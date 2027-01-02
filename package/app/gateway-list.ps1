# KAT gateway list - display-only cross-check (2026-12-29).
# Dot-sourced by kat-app.ps1's background poller. Reads /status (and
# /witness on the RAK gateways) from the three KAT testnet gateways
# and formats height/peers/indexer lag/source plus a disagreement
# warning, mirroring the portal gateway-failover module
# (KAT-Five-Guardians PR #2, commit 221107ca). Display only: it never
# changes the seed, the local gateway, mining, or broadcast, and it
# holds no keys. Primary (AWS) is unsigned; gateway2/3 are RAK Pi
# witnesses with pinned Ed25519 pubkeys and DEGRADED PARITY indexers
# (441 vs 944 inscriptions at last check) - labeled, never complete.
# Windows PowerShell 5.1 has no Ed25519 verifier, so a RAK witness is
# checked for chain/genesis/gateway-name/pinned-pubkey/expiry and
# labeled UNVERIFIED (signature not checked in this app) - never
# faked as VERIFIED. Testnet only - mainnet not live.
# 1 KAT = 100,000,000 Katoshi (display unit only).

$script:KatGatewayGenesis = '00000000099973128de7aa365e79c0ef1493fd8f1e7ece02b0d7e3ed18f4d878'
$script:KatGateways = @(
  @{ Id = 'gateway1'; Label = 'Gateway 1 AWS (primary, unsigned)'
     Base = 'https://gateway.8ie8ieengine.xyz'; Primary = $true; Pubkey = $null },
  @{ Id = 'gateway2'; Label = 'Gateway 2 RAK Pi (witness, degraded parity)'
     Base = 'https://gateway2.8ie8ieengine.xyz'; Primary = $false
     Pubkey = 'de61b69009e0e3f63ff15b90df22b7123809be73f6abbbaa4560f1370a4d8433' },
  @{ Id = 'gateway3'; Label = 'Gateway 3 RAK Pi (witness, degraded parity)'
     Base = 'https://gateway3.8ie8ieengine.xyz'; Primary = $false
     Pubkey = '2892389f35abb4155dd6484aef5769717d84e735661a14166df53c9520164992' }
)

function Get-KatGatewayJson([string]$Url) {
  $req = [System.Net.HttpWebRequest]::Create($Url)
  $req.Timeout = 3000; $req.ReadWriteTimeout = 3000
  $req.Accept = 'application/json'
  $resp = $req.GetResponse()
  try {
    $reader = New-Object System.IO.StreamReader($resp.GetResponseStream())
    try { return ($reader.ReadToEnd() | ConvertFrom-Json) }
    finally { $reader.Close() }
  } finally { $resp.Close() }
}

# Pure: witness identity checks. Returns 'UNVERIFIED' or 'INVALID: reason'.
function Test-KatWitness($Gateway, $W, [long]$NowSec) {
  if (-not $W) { return 'INVALID: no witness' }
  if ([string]$W.chain -ne 'test') { return 'INVALID: chain not test' }
  if ([string]$W.genesisHash -ne $script:KatGatewayGenesis) { return 'INVALID: genesis mismatch' }
  if ([string]$W.gateway -ne $Gateway.Id) { return 'INVALID: gateway name mismatch' }
  if (-not $Gateway.Pubkey -or [string]$W.pubkey -ne $Gateway.Pubkey) { return 'INVALID: pubkey not pinned' }
  if (-not $W.sig) { return 'INVALID: unsigned witness' }
  if ($null -ne $W.expiresAt -and [long]$W.expiresAt -lt $NowSec) { return 'INVALID: witness expired' }
  return 'UNVERIFIED'
}

# Pure: normalize one /status body into a probe hashtable.
function ConvertTo-KatGatewayProbe($Gateway, $Status) {
  $height = if ($null -ne $Status.height) { [long]$Status.height }
            elseif ($null -ne $Status.blocks) { [long]$Status.blocks } else { $null }
  $indexerHeight = if ($null -ne $Status.indexerHeight) { [long]$Status.indexerHeight } else { $null }
  $lag = if ($null -ne $Status.indexerLag) { [long]$Status.indexerLag }
         elseif ($null -ne $indexerHeight -and $null -ne $height) { $height - $indexerHeight }
         else { $null }
  $peers = if ($null -ne $Status.peers) { [long]$Status.peers }
           elseif ($null -ne $Status.connectionCount) { [long]$Status.connectionCount } else { $null }
  $source = if ($Gateway.Primary) { 'gateway1 (primary, unsigned)' }
            else { "$($Gateway.Id) - DEGRADED PARITY (partial indexer, not complete)" }
  return @{
    Id = $Gateway.Id; Label = $Gateway.Label; Primary = [bool]$Gateway.Primary
    Ok = $true; Chain = [string]$Status.chain; Height = $height
    BestHash = [string]$Status.bestHash; Peers = $peers; IndexerLag = $lag
    Witness = if ($Gateway.Primary) { 'NONE' } else { 'UNVERIFIED' }
    Source = $source; Error = $null
  }
}

