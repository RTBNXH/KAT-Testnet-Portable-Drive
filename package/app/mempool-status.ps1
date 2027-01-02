# KAT mempool / connections / miner-hashrate display (KAT-2026-066).
# Dot-sourced by kat-app.ps1's background poller. Pure formatting over
# LOCAL node RPC results (getmempoolinfo + getrawmempool verbose,
# getconnectioncount + getpeerinfo) plus a labeled gateway cross-check.
# Display only: no keys, no broadcast, no consensus/mining change.
# Rules that fix "mempool 0.0 KB / connections 1 / miner 0.0 H/s forever":
#  - unknown is shown as unknown, never as 0. A real empty mempool is
#    "0 tx - 0.0 KB" only when local RPC actually answered size=0.
#  - a last-known value whose refresh failed is labeled stale + age.
#  - connections total (getconnectioncount) is cross-checked against
#    getpeerinfo inbound/outbound; any mismatch is said out loud.
#  - miner hashrate names its source (miner log) and its age; a stale
#    or missing log is unknown/measuring, never a frozen 0.0 H/s.
#  - the gateway count is a remote cross-check only; it never replaces
#    the local count (mempools differ by propagation/policy).
# Testnet only. 1 KAT = 100,000,000 Katoshi (display unit only).

$script:KatMempoolStaleSec = 15   # poller ticks every ~4s; >3 missed = stale
$script:KatMempoolListCap  = 20   # tx rows kept for display
$script:KatMinerLogStaleSec = 30  # miner writes a log line every ~5s

function Get-KatProp($Obj, [string]$Name) {
  if ($null -eq $Obj) { return $null }
  if ($Obj -is [hashtable]) {
    if ($Obj.ContainsKey($Name)) { return $Obj[$Name] }
    return $null
  }
  $p = $Obj.PSObject.Properties[$Name]
  if ($p) { return $p.Value }
  return $null
}

function Format-KatHash([double]$h) {
  if ($h -ge 1000000) { return ('{0:N2} MH/s' -f ($h / 1000000)) }
  if ($h -ge 1000) { return ('{0:N2} KH/s' -f ($h / 1000)) }
  return ('{0:N1} H/s' -f $h)
}

# Pure: normalize getmempoolinfo + getrawmempool(true) into a view.
# $Info $null (RPC failed) => Known=$false. $Raw may be $null when the
# verbose list was skipped/failed; count+bytes still stand on their own.
function ConvertTo-KatMempoolView($Info, $Raw, [long]$FetchedAtSec) {
  if ($null -eq $Info -or $null -eq (Get-KatProp $Info 'size')) {
    return @{ Known = $false; Count = $null; Bytes = $null; Txs = @()
              ListKnown = $false; Truncated = $false; Discrepancy = $null
              FetchedAtSec = $FetchedAtSec
              Source = 'local RPC getmempoolinfo (no answer)' }
  }
  $count = [long](Get-KatProp $Info 'size')
  $bytes = [double](Get-KatProp $Info 'bytes')
  $txs = @(); $listKnown = $false; $discrepancy = $null
  if ($null -ne $Raw) {
    $listKnown = $true
    $rows = @()
    foreach ($prop in $Raw.PSObject.Properties) {
      $e = $prop.Value
      $feeKat = $null
      $fees = Get-KatProp $e 'fees'
      if ($null -ne $fees -and $null -ne (Get-KatProp $fees 'base')) {
        $feeKat = [double](Get-KatProp $fees 'base')
      }
      $rows += @{ Txid = [string]$prop.Name
                  Vsize = if ($null -ne (Get-KatProp $e 'vsize')) { [long](Get-KatProp $e 'vsize') } else { $null }
                  FeeKatoshi = if ($null -ne $feeKat) { [long][Math]::Round($feeKat * 100000000) } else { $null }
                  Time = if ($null -ne (Get-KatProp $e 'time')) { [long](Get-KatProp $e 'time') } else { $null } }
    }
    if ($rows.Count -ne $count) {
      $discrepancy = "getmempoolinfo size $count vs getrawmempool $($rows.Count) tx (changed between calls?)"
    }
    $txs = @($rows | Sort-Object { if ($null -ne $_.Time) { $_.Time } else { 0 } } -Descending |
             Select-Object -First $script:KatMempoolListCap)
  }
  return @{ Known = $true; Count = $count; Bytes = $bytes; Txs = $txs
            ListKnown = $listKnown
            Truncated = ($count -gt $txs.Count -and $listKnown)
            Discrepancy = $discrepancy; FetchedAtSec = $FetchedAtSec
            Source = 'local RPC getmempoolinfo + getrawmempool(verbose)' }
}

function Test-KatMempoolStale($View, [long]$NowSec) {
  if (-not $View -or -not $View.Known) { return $false }
  return (($NowSec - [long]$View.FetchedAtSec) -gt $script:KatMempoolStaleSec)
}

# Short stat-box text. Unknown/stale stay short; detail line explains.
function Format-KatMempoolStat($View, [long]$NowSec) {
  if (-not $View -or -not $View.Known) { return 'unknown' }
  if (Test-KatMempoolStale $View $NowSec) { return 'stale' }
  return ('{0} tx - {1:N1} KB' -f $View.Count, ([double]$View.Bytes / 1KB))
}

