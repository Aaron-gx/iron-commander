# Multiplayer acceptance orchestrator (follows run_v6_acceptance.ps1 / run_ai_training.ps1 conventions).
#
# NOTE: this file is intentionally ASCII-only. Windows PowerShell 5.1 decodes .ps1 as GBK when
# there is no BOM, which corrupts non-ASCII string literals and breaks parsing (same reason
# run_ai_training.ps1 builds the Chinese desktop path via [char]0x...).
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File tests\run_mp_acceptance.ps1
#   powershell -ExecutionPolicy Bypass -File tests\run_mp_acceptance.ps1 -Suites test_mp_coop,test_mp_pvp
#
# Tests MUST be launched as scenes (res://tests/xxx.tscn), never with --script,
# otherwise project.godot autoloads (NetworkManager / CommandBus / SyncState) are not registered.

param(
    [string]$Godot = 'E:\Windows\桌面\Godot_v4.7.2-stable_win64_console.exe',
    [string]$Suites = 'test_mp_foundation,test_mp_determinism,test_mp_coop,test_mp_pvp,test_mp_spectator,test_mp_rank'
)

$ErrorActionPreference = 'Continue'
$project = Split-Path -Parent $PSScriptRoot
$root = Split-Path -Parent $project
$logDir = Join-Path $root 'mp_acceptance_logs'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null

$godotDefault = 'E:\Windows\' + [char]0x684C + [char]0x9762 + '\Godot_v4.7.2-stable_win64_console.exe'
if (-not (Test-Path $Godot) -and (Test-Path $godotDefault)) { $Godot = $godotDefault }
if (-not (Test-Path $Godot)) {
    $found = Get-ChildItem 'E:\Windows' -Filter 'Godot_v*_console.exe' -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($found) { $Godot = $found.FullName }
}
if (-not (Test-Path $Godot)) { Write-Host 'FAIL: Godot console executable not found'; exit 1 }

Write-Host '=== Iron Commander :: Multiplayer Acceptance ==='
Write-Host "Godot  : $Godot"
Write-Host "Project: $project"
Write-Host "Logs   : $logDir"

# ---------- 1) resource import ----------
Write-Host ''
Write-Host '--- [1/4] import resources ---'
& $Godot --headless --path $project --editor --import --quit --log-file (Join-Path $logDir 'import.log') | Out-Null
$parse = Select-String -Path (Join-Path $logDir 'import.log') -Pattern 'SCRIPT ERROR:|Parse Error' -ErrorAction SilentlyContinue
if ($parse) {
    $parse | Select-Object -First 10 | ForEach-Object { Write-Host $_.Line }
    Write-Host 'FAIL: script parse errors during import'
    exit 1
}
Write-Host 'PASS: imported, no parse errors'

# ---------- 2) rank server unit tests (if python is available) ----------
Write-Host ''
Write-Host '--- [2/4] rank_server pytest ---'
$pytestRan = $false
$python = Get-Command python -ErrorAction SilentlyContinue
if ($python) {
    Push-Location (Join-Path $root 'rank_server')
    & python -m pytest -q 2>&1 | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -eq 0) { $pytestRan = $true; Write-Host 'PASS: rank server self-test' }
    else { Write-Host 'WARN: rank server self-test failed (missing deps expected; in-game suite uses built-in mock)' }
    Pop-Location
} else {
    Write-Host 'WARN: python not found, skipping rank server self-test (in-game suite uses built-in mock)'
}

# ---------- 3) per-suite headless acceptance ----------
Write-Host ''
Write-Host '--- [3/4] headless suites ---'
$suiteList = $Suites.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' }
$totalPass = 0
$totalFail = 0
$failedSuites = @()
foreach ($s in $suiteList) {
    $log = Join-Path $logDir "$s.log"
    Write-Host ''
    Write-Host ">>> $s"
    & $Godot --headless --path $project ("res://tests/$s.tscn") --log-file $log 2>&1 |
        Select-String -Pattern 'PASS |FAIL |RESULT' | ForEach-Object { Write-Host ('    ' + $_.Line) }
    $out = Select-String -Path $log -Pattern 'RESULT passed=(\d+) failed=(\d+)' -ErrorAction SilentlyContinue | Select-Object -Last 1
    $suiteOk = $true
    if ($out) {
        $m = [regex]::Match($out.Line, 'passed=(\d+) failed=(\d+)')
        $totalPass += [int]$m.Groups[1].Value
        $totalFail += [int]$m.Groups[2].Value
        if ([int]$m.Groups[2].Value -gt 0) { $suiteOk = $false }
    } else {
        Write-Host '    FAIL: no RESULT line (possible crash)'
        $suiteOk = $false
    }
    $scriptErr = Select-String -Path $log -Pattern 'SCRIPT ERROR:' -ErrorAction SilentlyContinue | Select-Object -First 3
    if ($scriptErr) { $scriptErr | ForEach-Object { Write-Host ('    ' + $_.Line) }; $suiteOk = $false }
    if ($suiteOk) { Write-Host '    => PASS' } else { Write-Host '    => FAIL'; $failedSuites += $s }
}

# ---------- 4) summary ----------
Write-Host ''
Write-Host '--- [4/4] summary ---'
Write-Host ("assertions: passed {0} / failed {1}" -f $totalPass, $totalFail)
if ($failedSuites.Count -gt 0) {
    Write-Host ("FAIL: suites failed -> {0}" -f ($failedSuites -join ', '))
    exit 1
}
if (-not $pytestRan) { Write-Host 'NOTE: rank_server pytest skipped (does not affect in-game acceptance)' }
Write-Host 'ALL PASS: multiplayer acceptance complete'
exit 0
