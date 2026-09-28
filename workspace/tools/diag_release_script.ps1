param(
    [int]$TimeoutSeconds = 45
)

# Diagnose why the exported build produces no output under `--headless --script`.
#
# Method note: earlier attempts piped the log through `Select-String -Pattern
# 'CPU_BENCH'`, so the claim "the exported build prints nothing" was never
# actually verified -- a log full of unrelated output would have looked identical.
# This script dumps the RAW logs instead.
#
# Two cases, deliberately paired as a control experiment:
#
#   A. `--quit-after` : if this prints the engine banner and exits, then stdout
#      works, the PCK loads, and buffering is not the problem -- which isolates
#      the fault to `--script` handling rather than to the export as a whole.
#      If THIS hangs too, the problem is much more basic than `--script`.
#
#   B. `--verbose --script` : the failing case, with verbose engine logging on,
#      which prints resource lookups and main-loop decisions.
#
# ASCII-only on purpose: Windows PowerShell 5.1 decodes a BOM-less .ps1 as GBK.

$ErrorActionPreference = 'Stop'

$exe = 'e:\Learn\MeProject\2026.9.9-Zhanzheng\iron_commander\build\iron_commander.exe'
$root = 'e:\Learn\MeProject\2026.9.9-Zhanzheng'

function Run-Case {
    param([string]$Name, [string[]]$Arguments)

    $out = Join-Path $root ('_diag_' + $Name + '.out')
    $err = Join-Path $root ('_diag_' + $Name + '.err')
    Remove-Item -Force $out, $err -ErrorAction SilentlyContinue

    Write-Host ''
    Write-Host ('=========== CASE ' + $Name + ' ===========')
    Write-Host ('args: ' + ($Arguments -join ' '))

    $proc = Start-Process -FilePath $exe -ArgumentList $Arguments `
        -NoNewWindow -PassThru -RedirectStandardOutput $out -RedirectStandardError $err

    $sw = [Diagnostics.Stopwatch]::StartNew()
    while (-not $proc.HasExited) {
        Start-Sleep -Seconds 3
        if ($sw.Elapsed.TotalSeconds -gt $TimeoutSeconds) {
            try { $proc.Kill() } catch { }
            Start-Sleep -Seconds 1
            Write-Host ('RESULT: TIMEOUT after ' + $TimeoutSeconds + 's (had to kill)')
            break
        }
    }
    if ($proc.HasExited) {
        Write-Host ('RESULT: exited with code ' + $proc.ExitCode + ' after ' + [int]$sw.Elapsed.TotalSeconds + 's')
    }

    Write-Host '--- stdout (raw) ---'
    if (Test-Path $out) {
        $text = Get-Content $out -Raw
        if ([string]::IsNullOrWhiteSpace($text)) { Write-Host '(empty)' } else { Write-Host $text }
    } else {
        Write-Host '(no file)'
    }

    Write-Host '--- stderr (raw, first 60 lines) ---'
    if (Test-Path $err) {
        $lines = Get-Content $err
        if ($lines.Count -eq 0) { Write-Host '(empty)' } else { $lines | Select-Object -First 60 | ForEach-Object { Write-Host $_ } }
    } else {
        Write-Host '(no file)'
    }

    Get-Process -Name 'iron_commander' -ErrorAction SilentlyContinue | Stop-Process -Force
}

Run-Case -Name 'A_quit_after' -Arguments @('--headless', '--quit-after', '30')
Run-Case -Name 'B_verbose_script' -Arguments @('--headless', '--verbose', '--script', 'res://tests/verify_native_kernels.gd')
