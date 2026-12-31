# Tests update.ps1 in a temporary folder, with a made-up release on this PC:
#   powershell -NoProfile -ExecutionPolicy Bypass -STA -File wingvin/installer/test-update.ps1
$ErrorActionPreference = 'Stop'
$base = Join-Path ([IO.Path]::GetTempPath()) ('revise-test-' + [guid]::NewGuid().ToString('N'))
$root = "$base\Wing [1]"; $vise = "$root\mods\vise"; $web = "$base\web"; $new = "$base\new\vise"
$script:failed = 0
function Put([string]$path, [string]$text) { New-Item -ItemType Directory -Force -Path ([IO.Path]::GetDirectoryName($path)) | Out-Null; [IO.File]::WriteAllText($path, $text) }
function Check([string]$what, [bool]$ok) { if ($ok) { "ok    $what" } else { "WRONG $what"; $script:failed++ } }
function Text([string]$path) { if (Test-Path -LiteralPath $path) { return [IO.File]::ReadAllText($path) } }
function Update { return (powershell -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'update.ps1') -Folder $root -Quiet -Api "$address/latest.json" | Out-String) }
function Release([string]$version, [string]$sum) {
    Remove-Item -LiteralPath "$web\ReVISE.zip" -ErrorAction SilentlyContinue
    [IO.Compression.ZipFile]::CreateFromDirectory("$base\new", "$web\ReVISE.zip")
    if (-not $sum) { $sum = (Get-FileHash -LiteralPath "$web\ReVISE.zip").Hash.ToLower() }
    Put "$web\latest.json" "{`"tag_name`":`"v$version`",`"assets`":[{`"name`":`"ReVISE-$version.zip`",`"size`":5,`"digest`":`"sha256:$sum`",`"browser_download_url`":`"$address/ReVISE.zip`"}]}"
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$probe = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), 0; $probe.Start(); $port = $probe.LocalEndpoint.Port; $probe.Stop()
$address = "http://localhost:$port"; New-Item -ItemType Directory -Path $web | Out-Null
$server = Start-Job -ArgumentList "$address/", $web { param($at, $web)
    $listener = New-Object Net.HttpListener; $listener.Prefixes.Add($at); $listener.Start()
    while ($true) {
        $c = $listener.GetContext()
        if ($c.Request.Url.AbsolutePath -eq '/stop') { $c.Response.Close(); $listener.Stop(); break }
        $file = Join-Path $web $c.Request.Url.AbsolutePath.TrimStart('/')
        $b = [IO.File]::ReadAllBytes($file); if ($file -like '*.json') { $c.Response.ContentType = 'application/json' }
        $c.Response.ContentLength64 = $b.Length; $c.Response.OutputStream.Write($b, 0, $b.Length); $c.Response.Close()
    }
}
try {
    Put "$root\WingVIn.exe" ''; Put "$vise\vise.dll" 'old'; Put "$vise\mod.toml" "version = `"0.2.5`"`n"; Put "$vise\scripts\mine.luau" 'mine'; Put "$root\saves\s" 'save'
    Put "$new\vise.dll" 'new'; Put "$new\mod.toml" "version = `"0.2.10`"`n"; Put "$new\sub\more.txt" 'more'
    foreach ($f in 'install.ps1', 'update.ps1', 'wingvin.ps1') { Copy-Item (Join-Path $PSScriptRoot $f) $new }
    $ini = "$root\mods\.pengvin\data\vise\vise.ini"
    $null = powershell -NoProfile -ExecutionPolicy Bypass -STA -File "$new\install.ps1" -Folder $root -Quiet
    Check 'install creates vise.ini with only a comment line' ((Text $ini) -match '^#[^\r\n]*\r?\n?$')
    Put $ini "[vise]`nupdate_reminder = false`n"
    $null = powershell -NoProfile -ExecutionPolicy Bypass -STA -File "$new\install.ps1" -Folder $root -Quiet
    Check 'install keeps existing vise.ini unchanged' ((Text $ini) -eq "[vise]`nupdate_reminder = false`n")
    # Reset back to 0.2.5 and remove vise.ini so update tests creating it too.
    Put "$vise\vise.dll" 'old'; Put "$vise\mod.toml" "version = `"0.2.5`"`n"
    Remove-Item -LiteralPath $ini -Force
    Release '0.2.10' ('0' * 64)
    Check 'a wrong checksum changes nothing' ((Update) -match 'damaged' -and (Text "$vise\vise.dll") -eq 'old')
    Release '0.2.10'
    Check 'the update says so' ((Update) -match '0\.2\.10 is installed')
    Check 'update creates vise.ini with only a comment line when missing' ((Text $ini) -match '^#[^\r\n]*\r?\n?$')
    Put $ini "[vise]`ncustom = 1`n"
    Check 'the new files are there' ((Text "$vise\vise.dll") -eq 'new' -and (Text "$vise\sub\more.txt") -eq 'more')
    Check 'the installer stays out' (-not (Test-Path -LiteralPath "$vise\update.ps1"))
    Check 'own files and saves stay' ((Text "$vise\scripts\mine.luau") -eq 'mine' -and (Text "$root\saves\s") -eq 'save')
    Check 'the old version is kept' ((Text "$root\mods\.pengvin\data\vise\before-update\0.2.5\vise.dll") -eq 'old')
    Check 'the newest version is left alone' ((Update) -match 'You have the newest')
    Release '0.2.9'
    Check 'an older release is not installed' ((Update) -match 'You have the newest' -and (Text "$vise\vise.dll") -eq 'new')
    Put "$new\mod.toml" "version = `"0.2.11`"`n"; Put "$new\vise.dll" 'newer'
    Release '0.2.11'
    $null = Update
    Check 'update keeps existing vise.ini unchanged' ((Text $ini) -eq "[vise]`ncustom = 1`n")
    Put "$new\mod.toml" "version = `"0.2.12`"`n"; Put "$new\vise.dll" 'newest'; Put "$new\install.ps1" "Set-Content -LiteralPath '$vise\vise.dll' 'half'; exit 1"
    Release '0.2.12'
    Check 'a failed install is put back' ((Update) -match 'put back' -and (Text "$vise\vise.dll") -eq 'newer' -and (Text "$vise\mod.toml") -match '0\.2\.11')
    # A newer local vise folder next to update.ps1 installs locally without calling GitHub.
    $local = "$base\local\vise"
    Put "$local\vise.dll" 'from-local'; Put "$local\mod.toml" "version = `"0.2.13`"`n"
    foreach ($f in 'install.ps1', 'update.ps1', 'wingvin.ps1') { Copy-Item (Join-Path $PSScriptRoot $f) $local }
    $localOut = (powershell -NoProfile -ExecutionPolicy Bypass -STA -File "$local\update.ps1" -Folder $root -Quiet -Api 'http://127.0.0.1:1/unreachable' | Out-String)
    Check 'a newer local vise folder installs without GitHub' ($localOut -match '0\.2\.13 is installed' -and (Text "$vise\vise.dll") -eq 'from-local' -and (Text "$root\mods\.pengvin\data\vise\before-update\0.2.11\vise.dll") -eq 'newer')
    # Release ZIP with ReVISE.exe updates bundled folder and stages ReVISE.exe.new for -AppDir.
    $appDir = "$base\app"
    Put "$appDir\ReVISE.exe" 'old-app-exe'
    Put "$appDir\vise\mod.toml" "version = `"0.2.13`"`n"
    Put "$appDir\vise\vise.dll" 'old-bundled'
    Put "$new\mod.toml" "version = `"0.2.14`"`n"
    Put "$new\vise.dll" 'v14-dll'
    Copy-Item (Join-Path $PSScriptRoot 'install.ps1') $new -Force
    Put "$base\new\ReVISE.exe" 'new-app-exe-v14'
    Release '0.2.14'
    $appOut = (powershell -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'update.ps1') -Folder $root -AppDir $appDir -Quiet -Api "$address/latest.json" | Out-String)
    Check 'update with -AppDir installs in WingVIn, updates bundled files, and stages ReVISE.exe.new' (
        $appOut -match '0\.2\.14 is installed' -and
        $appOut -match 'APP_UPDATE ' -and
        (Text "$vise\vise.dll") -eq 'v14-dll' -and
        (Text "$appDir\vise\vise.dll") -eq 'v14-dll' -and
        (Text "$appDir\ReVISE.exe.new") -eq 'new-app-exe-v14' -and
        (Text "$appDir\ReVISE.exe") -eq 'old-app-exe'
    )
    # RC / pre-release update installs cleanly via -IncludePrerelease -Tag when mod.toml holds the base version.
    Put "$new\mod.toml" "version = `"0.2.15`"`n"
    Put "$new\vise.dll" 'v15-rc1-dll'
    Remove-Item -LiteralPath "$base\new\ReVISE.exe" -Force -ErrorAction SilentlyContinue
    Release '0.2.15-rc1'
    $rcOut = (powershell -NoProfile -ExecutionPolicy Bypass -STA -File (Join-Path $PSScriptRoot 'update.ps1') -Folder $root -Quiet -IncludePrerelease -Tag 'v0.2.15-rc1' -Api "$address/latest.json" | Out-String)
    Check 'RC pre-release update installs cleanly with base mod.toml version' (
        $rcOut -match '0\.2\.15-rc1 is installed' -and
        (Text "$vise\vise.dll") -eq 'v15-rc1-dll' -and
        (Text "$vise\mod.toml") -match '0\.2\.15'
    )
} finally { try { Invoke-WebRequest -Uri "$address/stop" -UseBasicParsing -TimeoutSec 2 | Out-Null } catch {}; Remove-Job $server -Force; Remove-Item -LiteralPath $base -Recurse -Force }
if ($script:failed) { "$script:failed wrong"; exit 1 }
