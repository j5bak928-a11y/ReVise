# Packs ReVISE and WingVIn logs into one ZIP for a GitHub bug report, with the Windows user name and PC name taken out.
# Started by "Make bug report.bat". Needs no administrator, downloads nothing and changes nothing in WingVIn.
#   -Folder <WingVIn folder> -Out <zip path> -Quiet   build the ZIP without questions
param([string]$Folder, [string]$Out, [switch]$Quiet)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.IO.Compression, System.IO.Compression.FileSystem
$source = $PSScriptRoot
$title = 'Make bug report'
. (Join-Path $PSScriptRoot 'wingvin.ps1')

function Scrub-Text([string]$text, [string]$userName, [string]$pcName) {
    if (-not $text) { return '' }
    # Scrub any Windows user folder path first (even if from another account or escaped in JSON).
    $text = [regex]::Replace($text, '(?i)([A-Za-z]:\\+Users\\+)[^\\/\r\n"''\s]+', '${1}<user>')
    $text = [regex]::Replace($text, '(?i)([A-Za-z]:/+Users/+)[^\\/\r\n"''\s]+', '${1}<user>')
    $text = [regex]::Replace($text, '(?i)(/[A-Za-z]/Users/)[^\\/\r\n"''\s]+', '${1}<user>')
    if ($userName -and $userName.Length -ge 2) {
        $text = [regex]::Replace($text, '(?i)(?<![A-Za-z0-9])' + [regex]::Escape($userName) + '(?![A-Za-z0-9])', '<user>')
    }
    if ($pcName -and $pcName.Length -ge 2) {
        $text = [regex]::Replace($text, '(?i)(?<![A-Za-z0-9])' + [regex]::Escape($pcName) + '(?![A-Za-z0-9])', '<pc>')
    }
    return $text
}

function Read-SafeTail([string]$path, [int]$maxBytes) {
    $fs = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    try {
        if ($fs.Length -gt $maxBytes) { [void]$fs.Seek($fs.Length - $maxBytes, [IO.SeekOrigin]::Begin) }
        $buf = New-Object byte[] ($fs.Length - $fs.Position)
        $read = $fs.Read($buf, 0, $buf.Length)
        return [Text.Encoding]::UTF8.GetString($buf, 0, $read)
    } finally { $fs.Dispose() }
}

function Get-LastViseRun([string]$path) {
    $text = Read-SafeTail $path (2 * 1024 * 1024)
    $hits = [regex]::Matches($text, '(?m)^\[INFO\] (?:vise: mods that load before the game|VISE [0-9]+\.[0-9]+)')
    if ($hits.Count -gt 0) {
        $lastStart = $hits[$hits.Count - 1].Index
        # Step back if the "early" header is right above "VISE x.y.z starting".
        if ($hits.Count -ge 2 -and
            $hits[$hits.Count - 1].Value -match 'VISE ' -and
            $hits[$hits.Count - 2].Value -match 'vise: mods that load' -and
            ($lastStart - $hits[$hits.Count - 2].Index) -lt 8000) {
            $lastStart = $hits[$hits.Count - 2].Index
        }
        return $text.Substring($lastStart)
    }
    return $text
}

