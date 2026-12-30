# Tests bug-report.ps1 in a temporary folder:
#   powershell -NoProfile -ExecutionPolicy Bypass -STA -File wingvin/installer/test-bug-report.ps1
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$base = Join-Path ([IO.Path]::GetTempPath()) ('revise-bugtest-' + [guid]::NewGuid().ToString('N'))
$root = "$base\WingVIn"; $mods = "$root\mods"; $data = "$mods\.pengvin\data\vise"; $outZip = "$base\report.zip"
$script:failed = 0
function Put([string]$path, [string]$text) { New-Item -ItemType Directory -Force -Path ([IO.Path]::GetDirectoryName($path)) | Out-Null; [IO.File]::WriteAllText($path, $text) }
function Check([string]$what, [bool]$ok) { if ($ok) { "ok    $what" } else { "WRONG $what"; $script:failed++ } }
try {
    $u = $env:USERNAME; $pc = $env:COMPUTERNAME
    Put "$root\WingVIn.exe" ''
    Put "$mods\vise\vise.dll" ''
    Put "$mods\vise\mod.toml" "version = `"0.2.6`"`n"
    Put "$mods\.pengvin\state.toml" "[enabled]`nvise = true`n"
    Put "$data\vise.ini" "[vise]`nupdate_reminder = true`n[dev_bridge]`ntoken = secret123`n"
    Put "$data\user-plugins\MyMod.asi" 'asi'
    Put "$data\early\DriveHUD.log" "loaded from C:\Users\$u\Downloads\WingVIn on $pc`n"
    Put "$mods\.pengvin\logs\vise.log" "[INFO] VISE 0.2.4 starting`nold run line`n[INFO] VISE 0.2.6 (ABI 1.11) starting on PengVIn`npath C:\Users\$u\Downloads\WingVIn and C:/Users/OtherPerson/test`n"
    Put "$root\logs\20261230-100000-1.log" "WingVIn        version=0.1.21 pengvin=0.3.3`npath C:\Users\$u\Desktop`n"
    Put "$root\logs\crash-1.txt" "crash at C:\Users\$u\WingVIn`n"
    Put "$root\logs\crash-1.dmp" 'binary dump must stay out'

    $out = (& (Join-Path $PSScriptRoot 'bug-report.ps1') -Folder $root -Out $outZip -Quiet 6>&1 | Out-String)
    Check 'bug-report creates the ZIP' ($out -match 'REPORT ' -and (Test-Path -LiteralPath $outZip -PathType Leaf))

    $zip = [IO.Compression.ZipFile]::OpenRead($outZip)
    try {
        $names = @($zip.Entries | ForEach-Object { $_.FullName })
        function EntryText([string]$name) {
            $e = $zip.GetEntry($name)
            if (-not $e) { return $null }
            $sr = New-Object IO.StreamReader($e.Open())
            try { return $sr.ReadToEnd() } finally { $sr.Dispose() }
        }
        Check 'contains summary, vise log, wingvin log, crash txt, vise.ini, mod log' (($names -contains 'summary.txt') -and ($names -contains 'vise-last.log.txt') -and ($names -contains 'wingvin-last.log.txt') -and ($names -contains 'crash-last.txt') -and ($names -contains 'vise.ini.txt') -and ($names -contains 'mod-logs/DriveHUD.log.txt'))
        Check 'skips .dmp files' (-not ($names -match '\.dmp'))
        $sum = EntryText 'summary.txt'
        Check 'summary lists versions and mods' ($sum -match 'ReVISE version: 0\.2\.6' -and $sum -match 'WingVIn version: 0\.1\.21' -and $sum -match 'MyMod\.asi')
        $vl = EntryText 'vise-last.log.txt'
        Check 'vise log keeps only the last run' ($vl -match 'VISE 0\.2\.6' -and $vl -notmatch 'old run line')
        $ini = EntryText 'vise.ini.txt'
        Check 'vise.ini strips dev_bridge token' ($ini -match 'token = <removed>' -and $ini -notmatch 'secret123')
        $allText = ($names | ForEach-Object { EntryText $_ }) -join "`n"
        Check 'Windows user name scrubbed from all entries' ($allText -notmatch [regex]::Escape($u) -and $allText -notmatch 'OtherPerson' -and $allText -match '<user>')
        Check 'PC name scrubbed from all entries' ($allText -notmatch [regex]::Escape($pc))
    } finally { $zip.Dispose() }

    # Names with spaces, dots, accents, and JSON \\ paths.
    $accent = "Jos$([char]0x00E9) Garc$([char]0x00ED)a"
    $outZip2 = "$base\report-special.zip"
    Put "$mods\.pengvin\logs\vise.log" (
        "[INFO] VISE 0.2.6 starting`n" +
        "space: C:\Users\Anna Example\Downloads\WingVIn`n" +
        "json: {`"path`":`"C:\\Users\\Anna Example\\Downloads\\WingVIn`"}`n" +
        "dot: C:/Users/j.doe/Desktop/mod.zip`n" +
        "accent: C:\Users\$accent\Downloads\file.asi and /c/Users/$accent/test`n" +
        "bare: user Anna Example on host MY-PC-99`n"
    )
    $null = & (Join-Path $PSScriptRoot 'bug-report.ps1') -Folder $root -Out $outZip2 -Quiet -UserName 'Anna Example' -ProfileDir 'C:\Users\Anna Example' -PcName 'MY-PC-99' 6>&1
    $zip2 = [IO.Compression.ZipFile]::OpenRead($outZip2)
    try {
        $sr = New-Object IO.StreamReader($zip2.GetEntry('vise-last.log.txt').Open())
        $vl2 = $sr.ReadToEnd(); $sr.Dispose()
        Check 'scrubs names with spaces in paths and text' ($vl2 -notmatch 'Anna' -and $vl2 -notmatch 'Example' -and $vl2 -match 'C:\\Users\\<user>\\Downloads\\WingVIn')
        Check 'scrubs JSON paths with double backslashes' ($vl2 -match 'C:\\\\Users\\\\<user>\\\\Downloads\\\\WingVIn')
        Check 'scrubs names with dots' ($vl2 -notmatch 'j\.doe' -and $vl2 -match 'C:/Users/<user>/Desktop/mod\.zip')
        Check 'scrubs names with accents' ($vl2 -notmatch 'Garc' -and $vl2 -notmatch "Jos$([char]0x00E9)" -and $vl2 -match '/c/Users/<user>/test')
        Check 'scrubs custom PC name' ($vl2 -notmatch 'MY-PC-99' -and $vl2 -match '<pc>')
    } finally { $zip2.Dispose() }
} finally { Remove-Item -LiteralPath $base -Recurse -Force }
if ($script:failed) { "$script:failed wrong"; exit 1 }
'All right.'
