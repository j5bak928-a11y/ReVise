# Puts mods (ZIP, .7z, folder or file) in the folder where ReVISE loads them. Started by ReVISE.exe. It needs no
# administrator, downloads nothing and starts nothing of any mod, except Leonida Outfitters' own Install.bat after asking.
#   -Folder <WingVIn folder> -Quiet -Items <paths>   add without questions
#   -Plan                                            only say what it would do
param([string]$Folder, [string[]]$Items, [switch]$Quiet, [switch]$Plan, [int64]$TestFreeBytes = -1)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.IO.Compression.FileSystem
$source = $PSScriptRoot
$title = 'Add mod to ReVISE'
. (Join-Path $PSScriptRoot 'wingvin.ps1')
. (Join-Path $PSScriptRoot 'add-mod-window.ps1')

# VISE's own parts, which ReVISE has built in, and the start-up files of other loaders.
$builtIn = 'vise-luau', 'vise-menu', 'vise-vfs', 'vise-textures', 'vise-console', 'vise-mnk', 'vise_core', 'ViceHook', 'ScriptHookVI'
$loaders = 'version', 'dinput8', 'dxgi', 'winmm', 'xinput1_4', 'xinput1_3', 'd3d12', 'dsound'
# Folders that other loaders use, and so do ZIPs of mods for them.
$known = 'plugins', 'scripts', 'mods', 'packages', 'early', 'user-plugins', 'user-scripts'
$papers = '^(readme|licen[cs]e|changelog|changes|credits|notice)([._ -].*)?$'
$modInstallers = '^(?:(?:setup|install|installer|uninstall|uninstaller)|(?:setup|install|uninstall)[._ -].+|.+[._ -](?:setup|install|installer|uninstall|uninstaller))\.(bat|cmd|ps1|vbs|exe|msi)$'
$modUninstallers = '^(?:uninstall|uninstaller|uninstall[._ -].+|.+[._ -](?:uninstall|uninstaller))\.(bat|cmd|ps1|vbs|exe|msi)$'
$installerFolders = 'setup', 'installer', 'uninstaller'
# What the player may have changed: an update leaves it alone.
$settings = '.ini', '.cfg', '.json', '.toml', '.state', '.sqlite3'

# The names a 64-bit Windows library exports and the libraries it needs; $null for any other file.
function Read-Library([string]$path) {
    $b = [IO.File]::ReadAllBytes($path)
    try {
        if ($b.Length -lt 512 -or [BitConverter]::ToUInt16($b, 0) -ne 0x5A4D) { return $null }
        $pe = [BitConverter]::ToInt32($b, 60)
        if ([BitConverter]::ToUInt32($b, $pe) -ne 0x4550 -or [BitConverter]::ToUInt16($b, $pe + 4) -ne 0x8664) { return $null }
        $optional = $pe + 24
        $first = $optional + [BitConverter]::ToUInt16($b, $pe + 20)
        $parts = @(for ($i = 0; $i -lt [BitConverter]::ToUInt16($b, $pe + 6); $i++) {
            $s = $first + 40 * $i
            , @([BitConverter]::ToUInt32($b, $s + 12), [Math]::Max([BitConverter]::ToUInt32($b, $s + 8), [BitConverter]::ToUInt32($b, $s + 16)), [BitConverter]::ToUInt32($b, $s + 20))
        })
        $at = { param($rva) foreach ($p in $parts) { if ($rva -ge $p[0] -and $rva -lt $p[0] + $p[1]) { return [int]($rva - $p[0] + $p[2]) } } throw 'outside the file' }
        $name = { param($from) $to = [Array]::IndexOf($b, [byte]0, $from); [Text.Encoding]::ASCII.GetString($b, $from, $to - $from) }
        $exports = @(); $needs = @()
        $rva = [BitConverter]::ToUInt32($b, $optional + 112)
        if ($rva) {
            $e = & $at $rva
            $count = [BitConverter]::ToUInt32($b, $e + 24)
            if ($count) {
                $table = & $at ([BitConverter]::ToUInt32($b, $e + 32))
                $exports = for ($i = 0; $i -lt $count; $i++) { & $name (& $at ([BitConverter]::ToUInt32($b, $table + 4 * $i))) }
            }
        }
        $rva = [BitConverter]::ToUInt32($b, $optional + 120)
        if ($rva) {
            for ($d = & $at $rva; [BitConverter]::ToUInt32($b, $d + 12); $d += 20) { $needs += & $name (& $at ([BitConverter]::ToUInt32($b, $d + 12))) }
        }
        # Delay-load imports (directory 13): libraries loaded on first call.
        if ([BitConverter]::ToUInt32($b, $optional + 108) -gt 13) {
            $rva = [BitConverter]::ToUInt32($b, $optional + 216)
            if ($rva) {
                try {
                    $imageBase = [BitConverter]::ToUInt64($b, $optional + 24)
                    for ($d = & $at $rva; [BitConverter]::ToUInt32($b, $d + 4); $d += 32) {
                        $attr = [BitConverter]::ToUInt32($b, $d)
                        $nva = [BitConverter]::ToUInt32($b, $d + 4)
                        $nrva = if ($attr -band 1) { $nva } else { [uint32]([uint64]$nva - $imageBase) }
                        $needs += & $name (& $at $nrva)
                    }
                } catch {}
            }
        }
        # Runtime lookup of ViceHook.dll / vise_core.dll via GetModuleHandle or LoadLibrary.
        $ascii = [Text.Encoding]::ASCII.GetString($b)
        $hasLateLib = ($ascii -match '(?i)(?<![A-Za-z0-9_])(ViceHook|vise_core)\.dll(?![A-Za-z0-9_])') -or
                      ([Text.Encoding]::Unicode.GetString($b) -match '(?i)(?<![A-Za-z0-9_])(ViceHook|vise_core)\.dll(?![A-Za-z0-9_])')
        $hasHookApi = $ascii -match '(?<![A-Za-z0-9_])(scriptRegister|scriptRegisterAdditionalThread|nativeInit|keyboardHandlerRegister|presentCallbackRegister|vise_core_get_ui_bridge)(?![A-Za-z0-9_])'
        return [pscustomobject]@{ Exports = @($exports); Needs = @($needs); LateLib = $hasLateLib; HookApi = $hasHookApi }
    } catch { return $null }
}

# plugin: started by VISE or ViceHook. early: does its work when it is loaded. wingvin: a mod for WingVIn itself.
function Get-LibraryKind([IO.FileInfo]$file) {
    if ($builtIn -contains $file.BaseName) { return 'builtin' }
    if ($file.Extension -eq '.dll' -and $loaders -contains $file.BaseName) { return 'loader' }
    $library = Read-Library $file.FullName
    if (-not $library) { return 'broken' }
    if ($library.Exports -contains 'pengvin_mod_entry') { return 'wingvin' }
    if ($library.Exports -contains 'vise_plugin_init' -or $library.Exports -contains 'shvi_plugin_load' -or $library.Needs -match '^(vise_core\.dll|ViceHook\.dll)$') { return 'plugin' }
    if ($library.LateLib -and ($file.Extension -eq '.asi' -or $library.HookApi)) { return 'plugin' }
    if ($file.Extension -eq '.asi' -and $library.HookApi) { return 'plugin' }
    if ($library.Needs -match '^(ScriptHook|Audacity)') { return 'other' }
    return 'early'
}

function New-Work { return [pscustomobject]@{ Files = New-Object System.Collections.Generic.List[object]; Text = New-Object System.Collections.Generic.List[object]; Mods = New-Object System.Collections.Generic.List[string]; Notes = New-Object System.Collections.Generic.List[string]; Enable = New-Object System.Collections.Generic.List[string]; Relocate = New-Object System.Collections.Generic.List[object]; Skipped = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); Outfitters = $null } }

