# Offline tests for app\gateway-list.ps1 - mock fetch, no network.
# Run on Windows:  powershell -File package\app\tests\gateway-list.tests.ps1
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'gateway-list.ps1')
$script:n = 0
function Assert([string]$Name, [bool]$Cond) {
  if (-not $Cond) { throw "FAIL: $Name" }
  $script:n++; Write-Host "ok $Name"
}
$HASH = 'ab' * 32
function New-Status([long]$Height = 4676, [string]$Hash = $HASH, [long]$Lag = 0) {
  return [pscustomobject]@{ chain = 'test'; height = $Height; bestHash = $Hash
    peers = 3; indexerHeight = $Height - $Lag; inscriptionCount = 944 }
}
function New-Witness($Gw, $Over = @{}) {
  $w = [pscustomobject]@{ v = 1; gateway = $Gw.Id; chain = 'test'
    genesisHash = $script:KatGatewayGenesis; height = 4676; bestHash = $HASH
    indexerHeight = 4676; inscriptionCount = 441; observedAt = 1000
    expiresAt = 9999999999; sig = 'c2ln'; pubkey = $Gw.Pubkey
    sigAlg = 'ed25519-canonical-json' }
  foreach ($k in $Over.Keys) { $w.$k = $Over[$k] }
  return $w
}
$gw1, $gw2, $gw3 = $script:KatGateways
Assert 'pinned pubkeys exact' (
  $gw1.Base -eq 'https://gateway.8ie8ieengine.xyz' -and -not $gw1.Pubkey -and
  $gw2.Pubkey -eq 'de61b69009e0e3f63ff15b90df22b7123809be73f6abbbaa4560f1370a4d8433' -and
  $gw3.Pubkey -eq '2892389f35abb4155dd6484aef5769717d84e735661a14166df53c9520164992')

function New-Fetch($Map) {
  return {
    param($u)
    foreach ($base in $Map.Keys) {
      if ($u.StartsWith($base)) {
        $v = $Map[$base][$u.Substring($base.Length)]
        if ($v -is [scriptblock]) { return (& $v) }
        return $v
      }
    }
    throw "unexpected url $u"
  }.GetNewClosure()
}
$down = { throw 'down' }

# agree
$fetch = New-Fetch @{
  $gw1.Base = @{ '/status' = New-Status 4676 }
  $gw2.Base = @{ '/status' = New-Status 4676; '/witness' = New-Witness $gw2 }
  $gw3.Base = @{ '/status' = New-Status 4675 ('cd' * 32); '/witness' = New-Witness $gw3 }
}
$r = Get-KatGatewayListText $fetch
Assert 'agree state, no warning' ($r.State -eq 'agree' -and -not $r.Warning)
Assert 'text: height/peers/lag/source + degraded parity + UNVERIFIED' (
  $r.Text -match 'height 4676' -and $r.Text -match 'peers 3' -and
  $r.Text -match 'indexer lag 0' -and $r.Text -match 'DEGRADED PARITY' -and
  $r.Text -match 'witness UNVERIFIED' -and $r.Text -match 'testnet only')

# disagree: same height, different hash
$fetch = New-Fetch @{
  $gw1.Base = @{ '/status' = New-Status 4676 }
  $gw2.Base = @{ '/status' = New-Status 4676 ('ff' * 32); '/witness' = New-Witness $gw2 }
  $gw3.Base = @{ '/status' = $down }
}
$r = Get-KatGatewayListText $fetch
Assert 'hash conflict -> disagree + unreachable row' (
  $r.State -eq 'disagree' -and $r.Warning -match 'GATEWAYS DISAGREE' -and
  $r.Text -match 'UNREACHABLE')

# disagree: height gap > 5
$fetch = New-Fetch @{
  $gw1.Base = @{ '/status' = New-Status 4676 }
  $gw2.Base = @{ '/status' = New-Status 4660; '/witness' = New-Witness $gw2 }
  $gw3.Base = @{ '/status' = $down }
}
Assert 'height gap > 5 -> disagree' ((Get-KatGatewayListText $fetch).State -eq 'disagree')

# primary down / single source / all down
$fetch = New-Fetch @{
  $gw1.Base = @{ '/status' = $down }
  $gw2.Base = @{ '/status' = New-Status 4676; '/witness' = New-Witness $gw2 }
  $gw3.Base = @{ '/status' = New-Status 4676; '/witness' = New-Witness $gw3 }
}
Assert 'primary down labeled' ((Get-KatGatewayListText $fetch).State -eq 'primary-down')
$fetch = New-Fetch @{
  $gw1.Base = @{ '/status' = New-Status 4676 }
  $gw2.Base = @{ '/status' = $down }; $gw3.Base = @{ '/status' = $down }
}
Assert 'single gateway not cross-checked' ((Get-KatGatewayListText $fetch).State -eq 'single-source')
$fetch = New-Fetch @{
  $gw1.Base = @{ '/status' = $down }
  $gw2.Base = @{ '/status' = $down }; $gw3.Base = @{ '/status' = $down }
}
Assert 'all down' ((Get-KatGatewayListText $fetch).State -eq 'down')

# witness identity failures
foreach ($case in @(
  @('expired', @{ expiresAt = 10 }), @('wrong genesis', @{ genesisHash = '00' * 32 }),
  @('unpinned pubkey', @{ pubkey = '11' * 32 }),
  @('wrong gateway name', @{ gateway = 'gateway3' }), @('unsigned', @{ sig = $null })
)) {
  $v = Test-KatWitness $gw2 (New-Witness $gw2 $case[1]) 2000
  Assert "witness $($case[0]) INVALID" ($v -like 'INVALID:*')
}
Assert 'good witness UNVERIFIED (never faked)' (
  (Test-KatWitness $gw2 (New-Witness $gw2) 2000) -eq 'UNVERIFIED')

# lag derived; non-test chain refused
$p = ConvertTo-KatGatewayProbe $gw2 (New-Status 4676 $HASH 4)
Assert 'indexer lag derived' ($p.IndexerLag -eq 4)
$bad = New-Status 4676; $bad.chain = 'main'
$fetch = New-Fetch @{ $gw1.Base = @{ '/status' = $bad } }
Assert 'chain != test refused' (-not (Get-KatGatewayProbe $gw1 $fetch).Ok)

Write-Host "`n$script:n gateway-list tests passed"
