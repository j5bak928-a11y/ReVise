# Gets the newest ReVISE from its GitHub releases and installs it. Started by ReVISE.exe. It needs no administrator,
# asks before it downloads, checks the ZIP against GitHub's checksum, and keeps the version it replaces.
#   -Folder <WingVIn folder> -Quiet   update there without questions
#   -AppDir <ReVISE app folder>       also update ReVISE.exe and bundled vise\ there
#   -IncludePrerelease                check RC / beta pre-releases as well
#   -Tag <release tag>                install a specific release tag (e.g. v0.2.8-rc1)
#   -Api <address>                    another place to ask, for tests
param([string]$Folder, [string]$AppDir, [switch]$Quiet, [switch]$IncludePrerelease, [string]$Tag, [string]$Api = '')
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Add-Type -AssemblyName System.Windows.Forms, System.IO.Compression.FileSystem
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$source = $PSScriptRoot
$title = 'Update ReVISE'
. (Join-Path $PSScriptRoot 'wingvin.ps1')

function Compare-ReVISEVersion([string]$a, [string]$b) {
    $ma = [regex]::Match(($a -replace '^[vV]', ''), '^(\d+\.\d+\.\d+)(?:-(.+))?$')
    $mb = [regex]::Match(($b -replace '^[vV]', ''), '^(\d+\.\d+\.\d+)(?:-(.+))?$')
    if (-not $ma.Success -or -not $mb.Success) { return [string]::Compare($a, $b, [StringComparison]::OrdinalIgnoreCase) }
    $bc = ([version]$ma.Groups[1].Value).CompareTo([version]$mb.Groups[1].Value)
    if ($bc -ne 0) { return $bc }
    $pa = $ma.Groups[2].Value
    $pb = $mb.Groups[2].Value
    if (-not $pa -and -not $pb) { return 0 }
    if (-not $pa) { return 1 }
    if (-not $pb) { return -1 }
    $sa = @([regex]::Split($pa, '(?<=\d)(?=\D)|(?<=\D)(?=\d)|\.'))
    $sb = @([regex]::Split($pb, '(?<=\d)(?=\D)|(?<=\D)(?=\d)|\.'))
    $max = [Math]::Max($sa.Count, $sb.Count)
    for ($i = 0; $i -lt $max; $i++) {
        if ($i -ge $sa.Count) { return -1 }
        if ($i -ge $sb.Count) { return 1 }
        [int]$na = 0; [int]$nb = 0
        $ia = [int]::TryParse($sa[$i], [ref]$na)
        $ib = [int]::TryParse($sb[$i], [ref]$nb)
        if ($ia -and $ib) {
            if ($na -ne $nb) { return $na.CompareTo($nb) }
        } else {
            $cc = [string]::Compare($sa[$i], $sb[$i], [StringComparison]::OrdinalIgnoreCase)
            if ($cc -ne 0) { return $cc }
        }
    }
    return 0
}

function Get-Version([string]$vise) {
    $file = Join-Path $vise 'mod.toml'
    if (Test-Path -LiteralPath $file) { return [regex]::Match([IO.File]::ReadAllText($file), '(?m)^version = "(\d+\.\d+\.\d+)').Groups[1].Value }
}

function Copy-Tree([string]$from, [string]$to, [string[]]$names) {
    foreach ($name in $names) {
        $file = Join-Path $from $name
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { continue }
        New-Item -ItemType Directory -Force -Path (Split-Path (Join-Path $to $name)) | Out-Null
        Copy-Item -LiteralPath $file -Destination (Join-Path $to $name) -Force
    }
}

