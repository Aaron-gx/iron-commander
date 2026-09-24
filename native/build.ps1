# Build driver for the PerfKernels GDExtension.
#
# Why this file exists instead of a plain `scons` invocation:
#   1. MinGW-w64 was installed through winget, so g++/gcc are NOT on the default
#      PATH. scons would otherwise fall back to MSVC, which is not installed.
#   2. It pins the exact platform/target/api_version combination that is known
#      to load on the local engine (4.7.2.stable.official).
#
# Usage (from the repository root):
#   powershell -NoProfile -ExecutionPolicy Bypass -File native\build.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File native\build.ps1 -Target template_release
#   powershell -NoProfile -ExecutionPolicy Bypass -File native\build.ps1 -Clean
#
# ASCII-only on purpose: Windows PowerShell 5.1 decodes a BOM-less .ps1 as GBK,
# which corrupts non-ASCII string literals and breaks parsing.

param(
    [string]$Target = 'template_debug',
    [string]$ApiVersion = '4.7',
    [switch]$Clean
)

$ErrorActionPreference = 'Stop'

$scriptDir = $PSScriptRoot
$mingwBin = 'C:\Users\Panda\AppData\Local\Microsoft\WinGet\Packages\BrechtSanders.WinLibs.POSIX.UCRT_Microsoft.Winget.Source_8wekyb3d8bbwe\mingw64\bin'

if (-not (Test-Path (Join-Path $mingwBin 'g++.exe'))) {
    Write-Host ('FAIL: g++.exe not found in ' + $mingwBin)
    Write-Host 'Install with: winget install --id BrechtSanders.WinLibs.POSIX.UCRT -e --source winget'
    exit 1
}

# Prepend MinGW so scons picks it up over an absent MSVC.
$env:PATH = $mingwBin + ';' + $env:PATH

# scons relays compiler diagnostics through Python's stdout. On a GBK console an
# unencodable byte makes Python raise UnicodeEncodeError, and the *real* compiler
# error gets replaced by a Python traceback -- which is exactly what happened the
# first time this build failed here. Forcing UTF-8 keeps build failures readable.
$env:PYTHONIOENCODING = 'utf-8'

$sconsArgs = @(
    'platform=windows',
    'use_mingw=yes',
    'arch=x86_64',
    ('api_version=' + $ApiVersion),
    ('target=' + $Target)
)

# godot-cpp is ~200 translation units and has to be built from source on the
# first run. Cap parallelism at 6: MinGW's C++ front end is memory hungry and
# unbounded -j on a small box thrashes instead of speeding up.
$jobs = [Math]::Min(6, [Math]::Max(2, [int]$env:NUMBER_OF_PROCESSORS))
$sconsArgs += ('-j' + $jobs)

if ($Clean) { $sconsArgs += '-c' }

Write-Host ('==> scons ' + ($sconsArgs -join ' '))
Push-Location $scriptDir
try {
    & python -m SCons @sconsArgs
    $code = $LASTEXITCODE
} finally {
    Pop-Location
}

if ($code -ne 0) {
    Write-Host ('FAIL: scons exited with ' + $code)
    exit $code
}
Write-Host 'OK: build finished'