function Mark-SkippedTree($work, [string]$dir) {
    foreach ($f in Get-ChildItem -LiteralPath $dir -File -Recurse -Force -ErrorAction SilentlyContinue) { [void]$work.Skipped.Add($f.FullName) }
}

function Test-HasOwnMods([string]$dir) {
    foreach ($f in Get-ChildItem -LiteralPath $dir -File -Recurse -Force -ErrorAction SilentlyContinue) {
        if ($f.Name -in 'mod.toml', 'vise.mod.json' -or $f.Extension -in '.luau', '.lua', '.asi') { return $true }
    }
    return $false
}

function Note-Unaccounted($work, [string]$rootDir) {
    $copied = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($f in $work.Files) { [void]$copied.Add($f.From) }
    $base = $rootDir.TrimEnd('\').Length + 1
    $left = New-Object System.Collections.Generic.List[string]
    foreach ($f in Get-ChildItem -LiteralPath $rootDir -File -Recurse -Force -ErrorAction SilentlyContinue) {
        if ($copied.Contains($f.FullName) -or $work.Skipped.Contains($f.FullName)) { continue }
        if ($f.Name -match $papers) { continue }
        $left.Add($f.FullName.Substring($base))
    }
    if ($left.Count -eq 0) { return }
    $shown = if ($left.Count -le 5) { $left -join ', ' } else { (($left | Select-Object -First 5) -join ', ') + " (and $($left.Count - 5) more)" }
    $work.Notes.Add("Not copied (unknown where they belong): $shown")
}

function Get-ReVISEVersion([string]$mods) {
    $file = Join-Path $mods 'vise\mod.toml'
    if (Test-Path -LiteralPath $file -PathType Leaf) {
        return [regex]::Match([IO.File]::ReadAllText($file), '(?m)^\s*version\s*=\s*"(\d+\.\d+\.\d+)').Groups[1].Value
    }
}

function Get-FreeBytes([string]$path) {
    if ($TestFreeBytes -ge 0) { return $TestFreeBytes }
    try {
        $root = [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($path))
        if ($root -match '^[A-Za-z]:\\') { return ([IO.DriveInfo]::new($root)).AvailableFreeSpace }
    } catch {}
    return [int64]::MaxValue
}

function Test-OutfittersRoot([string]$dir) {
    return (Test-Path -LiteralPath (Join-Path $dir 'Install.bat') -PathType Leaf) -and
           (Test-Path -LiteralPath (Join-Path $dir 'setup\easy.py') -PathType Leaf) -and
           (Test-Path -LiteralPath (Join-Path $dir 'mods\WardrobeStudio.asi') -PathType Leaf)
}

function Find-Outfitters([string]$dir) {
    if (Test-OutfittersRoot $dir) { return $dir }
    $subs = @(Get-ChildItem -LiteralPath $dir -Directory -Force -ErrorAction SilentlyContinue)
    $files = @(Get-ChildItem -LiteralPath $dir -File -Force -ErrorAction SilentlyContinue)
    if ($subs.Count -eq 1 -and $files.Count -eq 0 -and (Test-OutfittersRoot $subs[0].FullName)) { return $subs[0].FullName }
    return $null
}

function Test-LootGoblinRoot([string]$dir) {
    return (Test-Path -LiteralPath (Join-Path $dir 'LootGoblinTracker.exe') -PathType Leaf) -and
           (Test-Path -LiteralPath (Join-Path $dir 'plugin\build\auto_tracker.asi') -PathType Leaf)
}

function Find-LootGoblin([string]$dir) {
    if (Test-LootGoblinRoot $dir) { return $dir }
    $subs = @(Get-ChildItem -LiteralPath $dir -Directory -Force -ErrorAction SilentlyContinue)
    $files = @(Get-ChildItem -LiteralPath $dir -File -Force -ErrorAction SilentlyContinue)
    if ($subs.Count -eq 1 -and $files.Count -eq 0 -and (Test-LootGoblinRoot $subs[0].FullName)) { return $subs[0].FullName }
    return $null
}

function Add-LootGoblin($work, [string]$dir, [string]$mods, [string]$data) {
    $plugin = Get-Item -LiteralPath (Join-Path $dir 'plugin\build\auto_tracker.asi') -Force
    $target = Add-Library $work $plugin (Get-LibraryKind $plugin) $mods $data
    Mark-SkippedTree $work $dir
    if ($target) {
        $work.Notes.Add('LootGoblin Tracker: added auto_tracker.asi. Unzip LootGoblinTracker-Portable in its own folder and run LootGoblinTracker.exe to open the map.')
    }
}

function Find-LeonidaExchange([string]$dir) {
    $candidates = @($dir)
    $subs = @(Get-ChildItem -LiteralPath $dir -Directory -Force -ErrorAction SilentlyContinue)
    $files = @(Get-ChildItem -LiteralPath $dir -File -Force -ErrorAction SilentlyContinue)
    if ($subs.Count -eq 1 -and $files.Count -eq 0) { $candidates += $subs[0].FullName }
    foreach ($c in $candidates) {
        # Manual ZIP layout: plugins\LeonidaExchange.asi + LeonidaExchange\leonida_exchange.luau
        if ((Test-Path -LiteralPath (Join-Path $c 'plugins\LeonidaExchange.asi') -PathType Leaf) -and
            (Test-Path -LiteralPath (Join-Path $c 'LeonidaExchange\leonida_exchange.luau') -PathType Leaf)) {
            return [pscustomobject]@{ Root = $c; Layout = 'manual' }
        }
        # Full Windows ZIP layout: runtime\plugins\LeonidaExchange.asi + scripts\leonida_exchange.luau
        if ((Test-Path -LiteralPath (Join-Path $c 'runtime\plugins\LeonidaExchange.asi') -PathType Leaf) -and
            (Test-Path -LiteralPath (Join-Path $c 'scripts\leonida_exchange.luau') -PathType Leaf)) {
            return [pscustomobject]@{ Root = $c; Layout = 'win64' }
        }
    }
    return $null
}

function Add-LeonidaExchange($work, $lx, [string]$mods, [string]$data) {
    $root = $lx.Root
    $winLx = Join-Path $mods 'vise\windows\LeonidaExchange'
    $asiPath = if ($lx.Layout -eq 'manual') { Join-Path $root 'plugins\LeonidaExchange.asi' } else { Join-Path $root 'runtime\plugins\LeonidaExchange.asi' }
    $plugin = Get-Item -LiteralPath $asiPath -Force
    $target = Add-Library $work $plugin (Get-LibraryKind $plugin) $mods $data
    if ($target) {
        if ($lx.Layout -eq 'manual') {
            Add-Tree $work (Join-Path $root 'LeonidaExchange') $winLx
        } else {
            $work.Files.Add([pscustomobject]@{ From = (Join-Path $root 'scripts\leonida_exchange.luau'); To = (Join-Path $winLx 'leonida_exchange.luau') })
            $libDir = Join-Path $root 'scripts\lib'
            if (Test-Path -LiteralPath $libDir -PathType Container) { Add-Tree $work $libDir (Join-Path $winLx 'lib') }
            $rec = Join-Path $root 'tools\Leonida-Recover.exe'
            if (Test-Path -LiteralPath $rec -PathType Leaf) { $work.Files.Add([pscustomobject]@{ From = $rec; To = (Join-Path $winLx 'Leonida-Recover.exe') }) }
        }
        $iconDir = Join-Path $root 'scripts\leonida_exchange'
        if (Test-Path -LiteralPath $iconDir -PathType Container) {
            Add-Tree $work $iconDir "$data\user-scripts\leonida_exchange"
        }
        # Clean up any stale standalone script copy from older ReVISE installs so vise-luau doesn't double-load it.
        $stale = "$data\user-scripts\leonida_exchange.luau"
        if (Test-Path -LiteralPath $stale -PathType Leaf) {
            $work.Relocate.Add([pscustomobject]@{ OldLib = $stale; OldDir = "$data\user-scripts"; Target = $winLx; Stem = '__lx_stale__' })
        }
    }
    Mark-SkippedTree $work $root
}

function Set-ClipboardText([string]$text) {
    try { [System.Windows.Forms.Clipboard]::SetText($text) } catch {}
}

function Test-NativeQuitOn([string]$mods, [string]$data) {
    $state = Join-Path $mods '.pengvin\state.toml'
    if ((Test-Path -LiteralPath $state -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $mods 'native-quit') -PathType Container)) {
        $text = [IO.File]::ReadAllText($state)
        $section = [regex]::Match($text, '(?ms)^\[enabled\][ \t]*\r?\n(.*?)(?=^\[|\z)')
        if ($section.Success -and $section.Groups[1].Value -match '(?m)^[ \t]*"?native-quit"?[ \t]*=[ \t]*true\b') { return $true }
    }
    foreach ($place in "$data\user-plugins", "$data\early", "$mods\vise\windows") {
        if (-not (Test-Path -LiteralPath $place)) { continue }
        if (Get-ChildItem -LiteralPath $place -File -ErrorAction SilentlyContinue | Where-Object { $_.BaseName -match '^NativeQuit$' -and $_.Extension -in '.asi', '.dll' }) { return $true }
    }
    return $false
}

