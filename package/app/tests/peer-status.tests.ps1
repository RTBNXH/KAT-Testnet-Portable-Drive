# Offline tests for app\peer-status.ps1 - fixture peerinfo, no network.
# Run on Windows:  powershell -File package\app\tests\peer-status.tests.ps1
# Regression for KAT-2026-067: desktop peers/connections 1 at h~4227
# (gateway ~h4740), single-gateway/decentralization concern.
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'peer-status.ps1')
$script:n = 0
function Assert([string]$Name, [bool]$Cond) {
  if (-not $Cond) { throw "FAIL: $Name" }
  $script:n++; Write-Host "ok $Name"
}

# --- bootstrap list safety: public anchor only, no home IP, no RPC ---
$targets = @(Get-KatBootstrapTargets)
Assert 'bootstrap: exactly the AWS anchor IP + hostname' (
  $targets.Count -eq 2 -and $targets -contains '3.143.3.104:19333' -and
  $targets -contains 'testnet-seed.8ie8ieengine.xyz:19333')
Assert 'bootstrap: LAN/home/RPC/loopback entries rejected' (
  -not (Test-KatBootstrapPeerSafe '192.168.1.160:19333') -and
  -not (Test-KatBootstrapPeerSafe '10.0.0.5:19333') -and
  -not (Test-KatBootstrapPeerSafe '172.16.0.9:19333') -and
  -not (Test-KatBootstrapPeerSafe '127.0.0.1:19333') -and
  -not (Test-KatBootstrapPeerSafe '3.143.3.104:19332') -and
  -not (Test-KatBootstrapPeerSafe 'gateway.8ie8ieengine.xyz:443') -and
  -not (Test-KatBootstrapPeerSafe 'my-pc.local:19333'))
Assert 'bootstrap: a future public P2P seed would pass' (Test-KatBootstrapPeerSafe '203.0.113.9:19333')
$confPath = Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'node\kat.conf'
if (Test-Path $confPath) {
  $conf = Get-Content $confPath -Raw
  foreach ($line in @(Get-KatBootstrapConfLines)) {
    Assert "kat.conf carries $line" ($conf -match [regex]::Escape($line))
  }
  Assert 'kat.conf: RPC stays loopback, no home/LAN addnode' (
    $conf -match 'rpcbind=127\.0\.0\.1' -and $conf -match 'rpcallowip=127\.0\.0\.1' -and
    $conf -notmatch 'addnode=(192\.168\.|10\.|172\.(1[6-9]|2\d|3[01])\.|127\.)' -and
    $conf -notmatch 'addnode=[^ \r\n]*:19332')
}

# --- Ivan case: 1 outbound seed peer, h4227 vs gateway h4740 ---
$one = '[{"id":0,"addr":"3.143.3.104:19333","inbound":false,"connection_type":"manual","subver":"/Satoshi:29.0.0/","startingheight":4740,"synced_blocks":4227}]' | ConvertFrom-Json
$v1 = ConvertTo-KatPeerListView $one
Assert 'one peer: seed connected, 0 in / 1 out, none discovered' (
  $v1.SeedConnected -and $v1.Inbound -eq 0 -and $v1.Outbound -eq 1 -and $v1.DiscoveredOutbound -eq 0)
Assert 'peer list UI: OUT seed-anchor with heights' (
  (Format-KatPeerList $v1) -match 'OUT 3\.143\.3\.104:19333 synced h4227 \[seed-anchor/manual\]')
$d1 = Format-KatDiscoveryLabel $v1
Assert 'discovery: NOT YET VERIFIED + single-anchor honesty' (
  $d1 -match 'NOT YET VERIFIED' -and $d1 -match 'not a decentralized mesh yet')
Assert 'discovery: inbound not verified, NAT-normal, RPC local' (
  $d1 -match 'inbound not verified' -and $d1 -match 'RPC stays local')
Assert 'discovery: gateways/tunnels are not P2P peers' ($d1 -match 'HTTP read gateways, not P2P peers')
$lag = Format-KatHeightLag 4227 4740 20
Assert 'lag: 4227 vs 4740 = severe stale-sync warning (513)' (
  $lag.Level -eq 'severe' -and $lag.Lag -eq 513 -and $lag.Text -match 'STALE SYNC WARNING' -and $lag.Text -match '513 blocks behind')

# --- discovered + inbound peers: verification flips only on facts ---
$mesh = @'
[{"addr":"3.143.3.104:19333","inbound":false,"connection_type":"manual","synced_blocks":4740},
 {"addr":"203.0.113.9:19333","inbound":false,"connection_type":"outbound-full-relay","synced_blocks":4740},
 {"addr":"198.51.100.4:51234","inbound":true,"connection_type":"inbound","synced_blocks":4739}]
'@ | ConvertFrom-Json
$v2 = ConvertTo-KatPeerListView $mesh
Assert 'mesh: 1 discovered outbound, 1 inbound' ($v2.DiscoveredOutbound -eq 1 -and $v2.Inbound -eq 1 -and $v2.Outbound -eq 2)
Assert 'peer list UI: IN/OUT + discovered tag' (
  (Format-KatPeerList $v2) -match 'OUT 203\.0\.113\.9:19333.*\[discovered/outbound-full-relay\]' -and
  (Format-KatPeerList $v2) -match 'IN 198\.51\.100\.4:51234.*\[inbound/inbound\]')
$d2 = Format-KatDiscoveryLabel $v2
Assert 'discovery: addr-relay + inbound VERIFIED from peerinfo' (
  $d2 -match 'addr-relay/dnsseed discovery VERIFIED' -and $d2 -match 'inbound reachable VERIFIED')

# --- empty / unknown / lag edges ---
$v0 = ConvertTo-KatPeerListView @()
Assert 'no peers: dialing seed, tunnels-not-peers note' (
  (Format-KatPeerList $v0) -match 'none connected.*AWS anchor' -and
  (Format-KatPeerList $v0) -match 'not P2P peers')
$vU = ConvertTo-KatPeerListView $null
Assert 'unknown peerinfo labeled unknown' ((Format-KatPeerList $vU) -match 'unknown' -and (Format-KatDiscoveryLabel $vU) -match 'unknown')
Assert 'lag ok within threshold' ((Format-KatHeightLag 4739 4740 5).Level -eq 'ok')
Assert 'lag warn over threshold' ((Format-KatHeightLag 4730 4740 5).Level -eq 'warn')
Assert 'lag unknown gateway never claims in sync' (
  (Format-KatHeightLag 4227 $null $null).Level -eq 'unknown' -and
  (Format-KatHeightLag 4227 $null $null).Text -match 'not claimed in sync')
Assert 'lag ahead labeled gateway-may-lag' ((Format-KatHeightLag 4750 4740 5).Text -match 'HEIGHT AHEAD')

Write-Host "ALL $script:n peer-status tests passed"
