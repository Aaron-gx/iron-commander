param(
    [int]$TimeoutSeconds = 300,
    # Comma-separated, NOT a PowerShell array: when this script is invoked with
    # `powershell -File`, an array literal like @('a','b') is passed through as
    # mangled string tokens, so the second element silently disappears. That is
    # exactly what made the first native on/off A/B useless -- it reported
    # native_disabled=0 for both runs. A comma-separated string survives.
    [string]$UserArgs = '--bench'
)

# Run the CPU benchmark against the EXPORTED release build.
#
# Every frame-rate number in this project so far came from the editor binary in
# debug mode. This is the first measurement of what the shipped game would
# actually cost, and it is the number that decides whether a native SoA unit
# store (a large refactor) is worth building at all.
#
# Why a script rather than an inline command: the tool's shell is PowerShell, so
# `&` is the call operator and a bare quoted executable path followed by `--`
# flags is a parse error. Baking the invocation into a file avoids that class of
# quoting bug entirely.
#
# ASCII-only on purpose: Windows PowerShell 5.1 decodes a BOM-less .ps1 as GBK.

$ErrorActionPreference = 'Stop'

$exe = 'e:\Learn\MeProject\2026.9.9-Zhanzheng\iron_commander\build\iron_commander.exe'
$log = 'e:\Learn\MeProject\2026.9.9-Zhanzheng\_release_bench.log'
$errLog = $log + '.err'

if (-not (Test-Path $exe)) {
    Write-Host 'FAIL: exported executable missing'
    exit 1
}

Write-Host ('==> exe     : ' + (Get-Item $exe).Length + ' bytes')
Write-Host ('==> userargs: ' + ($argList -join ' '))

# Each user arg is its own element: Start-Process joins the array with spaces, so a
# single element containing "--bench --no-native" would arrive as one argument and
# OS.get_cmdline_user_args().has("--bench") would miss it.
$argList = $UserArgs -split ','
$proc = Start-Process -FilePath $exe `
    -ArgumentList (@('--headless', '--') + $argList) `
    -NoNewWindow -PassThru `
    -RedirectStandardOutput $log -RedirectStandardError $errLog

$sw = [Diagnostics.Stopwatch]::StartNew()
while (-not $proc.HasExited) {
    Start-Sleep -Seconds 5
    if ($sw.Elapsed.TotalSeconds -gt $TimeoutSeconds) {
        try { $proc.Kill() } catch { }
        Write-Host 'TIMEOUT'
        break
    }
    Write-Host ('... ' + [int]$sw.Elapsed.TotalSeconds + 's / ' + $TimeoutSeconds + 's')
}

# WaitForExit() before reading ExitCode: with -PassThru + redirection the property
# can still be unset right after HasExited flips, which printed an empty 'exit=' and
# hid whether the process returned cleanly or died on an access violation.
try { $proc.WaitForExit() } catch { }
$code = $null
try { $code = $proc.ExitCode } catch { }
if ($code -eq $null) {
    Write-Host 'exit=<unknown>'
} else {
    # Also as hex: crash codes are far more recognisable that way (0xC0000005 is an
    # access violation, 0xC0000409 a stack buffer overrun).
    Write-Host ('exit=' + $code + ' (hex 0x' + ('{0:X8}' -f [int]$code) + ')')
}
Write-Host '=== RELEASE_BENCH (stdout) ==='
if (Test-Path $log) {
    Get-Content $log | Select-String -Pattern 'RELEASE_BENCH|BUILD_STAGE' | ForEach-Object { $_.Line }
}
Write-Host '=== errors (stderr) ==='
if (Test-Path $errLog) {
    Get-Content $errLog -Tail 20
}
