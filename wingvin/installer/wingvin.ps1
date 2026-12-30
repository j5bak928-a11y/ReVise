# What install.ps1 and add-mod.ps1 share: finding WingVIn, asking, and WingVIn's list of mods that are on.
# They set $source, $Quiet and $title first.

function Show-Text([string]$text, [string]$buttons = 'OK', [string]$icon = 'Information') {
    if ($Quiet) { Write-Host $text; return 'OK' }
    $top = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true }
    try { return [string][System.Windows.Forms.MessageBox]::Show($top, $text, $title, $buttons, $icon) } finally { $top.Dispose() }
}

function Test-WingVIn([string]$path) {
    return [bool]$path -and (Test-Path -LiteralPath (Join-Path $path 'WingVIn.exe') -PathType Leaf)
}

function Get-RunningFolder {
    Get-Process -Name WingVIn -ErrorAction SilentlyContinue | ForEach-Object { if ($_.Path) { Split-Path $_.Path } }
}

# Best guess first: the one that runs, those with a shortcut, then the usual places, newest first.
function Find-WingVIn {
    $found = New-Object System.Collections.Generic.List[string]
    $add = { param($path) if ((Test-WingVIn $path) -and $found -notcontains $path) { $found.Add($path) } }
    # Unpacked inside WingVIn's own folder or its mods folder.
    $up = $source
    for ($i = 0; $i -lt 4 -and $up; $i++) { $up = Split-Path $up; & $add $up }
    Get-RunningFolder | ForEach-Object { & $add $_ }
    $desktop = [Environment]::GetFolderPath('Desktop')
    $shell = New-Object -ComObject WScript.Shell
    foreach ($place in $desktop, [Environment]::GetFolderPath('Programs'), "$env:APPDATA\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar") {
        if (-not $place -or -not (Test-Path -LiteralPath $place)) { continue }
        Get-ChildItem -LiteralPath $place -Filter *.lnk -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '*WingVIn*' } | ForEach-Object {
            $target = $shell.CreateShortcut($_.FullName).TargetPath
            if ($target -like '*\WingVIn.exe') { & $add (Split-Path $target) }
        }
    }
    $places = @("$env:USERPROFILE\Downloads", $desktop, [Environment]::GetFolderPath('MyDocuments'))
    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        if ($drive.DriveType -ne 'Fixed' -or -not $drive.IsReady) { continue }
        $places += $drive.RootDirectory.FullName
        $places += 'Games', 'Game', 'WingVIn', 'Mods' | ForEach-Object { Join-Path $drive.RootDirectory.FullName $_ }
    }
    $hits = foreach ($place in $places | Where-Object { $_ -and (Test-Path -LiteralPath $_) }) {
        $depth = if ($place.Length -le 3) { 1 } else { 2 }
        Get-ChildItem -LiteralPath $place -Filter WingVIn.exe -File -Recurse -Depth $depth -ErrorAction SilentlyContinue
    }
    $hits | Sort-Object LastWriteTime -Descending | ForEach-Object { & $add $_.DirectoryName }
    return $found.ToArray()
}

function Select-Folder {
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog -Property @{ Description = 'Choose the folder that has WingVIn.exe in it.'; ShowNewFolderButton = $false }
    while ($dialog.ShowDialog() -eq 'OK') {
        if (Test-WingVIn $dialog.SelectedPath) { return $dialog.SelectedPath }
        if ((Show-Text "There is no WingVIn.exe in this folder:`n$($dialog.SelectedPath)`n`nChoose another one?" 'OKCancel' 'Warning') -ne 'OK') { return $null }
    }
    return $null
}

# Turns a mod on in WingVIn's own list, and leaves every other line as it is.
function Enable-Mod([string]$mods, [string]$id) {
    $file = Join-Path $mods '.pengvin\state.toml'
    $utf8 = New-Object System.Text.UTF8Encoding $false
    if (-not (Test-Path -LiteralPath $file)) {
        New-Item -ItemType Directory -Force -Path (Split-Path $file) | Out-Null
        [IO.File]::WriteAllText($file, "[enabled]`n$id = true`n", $utf8)
        return
    }
    $text = [IO.File]::ReadAllText($file)
    $section = [regex]::Match($text, '(?ms)^\[enabled\][ \t]*\r?\n(.*?)(?=^\[|\z)')
    if (-not $section.Success) {
        $new = $text.TrimEnd() + "`n`n[enabled]`n$id = true`n"
    } else {
        $body = $section.Groups[1]
        $line = [regex]::Match($body.Value, ('(?m)^[ \t]*"?' + [regex]::Escape($id) + '"?[ \t]*=[ \t]*(true|false)'))
        if ($line.Success) {
            $value = $line.Groups[1]
            $new = $text.Remove($body.Index + $value.Index, $value.Length).Insert($body.Index + $value.Index, 'true')
        } else {
            $new = $text.Insert($body.Index, "$id = true`n")
        }
    }
    if ($new -cne $text) { [IO.File]::WriteAllText($file, $new, $utf8) }
}

# Creates vise.ini with only a comment line if it does not exist; never changes an existing one.
function Ensure-ViseIni([string]$mods) {
    $ini = Join-Path $mods '.pengvin\data\vise\vise.ini'
    if (Test-Path -LiteralPath $ini) { return }
    New-Item -ItemType Directory -Force -Path (Split-Path $ini) | Out-Null
    $utf8 = New-Object System.Text.UTF8Encoding $false
    [IO.File]::WriteAllText($ini, "# ReVISE settings`n", $utf8)
}
