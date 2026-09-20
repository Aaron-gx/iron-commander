param(
    [string]$Godot = 'E:\Windows\桌面\Godot_v4.7.2-stable_win64_console.exe',
    [switch]$SkipBenchmark
)
$ErrorActionPreference = 'Stop'
$project = Split-Path $PSScriptRoot -Parent
if (-not (Test-Path -LiteralPath $Godot)) { throw "Godot executable not found: $Godot" }
& $Godot --headless --path $project --editor --import --quit --log-file build/v6_import.log
if ($LASTEXITCODE -ne 0) { throw 'Asset import failed' }
$suites = @('check_project_scene', 'test_command_v4', 'test_command_v5', 'test_command_upgrade', 'test_gameplay_v3', 'test_detail_acceptance', 'test_command_v6', 'play_command_v5', 'stress_command_v5')
if (-not $SkipBenchmark) { $suites += 'benchmark_v6' }
foreach ($suite in $suites) {
    $log = "build/v6_$suite.log"
    & $Godot --path $project "res://tests/$suite.tscn" --log-file $log
    if ($LASTEXITCODE -ne 0) { throw "Suite failed: $suite" }
    $errors = Select-String -LiteralPath (Join-Path $project $log) -Pattern 'SCRIPT ERROR:|^FAIL |^ERROR:'
    if ($errors) { throw "Runtime errors in $log; inspect the log before acceptance" }
}
