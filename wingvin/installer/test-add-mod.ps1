# Tests add-mod.ps1 in a temporary folder, with made-up mods:
#   powershell -NoProfile -ExecutionPolicy Bypass -STA -File wingvin/installer/test-add-mod.ps1
$ErrorActionPreference = 'Stop'
$base = Join-Path ([IO.Path]::GetTempPath()) ('revise-test-' + [guid]::NewGuid().ToString('N'))
$root = "$base\WingVIn"; $mods = "$root\mods"; $data = "$mods\.pengvin\data\vise"; $in = "$base\in [1]"
$script:failed = 0
function Put([string]$path, [string]$text) { New-Item -ItemType Directory -Force -Path ([IO.Path]::GetDirectoryName($path)) | Out-Null; [IO.File]::WriteAllText($path, $text) }
function Add([string[]]$paths) { return (& (Join-Path $PSScriptRoot 'add-mod.ps1') -Folder $root -Quiet -Items $paths 6>&1 | Out-String) }
function Check([string]$what, [bool]$ok) { if ($ok) { "ok    $what" } else { "WRONG $what"; $script:failed++ } }
function Text([string]$path) { if (Test-Path -LiteralPath $path) { return [IO.File]::ReadAllText($path) } }
try {
    Put "$root\WingVIn.exe" ''; Put "$mods\vise\vise.dll" ''
    Put "$in\scripts\a.luau" 'one'; Put "$in\scripts\lib\b.luau" 'lib'; Put "$in\scripts\a.json" 'theirs'; Put "$in\scripts\README.md" 'x'
    $null = Add "$in\scripts"
    Check 'a script and its lib' ((Text "$data\user-scripts\a.luau") -eq 'one' -and (Text "$data\user-scripts\lib\b.luau") -eq 'lib')
    Check 'the README stays out' (-not (Test-Path -LiteralPath "$data\user-scripts\README.md"))
    Put "$data\user-scripts\a.json" 'mine'; Put "$in\scripts\a.luau" 'two'
    $null = Add "$in\scripts"
    Check 'an update replaces the script' ((Text "$data\user-scripts\a.luau") -eq 'two')
    Check 'an update keeps settings' ((Text "$data\user-scripts\a.json") -eq 'mine')
    Check 'the old script is kept' ([bool](Get-ChildItem -LiteralPath "$data\replaced" -Recurse -Filter a.luau))
    Put "$in\pack\vise.mod.json" '{"id":"my-pack"}'; Put "$in\pack\scripts\main.luau" 'x'
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::CreateFromDirectory("$in\pack", "$in\pack-1.0.zip")
    $null = Add "$in\pack-1.0.zip"
    Check 'a package from a ZIP' ((Text "$data\packages\my-pack\scripts\main.luau") -eq 'x')
    Put "$in\bad\vise.mod.json" '{"id":"..\\..\\x"}'
    Check 'a package with a path for a name' ((Add "$in\bad") -match 'not a name')
    $zip = [IO.Compression.ZipFile]::Open("$in\slip.zip", 'Create'); [void]$zip.CreateEntry('../../../evil.luau'); $zip.Dispose()
    Check 'a ZIP that writes outside its folder' ((Add "$in\slip.zip") -match 'cannot be unpacked' -and -not (Get-ChildItem -LiteralPath $base -Recurse -Filter evil*))
    $tar = Join-Path $env:SystemRoot 'System32\tar.exe'
    Put "$in\pack7z\scripts\from7z.luau" 'seven'
    & $tar -a -cf "$in\mod.7z" -C "$in\pack7z" .
    $null = Add "$in\mod.7z"
    Check 'a script from a .7z' ((Text "$data\user-scripts\from7z.luau") -eq 'seven')
    Put "$in\bad.7z" 'not a 7z archive'
    Check 'a broken .7z tells the player to make a ZIP' ((Add "$in\bad.7z") -match 'Turn it into a ZIP')
    Put "$in\outside7z\evil7z.luau" 'x'; New-Item -ItemType Directory -Force -Path "$in\outside7z\sub" | Out-Null
    & $tar -a -cf "$in\slip.7z" -C "$in\outside7z\sub" ../evil7z.luau
    Check 'a .7z that writes outside its folder' ((Add "$in\slip.7z") -match 'cannot be unpacked' -and -not (Get-ChildItem -LiteralPath $root -Recurse -Filter evil7z*))
    Put "$in\junk.dll" 'junk'
    Check 'a file that is no library' ((Add "$in\junk.dll") -match 'not a 64-bit')
    # A real library that is neither a plugin nor a mod for WingVIn.
    Copy-Item "$env:SystemRoot\System32\choice.exe" "$in\old.dll"; Put "$in\old.ini" 'x'
    $null = Add "$in\old.dll"
    Check 'an old .dll with its .ini' ((Test-Path -LiteralPath "$data\early\old.dll") -and (Text "$data\early\old.ini") -eq 'x')
    Remove-Item -LiteralPath "$data\early\old.dll"; New-Item -ItemType Directory "$mods\other\early" | Out-Null; Copy-Item -LiteralPath "$in\old.dll" "$mods\other\early\"
    Check 'the same mod twice' ((Add "$in\old.dll") -match 'already there' -and -not (Test-Path -LiteralPath "$data\early\old.dll"))
    # Leonida Outfitters: requires ReVISE >= 0.2.5, keeps unpacked ZIP, sets clipboard, runs Install.bat, checks files and Native Quit clash.
    Put "$in\ows\setup\easy.py" '# fake'; Put "$in\ows\mods\WardrobeStudio.asi" 'fake'
    Put "$in\ows\Install.bat" "@echo off`r`nexit /b 0`r`n"
    Put "$mods\vise\mod.toml" "version = `"0.2.4`"`n"; Put "$mods\vise\windows\ViceHook.dll" 'vh'
    Check 'Outfitters blocked on ReVISE 0.2.4' ((Add "$in\ows") -match '0\.2\.5 or newer')
    Put "$mods\vise\mod.toml" "version = `"0.2.5`"`n"
    Check 'Outfitters reports missing files' ((Add "$in\ows") -match 'MISSING.*WardrobeStudio\.asi.*WardrobeStudioArchives\.dll.*rpf')
    $win = "$mods\vise\windows"
    Put "$in\ows\Install.bat" "@echo off`r`nif not exist `"$win\rpf`" mkdir `"$win\rpf`"`r`necho a>`"$win\WardrobeStudio.asi`"`r`necho b>`"$win\WardrobeStudioArchives.dll`"`r`necho c>`"$win\rpf\common.rpf`"`r`n"
    [IO.Compression.ZipFile]::CreateFromDirectory("$in\ows", "$in\leonida-outfitters-2.3.3.zip")
    Put "$mods\native-quit\mod.toml" "id = `"native-quit`"`n"; Put "$mods\.pengvin\state.toml" "[enabled]`nnative-quit = true`n"
    Add-Type -AssemblyName System.Windows.Forms
    $owsOut = Add "$in\leonida-outfitters-2.3.3.zip"
    Check 'Outfitters ZIP runs Install.bat and verifies files' ($owsOut -match 'OUTFITTERS OK' -and (Test-Path -LiteralPath "$win\rpf\common.rpf"))
    Check 'Outfitters ZIP keeps its folder for uninstall' (Test-Path -LiteralPath "$data\installers\leonida-outfitters-2.3.3\Install.bat")
    $clipOk = $owsOut -match ('CLIPBOARD ' + [regex]::Escape("$win\ViceHook.dll"))
    try { if ([System.Windows.Forms.Clipboard]::ContainsText()) { $clipOk = $clipOk -and ([System.Windows.Forms.Clipboard]::GetText() -eq "$win\ViceHook.dll") } } catch {}
    Check 'Outfitters prepares ViceHook.dll path for clipboard' $clipOk
    Check 'Outfitters warns when Native Quit is on' ($owsOut -match 'WARNING Native Quit')
    # A mod's own setup.ps1 or install.ps1 stays out of early.
    Put "$in\earlymod\myearly.ini" 'cfg'; Put "$in\earlymod\setup.ps1" 'x'; Put "$in\earlymod\install.ps1" 'y'
    Copy-Item "$env:SystemRoot\System32\choice.exe" "$in\earlymod\myearly.dll"
    $null = Add "$in\earlymod"
    Check 'early mod keeps .ini but skips setup.ps1 and install.ps1' ((Test-Path -LiteralPath "$data\early\myearly.dll") -and (Text "$data\early\myearly.ini") -eq 'cfg' -and -not (Test-Path -LiteralPath "$data\early\setup.ps1") -and -not (Test-Path -LiteralPath "$data\early\install.ps1"))
    # Mods that load ViceHook.dll dynamically at runtime go to user-plugins.
    $pe = [IO.File]::ReadAllBytes("$env:SystemRoot\System32\choice.exe")
    New-Item -ItemType Directory -Force -Path "$in\late" | Out-Null
    [IO.File]::WriteAllBytes("$in\late\late-a.asi", ($pe + [Text.Encoding]::ASCII.GetBytes("`0ViceHook.dll`0")))
    [IO.File]::WriteAllBytes("$in\late\late-w.asi", ($pe + [Text.Encoding]::Unicode.GetBytes("`0ViceHook.dll`0")))
    [IO.File]::WriteAllBytes("$in\late\late-d.dll", ($pe + [Text.Encoding]::ASCII.GetBytes("`0ViceHook.dll`0scriptRegister`0")))
    $null = Add "$in\late\late-a.asi", "$in\late\late-w.asi", "$in\late\late-d.dll"
    Check 'late ViceHook .asi (ASCII and UTF-16) and .dll go to user-plugins' ((Test-Path -LiteralPath "$data\user-plugins\late-a.asi") -and (Test-Path -LiteralPath "$data\user-plugins\late-w.asi") -and (Test-Path -LiteralPath "$data\user-plugins\late-d.asi"))
    # Issue #3: a plugin's own scripts folder is copied completely (flat or beside plugins/), and unknown leftover files are reported, never skipped silently.
    New-Item -ItemType Directory -Force -Path "$in\plugscripts\scripts\sub" | Out-Null
    [IO.File]::WriteAllBytes("$in\plugscripts\MusicMod.asi", ($pe + [Text.Encoding]::ASCII.GetBytes("`0ViceHook.dll`0")))
    Put "$in\plugscripts\scripts\config.json" 'cfg'; Put "$in\plugscripts\scripts\sub\tool.py" 'py'; Put "$in\plugscripts\scripts\sub\helper.dll" 'dll'
    $psOut = Add "$in\plugscripts"
    Check 'plugin own scripts folder copied completely' ((Text "$data\user-plugins\scripts\config.json") -eq 'cfg' -and (Text "$data\user-plugins\scripts\sub\tool.py") -eq 'py' -and (Text "$data\user-plugins\scripts\sub\helper.dll") -eq 'dll' -and $psOut -notmatch 'Not copied')
    New-Item -ItemType Directory -Force -Path "$in\nestedplug\plugins", "$in\nestedplug\scripts\app" | Out-Null
    [IO.File]::WriteAllBytes("$in\nestedplug\plugins\NestedMod.asi", ($pe + [Text.Encoding]::ASCII.GetBytes("`0ViceHook.dll`0")))
    Put "$in\nestedplug\scripts\app\ui.html" 'html'
    $npOut = Add "$in\nestedplug"
    Check 'sibling scripts folder next to plugins/ copied completely' ((Text "$data\user-plugins\scripts\app\ui.html") -eq 'html' -and $npOut -notmatch 'Not copied')
    New-Item -ItemType Directory -Force -Path "$in\partial\plugins", "$in\partial\mystery" | Out-Null
    [IO.File]::WriteAllBytes("$in\partial\plugins\GoodMod.asi", ($pe + [Text.Encoding]::ASCII.GetBytes("`0ViceHook.dll`0")))
    Put "$in\partial\mystery\orphan.dat" 'x'
    Check 'unhandled files are reported, never skipped silently' ((Add "$in\partial") -match 'Not copied.*mystery\\orphan\.dat')
    # Issue #2: never copy parts of a mod's installer (installer-based mods or setup/ folders), and clean up old loose Outfitters files.
    New-Item -ItemType Directory -Force -Path "$in\bankheist\setup", "$in\bankheist\mods" | Out-Null
    Put "$in\bankheist\Install.bat" "@echo off`r`n"
    [IO.File]::WriteAllBytes("$in\bankheist\setup\python311.dll", $pe)
    [IO.File]::WriteAllBytes("$in\bankheist\mods\BankHeist.asi", ($pe + [Text.Encoding]::ASCII.GetBytes("`0ViceHook.dll`0")))
    $bhOut = Add "$in\bankheist"
    Check 'mod with its own installer copies nothing and shows ViceHook.dll path' ($bhOut -match 'has its own installer' -and $bhOut -match 'ViceHook\.dll' -and -not (Test-Path -LiteralPath "$data\early\python311.dll") -and -not (Test-Path -LiteralPath "$data\user-plugins\BankHeist.asi"))
    New-Item -ItemType Directory -Force -Path "$in\withsetup\setup" | Out-Null
    [IO.File]::WriteAllBytes("$in\withsetup\WithSetup.asi", ($pe + [Text.Encoding]::ASCII.GetBytes("`0ViceHook.dll`0")))
    [IO.File]::WriteAllBytes("$in\withsetup\setup\insthelper.dll", $pe)
    Put "$in\withsetup\Uninstall.bat" 'x'
    $wsOut = Add "$in\withsetup"
    Check 'standalone plugin skips setup folder and Uninstall.bat' ((Test-Path -LiteralPath "$data\user-plugins\WithSetup.asi") -and -not (Test-Path -LiteralPath "$data\user-plugins\setup\insthelper.dll") -and -not (Test-Path -LiteralPath "$data\user-plugins\Uninstall.bat") -and $wsOut -match 'installer folder')
    # Python/VC runtime DLLs and embedded Python files in early are NOT touched when no Outfitters files exist.
    Put "$data\early\python312.dll" 'py'; Put "$data\early\vcruntime140.dll" 'vc'; Put "$data\early\python.exe" 'exe'; Put "$data\early\_ssl.pyd" 'pyd'
    $noClean = Add "$in\ows"
    Check 'early runtime DLLs stay untouched when no Outfitters files exist' ($noClean -notmatch 'CLEANED ' -and (Test-Path -LiteralPath "$data\early\python312.dll") -and (Test-Path -LiteralPath "$data\early\vcruntime140.dll") -and (Test-Path -LiteralPath "$data\early\python.exe") -and (Test-Path -LiteralPath "$data\early\_ssl.pyd"))
    # Old loose Outfitters files (including row/WorldOutfits/ini/state and early python/ssl/vcruntime DLLs) are backed up and moved when Outfitters is present.
    Put "$data\user-plugins\WardrobeStudio.asi" 'old-asi'; Put "$data\user-plugins\UiKit.dll" 'old-ui'
    Put "$data\user-plugins\0-WardrobeStudioRow.asi" 'row'; Put "$data\user-plugins\rows.json" '{}'
    Put "$data\user-plugins\WorldOutfits.asi" 'wo'; Put "$data\user-plugins\WorldOutfits.log" 'wolog'
    Put "$data\user-plugins\WardrobeStudio.ini" 'ini'; Put "$data\user-plugins\WardrobeStudio_room.state" 'st'
    Put "$data\early\WardrobeStudioArchives.dll" 'old-arc'; Put "$data\early\rpf\common.rpf" 'old-rpf'
    foreach ($dep in 'libcrypto-3.dll', 'libffi-8.dll', 'libssl-3.dll', 'python3.dll', 'sqlite3.dll', 'vcruntime140_1.dll', 'pythonw.exe', 'python312.zip', 'python312._pth', 'python.cat') { Put "$data\early\$dep" 'dep' }
    $owsClean = Add "$in\ows"
    $allMoved = -not (Test-Path -LiteralPath "$data\user-plugins\WardrobeStudio.asi") -and
                -not (Test-Path -LiteralPath "$data\user-plugins\0-WardrobeStudioRow.asi") -and
                -not (Test-Path -LiteralPath "$data\user-plugins\rows.json") -and
                -not (Test-Path -LiteralPath "$data\user-plugins\WorldOutfits.asi") -and
                -not (Test-Path -LiteralPath "$data\user-plugins\WorldOutfits.log") -and
                -not (Test-Path -LiteralPath "$data\user-plugins\WardrobeStudio.ini") -and
                -not (Test-Path -LiteralPath "$data\user-plugins\WardrobeStudio_room.state") -and
                -not (Test-Path -LiteralPath "$data\user-plugins\UiKit.dll") -and
                -not (Test-Path -LiteralPath "$data\early\WardrobeStudioArchives.dll") -and
                -not (Test-Path -LiteralPath "$data\early\rpf\common.rpf") -and
                -not (Test-Path -LiteralPath "$data\early\libcrypto-3.dll") -and
                -not (Test-Path -LiteralPath "$data\early\python312.dll") -and
                -not (Test-Path -LiteralPath "$data\early\vcruntime140_1.dll") -and
                -not (Test-Path -LiteralPath "$data\early\python.exe") -and
                -not (Test-Path -LiteralPath "$data\early\python312.zip") -and
                -not (Test-Path -LiteralPath "$data\early\_ssl.pyd")
    Check 'old loose Outfitters files moved to backup before Install.bat' ($owsClean -match 'CLEANED ' -and $allMoved -and [bool](Get-ChildItem -LiteralPath "$data\replaced" -Recurse -Filter 0-WardrobeStudioRow.asi) -and [bool](Get-ChildItem -LiteralPath "$data\replaced" -Recurse -Filter python312.dll) -and [bool](Get-ChildItem -LiteralPath "$data\replaced" -Recurse -Filter _ssl.pyd))
    # Wrong-folder copy (e.g. EnhancedGore.asi in early) is moved out and settings kept, never leaving two copies.
    Put "$data\early\EnhancedGore.asi" 'old-wrong'; Put "$data\early\EnhancedGore.ini" 'my-settings'
    New-Item -ItemType Directory -Force -Path "$in\egore" | Out-Null
    [IO.File]::WriteAllBytes("$in\egore\EnhancedGore.asi", ($pe + [Text.Encoding]::ASCII.GetBytes("`0ViceHook.dll`0")))
    Put "$in\egore\EnhancedGore.ini" 'default-settings'
    $egOut = Add "$in\egore"
    Check 'wrong-folder copy moved out, new plugin installed and settings kept' ($egOut -match 'ADDED EnhancedGore\.asi' -and (Test-Path -LiteralPath "$data\user-plugins\EnhancedGore.asi") -and (Text "$data\user-plugins\EnhancedGore.ini") -eq 'my-settings' -and -not (Test-Path -LiteralPath "$data\early\EnhancedGore.asi") -and -not (Test-Path -LiteralPath "$data\early\EnhancedGore.ini") -and [bool](Get-ChildItem -LiteralPath "$data\replaced" -Recurse -Filter EnhancedGore.asi))
    # Free space message formats 2.7 GB as "2.7 GB" (not "31 GB").
    $lowDisk = (& (Join-Path $PSScriptRoot 'add-mod.ps1') -Folder $root -Quiet -Items "$in\ows" -TestFreeBytes ([int64](2.7 * 1GB)) 6>&1 | Out-String)
    Check 'Outfitters low disk space formats 2.7 GB right' ($lowDisk -match 'only 2\.7 GB free')
    # ScriptHook VI plugins exporting shvi_plugin_load (.asi or .dll) go to user-plugins as .asi.
    $shviPe = New-Object byte[] 0x600
    [BitConverter]::GetBytes([uint16]0x5A4D).CopyTo($shviPe, 0)         # MZ
    [BitConverter]::GetBytes([int32]0x80).CopyTo($shviPe, 60)           # e_lfanew
    [BitConverter]::GetBytes([uint32]0x4550).CopyTo($shviPe, 0x80)      # PE\0\0
    [BitConverter]::GetBytes([uint16]0x8664).CopyTo($shviPe, 0x84)      # AMD64
    [BitConverter]::GetBytes([uint16]1).CopyTo($shviPe, 0x86)           # 1 section
    [BitConverter]::GetBytes([uint16]0xF0).CopyTo($shviPe, 0x94)        # SizeOfOptionalHeader
    [BitConverter]::GetBytes([uint16]0x20B).CopyTo($shviPe, 0x98)       # PE32+
    [BitConverter]::GetBytes([uint32]16).CopyTo($shviPe, 0x104)         # NumberOfRvaAndSizes
    [BitConverter]::GetBytes([uint32]0x1000).CopyTo($shviPe, 0x108)     # Export Directory RVA
    [BitConverter]::GetBytes([uint32]0x100).CopyTo($shviPe, 0x10C)      # Export Directory Size
    # Section header at 0x80 + 24 + 0xF0 = 0x188: VirtualSize=0x400, VirtualAddress=0x1000, SizeOfRawData=0x400, PointerToRawData=0x200
    [BitConverter]::GetBytes([uint32]0x400).CopyTo($shviPe, 0x190)
    [BitConverter]::GetBytes([uint32]0x1000).CopyTo($shviPe, 0x194)
    [BitConverter]::GetBytes([uint32]0x400).CopyTo($shviPe, 0x198)
    [BitConverter]::GetBytes([uint32]0x200).CopyTo($shviPe, 0x19C)
    # IMAGE_EXPORT_DIRECTORY at file offset 0x200 (RVA 0x1000): NumberOfNames=1 (+24), AddressOfNames=0x1040 (+32)
    [BitConverter]::GetBytes([uint32]1).CopyTo($shviPe, 0x218)
    [BitConverter]::GetBytes([uint32]0x1040).CopyTo($shviPe, 0x220)
    [BitConverter]::GetBytes([uint32]0x1050).CopyTo($shviPe, 0x240)
    [Text.Encoding]::ASCII.GetBytes("shvi_plugin_load`0").CopyTo($shviPe, 0x250)
    New-Item -ItemType Directory -Force -Path "$in\shvi" | Out-Null
    [IO.File]::WriteAllBytes("$in\shvi\LootGoblin.asi", $shviPe)
    [IO.File]::WriteAllBytes("$in\shvi\ShviMod.dll", $shviPe)
    $shviOut = Add "$in\shvi\LootGoblin.asi", "$in\shvi\ShviMod.dll"
    Check 'ScriptHook VI plugins (.asi and .dll) go to user-plugins as .asi' ((Test-Path -LiteralPath "$data\user-plugins\LootGoblin.asi") -and (Test-Path -LiteralPath "$data\user-plugins\ShviMod.asi") -and $shviOut -notmatch 'not support')
    # Modmee layout: "Install Modmee.exe" + 9 editor .asi files + bundled VISE files; editor files go to user-plugins, VISE files skipped, clear note shown.
    New-Item -ItemType Directory -Force -Path "$in\modmee\plugins" | Out-Null
    Put "$in\modmee\Install Modmee.exe" 'installer-exe'
    [IO.File]::WriteAllBytes("$in\modmee\vise_core.dll", $pe)
    [IO.File]::WriteAllBytes("$in\modmee\ViceHook.dll", $pe)
    [IO.File]::WriteAllBytes("$in\modmee\plugins\vise-menu.asi", $pe)
    for ($i = 1; $i -le 9; $i++) {
        [IO.File]::WriteAllBytes("$in\modmee\plugins\modmee-editor-$i.asi", ($pe + [Text.Encoding]::ASCII.GetBytes("`0ViceHook.dll`0")))
    }
    $mmOut = Add "$in\modmee"
    $mmAll9 = (@(1..9 | Where-Object { Test-Path -LiteralPath "$data\user-plugins\modmee-editor-$_.asi" }).Count -eq 9)
    $mmNoVise = (-not (Test-Path -LiteralPath "$data\user-plugins\vise-menu.asi")) -and (-not (Test-Path -LiteralPath "$data\early\vise_core.dll")) -and (-not (Test-Path -LiteralPath "$data\user-plugins\Install Modmee.exe"))
    Check 'Modmee adds all 9 editor plugins, skips VISE files, and tells player Install Modmee.exe is not needed' ($mmAll9 -and $mmNoVise -and $mmOut -match [regex]::Escape("You don't need Install Modmee.exe, ReVISE already added the mod.") -and $mmOut -notmatch 'Not copied.*Install Modmee\.exe')
    # "<mod> Setup.exe" next to an added plugin gets the same clear note.
    New-Item -ItemType Directory -Force -Path "$in\namedsetup" | Out-Null
    Put "$in\namedsetup\CoolMod Setup.exe" 'setup-exe'
    [IO.File]::WriteAllBytes("$in\namedsetup\CoolMod.asi", ($pe + [Text.Encoding]::ASCII.GetBytes("`0ViceHook.dll`0")))
    $nsOut = Add "$in\namedsetup"
    Check 'named Setup.exe next to added plugin says it is not needed' ((Test-Path -LiteralPath "$data\user-plugins\CoolMod.asi") -and -not (Test-Path -LiteralPath "$data\user-plugins\CoolMod Setup.exe") -and $nsOut -match [regex]::Escape("You don't need CoolMod Setup.exe, ReVISE already added the mod."))
    # Named installer when NO mod files were added must NOT say "ReVISE already added the mod".
    New-Item -ItemType Directory -Force -Path "$in\instonly" | Out-Null
    Put "$in\instonly\Install OnlyMod.exe" 'only-exe'
    Put "$in\instonly\payload.bin" 'bin'
    $ioOut = Add "$in\instonly"
    Check 'named installer with no added mod files does not claim mod was added' ($ioOut -match 'has its own installer' -and $ioOut -notmatch 'already added the mod')
    # ScriptHookVI.dll is skipped as built-in and never copied into early.
    New-Item -ItemType Directory -Force -Path "$in\shvi-bundle" | Out-Null
    [IO.File]::WriteAllBytes("$in\shvi-bundle\ScriptHookVI.dll", $pe)
    [IO.File]::WriteAllBytes("$in\shvi-bundle\MyShviMod.asi", $shviPe)
    $sbOut = Add "$in\shvi-bundle"
    Check 'bundled ScriptHookVI.dll is skipped as built-in while its plugin installs' ((Test-Path -LiteralPath "$data\user-plugins\MyShviMod.asi") -and -not (Test-Path -LiteralPath "$data\early\ScriptHookVI.dll") -and $sbOut -match 'ScriptHookVI\.dll: not needed, ReVISE has it built in')
    # LootGoblinTracker-Portable installs only auto_tracker.asi and never dumps runtime Python DLLs or extra adapters.
    New-Item -ItemType Directory -Force -Path "$in\lg\LootGoblinTracker-Portable\plugin\build","$in\lg\LootGoblinTracker-Portable\plugin\vise","$in\lg\LootGoblinTracker-Portable\runtime\python","$in\lg\LootGoblinTracker-Portable\runtime\scripthook-vi\mods" | Out-Null
    Put "$in\lg\LootGoblinTracker-Portable\LootGoblinTracker.exe" 'app-exe'
    [IO.File]::WriteAllBytes("$in\lg\LootGoblinTracker-Portable\plugin\build\auto_tracker.asi", $shviPe)
    [IO.File]::WriteAllBytes("$in\lg\LootGoblinTracker-Portable\plugin\build\LootGoblinPosition.asi", ($pe + [Text.Encoding]::ASCII.GetBytes("`0ViceHook.dll`0")))
    Put "$in\lg\LootGoblinTracker-Portable\plugin\vise\auto_tracker.luau" '-- luau'
    [IO.File]::WriteAllBytes("$in\lg\LootGoblinTracker-Portable\runtime\python\python312.dll", $pe)
    [IO.File]::WriteAllBytes("$in\lg\LootGoblinTracker-Portable\runtime\scripthook-vi\mods\ScriptHookVI.dll", $pe)
    $lgOut = Add "$in\lg"
    $lgClean = (Test-Path -LiteralPath "$data\user-plugins\auto_tracker.asi") -and
               (-not (Test-Path -LiteralPath "$data\user-plugins\LootGoblinPosition.asi")) -and
               (-not (Test-Path -LiteralPath "$data\user-scripts\auto_tracker.luau")) -and
               (-not (Test-Path -LiteralPath "$data\early\python312.dll")) -and
               (-not (Test-Path -LiteralPath "$data\early\ScriptHookVI.dll"))
    Check 'LootGoblinTracker-Portable installs only auto_tracker.asi and keeps early/scripts clean' ($lgClean -and $lgOut -match 'LootGoblin Tracker: added auto_tracker\.asi' -and $lgOut -notmatch 'Not copied')
    # Leonida Exchange (manual ZIP and win64 ZIP layouts): plugin in user-plugins, LeonidaExchange\ beside vise_core.dll, icon in user-scripts\leonida_exchange\, stale user-scripts\leonida_exchange.luau moved to backup.
    Put "$data\user-scripts\leonida_exchange.luau" 'stale-copy'
    New-Item -ItemType Directory -Force -Path "$in\lx-manual\plugins","$in\lx-manual\LeonidaExchange\lib","$in\lx-manual\scripts\leonida_exchange" | Out-Null
    [IO.File]::WriteAllBytes("$in\lx-manual\plugins\LeonidaExchange.asi", ($pe + [Text.Encoding]::ASCII.GetBytes("`0vise_core.dll`0")))
    Put "$in\lx-manual\LeonidaExchange\leonida_exchange.luau" '-- lx main'
    Put "$in\lx-manual\LeonidaExchange\lib\lx_market.luau" '-- lx market'
    Put "$in\lx-manual\scripts\leonida_exchange\icon.png" 'png'
    $lxOut = Add "$in\lx-manual"
    $lxOk = (Test-Path -LiteralPath "$data\user-plugins\LeonidaExchange.asi") -and
            (Test-Path -LiteralPath "$root\mods\vise\windows\LeonidaExchange\leonida_exchange.luau") -and
            (Test-Path -LiteralPath "$root\mods\vise\windows\LeonidaExchange\lib\lx_market.luau") -and
            (Test-Path -LiteralPath "$data\user-scripts\leonida_exchange\icon.png") -and
            (-not (Test-Path -LiteralPath "$data\user-scripts\leonida_exchange.luau"))
    Check 'Leonida Exchange manual layout installs plugin, windows/LeonidaExchange, icon and cleans stale script' ($lxOk -and $lxOut -notmatch 'Not copied')
    # Win64 layout (runtime\plugins + scripts\lib + tools\Leonida-Recover.exe)
    New-Item -ItemType Directory -Force -Path "$in\lx-win64\Leonida-Exchange\runtime\plugins","$in\lx-win64\Leonida-Exchange\scripts\lib","$in\lx-win64\Leonida-Exchange\scripts\leonida_exchange","$in\lx-win64\Leonida-Exchange\tools" | Out-Null
    [IO.File]::WriteAllBytes("$in\lx-win64\Leonida-Exchange\runtime\plugins\LeonidaExchange.asi", ($pe + [Text.Encoding]::ASCII.GetBytes("`0vise_core.dll`0")))
    Put "$in\lx-win64\Leonida-Exchange\scripts\leonida_exchange.luau" '-- lx win64'
    Put "$in\lx-win64\Leonida-Exchange\scripts\lib\lx_view.luau" '-- lx view'
    Put "$in\lx-win64\Leonida-Exchange\tools\Leonida-Recover.exe" 'rec'
    Put "$in\lx-win64\Leonida-Exchange\scripts\leonida_exchange\icon.png" 'png2'
    $lx2Out = Add "$in\lx-win64"
    $lx2Ok = (Test-Path -LiteralPath "$root\mods\vise\windows\LeonidaExchange\lib\lx_view.luau") -and
             (Test-Path -LiteralPath "$root\mods\vise\windows\LeonidaExchange\Leonida-Recover.exe") -and
             ((Text "$root\mods\vise\windows\LeonidaExchange\leonida_exchange.luau") -eq '-- lx win64')
    Check 'Leonida Exchange win64 layout installs plugin, windows/LeonidaExchange and icon cleanly' ($lx2Ok -and $lx2Out -notmatch 'Not copied')
    # Native .dll mods are wrapped as WingVIn mod packages with dll_mod_loader.dll when the shim is installed.
    Put "$mods\vise\dll_mod_loader.dll" 'shim'
    Put "$mods\vise\mod.toml" "version = `"0.2.8`"`n"
    Copy-Item "$env:SystemRoot\System32\choice.exe" "$in\wrapped.dll"; Put "$in\wrapped.ini" 'x'; Put "$in\wrapped\data.txt" 'data'
    $wrapOut = Add "$in\wrapped.dll"
    Check 'a DLL mod becomes a WingVIn package with version and dll_loader.txt' ($wrapOut -match 'wrapped\.dll  \(DLL mod for WingVIn\)' -and
        (Text "$mods\wrapped\dll_mod_loader.dll") -eq 'shim' -and (Test-Path -LiteralPath "$mods\wrapped\wrapped.dll") -and
        (Text "$mods\wrapped\wrapped.ini") -eq 'x' -and (Text "$mods\wrapped\wrapped\data.txt") -eq 'data' -and
        (Text "$mods\wrapped\mod.toml") -match 'library = "dll_mod_loader\.dll"' -and
        (Text "$mods\wrapped\mod.toml") -match 'version = "0\.2\.8"' -and
        (Text "$mods\wrapped\dll_loader.txt") -match 'wrapped\.dll' -and
        (Text "$mods\.pengvin\state.toml") -match '(?m)^wrapped = true$')
    # Folder with DLL + nested plugins/ and scripts/: must NOT trap plugins/ or scripts/ inside mods/<name>/.
    Put "$in\dllfolder\dllfolder.ini" 'cfg'; Put "$in\dllfolder\data\asset.txt" 'asset'; Put "$in\dllfolder\README.md" 'readme'
    Put "$in\dllfolder\Install.bat" 'x'
    Copy-Item "$env:SystemRoot\System32\choice.exe" "$in\dllfolder\dllfolder.dll"
    New-Item -ItemType Directory -Force -Path "$in\dllfolder\plugins","$in\dllfolder\scripts" | Out-Null
    [IO.File]::WriteAllBytes("$in\dllfolder\plugins\subplug.asi", ($pe + [Text.Encoding]::ASCII.GetBytes("`0ViceHook.dll`0scriptRegister`0")))
    Put "$in\dllfolder\scripts\helper.luau" '-- helper'
    $wrapFolderOut = Add "$in\dllfolder"
    Check 'a DLL mod folder keeps data, routes plugins/ and scripts/ out, and skips README/installers' (
        $wrapFolderOut -match 'dllfolder  \(DLL mod for WingVIn\)' -and
        (Test-Path -LiteralPath "$mods\dllfolder\dllfolder.dll") -and (Text "$mods\dllfolder\dllfolder.ini") -eq 'cfg' -and
        (Text "$mods\dllfolder\data\asset.txt") -eq 'asset' -and
        (Test-Path -LiteralPath "$data\user-plugins\subplug.asi") -and
        (Test-Path -LiteralPath "$data\user-scripts\helper.luau") -and
        -not (Test-Path -LiteralPath "$mods\dllfolder\plugins") -and
        -not (Test-Path -LiteralPath "$mods\dllfolder\scripts") -and
        -not (Test-Path -LiteralPath "$mods\dllfolder\README.md") -and -not (Test-Path -LiteralPath "$mods\dllfolder\Install.bat") -and
        (Text "$mods\.pengvin\state.toml") -match '(?m)^dllfolder = true$')
    # Old copies in early move into the DLL package for both single DLLs and folders, keeping user settings.
    Put "$data\early\old2.dll" 'old'; Put "$data\early\old2.ini" 'mine'
    Copy-Item "$env:SystemRoot\System32\choice.exe" "$in\old2.dll"; Put "$in\old2.ini" 'new'
    $old2Out = Add "$in\old2.dll"
    Check 'an old early copy moves into the single DLL package and keeps settings' ($old2Out -match 'moving old copy from early' -and
        -not (Test-Path -LiteralPath "$data\early\old2.dll") -and -not (Test-Path -LiteralPath "$data\early\old2.ini") -and
        (Test-Path -LiteralPath "$mods\old2\old2.dll") -and (Text "$mods\old2\old2.ini") -eq 'mine')
    Put "$data\early\old3.dll" 'old3'; Put "$data\early\old3.ini" 'mine3'
    New-Item -ItemType Directory -Force -Path "$in\old3folder" | Out-Null
    Copy-Item "$env:SystemRoot\System32\choice.exe" "$in\old3folder\old3.dll"; Put "$in\old3folder\old3.ini" 'new3'
    $old3Out = Add "$in\old3folder"
    Check 'a DLL folder removes old early copy and keeps user settings' ($old3Out -match 'moving old copy from early' -and
        -not (Test-Path -LiteralPath "$data\early\old3.dll") -and -not (Test-Path -LiteralPath "$data\early\old3.ini") -and
        (Test-Path -LiteralPath "$mods\old3folder\old3.dll") -and (Text "$mods\old3folder\old3.ini") -eq 'mine3')
    # VISE plugin .dll files still go to user-plugins as .asi when the shim is installed.
    [IO.File]::WriteAllBytes("$in\late-shim.dll", ($pe + [Text.Encoding]::ASCII.GetBytes("`0ViceHook.dll`0scriptRegister`0")))
    $lateShimOut = Add "$in\late-shim.dll"
    Check 'a plugin DLL still goes to user-plugins with the shim installed' ((Test-Path -LiteralPath "$data\user-plugins\late-shim.asi") -and -not (Test-Path -LiteralPath "$mods\late-shim") -and $lateShimOut -notmatch 'DLL mod for WingVIn')
} finally { Remove-Item -LiteralPath $base -Recurse -Force }
if ($script:failed) { "$script:failed wrong"; exit 1 }
'All right.'
