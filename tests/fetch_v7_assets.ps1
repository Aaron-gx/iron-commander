$ErrorActionPreference = 'Stop'
$destination = Join-Path $PSScriptRoot '../assets/textures/battlefield'
$files = Invoke-RestMethod 'https://api.polyhaven.com/files/tree_small_02'
foreach ($entry in @(@('leaves_diff','jpg'),@('leaves_alpha','png'),@('leaves_nor_gl','jpg'))) {
    $asset = $files.($entry[0]).'1k'.($entry[1])
    $path = Join-Path $destination ('tree_' + $entry[0] + '.' + $entry[1])
    if (!(Test-Path $path)) { Invoke-WebRequest $asset.url -OutFile $path }
    if ((Get-FileHash $path -Algorithm MD5).Hash.ToLowerInvariant() -ne $asset.md5) { throw "Checksum mismatch: $path" }
    Write-Output "Verified $path"
}