function List-Folder([string]$dir) {
    if (-not (Test-Path -LiteralPath $dir)) { return @('  (not created yet)') }
    $items = @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue | Sort-Object PSIsContainer, Name)
    if (-not $items.Count) { return @('  (empty)') }
    return @($items | ForEach-Object { if ($_.PSIsContainer) { "  $($_.Name)\" } else { "  $($_.Name) ($($_.Length) bytes)" } })
}

function Add-ZipText($zip, [string]$entryName, [string]$text) {
    $entry = $zip.CreateEntry($entryName, [IO.Compression.CompressionLevel]::Optimal)
    $sw = New-Object IO.StreamWriter($entry.Open(), (New-Object Text.UTF8Encoding $false))
    try { $sw.Write($text) } finally { $sw.Dispose() }
}

try {
    if (-not $Folder) {
        if ($Quiet) { throw 'Use -Folder with -Quiet.' }
        Write-Host 'Looking for WingVIn...'
        $Folder = @(Find-WingVIn | Where-Object { Test-Path -LiteralPath (Join-Path $_ 'mods\vise\vise.dll') })[0]
        if (-not $Folder) { $Folder = @(Find-WingVIn)[0] }
        if (-not $Folder) { [void](Show-Text 'No WingVIn folder was found. Choose your WingVIn folder.'); $Folder = Select-Folder }
        if (-not $Folder) { exit 2 }
    }
    if (-not (Test-WingVIn $Folder)) { throw "There is no WingVIn.exe in $Folder" }
    $Folder = (Get-Item -LiteralPath $Folder).FullName
    $mods = Join-Path $Folder 'mods'
    $data = Join-Path $mods '.pengvin\data\vise'
    $userName = $env:USERNAME
    $pcName = $env:COMPUTERNAME

    $reviseVer = '(not installed)'
    $modToml = Join-Path $mods 'vise\mod.toml'
    if (Test-Path -LiteralPath $modToml -PathType Leaf) {
        $m = [regex]::Match([IO.File]::ReadAllText($modToml), '(?m)^\s*version\s*=\s*"([^"]+)"')
        if ($m.Success) { $reviseVer = $m.Groups[1].Value }
    }

    $logsDir = Join-Path $Folder 'logs'
    $newestLog = if (Test-Path -LiteralPath $logsDir) {
        Get-ChildItem -LiteralPath $logsDir -Filter *.log -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    }
    $newestCrash = if (Test-Path -LiteralPath $logsDir) {
        Get-ChildItem -LiteralPath $logsDir -Filter crash-*.txt -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    }
    $wingvinVer = '(unknown)'
    $wingvinText = $null
    if ($newestLog) {
        $wingvinText = Read-SafeTail $newestLog.FullName (2 * 1024 * 1024)
        $wm = [regex]::Match($wingvinText, '(?m)^WingVIn\s+version=([^\s]+)')
        if ($wm.Success) { $wingvinVer = $wm.Groups[1].Value }
    }

    $summary = New-Object System.Collections.Generic.List[string]
    $summary.Add("ReVISE bug report ($(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))")
    $summary.Add("ReVISE version: $reviseVer")
    $summary.Add("WingVIn version: $wingvinVer")
    $summary.Add("WingVIn folder: $Folder")
    $summary.Add("WingVIn running now: $(if (@(Get-RunningFolder) -contains $Folder) { 'yes (close WingVIn first for complete logs)' } else { 'no' })")
    $summary.Add('')
    $statePath = Join-Path $mods '.pengvin\state.toml'
    $summary.Add('=== mods/.pengvin/state.toml ===')
    if (Test-Path -LiteralPath $statePath -PathType Leaf) { $summary.Add([IO.File]::ReadAllText($statePath).TrimEnd()) } else { $summary.Add('(missing)') }
    $summary.Add('')
    foreach ($pair in @(
        @('user-plugins', "$data\user-plugins"),
        @('early', "$data\early"),
        @('user-scripts', "$data\user-scripts"),
        @('packages', "$data\packages"),
        @('mods/vise/windows', "$mods\vise\windows")
    )) {
        $summary.Add("=== $($pair[0]) ===")
        foreach ($line in List-Folder $pair[1]) { $summary.Add($line) }
        $summary.Add('')
    }

    if (-not $Out) {
        $desktop = [Environment]::GetFolderPath('Desktop')
        $dir = if ($desktop -and (Test-Path -LiteralPath $desktop)) { $desktop } else { $Folder }
        $Out = Join-Path $dir ('ReVISE-bug-report-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.zip')
    }
    $outParent = Split-Path $Out
    if ($outParent) { New-Item -ItemType Directory -Force -Path $outParent | Out-Null }
    if (Test-Path -LiteralPath $Out) { Remove-Item -LiteralPath $Out -Force }

    $zip = [IO.Compression.ZipFile]::Open($Out, 'Create')
    try {
        Add-ZipText $zip 'summary.txt' (Scrub-Text ($summary -join "`r`n") $userName $pcName)
        $viseLog = Join-Path $mods '.pengvin\logs\vise.log'
        if (Test-Path -LiteralPath $viseLog -PathType Leaf) {
            Add-ZipText $zip 'vise-last.log.txt' (Scrub-Text (Get-LastViseRun $viseLog) $userName $pcName)
        }
        if ($wingvinText) {
            Add-ZipText $zip 'wingvin-last.log.txt' (Scrub-Text $wingvinText $userName $pcName)
        }
        if ($newestCrash) {
            Add-ZipText $zip 'crash-last.txt' (Scrub-Text (Read-SafeTail $newestCrash.FullName (512 * 1024)) $userName $pcName)
        }
        $viseIni = Join-Path $data 'vise.ini'
        if (Test-Path -LiteralPath $viseIni -PathType Leaf) {
            $ini = [regex]::Replace([IO.File]::ReadAllText($viseIni), '(?m)^(\s*token\s*=\s*).+$', '${1}<removed>')
            Add-ZipText $zip 'vise.ini.txt' (Scrub-Text $ini $userName $pcName)
        }
        # Small mod logs beside plugins/early (e.g. DriveHUD.log, WardrobeStudioArchives.log).
        $modLogs = @(foreach ($d in "$data\early", "$data\user-plugins", "$mods\vise\windows") {
            if (Test-Path -LiteralPath $d) { Get-ChildItem -LiteralPath $d -Filter *.log -File -ErrorAction SilentlyContinue }
        }) | Sort-Object LastWriteTime -Descending | Select-Object -First 10
        $seenNames = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach ($ml in $modLogs) {
            $base = $ml.Name
            $entry = "mod-logs/$base.txt"
            $n = 1
            while (-not $seenNames.Add($entry)) { $entry = "mod-logs/$($ml.BaseName)-$($n++).log.txt" }
            Add-ZipText $zip $entry (Scrub-Text (Read-SafeTail $ml.FullName (256 * 1024)) $userName $pcName)
        }
    } finally { $zip.Dispose() }

    if ($Quiet) {
        Write-Host "REPORT $Out"
    } else {
        try { Start-Process 'explorer.exe' -ArgumentList "/select,`"$Out`"" } catch {}
        [void](Show-Text "Your bug report ZIP is ready:`n$Out`n`nYour Windows user name and PC name were taken out of the logs.`nDrag this ZIP into your bug report on GitHub:`nhttps://github.com/j5bak928-a11y/ReVise/issues/new/choose")
    }
    exit 0
} catch {
    [void](Show-Text "The bug report was not made.`n`n$($_.Exception.Message)" 'OK' 'Error')
    exit 1
}
