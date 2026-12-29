# Puts ReVISE in WingVIn's mods folder and turns it on. Started by "Install ReVISE.bat". It needs no administrator, downloads
# nothing, and changes only mods\vise and the line "vise" in WingVIn's list of mods that are on.
#   -Folder <WingVIn folder> -Quiet   install there without questions
#   -Find                             only print the WingVIn folders it finds
param([string]$Folder, [switch]$Quiet, [switch]$Find)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
$source = $PSScriptRoot

function Show-Text([string]$text, [string]$buttons = 'OK', [string]$icon = 'Information') {
    if ($Quiet) { Write-Host $text; return 'OK' }
    $top = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true }
    try { return [string][System.Windows.Forms.MessageBox]::Show($top, $text, 'Install ReVISE', $buttons, $icon) } finally { $top.Dispose() }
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

# Turns ReVISE on in WingVIn's own list, and leaves every other line as it is.
function Enable-Mod([string]$mods) {
    $file = Join-Path $mods '.pengvin\state.toml'
    $utf8 = New-Object System.Text.UTF8Encoding $false
    if (-not (Test-Path -LiteralPath $file)) {
        New-Item -ItemType Directory -Force -Path (Split-Path $file) | Out-Null
        [IO.File]::WriteAllText($file, "[enabled]`nvise = true`n", $utf8)
        return
    }
    $text = [IO.File]::ReadAllText($file)
    $section = [regex]::Match($text, '(?ms)^\[enabled\][ \t]*\r?\n(.*?)(?=^\[|\z)')
    if (-not $section.Success) {
        $new = $text.TrimEnd() + "`n`n[enabled]`nvise = true`n"
    } else {
        $body = $section.Groups[1]
        $line = [regex]::Match($body.Value, '(?m)^[ \t]*"?vise"?[ \t]*=[ \t]*(true|false)')
        if ($line.Success) {
            $value = $line.Groups[1]
            $new = $text.Remove($body.Index + $value.Index, $value.Length).Insert($body.Index + $value.Index, 'true')
        } else {
            $new = $text.Insert($body.Index, "vise = true`n")
        }
    }
    if ($new -cne $text) { [IO.File]::WriteAllText($file, $new, $utf8) }
}

function Install-ReVISE([string]$root) {
    $target = Join-Path $root 'mods\vise'
    if ([IO.Path]::GetFullPath($target).TrimEnd('\') -ne [IO.Path]::GetFullPath($source).TrimEnd('\')) {
        foreach ($file in Get-ChildItem -LiteralPath $source -File -Recurse) {
            $name = $file.FullName.Substring($source.TrimEnd('\').Length + 1)
            if ($name -eq 'install.ps1') { continue }
            $to = Join-Path $target $name
            New-Item -ItemType Directory -Force -Path (Split-Path $to) | Out-Null
            Copy-Item -LiteralPath $file.FullName -Destination $to -Force
            if ((Get-FileHash -LiteralPath $to).Hash -ne (Get-FileHash -LiteralPath $file.FullName).Hash) { throw "$name was not copied right." }
        }
    }
    Enable-Mod (Join-Path $root 'mods')
}

try {
    if ($Find) { Find-WingVIn; exit 0 }
    if (-not (Test-Path -LiteralPath (Join-Path $source 'vise.dll'))) { throw 'vise.dll is missing. Unpack the whole ZIP again.' }
    $version = [regex]::Match([IO.File]::ReadAllText((Join-Path $source 'mod.toml')), '(?m)^version = "([^"]+)"').Groups[1].Value
    if (-not $Folder) {
        if ($Quiet) { throw 'Use -Folder with -Quiet.' }
        Write-Host 'Looking for WingVIn...'
        $first = @(Find-WingVIn)[0]
        if ($first) {
            $answer = Show-Text "WingVIn found here:`n$first`n`nInstall ReVISE $version there?`n`nYes = install`nNo = choose another folder" 'YesNoCancel' 'Question'
            if ($answer -eq 'Yes') { $Folder = $first } elseif ($answer -eq 'No') { $Folder = Select-Folder }
        } elseif ((Show-Text 'WingVIn was not found. Choose its folder yourself?' 'OKCancel' 'Question') -eq 'OK') { $Folder = Select-Folder }
        if (-not $Folder) { exit 2 }
    }
    if (-not (Test-WingVIn $Folder)) { throw "There is no WingVIn.exe in $Folder" }
    $Folder = (Get-Item -LiteralPath $Folder).FullName
    while (@(Get-RunningFolder) -contains $Folder) {
        if ($Quiet) { throw 'WingVIn is open. Close it first.' }
        if ((Show-Text 'WingVIn is open. Save your game, close WingVIn, then press Retry.' 'RetryCancel' 'Warning') -ne 'Retry') { exit 2 }
    }
    Install-ReVISE $Folder
    [void](Show-Text "ReVISE $version is installed and turned on.`n`nStart WingVIn and press F4 in the game to open the menu.")
    exit 0
} catch {
    [void](Show-Text "ReVISE was not installed right.`n`n$($_.Exception.Message)" 'OK' 'Error')
    exit 1
}
