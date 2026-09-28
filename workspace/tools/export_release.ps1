param(
    [string]$Preset = 'Windows Desktop'
)

# Export a release build of the project.
#
# Why a script: the tool's shell is PowerShell, so `&` is the *call* operator and
# cannot be used to chain commands, and quoted executable paths need `&`. Baking
# the invocation into a file avoids that class of quoting bug entirely -- the
# same reason native\build.ps1 and tests\run_headless.ps1 exist.
#
# This export is the whole point of the exercise: every frame-rate number so far
# came from the EDITOR binary in debug mode. A release template has debug checks
# and the remote debugger compiled out, so it is the only way to see the ceiling
# the shipped game would actually have.
#
# ASCII-only on purpose: Windows PowerShell 5.1 decodes a BOM-less .ps1 as GBK.

$ErrorActionPreference = 'Stop'

# Discover the engine instead of hard-coding its path.
#
# The console binary lives under a directory whose name is non-ASCII. This script
# has no BOM, and Windows PowerShell 5.1 decodes a BOM-less .ps1 as GBK -- so such
# a literal arrives mangled (`桌面` came through as `妗岄潰`) and the lookup fails
# with "engine not found". Searching the ASCII parent instead removes the whole
# class of encoding problem rather than papering over one instance of it.
$engine = $null
$engineHits = Get-ChildItem -LiteralPath 'E:\Windows' -Recurse -Depth 2 `
    -Filter 'Godot_v4.7.2-stable_win64_console.exe' -ErrorAction SilentlyContinue
if ($engineHits) {
    $engine = @($engineHits)[0].FullName
}
if (-not $engine -or -not (Test-Path $engine)) {
    Write-Host 'FAIL: Godot console binary not found under E:\Windows'
    exit 3
}
Write-Host ('==> engine  : ' + $engine)
$project = 'e:\Learn\MeProject\2026.9.9-Zhanzheng\iron_commander'
$presetFile = Join-Path $project 'export_presets.cfg'
$out = Join-Path $project 'build\iron_commander.exe'

# Refuse to export on top of a stale GDExtension release DLL.
#
# This is not a nicety. A release DLL two hours older than the sources -- missing a
# method the GDScript side had by then started calling 400+ times per step -- yielded
# an export where the game appeared to FREEZE the moment the battle started. No crash,
# no load error, just an endless per-call runtime error stream; the shipped artefact
# would have been unplayable, and the symptom was indistinguishable from a genuine
# release-only native bug. Checking the timestamp costs nothing.
$nativeSrcDir = Join-Path (Split-Path $project -Parent) 'native\src'
$releaseDll = Join-Path $project 'bin\perf_kernels.windows.template_release.x86_64.dll'
if (-not (Test-Path $releaseDll)) {
    Write-Host 'FAIL: release GDExtension DLL missing -- run tools\build_release_dll.ps1 first'
    exit 4
}
$dllTime = (Get-Item $releaseDll).LastWriteTime
$staleInputs = @(Get-ChildItem -LiteralPath $nativeSrcDir -Recurse -Include '*.cpp', '*.h' -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTime -gt $dllTime })
if ($staleInputs.Count -gt 0) {
    Write-Host ('FAIL: release GDExtension DLL is STALE (built ' + $dllTime + '); newer inputs:')
    $staleInputs | ForEach-Object { Write-Host ('  ' + $_.Name + ' @ ' + $_.LastWriteTime) }
    Write-Host '      rebuild it first:  powershell -File tools\build_release_dll.ps1'
    exit 4
}
Write-Host ('==> native  : release DLL current @ ' + $dllTime)

if (-not (Test-Path $presetFile)) {
    Write-Host 'FAIL: export_presets.cfg missing'
    exit 1
}
if (-not (Test-Path $engine)) {
    Write-Host ('FAIL: engine not found at ' + $engine)
    exit 1
}

Write-Host ('==> preset  : ' + $Preset)
Write-Host ('==> project : ' + $project)
Write-Host ('==> output  : ' + $out)

& $engine --headless --path $project --export-release $Preset
$code = $LASTEXITCODE
Write-Host ('==> engine exit=' + $code)

if (Test-Path $out) {
    Write-Host ('EXPORTED bytes=' + (Get-Item $out).Length)
} else {
    Write-Host 'FAILED: no executable produced'
    exit 2
}

# --- Post-export: place the GDExtension library where the runtime looks for it.
#
# This step is not optional and the exporter does NOT do it for you. Observed on
# this project: after a clean export the game failed to start with
#     Can't open dynamic library: bin/perf_kernels.windows.template_release.x86_64.dll
#     Error: Error 126 (module not found)
# GDExtension libraries cannot be loaded out of the PCK -- they must exist as real
# files next to the executable -- and the exporter neither copied them nor
# reported anything wrong.
#
# The consequence is the dangerous part: the game still starts and still runs,
# it just silently falls back to the GDScript implementations. A shipper would
# believe they had shipped the optimised build while actually shipping the
# unoptimised one, with no error to point at the cause.
#
# Copied to both locations on purpose: the runtime resolved the library as a
# bare `bin/...` relative path, but keeping a copy beside the executable as well
# costs 40 KB and makes the layout robust to that detail changing.
$buildDir = Join-Path $project 'build'
$buildBinDir = Join-Path $buildDir 'bin'
$sourceBin = Join-Path $project 'bin'
New-Item -ItemType Directory -Force -Path $buildBinDir | Out-Null

$copied = 0
Get-ChildItem $sourceBin -Filter '*.dll' | ForEach-Object {
    Copy-Item $_.FullName (Join-Path $buildBinDir $_.Name) -Force
    Copy-Item $_.FullName (Join-Path $buildDir $_.Name) -Force
    $copied++
    Write-Host ('  copied ' + $_.Name)
}
Write-Host ('==> GDExtension libraries placed: ' + $copied)

if ($copied -eq 0) {
    Write-Host 'WARNING: no .dll found in the project bin/ -- the export will run WITHOUT native kernels'
}

Get-ChildItem $buildDir -Filter '*.exe' | ForEach-Object { Write-Host ('  build/ ' + $_.Name + '  ' + $_.Length + ' bytes') }
Get-ChildItem $buildBinDir | ForEach-Object { Write-Host ('  build/bin/ ' + $_.Name + '  ' + $_.Length + ' bytes') }