function Get-OutfittersMissing([string]$mods, [string]$data) {
    $win = Join-Path $mods 'vise\windows'
    $missing = New-Object System.Collections.Generic.List[string]
    if (-not ((Test-Path -LiteralPath "$win\WardrobeStudio.asi" -PathType Leaf) -or (Test-Path -LiteralPath "$data\user-plugins\WardrobeStudio.asi" -PathType Leaf))) {
        $missing.Add('WardrobeStudio.asi')
    }
    if (-not ((Test-Path -LiteralPath "$win\WardrobeStudioArchives.dll" -PathType Leaf) -or (Test-Path -LiteralPath "$data\early\WardrobeStudioArchives.dll" -PathType Leaf))) {
        $missing.Add('WardrobeStudioArchives.dll')
    }
    $hasRpf = $false
    foreach ($rpf in "$win\rpf", "$data\early\rpf") {
        if ((Test-Path -LiteralPath $rpf -PathType Container) -and @(Get-ChildItem -LiteralPath $rpf -File -Recurse -ErrorAction SilentlyContinue).Count -gt 0) {
            $hasRpf = $true; break
        }
    }
    if (-not $hasRpf) { $missing.Add('rpf folder with files') }
    return $missing.ToArray()
}

function Find-LooseOutfitters([string]$data) {
    $found = New-Object System.Collections.Generic.List[string]
    $up = "$data\user-plugins"
    $ea = "$data\early"
    $hasMain = $false
    foreach ($dir in $up, $ea) {
        if (-not (Test-Path -LiteralPath $dir)) { continue }
        foreach ($marker in 'WardrobeStudio.asi', 'WardrobeStudio.dll', 'WardrobeStudioArchives.dll', '0-WardrobeStudioRow.asi') {
            if (Test-Path -LiteralPath (Join-Path $dir $marker) -PathType Leaf) { $hasMain = $true; break }
        }
        if (-not $hasMain -and @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'WorldOutfits*' }).Count -gt 0) {
            $hasMain = $true
        }
        if ($hasMain) { break }
    }
    if (-not $hasMain) { return @() }
    $names = 'WardrobeStudio.asi', 'WardrobeStudio.dll', 'WardrobeStudioArchives.dll', 'WardrobeStudioArchives.log',
             '0-WardrobeStudioRow.asi', 'rows.json', 'WardrobeStudio.ini', 'WardrobeStudio_room.state',
             'UiKit.dll', 'WardrobeStudio', 'WardrobeStudio_added.txt', 'WardrobeStudio_notshown.txt'
    foreach ($dir in $up, $ea) {
        if (-not (Test-Path -LiteralPath $dir)) { continue }
        foreach ($n in $names) {
            $p = Join-Path $dir $n
            if ((Test-Path -LiteralPath $p) -and ($found -notcontains $p)) { $found.Add($p) }
        }
        foreach ($wo in Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'WorldOutfits*' }) {
            if ($found -notcontains $wo.FullName) { $found.Add($wo.FullName) }
        }
    }
    $earlyDeps = 'libcrypto-3.dll', 'libffi-8.dll', 'libssl-3.dll', 'python3.dll', 'python312.dll', 'sqlite3.dll', 'vcruntime140.dll', 'vcruntime140_1.dll',
                 'python.exe', 'pythonw.exe', 'python312.zip', 'python312._pth', 'python.cat'
    if (Test-Path -LiteralPath $ea) {
        foreach ($d in $earlyDeps) {
            $p = Join-Path $ea $d
            if ((Test-Path -LiteralPath $p -PathType Leaf) -and ($found -notcontains $p)) { $found.Add($p) }
        }
        foreach ($pyd in Get-ChildItem -LiteralPath $ea -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Extension -ieq '.pyd' }) {
            if ($found -notcontains $pyd.FullName) { $found.Add($pyd.FullName) }
        }
        if ((Test-Path -LiteralPath "$ea\WardrobeStudioArchives.dll" -PathType Leaf) -and (Test-Path -LiteralPath "$ea\rpf" -PathType Container)) {
            $found.Add("$ea\rpf")
        }
    }
    return $found.ToArray()
}

