# Run one headless Godot test with a HARD TIMEOUT and stream its result.
#
# Why this exists instead of a one-liner:
#   1. `godot ... | Select-String ...` buffers the whole pipeline, so a test that
#      builds two 2500-unit scenes (and therefore prints nothing for a minute)
#      looks like a hang and gets killed by the caller.
#   2. A wrapper without a timeout is worse than no wrapper: if Godot gets stuck,
#      the `while (-not $proc.HasExited)` loop spins forever. That happened once
#      and cost a whole night of wall clock. Hence -TimeoutSeconds below, which
#      is enforced and kills the process tree.
#
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\run_headless.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\run_headless.ps1 -Script res://tests/verify_native_kernels.gd
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\run_headless.ps1 -Scene res://tests/test_unit_visibility.tscn -TimeoutSeconds 300
#
# ASCII-only on purpose: Windows PowerShell 5.1 decodes a BOM-less .ps1 as GBK.

param(
    [string]$Script = 'res://tests/verify_native_traffic.gd',
    [string]$Scene = '',
    [string]$Log = 'E:\Learn\MeProject\2026.9.9-Zhanzheng\_headless_out.log',
    [string]$Filter = 'PASS|FAIL|RESULT|BENCH|SCRIPT ERROR|Parse Error',
    [int]$TimeoutSeconds = 180
)

$ErrorActionPreference = 'Continue'

# The Godot path contains Chinese characters and this file must stay ASCII, so
# the directory name is built from code points (same trick as run_mp_acceptance.ps1).
$godot = 'E:\Windows\' + [char]0x684C + [char]0x9762 + '\Godot_v4.7.2-stable_win64_console.exe'
$project = 'E:\Learn\MeProject\2026.9.9-Zhanzheng\iron_commander'

if (-not (Test-Path $godot)) { Write-Host 'FAIL: godot console exe not found'; exit 1 }
if (-not (Test-Path $project)) { Write-Host 'FAIL: project dir not found'; exit 1 }

$target = $Script
if ($Scene -ne '') { $target = $Scene }
$isScene = $target.EndsWith('.tscn')

$argList = @('--headless', '--path', $project)
if ($isScene) { $argList += $target } else { $argList += @('--script', $target) }

$errLog = $Log + '.err'
Remove-Item -Force $Log, $errLog -ErrorAction SilentlyContinue

Write-Host ('==> target   : ' + $target)
Write-Host ('==> timeout  : ' + $TimeoutSeconds + 's')
Write-Host ('==> log      : ' + $Log)

$proc = Start-Process -FilePath $godot -ArgumentList $argList `
    -RedirectStandardOutput $Log -RedirectStandardError $errLog -NoNewWindow -PassThru

$started = Get-Date
$deadline = $started.AddSeconds($TimeoutSeconds)
$timedOut = $false

while (-not $proc.HasExited) {
    if ((Get-Date) -gt $deadline) {
        $timedOut = $true
        Write-Host ('TIMEOUT after ' + $TimeoutSeconds + 's -> killing pid ' + $proc.Id + ' and its tree')
        # /T takes the child tree with it: a stuck Godot can leave helpers behind.
        & taskkill /PID $proc.Id /T /F 2>&1 | Out-Null
        break
    }
    Start-Sleep -Seconds 5
    $elapsed = [int]((Get-Date) - $started).TotalSeconds
    $size = 0
    if (Test-Path $Log) { $size = (Get-Item $Log).Length }
    Write-Host ('... ' + $elapsed + 's / ' + $TimeoutSeconds + 's, log ' + $size + ' bytes')
}

# taskkill is asynchronous; give it a bounded moment, then stop caring.
if ($timedOut) {
    Start-Sleep -Seconds 2
}

Write-Host '=== output ==='
if (Test-Path $Log) { Get-Content $Log | Select-String -Pattern $Filter }
if ((Test-Path $errLog) -and ((Get-Item $errLog).Length -gt 0)) {
    Write-Host '--- stderr (tail) ---'
    Get-Content $errLog | Select-Object -Last 8
}

if ($timedOut) {
    Write-Host ('FAIL: timed out after ' + $TimeoutSeconds + ' seconds (no verdict produced)')
    exit 2
}
Write-Host ('=== exit code ' + $proc.ExitCode + ' ===')
exit $proc.ExitCode
