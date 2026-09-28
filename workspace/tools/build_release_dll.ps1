# Build the GDExtension *release* target, but only when it is actually needed.
#
# Why `-Target template_release` matters at all: perf_kernels.gdextension maps
# `windows.release.x86_64` to a separate DLL. Exporting a release build without a
# current release DLL makes the extension miss methods the GDScript side calls,
# which does not fail loudly -- it produces a runtime error *per call*, hundreds of
# times per frame, and the game degrades into what looks like a hang.
#
# That is not hypothetical. This script used to skip whenever the DLL merely
# *existed*, so a two-hour-old release DLL (missing a method added later) survived
# into an export and made the exported game appear to freeze the moment the battle
# started. The whole afternoon went into hunting a "release-only native bug" that
# was really a stale artefact. Hence the staleness check below: the DLL is rebuilt
# when it is missing OR older than any source file.
#
# Runs synchronously on purpose: a detached build means "started" is the only thing
# you can know, and every consumer of this script then has to guess when it finished.
# The release target rebuilds godot-cpp from scratch, so expect several minutes.
#
# ASCII-only on purpose: Windows PowerShell 5.1 decodes a BOM-less .ps1 as GBK.

$ErrorActionPreference = 'Stop'

$repo = 'e:\Learn\MeProject\2026.9.9-Zhanzheng'
$script = Join-Path $repo 'native\build.ps1'
$srcDir = Join-Path $repo 'native\src'
$logBase = Join-Path $repo '_relbuild'
$dll = Join-Path $repo 'iron_commander\bin\perf_kernels.windows.template_release.x86_64.dll'

if (-not (Test-Path $script)) {
    Write-Host ('FAIL: build script missing at ' + $script)
    exit 2
}

$sources = Get-ChildItem -LiteralPath $srcDir -Recurse -Include '*.cpp', '*.h' -ErrorAction SilentlyContinue
$sources = @($sources) + @(Get-Item $script)

if (Test-Path $dll) {
    $dllTime = (Get-Item $dll).LastWriteTime
    $newer = @($sources | Where-Object { $_.LastWriteTime -gt $dllTime })
    if ($newer.Count -eq 0) {
        Write-Host ('release DLL up to date: ' + (Get-Item $dll).Length + ' bytes @ ' + $dllTime)
        exit 0
    }
    Write-Host ('release DLL is STALE (built ' + $dllTime + '), newer inputs:')
    $newer | ForEach-Object { Write-Host ('  ' + $_.Name + ' @ ' + $_.LastWriteTime) }
} else {
    Write-Host 'release DLL missing'
}

$arguments = @(
    '-NoProfile', '-ExecutionPolicy', 'Bypass',
    '-File', $script,
    '-Target', 'template_release'
)

Write-Host 'building template_release (this recompiles godot-cpp; expect several minutes)...'
$proc = Start-Process -FilePath 'powershell' -ArgumentList $arguments `
    -NoNewWindow -PassThru -Wait `
    -RedirectStandardOutput ($logBase + '.out') `
    -RedirectStandardError ($logBase + '.err')

Write-Host ('build exit=' + $proc.ExitCode)

if (Test-Path $dll) {
    Write-Host ('OK: ' + (Get-Item $dll).Length + ' bytes @ ' + (Get-Item $dll).LastWriteTime)
} else {
    Write-Host 'FAIL: release DLL still missing after build'
    if (Test-Path ($logBase + '.err')) { Get-Content ($logBase + '.err') -Tail 20 }
    exit 3
}
