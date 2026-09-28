param(
    [int]$TimeoutSeconds = 1800,
    [switch]$Status
)

# Ensure the Godot export templates are installed, resuming an interrupted
# download as needed.
#
# Why this exists / the mistakes it encodes:
#
#   1. The archive is 1.19 GB+ and this network delivers ~0.9 MB/s with frequent
#      reconnects, so a straight download is a 20-30 minute wait. curl runs as a
#      child process and a heartbeat prints every 10 s, keeping the session alive.
#
#   2. An earlier version decided "download complete" by comparing the file size
#      against a HARD-CODED estimate (1,190,000,000 bytes). That estimate was too
#      low, so the file was declared complete at 1,213,706,240 bytes, curl was
#      killed, and the result was a truncated ZIP that no extractor could open
#      ("End of Central Directory record could not be found"). Completion is now
#      decided by actually opening the ZIP central directory -- the only check
#      that cannot be fooled by a guess about the size.
#
#   3. `-C -` resumes, so an interrupted transfer costs only the bytes that were
#      genuinely not delivered.
#
# ASCII-only on purpose: Windows PowerShell 5.1 decodes a BOM-less .ps1 as GBK.

$ErrorActionPreference = 'Stop'

$url = 'https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz'
$tmp = 'e:\Learn\MeProject\2026.9.9-Zhanzheng\_templates_download'
$tpz = Join-Path $tmp 'templates.tpz'
$root = Join-Path $env:APPDATA 'Godot\export_templates'
$ver = '4.7.2.stable'
$dir = Join-Path $root $ver
$marker = Join-Path $dir 'windows_release_x86_64.exe'

Add-Type -AssemblyName System.IO.Compression.FileSystem

function Test-ArchiveUsable {
    if (-not (Test-Path $tpz)) { return $false }
    try {
        $zip = [System.IO.Compression.ZipFile]::OpenRead($tpz)
        $zip.Dispose()
        return $true
    } catch {
        return $false
    }
}

function Get-ArchiveBytes {
    if (Test-Path $tpz) { return (Get-Item $tpz).Length }
    return 0
}

function Show-Status {
    if (Test-Path $marker) { Write-Host 'TEMPLATE_STATUS=PRESENT' } else { Write-Host 'TEMPLATE_STATUS=MISSING' }
    Write-Host ('archive bytes=' + (Get-ArchiveBytes))
    if (Test-ArchiveUsable) { Write-Host 'archive ZIP=USABLE' } else { Write-Host 'archive ZIP=TRUNCATED' }
    $curl = Get-Process -Name 'curl' -ErrorAction SilentlyContinue
    if ($curl) { Write-Host ('curl running=' + $curl.Count) } else { Write-Host 'curl running=0' }
}

function Extract-Templates {
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $zip = [System.IO.Compression.ZipFile]::OpenRead($tpz)
    $count = 0
    try {
        foreach ($entry in $zip.Entries) {
            if ($entry.FullName.EndsWith('/')) { continue }
            if (-not $entry.FullName.StartsWith('templates/')) { continue }
            $rel = $entry.FullName.Substring(('templates/').Length)
            $target = Join-Path $dir $rel
            $parent = Split-Path -Parent $target
            if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $target, $true)
            $count++
        }
    } finally {
        $zip.Dispose()
    }
    Write-Host ('EXTRACTED ' + $count + ' files into ' + $dir)
}

if ($Status) {
    Show-Status
    exit 0
}

if (Test-Path $marker) {
    Write-Host 'already installed'
    Show-Status
    exit 0
}

New-Item -ItemType Directory -Force -Path $tmp | Out-Null

# Resume (or start) the transfer unless the archive is already a valid ZIP.
if (Test-ArchiveUsable) {
    Write-Host 'archive already usable, skipping download'
} else {
    $stale = Get-Process -Name 'curl' -ErrorAction SilentlyContinue
    if ($stale) { $stale | Stop-Process -Force; Start-Sleep -Seconds 2 }

    Write-Host ('resuming from ' + (Get-ArchiveBytes) + ' bytes')
    $arguments = @(
        '-L', '--fail', '--connect-timeout', '45',
        '--retry', '20', '--retry-delay', '5', '--retry-all-errors',
        '-C', '-', '-o', $tpz, $url
    )
    $proc = Start-Process -FilePath 'curl.exe' -ArgumentList $arguments -NoNewWindow -PassThru `
        -RedirectStandardOutput (Join-Path $tmp 'curl.out') `
        -RedirectStandardError (Join-Path $tmp 'curl.err')
    Write-Host ('curl pid=' + $proc.Id)

    # Wait for curl itself to finish. Never infer completion from a byte count.
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $lastBytes = Get-ArchiveBytes
    while ($true) {
        Start-Sleep -Seconds 10
        $bytes = Get-ArchiveBytes
        $rateKb = [int](($bytes - $lastBytes) / 10.0 / 1KB)
        $lastBytes = $bytes
        Write-Host ('... ' + [int]$sw.Elapsed.TotalSeconds + 's / ' + $TimeoutSeconds + 's  ' +
            [int]($bytes / 1MB) + ' MB  ' + $rateKb + ' KB/s')
        if ($proc.HasExited) { break }
        if ($sw.Elapsed.TotalSeconds -gt $TimeoutSeconds) {
            Write-Host 'WAIT TIMEOUT, leaving curl running'
            Show-Status
            exit 3
        }
    }
    Write-Host ('curl exit=' + $proc.ExitCode)
}

if (-not (Test-ArchiveUsable)) {
    Write-Host 'FAIL: archive still not a usable ZIP'
    Show-Status
    exit 4
}

Extract-Templates
Show-Status
