# KAT bootstrap peers / peer discovery / height-lag display (KAT-2026-067).
# Dot-sourced by kat-app.ps1's poller and start-all.ps1's seed dial.
# Display + dial-list only: no keys, no RPC exposure, no consensus change.
#
# Honest topology (Ivan's "connections 1, is this decentralized?" case):
#  - The ONLY public P2P bootstrap peer today is the AWS anchor seed,
#    by IP and by hostname (same node, two dial forms). That is a
#    single-anchor bootstrap, NOT yet a decentralized peer mesh.
#  - Gateway1/2/3 are HTTP(S) read gateways (Cloudflare tunnels for
#    the RAK Pis). An HTTP tunnel does NOT create a P2P peer and must
#    never be listed as one. The RAK nodes sit on a home LAN behind
#    NAT with no public P2P address, so they are not bootstrap peers.
#  - No home/LAN IP is ever published or dialed from this list, and
#    RPC (19332) stays 127.0.0.1-only; bootstrap is outbound P2P
#    (19333) only. Inbound peers appear only if the user forwards
#    19333 themselves - the app never asks for RPC exposure.
#  - Peer discovery beyond the anchor (addr relay / dnsseed) is
#    labeled VERIFIED only when getpeerinfo actually shows a non-seed
#    outbound peer; until then it is labeled NOT YET VERIFIED.
# Testnet only - coins have NO value, mainnet untouched.

$script:KatBootstrapPeers = @(
  @{ Target = '3.143.3.104:19333'; Kind = 'aws-anchor-ip'
     Label = 'AWS anchor seed (public P2P, outbound dial only)' },
  @{ Target = 'testnet-seed.8ie8ieengine.xyz:19333'; Kind = 'aws-anchor-hostname'
     Label = 'AWS anchor seed hostname (same node as the IP form)' }
)
$script:KatHeightLagWarn = 5     # blocks behind gateway => warn
$script:KatHeightLagSevere = 50  # blocks behind => stale-sync warning
$script:KatPeerListCap = 6

# Safety gate for any bootstrap entry: public host, P2P port only,
# never private/LAN/loopback, never the RPC port. A future second
# public seed must pass this before it can be dialed or shipped.
function Test-KatBootstrapPeerSafe([string]$Target) {
  if ($Target -notmatch '^([A-Za-z0-9.-]+):(\d+)$') { return $false }
  $hostName = $Matches[1]; $port = [int]$Matches[2]
  if ($port -ne 19333) { return $false }            # P2P only, never RPC 19332
  if ($hostName -match '^(localhost|.*\.local|.*\.lan|.*\.home)$') { return $false }
  if ($hostName -match '^(\d+)\.(\d+)\.(\d+)\.(\d+)$') {
    $a = [int]$Matches[1]; $b = [int]$Matches[2]
    if ($a -eq 10 -or $a -eq 127 -or $a -eq 0) { return $false }
    if ($a -eq 192 -and $b -eq 168) { return $false }
    if ($a -eq 172 -and $b -ge 16 -and $b -le 31) { return $false }
    if ($a -eq 169 -and $b -eq 254) { return $false }
  }
  return $true
}

function Get-KatBootstrapTargets {
  $out = @()
  foreach ($p in $script:KatBootstrapPeers) {
    if (Test-KatBootstrapPeerSafe $p.Target) { $out += $p.Target }
  }
  return $out
}

# addnode lines for kat.conf [test] - must match package\node\kat.conf.
function Get-KatBootstrapConfLines {
  return @(Get-KatBootstrapTargets | ForEach-Object { "addnode=$_" })
}

function Test-KatSeedAddr([string]$Addr) {
  return ($Addr -match '^3\.143\.3\.104:' -or $Addr -match 'testnet-seed\.8ie8ieengine\.xyz')
}

# Pure: normalize getpeerinfo into rows + discovery facts.
# connection_type (Bitcoin Core): manual (addnode), outbound-full-relay
# / block-relay-only / addr-fetch (discovered), inbound.
function ConvertTo-KatPeerListView($PeerInfo) {
  if ($null -eq $PeerInfo) {
    return @{ Known = $false; Rows = @(); Inbound = $null; Outbound = $null
              SeedConnected = $false; DiscoveredOutbound = 0; ManualOutbound = 0 }
  }
  $rows = @(); $inbound = 0; $seed = $false; $discovered = 0; $manual = 0
  foreach ($peer in @($PeerInfo)) {
    $addr = [string]$peer.addr
    $isIn = [bool]$peer.inbound
    $type = if ($peer.connection_type) { [string]$peer.connection_type }
            elseif ($isIn) { 'inbound' } else { 'outbound' }
    $isSeed = Test-KatSeedAddr $addr
    if ($isIn) { $inbound++ }
    else {
      if ($isSeed -or $type -eq 'manual') { $manual++ } else { $discovered++ }
    }
    if ($isSeed) { $seed = $true }
    $rows += @{ Addr = $addr; Inbound = $isIn; Type = $type; IsSeed = $isSeed
                Subver = if ($peer.subver) { [string]$peer.subver } else { $null }
                SyncedHeight = if ($null -ne $peer.synced_blocks) { [long]$peer.synced_blocks } else { $null }
                StartingHeight = if ($null -ne $peer.startingheight) { [long]$peer.startingheight } else { $null } }
  }
  return @{ Known = $true; Rows = $rows; Inbound = $inbound
            Outbound = ($rows.Count - $inbound); SeedConnected = $seed
            DiscoveredOutbound = $discovered; ManualOutbound = $manual }
}

