# Offline tests for app\mempool-status.ps1 - fixture RPC bodies, no node.
# Run on Windows:  powershell -File package\app\tests\mempool-status.tests.ps1
# Regression for KAT-2026-066: desktop showed mempool 0.0 KB /
# connections 1 / miner 0.0 H/s while the portal showed mempool txs.
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'mempool-status.ps1')
$script:n = 0
function Assert([string]$Name, [bool]$Cond) {
  if (-not $Cond) { throw "FAIL: $Name" }
  $script:n++; Write-Host "ok $Name"
}
$NOW = 1767043200  # fixed clock; fixtures are relative to it

# --- nonempty mempool fixture (getmempoolinfo + getrawmempool verbose) ---
$info = '{"size":3,"bytes":1536,"usage":4096,"maxmempool":300000000,"mempoolminfee":0.00001,"minrelaytxfee":0.00001}' | ConvertFrom-Json
$raw = @"
{
  "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa":
    {"vsize":250,"weight":1000,"time":$($NOW - 30),"height":4739,
     "fees":{"base":0.00002500,"modified":0.00002500,"ancestor":0.00002500,"descendant":0.00002500},
     "depends":[],"spentby":[],"bip125-replaceable":false,"unbroadcast":false},
  "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb":
    {"vsize":500,"weight":2000,"time":$($NOW - 10),"height":4739,
     "fees":{"base":0.00005000,"modified":0.00005000,"ancestor":0.00005000,"descendant":0.00005000},
     "depends":[],"spentby":[],"bip125-replaceable":true,"unbroadcast":false},
  "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc":
    {"vsize":786,"weight":3144,"time":$($NOW - 90),"height":4738,
     "fees":{"base":0.00007860,"modified":0.00007860,"ancestor":0.00007860,"descendant":0.00007860},
     "depends":[],"spentby":[],"bip125-replaceable":false,"unbroadcast":false}
}
"@ | ConvertFrom-Json
$v = ConvertTo-KatMempoolView $info $raw $NOW
Assert 'nonempty: known, count 3, bytes 1536' ($v.Known -and $v.Count -eq 3 -and $v.Bytes -eq 1536)
Assert 'nonempty: stat is count + KB, never bare 0.0 KB' ((Format-KatMempoolStat $v $NOW) -eq '3 tx - 1.5 KB')
Assert 'nonempty: tx list newest first' ($v.Txs[0].Txid -match '^bbbb' -and $v.Txs[2].Txid -match '^cccc')
Assert 'nonempty: fee shown in Katoshi' ($v.Txs[0].FeeKatoshi -eq 5000)
$d = Format-KatMempoolDetail $v $NOW 5 4739 12
Assert 'detail: local source + age + tx rows' ($d -match 'local RPC' -and $d -match 'bbbbbbbbbbbb' -and $d -match '500 vB' -and $d -match '5000 Katoshi')
Assert 'detail: gateway cross-check labeled remote + differs note' ($d -match 'Gateway cross-check \(remote' -and $d -match 'differs from local')
Assert 'detail: gateway never replaces local count' ($d -match 'Mempool 3 tx')

# --- real empty mempool (live h4739 shape): 0 is shown only as confirmed ---
$empty = ConvertTo-KatMempoolView ('{"size":0,"bytes":0}' | ConvertFrom-Json) ('{}' | ConvertFrom-Json) $NOW
Assert 'empty: stat 0 tx - 0.0 KB' ((Format-KatMempoolStat $empty $NOW) -eq '0 tx - 0.0 KB')
Assert 'empty: detail says confirmed by local RPC' ((Format-KatMempoolDetail $empty $NOW 0 4739 3) -match 'empty - 0 tx confirmed by local RPC')