function Get-KatGatewayProbe($Gateway, [scriptblock]$Fetch) {
  if (-not $Fetch) { $Fetch = { param($u) Get-KatGatewayJson $u } }
  try {
    $probe = ConvertTo-KatGatewayProbe $Gateway (& $Fetch "$($Gateway.Base)/status")
  } catch {
    return @{ Id = $Gateway.Id; Label = $Gateway.Label; Primary = [bool]$Gateway.Primary
              Ok = $false; Error = $_.Exception.Message; Source = "$($Gateway.Id) unreachable" }
  }
  if ($probe.Chain -ne 'test') {
    $probe.Ok = $false; $probe.Error = 'chain not test'; return $probe
  }
  if ($Gateway.Pubkey) {
    try {
      $w = & $Fetch "$($Gateway.Base)/witness"
      $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
      $verdict = Test-KatWitness $Gateway $w $now
      if ($verdict -like 'INVALID:*') {
        $probe.Ok = $false; $probe.Error = "witness $($verdict.Substring(9))"
      } else { $probe.Witness = $verdict }
    } catch { $probe.Witness = 'UNVERIFIED' }
  }
  return $probe
}

# Pure: cross-check probes -> @{ State; Warning; Summary; Text }
function Format-KatGatewayList($Probes) {
  $good = @($Probes | Where-Object { $_.Ok })
  $primary = @($Probes | Where-Object { $_.Primary })[0]
  $state = 'down'; $warning = 'ALL GATEWAYS UNREACHABLE - showing no live chain data'
  $summary = $null
  if ($good.Count -gt 0) {
    $heights = @($good | Where-Object { $null -ne $_.Height } | ForEach-Object { [long]$_.Height })
    $gap = if ($heights.Count -gt 0) {
      ($heights | Measure-Object -Maximum).Maximum - ($heights | Measure-Object -Minimum).Minimum
    } else { 0 }
    $conflict = $false
    foreach ($a in $good) { foreach ($b in $good) {
      if ($null -ne $a.Height -and $a.Height -eq $b.Height -and
          $a.BestHash -and $b.BestHash -and $a.BestHash -ne $b.BestHash) { $conflict = $true }
    } }
    $secondaries = @($good | Where-Object { -not $_.Primary })
    if ($conflict -or $gap -gt 5) {
      $state = 'disagree'
      $why = if ($conflict) { 'different best hash at the same height' }
             else { "height gap $gap > 5" }
      $warning = "GATEWAYS DISAGREE - $why. Treat displayed data as unverified."
    } elseif (-not $primary -or -not $primary.Ok) {
      $state = 'primary-down'
      $warning = 'PRIMARY GATEWAY DOWN - list is a read-only cross-check from RAK witnesses (DEGRADED PARITY). Seed/local gateway unchanged.'
    } elseif ($secondaries.Count -eq 0) {
      $state = 'single-source'
      $warning = 'SINGLE GATEWAY - not cross-checked; no RAK witness answered.'
    } else {
      $state = 'agree'; $warning = $null
      $summary = "$($good.Count) gateways agree at height $($primary.Height) (witness signature UNVERIFIED in this app)"
    }
  }
  $lines = @('Gateways (testnet only - mainnet not live):')
  foreach ($p in $Probes) {
    if (-not $p.Ok) {
      $lines += "  $($p.Label): UNREACHABLE ($($p.Error))"
    } else {
      $h = if ($null -ne $p.Height) { $p.Height } else { '-' }
      $pe = if ($null -ne $p.Peers) { $p.Peers } else { '-' }
      $lag = if ($null -ne $p.IndexerLag) { $p.IndexerLag } else { '-' }
      $wit = if ($p.Primary) { 'unsigned' } else { "witness $($p.Witness)" }
      $lines += "  $($p.Label): height $h - peers $pe - indexer lag $lag - $wit - source $($p.Source)"
    }
  }
  if ($warning) { $lines += $warning } else { $lines += $summary }
  return @{ State = $state; Warning = $warning; Summary = $summary
            Text = ($lines -join "`r`n") }
}

function Get-KatGatewayListText([scriptblock]$Fetch) {
  $probes = @($script:KatGateways | ForEach-Object { Get-KatGatewayProbe $_ $Fetch })
  return (Format-KatGatewayList $probes)
}
