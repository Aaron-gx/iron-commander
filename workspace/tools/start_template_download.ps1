# Start the Godot export-template download as a DETACHED background process.
#
# Why detached instead of waiting: the archive is 1.19 GB and this network moves
# it at ~0.9 MB/s, so a straight download is a ~40 minute wall-clock wait. A
# background process keeps transferring while foreground work (code changes,
# analysis) continues, and `fetch_templates.ps1 -Status` reports progress.
#
# Why `-C -`: the first attempt was killed at 563 MB by a per-mirror time cap, so
# resuming matters. `--retry-all-errors` covers the transient connect timeouts
# this network produced earlier (a probe to github.com:443 timed out and then
# answered 200 a moment later).
#
# ASCII-only on purpose: Windows PowerShell 5.1 decodes a BOM-less .ps1 as GBK.

$ErrorActionPreference = 'Stop'

$url = 'https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz'
$tmp = 'e:\Learn\MeProject\2026.9.9-Zhanzheng\_templates_download'
$tpz = Join-Path $tmp 'templates.tpz'
$out = Join-Path $tmp 'curl.out'
$err = Join-Path $tmp 'curl.err'

# 1.19 GB measured by curl's own progress meter on the first attempt.
$expectedBytes = 1190000000

New-Item -ItemType Directory -Force -Path $tmp | Out-Null

$already = 0
if (Test-Path $tpz) { $already = (Get-Item $tpz).Length }
if ($already -ge $expectedBytes) {
    Write-Host ('archive already complete: ' + $already + ' bytes')
    exit 0
}

# A stale curl from a previous run would fight over the same output file.
$stale = Get-Process -Name 'curl' -ErrorAction SilentlyContinue
if ($stale) {
    Write-Host ('killing ' + $stale.Count + ' stale curl process(es)')
    $stale | Stop-Process -Force
    Start-Sleep -Seconds 1
}

Write-Host ('resuming from ' + $already + ' / ' + $expectedBytes + ' bytes')

$arguments = @(
    '-L', '--fail',
    '--connect-timeout', '45',
    '--retry', '10',
    '--retry-delay', '5',
    '--retry-all-errors',
    '-C', '-',
    '-o', $tpz,
    $url
)

$proc = Start-Process -FilePath 'curl.exe' -ArgumentList $arguments `
    -NoNewWindow -PassThru `
    -RedirectStandardOutput $out -RedirectStandardError $err

Write-Host ('STARTED pid=' + $proc.Id)
