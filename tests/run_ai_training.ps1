param(
    [string]$Godot = '',
    [int]$Shards = 6,
    [int]$Rounds = 2,
    [int]$MatchSeconds = 300,
    [int]$VerifyMatches = 12,
    [string]$Scenario = 'symmetric',
    [string]$Side = 'ally',
    [string]$Phase = 'all',
    [int]$Params = 0,
    [int]$Seeds = 0,
    [string]$Only = '',
    [switch]$SkipVerify
)
# NOTE: keep this file ASCII-only. Windows PowerShell 5.1 reads .ps1 as ANSI unless it
# carries a UTF-8 BOM, so non-ASCII text here gets mangled and breaks string quoting.
# All the Chinese diagnostics live in tests/ai_training.gd (GDScript is always UTF-8).
# The Godot desktop folder name is Chinese, so it is assembled from code points below
# instead of being written literally in this file.
#
# Phases:
#   noise  - measure the noise floor (sigma of the paired margin delta) and the
#            "how big must an improvement be to count" threshold
#   probe  - one coordinate-ascent round over the parameter list, then merge
#   verify - four-way win-rate verification, sharded by seed
#   seat   - attacker/defender seat-swap experiment
#   all    - noise, then probe rounds, then verify
#
# Shards default to 6 because the host has 6 physical cores; 8 shards oversubscribed
# and stretched a 110s match to ~240s without adding throughput.
$ErrorActionPreference = 'Stop'
$project = Split-Path $PSScriptRoot -Parent
if ($Godot -eq '') {
    $desktop = 'E:\Windows\' + [char]0x684C + [char]0x9762
    $Godot = Join-Path $desktop 'Godot_v4.7.2-stable_win64_console.exe'
    if (-not (Test-Path -LiteralPath $Godot)) {
        $found = Get-ChildItem -Path 'E:\Windows' -Filter 'Godot_v*_console.exe' -Recurse -ErrorAction SilentlyContinue |
            Select-Object -First 1
        if ($found) { $Godot = $found.FullName }
    }
}
if (-not (Test-Path -LiteralPath $Godot)) { throw "Godot executable not found: $Godot" }
foreach ($dir in @('build', 'config')) {
    $path = Join-Path $project $dir
    if (-not (Test-Path -LiteralPath $path)) { New-Item -ItemType Directory -Path $path | Out-Null }
}
# Run the trainer as a scene, not via --script: project.godot autoloads
# (PerformanceManager / Loading) are only registered for scene runs.
$scene = 'res://tests/ai_training.tscn'
$scenarioArg = "--scenario=$Scenario"
# Which side is the candidate. 'enemy' optimises the adversarial model the player faces.
$sideArg = "--side=$Side"
# Optional calibration knobs. 0 means "use the trainer's own defaults".
$tuneArgs = @()
if ($Params -gt 0) { $tuneArgs += "--params=$Params" }
if ($Seeds -gt 0) { $tuneArgs += "--seeds=$Seeds" }
if ($Only -ne '') { $tuneArgs += "--only=$Only" }

function Start-TrainingShard {
    param([string]$LogPath, [string[]]$Cli)
    $full = @('--headless', '--path', $project, $scene, '--') + $Cli
    return Start-Process -FilePath $Godot -PassThru -NoNewWindow `
        -RedirectStandardOutput $LogPath -ArgumentList $full
}

function Clear-ShardOutput {
    param([string]$Pattern)
    Get-ChildItem -Path (Join-Path $project 'build') -Filter $Pattern -ErrorAction SilentlyContinue |
        Remove-Item -ErrorAction SilentlyContinue
}

$doNoise = ($Phase -eq 'all' -or $Phase -eq 'noise')
$doProbe = ($Phase -eq 'all' -or $Phase -eq 'probe')
$doVerify = (($Phase -eq 'all' -or $Phase -eq 'verify') -and -not $SkipVerify)
$doSeat = ($Phase -eq 'seat')

# ---- 1. noise floor ----
if ($doNoise) {
    Write-Host ("== noise floor: {0} shards, scenario {1} ==" -f $Shards, $Scenario)
    Clear-ShardOutput 'noise_shard_*.json'
    $jobs = @()
    for ($shard = 0; $shard -lt $Shards; $shard++) {
        $log = Join-Path $project ("build/noise_s{0}.log" -f $shard)
        $jobs += Start-TrainingShard -LogPath $log -Cli @(
            '--mode=noise', "--shard=$shard/$Shards", $scenarioArg, "--seconds=$MatchSeconds")
    }
    $jobs | Wait-Process
    & $Godot --headless --path $project $scene -- --mode=noise-merge "--shards=$Shards"
}

# ---- 2. coordinate-ascent rounds ----
if ($doProbe) {
    for ($round = 1; $round -le $Rounds; $round++) {
        Write-Host ("== round {0}: probing with {1} shards ({2}s per match, scenario {3}) ==" -f $round, $Shards, $MatchSeconds, $Scenario)
        $jobs = @()
        for ($shard = 0; $shard -lt $Shards; $shard++) {
            $log = Join-Path $project ("build/train_r{0}_s{1}.log" -f $round, $shard)
            Remove-Item -LiteralPath (Join-Path $project ("build/train_shard_{0}.json" -f $shard)) -ErrorAction SilentlyContinue
            $jobs += Start-TrainingShard -LogPath $log -Cli (@(
                '--mode=probe', "--shard=$shard/$Shards", "--round=$round",
                $scenarioArg, $sideArg, "--seconds=$MatchSeconds") + $tuneArgs)
        }
        $jobs | Wait-Process
        Write-Host ("== round {0}: merging ==" -f $round)
        & $Godot --headless --path $project $scene -- --mode=merge "--round=$round" "--shards=$Shards" $scenarioArg $sideArg
        if ($LASTEXITCODE -ne 0) { throw ("merge failed on round {0}" -f $round) }
    }
}

# ---- 3. win-rate verification, sharded by seed ----
if ($doVerify) {
    Write-Host ("== verification: {0} shards, {1} seeds per scenario, scenario {2} ==" -f $Shards, $VerifyMatches, $Scenario)
    Clear-ShardOutput 'verify_shard_*.json'
    $jobs = @()
    for ($shard = 0; $shard -lt $Shards; $shard++) {
        $log = Join-Path $project ("build/verify_shard_{0}.log" -f $shard)
        $jobs += Start-TrainingShard -LogPath $log -Cli @(
            '--mode=verify', "--shard=$shard/$Shards", "--matches=$VerifyMatches", $scenarioArg, "--seconds=$MatchSeconds")
    }
    $jobs | Wait-Process
    & $Godot --headless --path $project $scene -- --mode=verify-merge "--shards=$Shards"
}

# ---- 4. seat / role separation experiment ----
if ($doSeat) {
    Write-Host ("== seat experiment: {0} shards, scenario {1} ==" -f $Shards, $Scenario)
    Clear-ShardOutput 'seat_shard_*.json'
    $jobs = @()
    for ($shard = 0; $shard -lt $Shards; $shard++) {
        $log = Join-Path $project ("build/seat_s{0}.log" -f $shard)
        $jobs += Start-TrainingShard -LogPath $log -Cli @(
            '--mode=seat', "--shard=$shard/$Shards", "--matches=$VerifyMatches", $scenarioArg, "--seconds=$MatchSeconds")
    }
    $jobs | Wait-Process
    & $Godot --headless --path $project $scene -- --mode=seat-merge "--shards=$Shards"
}

Write-Host '== done =='
