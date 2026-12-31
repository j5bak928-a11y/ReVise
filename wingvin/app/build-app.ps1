# Builds ReVISE.exe using Windows' built-in .NET Framework 4.8 C# compiler (zero extra runtimes needed).
#   powershell -NoProfile -ExecutionPolicy Bypass -File wingvin/app/build-app.ps1 [-Out dist\ReVISE.exe]
param([string]$Out)
$ErrorActionPreference = 'Stop'
$appDir = $PSScriptRoot
$repoRoot = Split-Path (Split-Path $appDir -Parent) -Parent
if (-not $Out) { $Out = Join-Path $repoRoot 'dist\ReVISE.exe' }

$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$wpf = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\WPF'
if (-not (Test-Path -LiteralPath $csc -PathType Leaf)) { throw "csc.exe not found at $csc" }

$ico = Join-Path $appDir 'revise.ico'
if (-not (Test-Path -LiteralPath $ico -PathType Leaf)) {
    python (Join-Path $appDir 'make_icon.py')
    if ($LASTEXITCODE -ne 0) { throw 'make_icon.py failed' }
}

$modToml = Join-Path $repoRoot 'vise\mod.toml'
$ver = '0.2.8'
if (Test-Path -LiteralPath $modToml -PathType Leaf) {
    $m = [regex]::Match([IO.File]::ReadAllText($modToml), '(?m)^\s*version\s*=\s*"(\d+\.\d+\.\d+)')
    if ($m.Success) { $ver = $m.Groups[1].Value }
}

$outParent = Split-Path $Out -Parent
if ($outParent) { New-Item -ItemType Directory -Force -Path $outParent | Out-Null }

$asmInfo = Join-Path ([IO.Path]::GetTempPath()) ('revise-asm-' + [guid]::NewGuid().ToString('N') + '.cs')
try {
    [IO.File]::WriteAllText($asmInfo, @"
using System.Reflection;
[assembly: AssemblyTitle("ReVISE")]
[assembly: AssemblyDescription("ReVISE Mod Manager for WingVIn")]
[assembly: AssemblyProduct("ReVISE")]
[assembly: AssemblyCompany("ReVISE")]
[assembly: AssemblyVersion("$ver.0")]
[assembly: AssemblyFileVersion("$ver.0")]
"@, (New-Object Text.UTF8Encoding $false))

    $args = @(
        '/nologo',
        '/target:winexe',
        '/platform:x64',
        '/optimize+',
        "/out:$Out",
        "/win32icon:$ico",
        "/win32manifest:$(Join-Path $appDir 'app.manifest')",
        "/r:$wpf\PresentationFramework.dll",
        "/r:$wpf\PresentationCore.dll",
        "/r:$wpf\WindowsBase.dll",
        '/r:System.Xaml.dll',
        '/r:System.Core.dll',
        '/r:System.Windows.Forms.dll',
        (Join-Path $appDir 'AppCore.cs'),
        (Join-Path $appDir 'MainWindow.cs'),
        $asmInfo
    )
    & $csc @args
    if ($LASTEXITCODE -ne 0) { throw "csc.exe failed with exit code $LASTEXITCODE" }
    $fi = Get-Item -LiteralPath $Out
    Write-Host "Built $($fi.FullName) ($($fi.Length) bytes, v$ver)"
} finally {
    if (Test-Path -LiteralPath $asmInfo) { Remove-Item -LiteralPath $asmInfo -Force }
}