function Move-LooseOutfitters([string[]]$items, [string]$data) {
    if (-not $items -or -not $items.Count) { return $null }
    $backup = Join-Path $data ('replaced\' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '\loose-outfitters')
    $base = $data.TrimEnd('\').Length + 1
    foreach ($src in $items) {
        if (-not (Test-Path -LiteralPath $src)) { continue }
        $rel = $src.Substring($base)
        $dst = Join-Path $backup $rel
        New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
        Move-Item -LiteralPath $src -Destination $dst -Force
    }
    return $backup
}

function Add-Outfitters($work, [string]$dir, [bool]$fromArchive, [string]$folderName, [string]$mods) {
    $ver = Get-ReVISEVersion $mods
    if (-not $ver -or ([version]$ver -lt [version]'0.2.5')) {
        $have = if ($ver) { " (you have $ver)" } else { '' }
        $work.Notes.Add("Leonida Outfitters: needs ReVISE 0.2.5 or newer$have. Update ReVISE first.")
        return
    }
    $viceHook = Join-Path $mods 'vise\windows\ViceHook.dll'
    if (-not (Test-Path -LiteralPath $viceHook -PathType Leaf)) {
        $work.Notes.Add('Leonida Outfitters: mods\vise\windows\ViceHook.dll is missing. Install ReVISE in ReVISE.exe first.')
        return
    }
    $need = [int64](3.5 * 1GB)
    $free = Get-FreeBytes $mods
    if ($free -lt $need) {
        $haveGB = [string]::Format([Globalization.CultureInfo]::InvariantCulture, '{0:0.0}', ($free / 1GB))
        $work.Notes.Add("Leonida Outfitters: needs at least 3.5 GB free disk space (only $haveGB GB free).")
        return
    }
    $data = Join-Path $mods '.pengvin\data\vise'
    $loose = @(Find-LooseOutfitters $data)
    $work.Outfitters = [pscustomobject]@{ Source = $dir; FromArchive = $fromArchive; FolderName = $folderName; Loose = $loose }
    $work.Mods.Add("Leonida Outfitters  (runs the mod's own installer)")
}

function Install-Outfitters($ows, [string]$mods, [bool]$cleanLoose = $true) {
    $data = Join-Path $mods '.pengvin\data\vise'
    $viceHook = Join-Path $mods 'vise\windows\ViceHook.dll'
    $cleanedTo = if ($cleanLoose -and $ows.Loose -and $ows.Loose.Count) { Move-LooseOutfitters $ows.Loose $data } else { $null }
    $runDir = $ows.Source
    $keptDir = $null
    if ($ows.FromArchive) {
        $safeName = ($ows.FolderName -replace '[^A-Za-z0-9._ -]', '_').Trim()
        if (-not $safeName) { $safeName = 'leonida-outfitters' }
        $keptDir = Join-Path $data "installers\$safeName"
        if (Test-Path -LiteralPath $keptDir) { Remove-Item -LiteralPath $keptDir -Recurse -Force }
        New-Item -ItemType Directory -Force -Path $keptDir | Out-Null
        Get-ChildItem -LiteralPath $ows.Source -Force | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $keptDir -Recurse -Force }
        $runDir = $keptDir
    }
    Set-ClipboardText $viceHook
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $env:ComSpec
    $psi.Arguments = '/c Install.bat'
    $psi.WorkingDirectory = $runDir
    $psi.UseShellExecute = (-not $Quiet)
    if ($Quiet) { $psi.CreateNoWindow = $true }
    $proc = [System.Diagnostics.Process]::Start($psi)
    $proc.WaitForExit()
    $missing = @(Get-OutfittersMissing $mods $data)
    $clash = Test-NativeQuitOn $mods $data
    return [pscustomobject]@{ Missing = $missing; NativeQuit = $clash; KeptDir = $keptDir; CleanedTo = $cleanedTo; ViceHook = $viceHook }
}

function Add-Tree($work, [string]$from, [string]$to) {
    $base = $from.TrimEnd('\').Length + 1
    foreach ($file in Get-ChildItem -LiteralPath $from -File -Recurse -Force) { $work.Files.Add([pscustomobject]@{ From = $file.FullName; To = Join-Path $to $file.FullName.Substring($base) }) }
}

function Get-DllShim([string]$mods) {
    $shim = Join-Path $mods 'vise\dll_mod_loader.dll'
    if (Test-Path -LiteralPath $shim -PathType Leaf) { return $shim }
    return $null
}

function Get-DllModId([string]$hint) {
    $id = ($hint -replace '\.(zip|7z)$', '' -replace '[^A-Za-z0-9_-]+', '-').Trim('-')
    if ($id.Length -gt 60) { $id = $id.Substring(0, 60).TrimEnd('-') }
    if (-not $id -or -not (Test-Id $id)) { $id = 'dll-mod' }
    return $id
}

# Reads safe file names from a dll_loader.txt manifest in exact written order.
function Get-DllLoaderEntries([string]$manifestPath) {
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) { return @() }
    $out = @()
    foreach ($raw in [IO.File]::ReadAllLines($manifestPath)) {
        $line = ($raw.TrimStart([char]0xFEFF) -split '#', 2)[0].Trim()
        if (-not $line -or $line -match '[\\/:]' -or $line -in '.', '..' -or $line -ieq 'dll_mod_loader.dll') { continue }
        $out += $line
    }
    return $out
}

# A WingVIn mod package: mod.toml (with version), the shim, dll_loader.txt, and the mod's DLLs.
function Add-DllPackage($work, [string]$hint, [object[]]$dlls, [string]$mods, [string]$shim) {
    $id = Get-DllModId $hint
    $pkg = Join-Path $mods $id
    $work.Files.Add([pscustomobject]@{ From = $shim; To = (Join-Path $pkg 'dll_mod_loader.dll') })
    $names = @()
    foreach ($dll in $dlls) {
        $work.Files.Add([pscustomobject]@{ From = $dll.FullName; To = (Join-Path $pkg $dll.Name) })
        $names += $dll.Name
    }
    $ver = Get-ReVISEVersion $mods
    if (-not $ver) { $ver = '0.2.8' }
    $safe = $hint -replace '"', "'"
    $toml = "name = `"$safe`"`nversion = `"$ver`"`ndescription = `"Windows DLL mod, loaded by ReVISE's DLL shim.`"`nlibrary = `"dll_mod_loader.dll`"`nenabled = true`n"
    $list = "# DLL files this shim loads, in order, one per line`n" + ($names -join "`n") + "`n"
    $work.Text.Add([pscustomobject]@{ To = (Join-Path $pkg 'mod.toml'); Text = $toml })
    $work.Text.Add([pscustomobject]@{ To = (Join-Path $pkg 'dll_loader.txt'); Text = $list })
    $work.Enable.Add($id)
    return $pkg
}

function Test-Id([string]$id) { return $id -match '^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$' }

# Where a library of this name already is, other than in $target.
function Find-Same([string]$mods, [string]$data, [string]$target, [string]$stem) {
    $places = @("$data\early", "$data\user-plugins") + @(Get-ChildItem -LiteralPath $mods -Directory | ForEach-Object { Join-Path $_.FullName 'early'; Join-Path $_.FullName 'plugins' })
    foreach ($place in $places) {
        if ($place -eq $target -or -not (Test-Path -LiteralPath $place)) { continue }
        $hit = Get-ChildItem -LiteralPath $place -File | Where-Object { $_.BaseName -eq $stem -and $_.Extension -in '.asi', '.dll' } | Select-Object -First 1
        if ($hit) { return $hit.FullName }
    }
    # Also check wrapped DLL mod packages using dll_loader.txt.
    foreach ($dir in Get-ChildItem -LiteralPath $mods -Directory -ErrorAction SilentlyContinue) {
        if ($dir.FullName -eq $target -or $dir.Name -like '.*' -or $dir.Name -ieq 'vise') { continue }
        $manifest = Join-Path $dir.FullName 'dll_loader.txt'
        foreach ($entry in (Get-DllLoaderEntries $manifest)) {
            $candidate = Join-Path $dir.FullName $entry
            if ((Test-Path -LiteralPath $candidate -PathType Leaf) -and ([IO.Path]::GetFileNameWithoutExtension($entry) -ieq $stem)) {
                return $candidate
            }
        }
    }
}

function Add-Library($work, [IO.FileInfo]$file, [string]$kind, [string]$mods, [string]$data) {
    switch ($kind) {
        'builtin' { [void]$work.Skipped.Add($file.FullName); $work.Notes.Add("$($file.Name): not needed, ReVISE has it built in."); return $null }
        'loader' { [void]$work.Skipped.Add($file.FullName); $work.Notes.Add("$($file.Name): not needed, it starts another loader."); return $null }
        'broken' { [void]$work.Skipped.Add($file.FullName); $work.Notes.Add("$($file.Name): not a 64-bit Windows library."); return $null }
        'wingvin' { [void]$work.Skipped.Add($file.FullName); $work.Notes.Add("$($file.Name): a mod for WingVIn itself, but its mod.toml is missing."); return $null }
        'other' { [void]$work.Skipped.Add($file.FullName); $work.Notes.Add("$($file.Name): made for a loader that ReVISE does not support."); return $null }
    }
    if ($file.Extension -eq '.dll' -and $kind -eq 'early') {
        $shim = Get-DllShim $mods
        if ($shim) {
            $pkgTarget = Join-Path $mods (Get-DllModId $file.BaseName)
            $same = Find-Same $mods $data $pkgTarget $file.BaseName
            $movedFrom = $null
            if ($same) {
                $sameDir = Split-Path $same -Parent
                if ($sameDir -eq "$data\early" -or $sameDir -eq "$data\user-plugins") {
                    $work.Relocate.Add([pscustomobject]@{ OldLib = $same; OldDir = $sameDir; Target = $pkgTarget; Stem = $file.BaseName })
                    $movedFrom = Split-Path $sameDir -Leaf
                } else {
                    [void]$work.Skipped.Add($file.FullName); $work.Notes.Add("$($file.Name): already there: $same"); return $null
                }
            }
            $pkg = Add-DllPackage $work $file.BaseName @($file) $mods $shim
            $label = 'DLL mod for WingVIn'
            if ($movedFrom) { $label += ", moving old copy from $movedFrom" }
            $work.Mods.Add("$($file.Name)  ($label)")
            return $pkg
        }
        $work.Notes.Add('ReVISE DLL shim (dll_mod_loader.dll) is missing; adding to early instead.')
    }
    $target = if ($kind -eq 'plugin') { "$data\user-plugins" } else { "$data\early" }
    $same = Find-Same $mods $data $target $file.BaseName
    $movedFrom = $null
    if ($same) {
        $sameDir = Split-Path $same -Parent
        if ($sameDir -eq "$data\early" -or $sameDir -eq "$data\user-plugins") {
            $work.Relocate.Add([pscustomobject]@{ OldLib = $same; OldDir = $sameDir; Target = $target; Stem = $file.BaseName })
            $movedFrom = Split-Path $sameDir -Leaf
        } else {
            [void]$work.Skipped.Add($file.FullName); $work.Notes.Add("$($file.Name): already there: $same"); return $null
        }
    }
    # ReVISE starts only .asi files as plugins.
    $name = if ($kind -eq 'plugin') { "$($file.BaseName).asi" } else { $file.Name }
    $work.Files.Add([pscustomobject]@{ From = $file.FullName; To = Join-Path $target $name })
    $label = if ($kind -eq 'plugin') { 'plugin' } else { 'loads before the game, beta' }
    if ($movedFrom) { $label += ", moving old copy from $movedFrom" }
    $work.Mods.Add("$($file.Name)  ($label)")
    return $target
}

function Add-Folder($work, [string]$path, [string]$mods, [string]$data) {
    $toml = Join-Path $path 'mod.toml'
    if (Test-Path -LiteralPath $toml -PathType Leaf) {
        $libraries = @(Get-ChildItem -LiteralPath $path -Filter *.dll -File | Where-Object { (Get-LibraryKind $_) -eq 'wingvin' })
        $id = [regex]::Match([IO.File]::ReadAllText($toml), '(?m)^\s*id\s*=\s*"([^"]+)"').Groups[1].Value
        if (-not $id) { $id = Split-Path $path -Leaf }
        if (-not $libraries) { Mark-SkippedTree $work $path; $work.Notes.Add("${id}: a mod for WingVIn without a Windows library in it.") }
        elseif ($id -eq 'vise') { Mark-SkippedTree $work $path; $work.Notes.Add('ReVISE itself: use Install & Update in ReVISE.exe for that.') }
        elseif (-not (Test-Id $id)) { Mark-SkippedTree $work $path; $work.Notes.Add("${id}: not a name for a mod.") }
        else { Add-Tree $work $path (Join-Path $mods $id); $work.Enable.Add($id); $work.Mods.Add("$id  (mod for WingVIn)") }
        return
    }
    $json = Join-Path $path 'vise.mod.json'
    if (Test-Path -LiteralPath $json -PathType Leaf) {
        $id = try { [string]([IO.File]::ReadAllText($json) | ConvertFrom-Json).id } catch { '' }
        if (-not $id) { $id = Split-Path $path -Leaf }
        if (-not (Test-Id $id)) { Mark-SkippedTree $work $path; $work.Notes.Add("${id}: not a name for a VISE package."); return }
        Add-Tree $work $path "$data\packages\$id"; $work.Mods.Add("$id  (VISE package)")
        return
    }
    $files = @(Get-ChildItem -LiteralPath $path -File -Force)
    $folders = @(Get-ChildItem -LiteralPath $path -Directory -Force)
    $kinds = @{}
    $siblingNeeds = @()
    $libraries = @($files | Where-Object { $_.Extension -in '.asi', '.dll' })
    foreach ($file in $libraries) {
        $kinds[$file.Name] = Get-LibraryKind $file
        $lib = Read-Library $file.FullName
        if ($lib) { $siblingNeeds += $lib.Needs }
    }
    $hasPlugin = $kinds.Values -contains 'plugin'
    $wrapLibs = @($libraries | Where-Object { $kinds[$_.Name] -eq 'early' } | Sort-Object Name)
    if ($wrapLibs.Count -gt 0 -and -not $hasPlugin) {
        $shim = Get-DllShim $mods
        if ($shim) {
            $hint = Split-Path $path -Leaf
            $pkgTarget = Join-Path $mods (Get-DllModId $hint)
            $movedFrom = @()
            $toWrap = @()
            foreach ($lib in $wrapLibs) {
                $same = Find-Same $mods $data $pkgTarget $lib.BaseName
                if ($same) {
                    $sameDir = Split-Path $same -Parent
                    if ($sameDir -eq "$data\early" -or $sameDir -eq "$data\user-plugins") {
                        $work.Relocate.Add([pscustomobject]@{ OldLib = $same; OldDir = $sameDir; Target = $pkgTarget; Stem = $lib.BaseName })
                        $movedFrom += (Split-Path $sameDir -Leaf)
                    } else {
                        [void]$work.Skipped.Add($lib.FullName)
                        $work.Notes.Add("$($lib.Name): already there: $same")
                        continue
                    }
                }
                $toWrap += $lib
            }
            if ($toWrap.Count -gt 0) {
                $pkg = Add-DllPackage $work $hint $toWrap $mods $shim
                foreach ($file in $files) {
                    if ($file.Extension -in '.asi', '.dll') { continue }
                    if ($file.Extension -in '.luau', '.lua') {
                        if ($file.Extension -eq '.lua') { [void]$work.Skipped.Add($file.FullName); $work.Notes.Add("$($file.Name): a Lua script for another loader; ReVISE runs .luau."); continue }
                        $work.Files.Add([pscustomobject]@{ From = $file.FullName; To = "$data\user-scripts\$($file.Name)" })
                        continue
                    }
                    if ($file.Name -match $papers) { continue }
                    if ($file.Name -match $modInstallers) {
                        [void]$work.Skipped.Add($file.FullName)
                        if ($file.Name -notmatch $modUninstallers) { $work.Notes.Add("You don't need $($file.Name), ReVISE already added the mod.") }
                        continue
                    }
                    $work.Files.Add([pscustomobject]@{ From = $file.FullName; To = (Join-Path $pkg $file.Name) })
                }
                foreach ($sub in $folders) {
                    if ($installerFolders -contains $sub.Name) {
                        Mark-SkippedTree $work $sub.FullName
                        $work.Notes.Add("$($sub.Name): mod installer folder, not copied.")
                    } elseif ($known -contains $sub.Name -and ($sub.Name -ne 'scripts' -or (Test-HasOwnMods $sub.FullName))) {
                        Add-Folder $work $sub.FullName $mods $data
                    } else {
                        Add-Tree $work $sub.FullName (Join-Path $pkg $sub.Name)
                    }
                }
                $label = 'DLL mod for WingVIn'
                $uniqMoved = @($movedFrom | Select-Object -Unique)
                if ($uniqMoved.Count -gt 0) { $label += ", moving old copy from $($uniqMoved -join ', ')" }
                $work.Mods.Add("$hint  ($label)")
            }
            return
        }
        $work.Notes.Add('ReVISE DLL shim (dll_mod_loader.dll) is missing; adding to early instead.')
    }
    $targets = @()
    $rest = @()
    foreach ($file in $libraries) {
        # A plain .dll next to a plugin (or imported by a sibling library) is a part of that plugin.
        if ($hasPlugin -and $file.Extension -eq '.dll' -and ($kinds[$file.Name] -eq 'early' -or $siblingNeeds -contains $file.Name)) { $rest += $file; continue }
        $target = Add-Library $work $file $kinds[$file.Name] $mods $data
        if ($target -and $targets -notcontains $target) { $targets += $target }
    }
    $scripts = @($files | Where-Object { $_.Extension -in '.luau', '.lua' })
    # A folder that comes with its own installer (and no standalone mod at the top):
    # if it also has an installer subfolder (like setup/), never copy anything from it.
    # Otherwise try subfolders first; if mod files were really added, tell the player they don't need the installer.
    $rootInstallers = @($files | Where-Object { $_.Name -match $modInstallers })
    $hasInstallerSub = @($folders | Where-Object { $installerFolders -contains $_.Name }).Count -gt 0
    if (-not $libraries -and -not $scripts -and $rootInstallers -and $hasInstallerSub) {
        Mark-SkippedTree $work $path
        $vh = Join-Path $mods 'vise\windows\ViceHook.dll'
        $vc = Join-Path $mods 'vise\windows\vise_core.dll'
        $work.Notes.Add("$($rootInstallers[0].Name): this mod has its own installer, so ReVISE did not copy its files. Run the mod's installer yourself; if it asks for ViceHook.dll, point it to $vh (or $vc if it asks for vise_core.dll).")
        return
    }
    if ($targets) {
        $rest += $files | Where-Object { $_.Extension -notin '.asi', '.dll', '.luau', '.lua' -and $_.Name -notmatch $papers }
        $pluginSubfolders = @()
        $otherKnown = @()
        foreach ($sub in $folders) {
            if ($installerFolders -contains $sub.Name) {
                Mark-SkippedTree $work $sub.FullName
                $work.Notes.Add("$($sub.Name): mod installer folder, not copied.")
            } elseif ($known -notcontains $sub.Name) { $pluginSubfolders += $sub }
            elseif ($sub.Name -eq 'scripts' -and -not (Test-HasOwnMods $sub.FullName)) { $pluginSubfolders += $sub }
            else { $otherKnown += $sub }
        }
        $notedInst = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach ($target in $targets) {
            foreach ($file in $rest) {
                if ($file.Name -match $modInstallers) {
                    [void]$work.Skipped.Add($file.FullName)
                    if ($notedInst.Add($file.FullName)) {
                        if ($file.Name -match $modUninstallers) { $work.Notes.Add("$($file.Name): mod installer file, not copied.") }
                        else { $work.Notes.Add("You don't need $($file.Name), ReVISE already added the mod.") }
                    }
                    continue
                }
                $work.Files.Add([pscustomobject]@{ From = $file.FullName; To = Join-Path $target $file.Name })
            }
            foreach ($sub in $pluginSubfolders) { Add-Tree $work $sub.FullName (Join-Path $target $sub.Name) }
        }
        foreach ($sub in $otherKnown) { Add-Folder $work $sub.FullName $mods $data }
    }
    if ($scripts) {
        $beforeScripts = $work.Files.Count
        foreach ($file in $scripts) {
            if ($file.Extension -eq '.lua') { [void]$work.Skipped.Add($file.FullName); $work.Notes.Add("$($file.Name): a Lua script for another loader; ReVISE runs .luau."); continue }
            $work.Files.Add([pscustomobject]@{ From = $file.FullName; To = "$data\user-scripts\$($file.Name)" }); $work.Mods.Add("$($file.Name)  (script)")
        }
        if (-not $targets) {
            $addedScript = $work.Files.Count -gt $beforeScripts
            foreach ($file in $files | Where-Object { $_.Extension -notin '.asi', '.dll', '.luau', '.lua' -and $_.Name -notmatch $papers }) {
                if ($file.Name -match $modInstallers) {
                    [void]$work.Skipped.Add($file.FullName)
                    if ($addedScript -and $file.Name -notmatch $modUninstallers) { $work.Notes.Add("You don't need $($file.Name), ReVISE already added the mod.") }
                    else { $work.Notes.Add("$($file.Name): mod installer file, not copied.") }
                    continue
                }
                $work.Files.Add([pscustomobject]@{ From = $file.FullName; To = "$data\user-scripts\$($file.Name)" })
            }
            foreach ($sub in $folders) {
                if ($installerFolders -contains $sub.Name) { Mark-SkippedTree $work $sub.FullName; $work.Notes.Add("$($sub.Name): mod installer folder, not copied."); continue }
                if ($known -contains $sub.Name) { Add-Folder $work $sub.FullName $mods $data } else { Add-Tree $work $sub.FullName "$data\user-scripts\$($sub.Name)" }
            }
        }
    }
    if ($targets -or $scripts) { return }
    if (-not $libraries -and (Split-Path $path -Leaf) -in 'stream', 'textures') {
        Mark-SkippedTree $work $path
        $work.Notes.Add("$(Split-Path $path -Leaf): game files; see 'Models, textures' in the README for where they go.")
        return
    }
    $beforeFiles = $work.Files.Count
    $scriptsSubs = @()
    foreach ($sub in $folders) {
        if ($installerFolders -contains $sub.Name) {
            Mark-SkippedTree $work $sub.FullName
            $work.Notes.Add("$($sub.Name): mod installer folder, not copied.")
            continue
        }
        if ($sub.Name -eq 'scripts' -and -not (Test-HasOwnMods $sub.FullName)) { $scriptsSubs += $sub; continue }
        Add-Folder $work $sub.FullName $mods $data
    }
    if ($scriptsSubs) {
        $addedPlugin = $false
        for ($i = $beforeFiles; $i -lt $work.Files.Count; $i++) {
            if ($work.Files[$i].To.StartsWith("$data\user-plugins\", 'OrdinalIgnoreCase')) { $addedPlugin = $true; break }
        }
        foreach ($sub in $scriptsSubs) {
            if ($addedPlugin) { Add-Tree $work $sub.FullName "$data\user-plugins\$($sub.Name)" }
            else { Add-Folder $work $sub.FullName $mods $data }
        }
    }
    if ($rootInstallers) {
        if ($work.Files.Count -gt $beforeFiles) {
            foreach ($inst in $rootInstallers) {
                [void]$work.Skipped.Add($inst.FullName)
                if ($inst.Name -match $modUninstallers) { $work.Notes.Add("$($inst.Name): mod installer file, not copied.") }
                else { $work.Notes.Add("You don't need $($inst.Name), ReVISE already added the mod.") }
            }
        } else {
            Mark-SkippedTree $work $path
            $vh = Join-Path $mods 'vise\windows\ViceHook.dll'
            $work.Notes.Add("$($rootInstallers[0].Name): this mod has its own installer, so ReVISE did not copy its files. Run the mod's installer yourself; if it asks for VISE or ViceHook.dll, point it to $vh")
        }
    }
}

# A single file: with the settings file and the folder of the same name next to it.
function Add-File($work, [IO.FileInfo]$file, [string]$mods, [string]$data) {
    if ($file.Extension -eq '.luau') {
        $work.Files.Add([pscustomobject]@{ From = $file.FullName; To = "$data\user-scripts\$($file.Name)" }); $work.Mods.Add("$($file.Name)  (script)")
        $target = "$data\user-scripts"
    } elseif ($file.Extension -in '.asi', '.dll') {
        $target = Add-Library $work $file (Get-LibraryKind $file) $mods $data
    } else { $work.Notes.Add("$($file.Name): not a mod that ReVISE knows. Use the mod's ZIP, .7z, folder, .asi, .dll or .luau."); return }
    if (-not $target) { return }
    $beside = Join-Path $file.DirectoryName $file.BaseName
    if (Test-Path -LiteralPath "$beside.ini" -PathType Leaf) { $work.Files.Add([pscustomobject]@{ From = "$beside.ini"; To = Join-Path $target "$($file.BaseName).ini" }) }
    if (Test-Path -LiteralPath $beside -PathType Container) { Add-Tree $work $beside (Join-Path $target $file.BaseName) }
}

function Expand-7z([string]$archive, [string]$to) {
    $tar = Join-Path $env:SystemRoot 'System32\tar.exe'
    if (-not (Test-Path -LiteralPath $tar -PathType Leaf)) { return 'unsupported' }
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $list = @(& $tar -tf $archive 2>$null)
        if ($LASTEXITCODE -ne 0) { return 'unsupported' }
        $details = @(& $tar -tvf $archive 2>$null)
        if ($LASTEXITCODE -ne 0) { return 'unsupported' }
        foreach ($line in $details) {
            if ($line -and $line[0] -notin '-', 'd') { return 'unsafe' }
        }
        $root = [IO.Path]::GetFullPath($to).TrimEnd('\')
        $prefix = $root + '\'
        foreach ($entry in $list) {
            $entry = [string]$entry
            if (-not $entry) { continue }
            $clean = $entry.TrimEnd("`r") -replace '/', '\'
            if ($clean -match ':' -or $clean.StartsWith('\')) { return 'unsafe' }
            if ($clean.Split('\') -contains '..') { return 'unsafe' }
            $full = try { [IO.Path]::GetFullPath((Join-Path $root $clean)).TrimEnd('\') } catch { return 'unsafe' }
            if ($full -ne $root -and -not $full.StartsWith($prefix, 'OrdinalIgnoreCase')) { return 'unsafe' }
        }
        New-Item -ItemType Directory -Force -Path $to | Out-Null
        $null = & $tar -xf $archive -C $to 2>$null
        if ($LASTEXITCODE -ne 0) {
            Remove-Item -LiteralPath $to -Recurse -Force -ErrorAction SilentlyContinue
            return 'unsupported'
        }
        foreach ($entry in Get-ChildItem -LiteralPath $to -Recurse -Force) {
            if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                Remove-Item -LiteralPath $to -Recurse -Force -ErrorAction SilentlyContinue
                return 'unsafe'
            }
        }
        return 'ok'
    } finally {
        $ErrorActionPreference = $prev
    }
}

function Get-Work([string[]]$paths, [string]$mods, [string]$temp) {
    $work = New-Work
    $data = Join-Path $mods '.pengvin\data\vise'
    $n = 0
    foreach ($path in $paths) {
        if (-not (Test-Path -LiteralPath $path)) { $work.Notes.Add("${path}: not found."); continue }
        $before = $work.Files.Count + $work.Mods.Count + $work.Notes.Count
        $item = Get-Item -LiteralPath $path -Force
        if ($item.PSIsContainer) {
            $ows = Find-Outfitters $item.FullName
            $lg = if (-not $ows) { Find-LootGoblin $item.FullName } else { $null }
            $lx = if (-not $ows -and -not $lg) { Find-LeonidaExchange $item.FullName } else { $null }
            if ($ows) { Add-Outfitters $work $ows $false $item.Name $mods }
            elseif ($lg) { Add-LootGoblin $work $lg $mods $data }
            elseif ($lx) { Add-LeonidaExchange $work $lx $mods $data }
            else {
                Add-Folder $work $item.FullName $mods $data
                if ($before -ne $work.Files.Count + $work.Mods.Count + $work.Notes.Count) { Note-Unaccounted $work $item.FullName }
            }
        } elseif ($item.Extension -eq '.zip') {
            # The folder keeps the name of the ZIP: a mod without a name of its own gets it.
            $to = Join-Path $temp "$((++$n))\$($item.BaseName)"
            try { [IO.Compression.ZipFile]::ExtractToDirectory($item.FullName, $to) } catch { $work.Notes.Add("$($item.Name): cannot be unpacked."); continue }
            $ows = Find-Outfitters $to
            $lg = if (-not $ows) { Find-LootGoblin $to } else { $null }
            $lx = if (-not $ows -and -not $lg) { Find-LeonidaExchange $to } else { $null }
            if ($ows) { Add-Outfitters $work $ows $true $item.BaseName $mods }
            elseif ($lg) { Add-LootGoblin $work $lg $mods $data }
            elseif ($lx) { Add-LeonidaExchange $work $lx $mods $data }
            else {
                Add-Folder $work $to $mods $data
                if ($before -ne $work.Files.Count + $work.Mods.Count + $work.Notes.Count) { Note-Unaccounted $work $to }
            }
        } elseif ($item.Extension -eq '.7z') {
            $to = Join-Path $temp "$((++$n))\$($item.BaseName)"
            $res = Expand-7z $item.FullName $to
            if ($res -eq 'unsafe') { $work.Notes.Add("$($item.Name): cannot be unpacked."); continue }
            if ($res -ne 'ok') { $work.Notes.Add("$($item.Name): cannot be unpacked here. Turn it into a ZIP and try again."); continue }
            $ows = Find-Outfitters $to
            $lg = if (-not $ows) { Find-LootGoblin $to } else { $null }
            $lx = if (-not $ows -and -not $lg) { Find-LeonidaExchange $to } else { $null }
            if ($ows) { Add-Outfitters $work $ows $true $item.BaseName $mods }
            elseif ($lg) { Add-LootGoblin $work $lg $mods $data }
            elseif ($lx) { Add-LeonidaExchange $work $lx $mods $data }
            else {
                Add-Folder $work $to $mods $data
                if ($before -ne $work.Files.Count + $work.Mods.Count + $work.Notes.Count) { Note-Unaccounted $work $to }
            }
        } else { Add-File $work $item $mods $data }
        if ($before -eq $work.Files.Count + $work.Mods.Count + $work.Notes.Count) { $work.Notes.Add("$($item.Name): no mod for ReVISE found in it.") }
    }
    $root = [IO.Path]::GetFullPath($mods).TrimEnd('\') + '\'
    foreach ($file in $work.Files) { if (-not [IO.Path]::GetFullPath($file.To).StartsWith($root, 'OrdinalIgnoreCase')) { throw "$($file.To) is not in WingVIn's mods folder." } }
    return $work
}

function Copy-Work($work, [string]$mods) {
    $backup = Join-Path $mods ('.pengvin\data\vise\replaced\' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    $kept = 0; $replaced = 0
    foreach ($rel in $work.Relocate) {
        if (Test-Path -LiteralPath $rel.OldLib -PathType Leaf) {
            $old = Join-Path $backup $rel.OldLib.Substring($mods.TrimEnd('\').Length + 1)
            New-Item -ItemType Directory -Force -Path (Split-Path $old) | Out-Null
            Move-Item -LiteralPath $rel.OldLib -Destination $old -Force
            $replaced++
        }
        foreach ($ext in $settings) {
            $oldCfg = Join-Path $rel.OldDir "$($rel.Stem)$ext"
            if (-not (Test-Path -LiteralPath $oldCfg -PathType Leaf)) { continue }
            $dstCfg = Join-Path $rel.Target "$($rel.Stem)$ext"
            if (-not (Test-Path -LiteralPath $dstCfg)) {
                New-Item -ItemType Directory -Force -Path $rel.Target | Out-Null
                Move-Item -LiteralPath $oldCfg -Destination $dstCfg -Force
            } else {
                $old = Join-Path $backup $oldCfg.Substring($mods.TrimEnd('\').Length + 1)
                New-Item -ItemType Directory -Force -Path (Split-Path $old) | Out-Null
                Move-Item -LiteralPath $oldCfg -Destination $old -Force
                $replaced++
            }
        }
        $oldSub = Join-Path $rel.OldDir $rel.Stem
        if (Test-Path -LiteralPath $oldSub -PathType Container) {
            $dstSub = Join-Path $rel.Target $rel.Stem
            if (-not (Test-Path -LiteralPath $dstSub)) {
                New-Item -ItemType Directory -Force -Path $rel.Target | Out-Null
                Move-Item -LiteralPath $oldSub -Destination $dstSub -Force
            } else {
                $old = Join-Path $backup $oldSub.Substring($mods.TrimEnd('\').Length + 1)
                New-Item -ItemType Directory -Force -Path (Split-Path $old) | Out-Null
                Move-Item -LiteralPath $oldSub -Destination $old -Force
                $replaced++
            }
        }
    }
    foreach ($file in $work.Files) {
        Update-Window
        if (Test-Path -LiteralPath $file.To) {
            if ((Get-FileHash -LiteralPath $file.To).Hash -eq (Get-FileHash -LiteralPath $file.From).Hash) { continue }
            if ($settings -contains [IO.Path]::GetExtension($file.To) -and [IO.Path]::GetFileName($file.To) -notin 'mod.toml', 'vise.mod.json') { $kept++; continue }
            $old = Join-Path $backup $file.To.Substring($mods.TrimEnd('\').Length + 1)
            New-Item -ItemType Directory -Force -Path (Split-Path $old) | Out-Null
            Copy-Item -LiteralPath $file.To -Destination $old
            $replaced++
        }
        New-Item -ItemType Directory -Force -Path (Split-Path $file.To) | Out-Null
        Copy-Item -LiteralPath $file.From -Destination $file.To -Force
        if ((Get-FileHash -LiteralPath $file.To).Hash -ne (Get-FileHash -LiteralPath $file.From).Hash) { throw "$($file.To) was not copied right." }
    }
    $utf8 = New-Object System.Text.UTF8Encoding $false
    foreach ($gen in $work.Text) {
        Update-Window
        if (Test-Path -LiteralPath $gen.To) {
            if ([IO.File]::ReadAllText($gen.To) -eq $gen.Text) { continue }
            $old = Join-Path $backup $gen.To.Substring($mods.TrimEnd('\').Length + 1)
            New-Item -ItemType Directory -Force -Path (Split-Path $old) | Out-Null
            Copy-Item -LiteralPath $gen.To -Destination $old
            $replaced++
        }
        New-Item -ItemType Directory -Force -Path (Split-Path $gen.To) | Out-Null
        [IO.File]::WriteAllText($gen.To, $gen.Text, $utf8)
    }
    foreach ($id in $work.Enable) { Enable-Mod $mods $id }
    $text = ''
    if ($kept) { $text += "Your own settings were kept.`n" }
    if ($replaced) { $text += "Older files are kept in $backup" }
    return $text.Trim()
}

# Looks at the mods; what was unpacked for it stays in .Temp until Close-Plan.
function Open-Plan([string[]]$paths, [string]$root) {
    $mods = Join-Path $root 'mods'
    if (-not (Test-Path -LiteralPath (Join-Path $mods 'vise\vise.dll'))) { throw 'ReVISE is not in this WingVIn yet. Install ReVISE in ReVISE.exe first.' }
    $temp = Join-Path ([IO.Path]::GetTempPath()) ('revise-mod-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $temp | Out-Null
    try { return [pscustomobject]@{ Work = Get-Work $paths $mods $temp; Mods = $mods; Temp = $temp } }
    catch { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue; throw }
}

function Close-Plan($plan) { if ($plan) { Remove-Item -LiteralPath $plan.Temp -Recurse -Force -ErrorAction SilentlyContinue } }

# Without a window.
function Add-Mods([string[]]$paths, [string]$root) {
    $open = Open-Plan $paths $root
    try {
        $work = $open.Work
        if ($Plan) {
            $work.Files | ForEach-Object { $_.To.Substring($open.Mods.Length + 1) }
            $work.Text | ForEach-Object { $_.To.Substring($open.Mods.Length + 1) }
            if ($work.Outfitters) {
                "OUTFITTERS $($work.Outfitters.Source)"
                foreach ($l in $work.Outfitters.Loose) { "LOOSE-OUTFITTERS $l" }
            }
        }
        if (-not $Plan -and $work.Mods.Count) {
            if (@(Get-RunningFolder) -contains $root) { throw 'WingVIn is open. Close it first.' }
            $more = if ($work.Files.Count -or $work.Enable.Count) { Copy-Work $work $open.Mods } else { '' }
            $owsResult = if ($work.Outfitters) { Install-Outfitters $work.Outfitters $open.Mods $true } else { $null }
            $work.Mods | ForEach-Object { "ADDED $_" }
            if ($owsResult) {
                if ($owsResult.CleanedTo) { "CLEANED $($owsResult.CleanedTo)" }
                if ($owsResult.Missing.Count) { "MISSING $($owsResult.Missing -join ', ')" }
                else { 'OUTFITTERS OK' }
                "CLIPBOARD $($owsResult.ViceHook)"
                if ($owsResult.NativeQuit) { 'WARNING Native Quit is on and clashes with Leonida Outfitters.' }
                if ($owsResult.KeptDir) { "KEPT $($owsResult.KeptDir)" }
            }
            if ($more) { $more }
        }
        $work.Notes | Select-Object -Unique | ForEach-Object { "NOTE $_" }
    } finally { Close-Plan $open }
}

# What was dropped on the .bat file, from the command line of the window it runs in: cmd itself changes some names.
function Get-Dropped {
    $parent = (Get-CimInstance Win32_Process -Filter "ProcessId=$PID").ParentProcessId
    $line = [string](Get-CimInstance Win32_Process -Filter "ProcessId=$parent").CommandLine
    $at = $line.IndexOf('Add mod to ReVISE.bat', [StringComparison]::OrdinalIgnoreCase)
    if ($at -lt 0) { return }
    [regex]::Matches($line.Substring($at + 'Add mod to ReVISE.bat'.Length).TrimStart('"'), '"([^"]+)"|([^\s"]+)') | ForEach-Object { if ($_.Groups[1].Success) { $_.Groups[1].Value } else { $_.Groups[2].Value } } | Where-Object { [IO.Path]::IsPathRooted($_) }
}

try {
    if (-not $Folder) {
        if ($Quiet) { throw 'Use -Folder with -Quiet.' }
        Write-Host 'Looking for WingVIn...'
        $Folder = @(Find-WingVIn | Where-Object { Test-Path -LiteralPath (Join-Path $_ 'mods\vise\vise.dll') })[0]
        if (-not $Folder) { [void](Show-Text 'No WingVIn with ReVISE was found. Choose the WingVIn folder.'); $Folder = Select-Folder }
        if (-not $Folder) { exit 2 }
    }
    if (-not (Test-WingVIn $Folder)) { throw "There is no WingVIn.exe in $Folder" }
    $Folder = (Get-Item -LiteralPath $Folder).FullName
    if (-not $Items -and -not $Quiet -and -not $Plan) { $Items = @(Get-Dropped) }
    if ($Quiet -or $Plan) { if ($Items) { Add-Mods $Items $Folder } } else { Show-Window $Folder $Items }
    exit 0
} catch {
    [void](Show-Text "The mod was not added.`n`n$($_.Exception.Message)" 'OK' 'Error')
    exit 1
}
