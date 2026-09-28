param(
    [int]$TimeoutSeconds = 45
)

# Test whether the exported build can run `--script` at all, and whether the
# `.gdc` (binary token) spelling is the one that works.
#
# The hypothesis being tested comes from the previous verbose run: the export
# rewrote every script to `res://.../*.gdc` (that is what `script_export_mode=2`
# means). If `--script res://tests/x.gd` only ever looks for a literal `.gd` file
# and the PCK contains `.gdc`, the load fails, the engine falls back to the main
# scene, and the process waits for input forever -- which is exactly the
# hang-with-no-error we observed. The `.gd` case is kept as a control so a
# passing `.gdc` case cannot be explained away as "it worked by accident".
#
# Raw logs, never filtered: an earlier attempt filtered on a marker string, so a
# log full of unrelated output was indistinguishable from an empty one.
#
# ASCII-only on purpose: Windows PowerShell 5.1 decodes a BOM-less .ps1 as GBK.

$ErrorActionPreference = 'Stop'

$exe = 'e:\Learn\MeProject\2026.9.9-Zhanzheng\iron_commander\build\iron_commander.exe'
$root = 'e:\Learn\MeProject\2026.9.9-Zhanzheng'

function Run-Case {
    param([string]$Name, [string]$ScriptPath)

    $out = Join-Path $root ('_diag_' + $Name + '.out')
    $err = Join-Path $root ('_diag_' + $Name + '.err')
    Remove-Item -Force $out, $err -ErrorAction SilentlyContinue

    Write-Host ''
    Write-Host ('=========== ' + $Name + ' ===========')
    Write-Host ('--script ' + $ScriptPath)

    $proc = Start-Process -FilePath $exe `
        -ArgumentList @('--headless', '--script', $ScriptPath) `
        -NoNewWindow -PassThru -RedirectStandardOutput $out -RedirectStandardError $err

    $sw = [Diagnostics.Stopwatch]::StartNew()
    $timedOut = $false
    while (-not $proc.HasExited) {
        Start-Sleep -Seconds 3
        if ($sw.Elapsed.TotalSeconds -gt $TimeoutSeconds) {
            try { $proc.Kill() } catch { }
            $timedOut = $true
            break
        }
    }
    Start-Sleep -Seconds 1

    if ($timedOut) {
        Write-Host ('RESULT: TIMEOUT after ' + $TimeoutSeconds + 's')
    } else {
        Write-Host ('RESULT: exited after ' + [int]$sw.Elapsed.TotalSeconds + 's')
    }

    Write-Host '--- stdout (raw) ---'
    if (Test-Path $out) {
        $text = Get-Content $out -Raw
        if ([string]::IsNullOrWhiteSpace($text)) { Write-Host '(empty)' } else { Write-Host $text }
    } else {
        Write-Host '(no file)'
    }

    Write-Host '--- stderr (raw) ---'
    if (Test-Path $err) {
        $text = Get-Content $err -Raw
        if ([string]::IsNullOrWhiteSpace($text)) { Write-Host '(empty)' } else { Write-Host $text }
    } else {
        Write-Host '(no file)'
    }

    Get-Process -Name 'iron_commander' -ErrorAction SilentlyContinue | Stop-Process -Force
}

# E is the decisive case, and it is deliberately NOT a tests/ script.
#
# `scripts/core/performance_manager.gd` is an autoload, so it is provably inside
# the PCK. If `--script` is honoured at all, pointing it at a plain Node script
# must produce a visible complaint (it does not inherit SceneTree/MainLoop) --
# an error we can read. If this case hangs just as silently as the tests/ cases,
# then `--script` is not being honoured in this exported build at all, and that
# is a different bug than "tests/ was not packed".
Run-Case -Name 'E_known_packed' -ScriptPath 'res://scripts/core/performance_manager.gd'
Run-Case -Name 'F_gd_control' -ScriptPath 'res://tests/verify_native_kernels.gd'