function Format-KatPeerList($View) {
  if (-not $View -or -not $View.Known) { return 'Peer list unknown - getpeerinfo did not answer' }
  if ($View.Rows.Count -eq 0) {
    return 'Peers: none connected - dialing AWS anchor seed outbound (bootstrap: single public anchor; gateways/RAK tunnels are HTTP, not P2P peers)'
  }
  $bits = @()
  foreach ($r in @($View.Rows | Select-Object -First $script:KatPeerListCap)) {
    $dir = if ($r.Inbound) { 'IN' } else { 'OUT' }
    $tag = if ($r.IsSeed) { 'seed-anchor' } elseif ($r.Inbound) { 'inbound' } else { 'discovered' }
    $h = if ($null -ne $r.SyncedHeight -and $r.SyncedHeight -ge 0) { " synced h$($r.SyncedHeight)" }
         elseif ($null -ne $r.StartingHeight) { " starting h$($r.StartingHeight)" } else { '' }
    $bits += "$dir $($r.Addr)$h [$tag/$($r.Type)]"
  }
  if ($View.Rows.Count -gt $script:KatPeerListCap) {
    $bits += "+$($View.Rows.Count - $script:KatPeerListCap) more peers"
  }
  return ('Peers: ' + ($bits -join '; '))
}

# Discovery / decentralization label - verified only from peerinfo facts.
function Format-KatDiscoveryLabel($View) {
  if (-not $View -or -not $View.Known) {
    return 'Peer discovery unknown - getpeerinfo did not answer'
  }
  $parts = @()
  if ($View.DiscoveredOutbound -gt 0) {
    $parts += "addr-relay/dnsseed discovery VERIFIED ($($View.DiscoveredOutbound) non-seed outbound peer(s) from getpeerinfo)"
  } else {
    $parts += 'addr-relay discovery NOT YET VERIFIED (only seed/manual outbound so far - single-anchor bootstrap, not a decentralized mesh yet)'
  }
  if ($View.Inbound -gt 0) {
    $parts += "inbound reachable VERIFIED ($($View.Inbound) inbound peer(s))"
  } else {
    $parts += 'inbound not verified (0 inbound - normal behind NAT/no 19333 forward; outbound sync still works, RPC stays local)'
  }
  $parts += 'gateway1/2/3 + RAK tunnels are HTTP read gateways, not P2P peers'
  return ($parts -join ' | ')
}

# Height lag vs the gateway cross-check. Unknown gateway = unknown lag,
# never "in sync". Lag is a warning label only; it stops nothing.
function Format-KatHeightLag($LocalHeight, $GatewayHeight, $GatewayAgeSec) {
  if ($null -eq $LocalHeight) {
    return @{ Lag = $null; Level = 'unknown'
              Text = 'Height lag unknown - local height unavailable' }
  }
  if ($null -eq $GatewayHeight) {
    return @{ Lag = $null; Level = 'unknown'
              Text = "Height lag unknown - gateway cross-check unavailable (local h$LocalHeight; not claimed in sync)" }
  }
  $lag = [long]$GatewayHeight - [long]$LocalHeight
  $age = if ($null -ne $GatewayAgeSec) { ", gateway checked $($GatewayAgeSec)s ago" } else { '' }
  if ($lag -gt $script:KatHeightLagSevere) {
    return @{ Lag = $lag; Level = 'severe'
              Text = "STALE SYNC WARNING - local h$LocalHeight is $lag blocks behind gateway h$GatewayHeight$age. Mining/faucet balances at h$LocalHeight are stale; keep the node running with the seed peer connected until height catches up (Connect Seed Now if peers stay 1/stuck)." }
  }
  if ($lag -gt $script:KatHeightLagWarn) {
    return @{ Lag = $lag; Level = 'warn'
              Text = "HEIGHT LAG - local h$LocalHeight is $lag blocks behind gateway h$GatewayHeight$age; syncing or stuck - watch peers/headers." }
  }
  if ($lag -lt -$script:KatHeightLagWarn) {
    return @{ Lag = $lag; Level = 'warn'
              Text = "HEIGHT AHEAD - local h$LocalHeight is $(-$lag) blocks ahead of gateway h$GatewayHeight$age (gateway may be lagging; local chain is yours)." }
  }
  return @{ Lag = $lag; Level = 'ok'
            Text = "Height in step with gateway (local h$LocalHeight, gateway h$GatewayHeight, lag $lag$age)." }
}