$temp = Join-Path ([IO.Path]::GetTempPath()) ('revise-update-' + [guid]::NewGuid().ToString('N'))
$kept = $null
try {
    if (-not $Folder) {
        if ($Quiet) { throw 'Use -Folder with -Quiet.' }
        Write-Host 'Looking for WingVIn...'
        # The first one that has ReVISE.
        $Folder = @(Find-WingVIn | Where-Object { Get-Version (Join-Path $_ 'mods\vise') })[0]
        if (-not $Folder) { $Folder = Select-Folder }
        if (-not $Folder) { exit 2 }
    }
    if (-not (Test-WingVIn $Folder)) { throw "There is no WingVIn.exe in $Folder" }
    $Folder = (Get-Item -LiteralPath $Folder).FullName
    $vise = Join-Path $Folder 'mods\vise'
    $old = Get-Version $vise
    if (-not $old) { throw "ReVISE is not installed in $Folder. Install ReVISE in ReVISE.exe first." }

    $from = $null
    $zipRoot = $null
    $new = $null
    $localVer = Get-Version $source
    $sameDir = $source.TrimEnd('\') -ieq $vise.TrimEnd('\')
    if (-not $Tag -and -not $IncludePrerelease -and -not $sameDir -and $localVer -and ([version]$localVer -gt [version]$old) -and (Test-Path -LiteralPath "$source\vise.dll" -PathType Leaf) -and (Test-Path -LiteralPath "$source\install.ps1" -PathType Leaf)) {
        $new = $localVer
        if (-not $Quiet -and (Show-Text "ReVISE $new is in this folder. You have $old.`n`n$Folder`n`nInstall it now? Your mods, scripts and saves stay." 'YesNo' 'Question') -ne 'Yes') { exit 2 }
        while (@(Get-RunningFolder) -contains $Folder) {
            if ($Quiet) { throw 'WingVIn is open. Close it first.' }
            if ((Show-Text 'WingVIn is open. Save your game, close WingVIn, then press Retry.' 'RetryCancel' 'Warning') -ne 'Retry') { exit 2 }
        }
        $from = $source
    } else {
        Write-Host 'Asking GitHub for ReVISE release...'
        $release = $null
        if ($Api) {
            $resp = Invoke-RestMethod -Uri $Api -UserAgent "ReVISE/$old" -TimeoutSec 20
            if ($resp -is [array]) {
                $release = @($resp | Where-Object { -not $_.draft -and ($IncludePrerelease -or -not $_.prerelease) }) |
                    Sort-Object -Property { $_.tag_name } -Descending | Select-Object -First 1
                if ($release) {
                    foreach ($cand in @($resp | Where-Object { -not $_.draft -and ($IncludePrerelease -or -not $_.prerelease) })) {
                        if ((Compare-ReVISEVersion $cand.tag_name $release.tag_name) -gt 0) { $release = $cand }
                    }
                }
            } else {
                $release = $resp
            }
        } elseif ($Tag) {
            $safeTag = [uri]::EscapeDataString($Tag)
            $release = Invoke-RestMethod -Uri "https://api.github.com/repos/j5bak928-a11y/ReVise/releases/tags/$safeTag" -UserAgent "ReVISE/$old" -TimeoutSec 20
        } elseif ($IncludePrerelease) {
            $list = Invoke-RestMethod -Uri 'https://api.github.com/repos/j5bak928-a11y/ReVise/releases?per_page=15' -UserAgent "ReVISE/$old" -TimeoutSec 20
            foreach ($cand in @($list | Where-Object { -not $_.draft })) {
                if (-not $release -or (Compare-ReVISEVersion $cand.tag_name $release.tag_name) -gt 0) { $release = $cand }
            }
        } else {
            $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/j5bak928-a11y/ReVise/releases/latest' -UserAgent "ReVISE/$old" -TimeoutSec 20
        }
        if (-not $release) { throw 'No matching ReVISE release was found on GitHub.' }
        $newMatch = [regex]::Match([string]$release.tag_name, '^v?(\d+\.\d+\.\d+)(?:-(?:rc|beta|alpha)[A-Za-z0-9.]*)?$')
        $new = [regex]::Match([string]$release.tag_name, '^v?(\d+\.\d+\.\d+(?:-(?:rc|beta|alpha)[A-Za-z0-9.]*)?)$').Groups[1].Value
        $newBase = $newMatch.Groups[1].Value
        if (-not $new -or -not $newBase) { throw 'GitHub gave no version that this updater knows.' }
        if (-not $Tag -and (Compare-ReVISEVersion $new $old) -le 0) { [void](Show-Text "You have the newest ReVISE: $old`n`n$Folder"); exit 0 }
        $asset = @($release.assets | Where-Object { $_.name -eq "ReVISE-$new.zip" })[0]
        $sum = [regex]::Match([string]$asset.digest, '^sha256:([0-9a-fA-F]{64})$').Groups[1].Value
        if (-not $asset -or -not $sum) { throw "ReVISE $new has no ZIP with a checksum yet. Try again later." }
        $size = '{0:0.0} MB' -f ($asset.size / 1MB)
        if (-not $Quiet -and (Show-Text "ReVISE $new is out. You have $old.`n`n$Folder`n`nDownload it from GitHub ($size) and install it? Your mods, scripts and saves stay." 'YesNo' 'Question') -ne 'Yes') { exit 2 }
        while (@(Get-RunningFolder) -contains $Folder) {
            if ($Quiet) { throw 'WingVIn is open. Close it first.' }
            if ((Show-Text 'WingVIn is open. Save your game, close WingVIn, then press Retry.' 'RetryCancel' 'Warning') -ne 'Retry') { exit 2 }
        }

        Write-Host "Downloading ReVISE $new..."
        New-Item -ItemType Directory -Path $temp | Out-Null
        $zip = Join-Path $temp 'ReVISE.zip'
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip -UserAgent "ReVISE/$old" -UseBasicParsing -TimeoutSec 600
        if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $sum) { throw 'The download is damaged. Nothing was changed; try again.' }
        [IO.Compression.ZipFile]::ExtractToDirectory($zip, "$temp\new")
        $zipRoot = "$temp\new"
        $from = "$temp\new\vise"
        if ((Get-Version $from) -ne $newBase -or -not (Test-Path -LiteralPath "$from\vise.dll") -or -not (Test-Path -LiteralPath "$from\install.ps1")) { throw 'The ZIP is not a whole ReVISE. Nothing was changed.' }
    }

    # Only ReVISE's own files: what players or mods put in mods\vise is not touched.
    $names = Get-ChildItem -LiteralPath $from -File -Recurse | ForEach-Object { $_.FullName.Substring((Get-Item -LiteralPath $from).FullName.Length + 1) }
    $kept = Join-Path $Folder "mods\.pengvin\data\vise\before-update\$old"
    Copy-Tree $vise $kept $names
    if ((Get-FileHash -LiteralPath "$kept\vise.dll").Hash -ne (Get-FileHash -LiteralPath "$vise\vise.dll").Hash) { throw 'The old version could not be kept. Nothing was changed.' }

    Write-Host 'Installing...'
    $said = & (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -NoProfile -ExecutionPolicy Bypass -STA -File "$from\install.ps1" -Folder $Folder -Quiet
    $expectedInstalled = if ($newBase) { $newBase } else { $new }
    if ($LASTEXITCODE -ne 0 -or (Get-Version $vise) -ne $expectedInstalled) {
        Copy-Tree $kept $vise $names
        throw "ReVISE $old was put back. $said"
    }
    Ensure-ViseIni (Join-Path $Folder 'mods')

    # Also update ReVISE.exe and bundled vise\ when updating from a release ZIP.
    $stagedExe = $null
    if ($zipRoot -and (Test-Path -LiteralPath "$zipRoot\ReVISE.exe" -PathType Leaf)) {
        $targetApp = $null
        if ($AppDir -and (Test-Path -LiteralPath $AppDir -PathType Container)) {
            $targetApp = (Get-Item -LiteralPath $AppDir).FullName
        } else {
            $parentDir = Split-Path $source -Parent
            if ($parentDir -and (Test-Path -LiteralPath (Join-Path $parentDir 'ReVISE.exe') -PathType Leaf)) {
                $targetApp = (Get-Item -LiteralPath $parentDir).FullName
            }
        }
        if ($targetApp) {
            $bundledDir = Join-Path $targetApp 'vise'
            if ((Test-Path -LiteralPath $bundledDir -PathType Container) -and ($bundledDir.TrimEnd('\') -ine $vise.TrimEnd('\'))) {
                try { Copy-Tree $from $bundledDir $names } catch {}
            }
            $srcExe = Join-Path $zipRoot 'ReVISE.exe'
            $dstExe = Join-Path $targetApp 'ReVISE.exe'
            $srcHash = (Get-FileHash -LiteralPath $srcExe -Algorithm SHA256).Hash
            if ($AppDir) {
                # Running ReVISE.exe is locked by Windows: stage ReVISE.exe.new for safe swap on exit.
                $staged = "$dstExe.new"
                Copy-Item -LiteralPath $srcExe -Destination $staged -Force
                if ((Get-FileHash -LiteralPath $staged -Algorithm SHA256).Hash -eq $srcHash) {
                    $stagedExe = $staged
                }
            } else {
                try {
                    Copy-Item -LiteralPath $srcExe -Destination $dstExe -Force
                } catch {
                    $staged = "$dstExe.new"
                    Copy-Item -LiteralPath $srcExe -Destination $staged -Force
                    if ((Get-FileHash -LiteralPath $staged -Algorithm SHA256).Hash -eq $srcHash) {
                        $stagedExe = $staged
                    }
                }
            }
        }
    }

    [void](Show-Text "ReVISE $new is installed.`n`nYour old version $old is kept here:`n$kept")
    if ($stagedExe) { Write-Output "APP_UPDATE $stagedExe" }
    exit 0
} catch {
    [void](Show-Text "ReVISE was not updated.`n`n$($_.Exception.Message)" 'OK' 'Error')
    exit 1
} finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue }
}
