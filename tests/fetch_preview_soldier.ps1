$ErrorActionPreference = 'Stop'
$destination = Join-Path $PSScriptRoot '../assets/models/preview_soldier'
New-Item -ItemType Directory -Force $destination | Out-Null
$metadata = Invoke-RestMethod -TimeoutSec 25 'https://api.github.com/repos/mrdoob/three.js/contents/examples/models/gltf/Soldier.glb'
$blob = Invoke-RestMethod -TimeoutSec 60 ('https://api.github.com/repos/mrdoob/three.js/git/blobs/' + $metadata.sha)
$bytes = [Convert]::FromBase64String($blob.content)
if ($bytes.Length -ne $metadata.size) { throw 'Incomplete download' }
[IO.File]::WriteAllBytes((Join-Path $destination 'Soldier.glb'), $bytes)
Write-Output ('Downloaded upstream Git blob ' + $metadata.sha + ', bytes ' + $bytes.Length)