# Detail line: source, freshness, tx list (newest first, capped),
# discrepancy, and the labeled gateway cross-check.
function Format-KatMempoolDetail($View, [long]$NowSec, $GatewayCount, $GatewayHeight, $GatewayAgeSec) {
  $parts = @()
  if (-not $View -or -not $View.Known) {
    $parts += 'Mempool unknown - local RPC getmempoolinfo did not answer (not shown as 0)'
  } else {
    $age = [Math]::Max(0, $NowSec - [long]$View.FetchedAtSec)
    if (Test-KatMempoolStale $View $NowSec) {
      $parts += "Mempool STALE - last local RPC $($age)s ago: $($View.Count) tx, $('{0:N1}' -f ([double]$View.Bytes / 1KB)) KB (refresh failing)"
    } elseif ($View.Count -eq 0) {
      $parts += "Mempool empty - 0 tx confirmed by local RPC $($age)s ago"
    } else {
      $parts += "Mempool $($View.Count) tx, $('{0:N1}' -f ([double]$View.Bytes / 1KB)) KB - local RPC, $($age)s ago"
    }
    if ($View.Discrepancy) { $parts += "DISCREPANCY: $($View.Discrepancy)" }
    if (-not $View.ListKnown -and $View.Count -gt 0) {
      $parts += 'tx list unavailable (getrawmempool did not answer)'
    }
    foreach ($tx in @($View.Txs | Select-Object -First 5)) {
      $short = if ($tx.Txid.Length -gt 12) { $tx.Txid.Substring(0, 12) + '...' } else { $tx.Txid }
      $bits = @($short)
      if ($null -ne $tx.Vsize) { $bits += "$($tx.Vsize) vB" }
      if ($null -ne $tx.FeeKatoshi) { $bits += "$($tx.FeeKatoshi) Katoshi fee" }
      if ($null -ne $tx.Time) { $bits += "$([Math]::Max(0, $NowSec - [long]$tx.Time))s old" }
      $parts += ($bits -join ' ')
    }
    if ($View.Truncated) { $parts += "+$($View.Count - $View.Txs.Count) more tx not listed" }
  }
  if ($null -ne $GatewayCount) {
    $gw = "Gateway cross-check (remote gateway1 /status, not your node): $GatewayCount tx"
    if ($null -ne $GatewayHeight) { $gw += " at height $GatewayHeight" }
    if ($null -ne $GatewayAgeSec) { $gw += ", checked $($GatewayAgeSec)s ago" }
    if ($View -and $View.Known -and [long]$GatewayCount -ne [long]$View.Count) {
      $gw += ' - differs from local (normal: propagation/policy; local count is yours)'
    }
    $parts += $gw
  } else {
    $parts += 'Gateway cross-check unavailable (remote gateway1 /status unreachable)'
  }
  return ($parts -join ' | ')
}

# Pure: getconnectioncount vs getpeerinfo inbound/outbound.
function ConvertTo-KatPeerView($ConnCount, $PeerInfo) {
  $total = if ($null -ne $ConnCount) { [long]$ConnCount } else { $null }
  $inbound = $null; $outbound = $null; $peerRows = $null
  if ($null -ne $PeerInfo) {
    $rows = @($PeerInfo)
    $peerRows = $rows.Count
    $inbound = @($rows | Where-Object { [bool](Get-KatProp $_ 'inbound') }).Count
    $outbound = $peerRows - $inbound
  }
  $discrepancy = $null
  if ($null -ne $total -and $null -ne $peerRows -and $total -ne $peerRows) {
    $discrepancy = "getconnectioncount $total vs getpeerinfo $peerRows peers (changed between calls, or a peer is connecting/disconnecting)"
  }
  return @{ Total = $total; Inbound = $inbound; Outbound = $outbound
            PeerRows = $peerRows; Discrepancy = $discrepancy
            Source = 'local RPC getconnectioncount + getpeerinfo' }
}

function Format-KatPeerDetail($View) {
  if (-not $View -or ($null -eq $View.Total -and $null -eq $View.PeerRows)) {
    return 'Connections unknown - local RPC getconnectioncount/getpeerinfo did not answer'
  }
  $parts = @()
  if ($null -ne $View.PeerRows) {
    $parts += "Connections $($View.PeerRows) peers: $($View.Inbound) inbound + $($View.Outbound) outbound (getpeerinfo)"
  }
  if ($null -ne $View.Total) { $parts += "getconnectioncount $($View.Total)" }
  if ($View.Discrepancy) { $parts += "DISCREPANCY: $($View.Discrepancy)" }
  if ($null -ne $View.PeerRows -and $View.PeerRows -eq 1 -and $View.Outbound -eq 1) {
    $parts += '1 outbound peer is normal when only the seed is reachable - it is not your mempool/miner'
  }
  return ($parts -join ' | ')
}

# Miner hashrate with source + age. Never a frozen 0.0 H/s: off, no log
# line yet, and stale log are three different honest states. A fresh
# log line that really says 0 is shown as 0 with its source.
function Format-KatMinerHashrate([bool]$MinerOn, $Hashps, $LogAgeSec) {
  if (-not $MinerOn) {
    return @{ Text = '-'; Source = 'miner not running - no miner hashrate (network estimate is in Benchmark)' }
  }
  if ($null -eq $Hashps -or $null -eq $LogAgeSec) {
    return @{ Text = 'measuring...'
              Source = 'miner running, waiting for its first log line (source: logs\miner.log)' }
  }
  if ([int]$LogAgeSec -ge $script:KatMinerLogStaleSec) {
    return @{ Text = 'unknown'
              Source = "miner log stale ($([int]$LogAgeSec)s since last line in logs\miner.log) - hashrate unknown, not 0" }
  }
  return @{ Text = (Format-KatHash ([double]$Hashps))
            Source = "miner hashrate measured from logs\miner.log, $([int]$LogAgeSec)s ago" }
}