# --- unknown: RPC did not answer => unknown, never 0 ---
$unk = ConvertTo-KatMempoolView $null $null $NOW
Assert 'unknown: not known, stat unknown' (-not $unk.Known -and (Format-KatMempoolStat $unk $NOW) -eq 'unknown')
Assert 'unknown: detail says not shown as 0' ((Format-KatMempoolDetail $unk $NOW $null $null $null) -match 'unknown.*not shown as 0')
Assert 'unknown: gateway unavailable labeled' ((Format-KatMempoolDetail $unk $NOW $null $null $null) -match 'Gateway cross-check unavailable')

# --- stale: last-known value, refresh failing => stale + age, not frozen ---
Assert 'stale: stat stale after threshold' ((Format-KatMempoolStat $v ($NOW + 60)) -eq 'stale')
Assert 'stale: detail keeps last count with STALE + age' ((Format-KatMempoolDetail $v ($NOW + 60) $null $null $null) -match 'STALE - last local RPC 60s ago: 3 tx')
Assert 'fresh within threshold is not stale' (-not (Test-KatMempoolStale $v ($NOW + 15)))

# --- count/list discrepancy + missing list ---
$disc = ConvertTo-KatMempoolView ('{"size":4,"bytes":2048}' | ConvertFrom-Json) $raw $NOW
Assert 'discrepancy: size vs raw count said out loud' ($disc.Discrepancy -match 'size 4 vs getrawmempool 3')
$noList = ConvertTo-KatMempoolView $info $null $NOW
Assert 'no list: count stands, list unavailable labeled' ($noList.Count -eq 3 -and (Format-KatMempoolDetail $noList $NOW $null $null $null) -match 'tx list unavailable')

# --- connections: inbound/outbound + discrepancy (the "connections 1" case) ---
$peers1 = '[{"id":0,"addr":"203.0.113.7:19333","inbound":false,"startingheight":4739}]' | ConvertFrom-Json
$p1 = ConvertTo-KatPeerView 1 $peers1
Assert 'peers: 1 outbound, 0 inbound' ($p1.Total -eq 1 -and $p1.Outbound -eq 1 -and $p1.Inbound -eq 0 -and -not $p1.Discrepancy)
Assert 'peers: detail explains 1 outbound' ((Format-KatPeerDetail $p1) -match '1 inbound|0 inbound \+ 1 outbound' -and (Format-KatPeerDetail $p1) -match 'only the seed is reachable')
$peers4 = '[{"inbound":false},{"inbound":false},{"inbound":true},{"inbound":true}]' | ConvertFrom-Json
$p4 = ConvertTo-KatPeerView 3 $peers4
Assert 'peers: discrepancy getconnectioncount vs getpeerinfo' ($p4.Discrepancy -match 'getconnectioncount 3 vs getpeerinfo 4' -and $p4.Inbound -eq 2 -and $p4.Outbound -eq 2)
$pU = ConvertTo-KatPeerView $null $null
Assert 'peers: unknown labeled' ((Format-KatPeerDetail $pU) -match 'Connections unknown')

# --- miner hashrate source states (the "0.0 H/s forever" case) ---
$mOff = Format-KatMinerHashrate $false $null $null
Assert 'miner off: dash + source says not running' ($mOff.Text -eq '-' -and $mOff.Source -match 'miner not running')
$mWait = Format-KatMinerHashrate $true $null $null
Assert 'miner on, no log line: measuring, not 0.0' ($mWait.Text -eq 'measuring...' -and $mWait.Source -match 'miner\.log')
$mStale = Format-KatMinerHashrate $true 0 120
Assert 'miner stale log: unknown, not frozen 0.0 H/s' ($mStale.Text -eq 'unknown' -and $mStale.Source -match 'stale.*not 0')
$mZero = Format-KatMinerHashrate $true 0 4
Assert 'miner fresh real 0: shown with source + age' ($mZero.Text -eq '0.0 H/s' -and $mZero.Source -match 'measured from logs\\miner\.log, 4s ago')
$mLive = Format-KatMinerHashrate $true 1234.5 5
Assert 'miner live: formatted + source' ($mLive.Text -eq '1.23 KH/s' -and $mLive.Source -match 'measured')

Write-Host "ALL $script:n mempool-status tests passed"
