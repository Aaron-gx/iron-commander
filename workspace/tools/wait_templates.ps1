param(
    [int]$TimeoutSeconds = 1500,
    [long]$ExpectedBytes = 1190000000
)

# Wait for the detached template download to finish, printing a heartbeat.
#
# Why a dedicated waiter: the archive is 1.19 GB and moves at ~0.9 MB/s on this
# network with occasional reconnects, so the transfer is a ~20-25 minute wait.
# A heartbeat every 10 s keeps the session alive and makes progress visible
# instead of looking like a hang.
#
# The reported rate is measured between heartbeats rather than read from curl's
# meter, because curl's meter resets every time `--retry` reconnects -- and that
# reset is exactly what made an earlier status check look like 60 KB/s when the
# real rate was 900 KB/s.
#
# ASCII-only on purpose: Windows PowerShell 5.1 decodes a BOM-less .ps1 as GBK.

$ErrorActionPreference = 'Stop'

$tmp = 'e:\Learn\MeProject\2026.9.9-Zhanzheng\_templates_download'
$tpz = Join-Path $tmp 'templates.tpz'

$sw = [Diagnostics.Stopwatch]::StartNew()
$lastBytes = 0
if (Test-Path $tpz) { $lastBytes = (Get-Item $tpz).Length }

Write-Host ('watching ' + $tpz)
Write-Host ('start bytes=' + $lastBytes + ' target=' + $ExpectedBytes)

$done = $false
while ($true) {
    Start-Sleep -Seconds 10
    $bytes = 0
    if (Test-Path $tpz) { $bytes = (Get-Item $tpz).Length }
    $rateKb = [int](($bytes - $lastBytes) / 10.0 / 1KB)
    $lastBytes = $bytes
    $elapsed = [int]$sw.Elapsed.TotalSeconds
    $percent = [int](100.0 * $bytes / $ExpectedBytes)
    Write-Host ('... ' + $elapsed + 's / ' + $TimeoutSeconds + 's  ' + [int]($bytes / 1MB) +
        ' MB (' + $percent + '%)  ' + $rateKb + ' KB/s')

    if ($bytes -ge $ExpectedBytes) {
        $done = $true
        break
    }
    if ($elapsed -gt $TimeoutSeconds) {
        break
    }
}

$curl = Get-Process -Name 'curl' -ErrorAction SilentlyContinue
if ($curl) {
    Write-Host ('curl still running: ' + $curl.Count)
} else {
    Write-Host 'curl not running'
}

if ($done) {
    Write-Host 'DOWNLOAD COMPLETE'
} else {
    Write-Host 'WAIT NOT FINISHED'
}
