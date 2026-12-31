# Puts ReVISE in WingVIn's mods folder and turns it on. Started by ReVISE.exe. It needs no administrator, downloads
# nothing, and changes only mods\vise, the line "vise" in WingVIn's list of mods that are on, and creates vise.ini if missing.
#   -Folder <WingVIn folder> -Quiet   install there without questions
#   -Find                             only print the WingVIn folders it finds
param([string]$Folder, [switch]$Quiet, [switch]$Find)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
$source = $PSScriptRoot
$title = 'Install ReVISE'
. (Join-Path $PSScriptRoot 'wingvin.ps1')

function Install-ReVISE([string]$root) {
    $target = Join-Path $root 'mods\vise'
    if ([IO.Path]::GetFullPath($target).TrimEnd('\') -ne [IO.Path]::GetFullPath($source).TrimEnd('\')) {
        foreach ($file in Get-ChildItem -LiteralPath $source -File -Recurse) {
            $name = $file.FullName.Substring($source.TrimEnd('\').Length + 1)
            if ($name -in 'install.ps1', 'update.ps1', 'wingvin.ps1', 'add-mod.ps1', 'add-mod-window.ps1', 'bug-report.ps1') { continue }
            $to = Join-Path $target $name
            New-Item -ItemType Directory -Force -Path (Split-Path $to) | Out-Null
            Copy-Item -LiteralPath $file.FullName -Destination $to -Force
            if ((Get-FileHash -LiteralPath $to).Hash -ne (Get-FileHash -LiteralPath $file.FullName).Hash) { throw "$name was not copied right." }
        }
    }
    $mods = Join-Path $root 'mods'
    Enable-Mod $mods 'vise'
    Ensure-ViseIni $mods
    $otherVise = @()
    foreach ($dir in Get-ChildItem -LiteralPath $mods -Directory -ErrorAction SilentlyContinue) {
        if ($dir.Name -eq 'vise' -or $dir.Name.StartsWith('.')) { continue }
        $toml = Join-Path $dir.FullName 'mod.toml'
        if ((Test-Path -LiteralPath $toml) -and ([IO.File]::ReadAllText($toml) -match '(?m)^\s*id\s*=\s*"vise"')) {
            $otherVise += $dir.Name
        }
    }
    if ($otherVise.Count -gt 0) {
        Write-Host ("Warning: another VISE mod folder was found (" + ($otherVise -join ', ') + "). Turn off WingVIn's built-in VISE so mods do not load twice.")
    }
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
