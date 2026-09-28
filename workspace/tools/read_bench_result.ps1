# Print the release-bench result file written by PerformanceManager._run_release_bench.
#
# Why a file and not just stdout: the exported game is a GUI-subsystem binary, so its
# stdout is block-buffered. The first few lines arrive, then everything printed after
# the 15-second measurement loop stays in the buffer and is lost when the process
# calls quit() -- adding a few frames of delay does not flush it. Writing a copy to
# user:// is the channel that survives.
#
# ASCII-only on purpose: Windows PowerShell 5.1 decodes a BOM-less .ps1 as GBK.

$root = $env:APPDATA
$hits = Get-ChildItem -LiteralPath $root -Recurse -Depth 4 -Filter 'release_bench.txt' -ErrorAction SilentlyContinue
if (-not $hits) {
    Write-Host ('NOT FOUND under ' + $root)
    Write-Host '--- candidate user dirs (Godot app_userdata) ---'
    Get-ChildItem -LiteralPath (Join-Path $root 'Godot\app_userdata') -Directory -ErrorAction SilentlyContinue |
        Select-Object -ExpandProperty Name
    Write-Host '--- top-level APPDATA dirs ---'
    Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
        Select-Object -ExpandProperty Name | Select-Object -First 30
    exit 1
}
foreach ($hit in $hits) {
    Write-Host ('==> ' + $hit.FullName)
    Get-Content -LiteralPath $hit.FullName
}
