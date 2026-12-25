# Make a kat-bootstrap-v1 snapshot from a STOPPED KAT testnet node.
# See bootstrap\README-BOOTSTRAP.txt. No wallets/keys are copied.
param([Parameter(Mandatory=$true)][string]$Datadir,
      [Parameter(Mandatory=$true)][int]$Height,
      [Parameter(Mandatory=$true)][string]$BestHash,
      [Parameter(Mandatory=$true)][string]$GenesisHash,
      [string]$OutZip = "kat-bootstrap-$Height.zip",
      [string]$Source = 'aws-anchor')
$ErrorActionPreference = 'Stop'
if (@(Get-Process katd,bitcoind -ErrorAction SilentlyContinue).Count -gt 0) {
  throw 'katd/bitcoind is running. Stop the node cleanly first (kat-cli -chain=test stop) so chainstate is consistent.'
}
$stage = Join-Path ([System.IO.Path]::GetTempPath()) "kat-bootstrap-$Height-$([guid]::NewGuid().ToString('N'))"
try {
  foreach ($rel in @('testnet3\blocks','testnet3\chainstate')) {
    $src = Join-Path $Datadir $rel
    if (-not (Test-Path $src)) { throw "Missing $src - is -Datadir the folder containing testnet3?" }
    $dst = Join-Path $stage $rel
    New-Item -ItemType Directory -Path (Split-Path $dst -Parent) -Force | Out-Null
    Copy-Item $src $dst -Recurse -Force
  }
  # LevelDB lock/log artefacts do not travel.
  Remove-Item (Join-Path $stage 'testnet3\chainstate\LOCK') -Force -ErrorAction SilentlyContinue
  $files = @()
  Get-ChildItem -LiteralPath $stage -Recurse -File | ForEach-Object {
    $rel = $_.FullName.Substring($stage.Length + 1) -replace '\\','/'
    $files += [ordered]@{ path = $rel
      sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLower()
      bytes = [long]$_.Length }
  }
  $manifest = [ordered]@{
    format = 'kat-bootstrap-v1'; chain = 'test'
    genesisHash = $GenesisHash; height = $Height; bestHash = $BestHash
    createdUtc = (Get-Date).ToUniversalTime().ToString('o')
    source = $Source; files = $files }
  $manifest | ConvertTo-Json -Depth 5 |
    Set-Content -LiteralPath (Join-Path $stage 'manifest.json') -Encoding UTF8
  if (Test-Path $OutZip) { Remove-Item $OutZip -Force }
  Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $OutZip
  $zipHash = (Get-FileHash -LiteralPath $OutZip -Algorithm SHA256).Hash.ToLower()
  Write-Host "Snapshot: $OutZip height=$Height files=$($files.Count)"
  Write-Host "SHA256: $zipHash"
  Write-Host 'Send the zip + this SHA256 to the user. Restart the anchor node now.'
} finally {
  Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
}
