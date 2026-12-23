# KAT TESTNET ADVANCED LAUNCHER (v22) - delegates to the same backend as
# the app (app\start-all.ps1 / app\stop-all.ps1) so advanced and beginner
# paths can never diverge. Prefer KAT-APP.bat + one START for normal use.
# Safety unchanged: RPC + faucet 127.0.0.1 only, tunnel = gateway only,
# chain folder from app\resolve-datadir.ps1 (default %USERPROFILE%\.kat-testnet,
# exactly as v35 when no pointer/env is set), reused, unknown programs never killed.
param([switch]$DashboardOnly, [switch]$Stop)
$ErrorActionPreference = 'Continue'
$root    = Split-Path $PSScriptRoot -Parent
# v37 launch fix: a missing/blocked resolver file must never kill the
# launch silently (hidden window, app just closes). Fall back to an
# inline copy of the same rules and say so in the log/message.
try { . (Join-Path $root 'app\resolve-datadir.ps1') }
catch {
  function Resolve-KatDatadir {
    $pkgRoot = Split-Path $PSScriptRoot -Parent
    if ($env:KAT_DATADIR -and $env:KAT_DATADIR.Trim()) { $c = $env:KAT_DATADIR.Trim() }
    elseif ((Test-Path -LiteralPath (Join-Path $pkgRoot '.kat-testnet\kat-chain-marker.txt')) -or
            (Test-Path -LiteralPath (Join-Path $pkgRoot '.kat-testnet\testnet3\wallets')) -or
            (Test-Path -LiteralPath (Join-Path $pkgRoot 'KAT-PORTABLE.txt'))) {
      return (Join-Path $pkgRoot '.kat-testnet')
    } elseif (Test-Path -LiteralPath (Join-Path $env:USERPROFILE '.kat-testnet-location.txt')) {
      $c = ((Get-Content -LiteralPath (Join-Path $env:USERPROFILE '.kat-testnet-location.txt') -Raw).Trim() -split "`r?`n")[0].Trim()
    } else {
      # v38 drive-agnostic (same rules as resolve-datadir.ps1):
      # chain at app-drive root > existing default chain > fresh
      # non-system-drive install keeps chain beside the app > default.
      $def = Join-Path $env:USERPROFILE '.kat-testnet'
      if ($pkgRoot -match '^([A-Za-z]:)\\') {
        $rootChain = $Matches[1] + '\.kat-testnet'
        if ($rootChain -ine (Join-Path $pkgRoot '.kat-testnet') -and
            ((Test-Path -LiteralPath (Join-Path $rootChain 'kat-chain-marker.txt')) -or
             (Test-Path -LiteralPath (Join-Path $rootChain 'testnet3\wallets')))) { return $rootChain }
      }
      $defChain = (Test-Path -LiteralPath (Join-Path $def 'kat-chain-marker.txt')) -or
                  (Test-Path -LiteralPath (Join-Path $def 'testnet3\wallets'))
      if ($defChain) { return $def }
      if ($pkgRoot -match '^[A-Za-z]:\\' -and $env:SystemDrive -and
          $pkgRoot.Substring(0,2) -ine $env:SystemDrive) {
        return (Join-Path $pkgRoot '.kat-testnet')
      }
      return $def
    }
    if ($c.Contains('%')) { $c = [System.Environment]::ExpandEnvironmentVariables($c) }
    $c = $c -replace '/', '\'
    if ($c -match '^\*:(\\.+)$') {
      $tail = $Matches[1]; $found = @()
      foreach ($d in [System.IO.DriveInfo]::GetDrives()) {
        try { if (-not $d.IsReady) { continue } } catch { continue }
        $cand = $d.RootDirectory.FullName.TrimEnd('\') + $tail
        if ((Test-Path -LiteralPath (Join-Path $cand 'kat-chain-marker.txt')) -or
            (Test-Path -LiteralPath (Join-Path $cand 'testnet3\wallets'))) { $found += $cand }
      }
      if ($found.Count -eq 1) { return $found[0] }
      throw "Chain folder $c not found on any connected drive (found $($found.Count)). Plug the USB / extra drive in and try again. Nothing was started."
    }
    if ($c -match '^\.{1,2}\\') { return [System.IO.Path]::GetFullPath((Join-Path $pkgRoot $c)) }
    if ($c -match '^[A-Za-z]:\\' -and -not (Test-Path -LiteralPath $c.Substring(0,3))) {
      $tail = $c.Substring(2); $found = @()
      foreach ($d in [System.IO.DriveInfo]::GetDrives()) {
        try { if (-not $d.IsReady) { continue } } catch { continue }
        $cand = $d.RootDirectory.FullName.TrimEnd('\') + $tail
        if ((Test-Path -LiteralPath (Join-Path $cand 'kat-chain-marker.txt')) -or
            (Test-Path -LiteralPath (Join-Path $cand 'testnet3\wallets'))) { $found += $cand }
      }
      if ($found.Count -eq 1) { return $found[0] }
      throw "Chain folder $c is on a drive that is not connected and no other drive has it. Plug it back in and try again. Nothing was started."
    }
    return $c
  }
  function Write-KatChainMarker([string]$path) {}
}
try { $datadir = Resolve-KatDatadir }
catch { Write-Host $_.Exception.Message; exit 1 }
$conf    = Join-Path $root 'node\kat.conf'
$cli     = Join-Path $root 'node\kat-cli.exe'
$logs    = Join-Path $root 'logs'
$urlFile = Join-Path $datadir 'public-url.txt'
$legacyUrlFile = Join-Path $root 'tunnel\public-url.txt'
if (-not (Test-Path $logs)) { New-Item -ItemType Directory -Path $logs | Out-Null }
$cliArgs = @("-chain=test", "-datadir=$datadir", "-conf=$conf", '-rpcconnect=127.0.0.1', '-rpcport=19332')

if ($Stop) {
  # Child process: the backend's exit code must not kill this launcher.
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'app\stop-all.ps1')
  exit $LASTEXITCODE
}
if (-not $DashboardOnly) {
  Write-Host '============================================================'
  Write-Host '  KAT TESTNET - ADVANCED START (same engine as the app)'
  Write-Host '  Order: node -> wallets -> faucet -> gateway -> link -> miner LAST'
  Write-Host '  RPC + faucet stay on 127.0.0.1. Tunnel = gateway only.'
  Write-Host '============================================================'
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'app\start-all.ps1')
  $code = $LASTEXITCODE
  if ($code -eq 1) { Write-Host 'FAILED - the reason and error lines are shown above. Nothing to dig up. Dashboard not started.'; exit 1 }
  if ($code -eq 3) { Write-Host 'Another START/STOP is already running - nothing was doubled. Dashboard below shows real state.' }
  if ($code -eq 4) { Write-Host 'Start was cancelled. Dashboard below shows real state.' }
  if ($code -eq 5) { Write-Host 'Node is still loading - it was left running. Wait a minute and press START in the app; KAT adopts it. Dashboard below shows real state.' }
  if ($code -eq 2) { Write-Host 'DEGRADED - dashboard below shows the real state of each piece.' }
}
# ---- text dashboard (real states, no invented numbers) ----
while ($true) {
  $h = $null; $peers = $null; $trusted = $null; $immature = $null
  $out = & $cli @cliArgs getblockcount 2>$null
  if ($LASTEXITCODE -eq 0) {
    $h = [int](($out -join '').Trim())
    $pc = & $cli @cliArgs getconnectioncount 2>$null
    if ($LASTEXITCODE -eq 0) { $peers = ($pc -join '').Trim() }
    $bal = & $cli @cliArgs -rpcwallet=faucet getbalances 2>$null
    if ($LASTEXITCODE -eq 0) {
      try { $j = ($bal -join "`n") | ConvertFrom-Json
            $trusted = $j.mine.trusted; $immature = $j.mine.immature } catch {}
    }
  }
  $minerOn = @(Get-Process kat-miner -ErrorAction SilentlyContinue).Count -gt 0
  $fp = $null; $gp = $null
  foreach ($p in 18781..18790) {
    try { $s = Invoke-RestMethod -Uri "http://127.0.0.1:$p/api/faucet/status" -TimeoutSec 1
          if ($s.ok) { $fp = $p; break } } catch {}
  }
  foreach ($p in 19887..19896) {
    try { $hh = Invoke-RestMethod -Uri "http://127.0.0.1:$p/health" -TimeoutSec 1
          if ($hh.environment -like 'desktop-testnet-read-only-gateway*') { $gp = $p; break } } catch {}
  }
  $tunnel = '(not up)'
  $cfOn = @(Get-Process cloudflared -ErrorAction SilentlyContinue).Count -gt 0
  if ($cfOn) {
    foreach ($uf in @($urlFile, $legacyUrlFile)) {
      if (Test-Path $uf) {
        $raw = Get-Content $uf -Raw -ErrorAction SilentlyContinue
        if ($raw) { $u = $raw.Trim(); if ($u -match 'trycloudflare') { $tunnel = $u; break } }
      }
    }
  }
  $nodeState = if ($null -ne $h) { "Running  height $h  peers $peers" } else { 'Stopped' }
  $minerState = if ($minerOn -and $null -ne $h) { 'Running' } elseif ($minerOn) { 'Degraded (node down)' } else { 'Stopped' }
  $faucetState = if ($fp -and $null -ne $h) { "Running  http://127.0.0.1:$fp (this PC only)" }
                 elseif ($fp) { 'Degraded (node down)' } else { 'Stopped' }
  $gwState = if ($gp -and $fp) { "Running  http://127.0.0.1:$gp/status (read-only)" }
             elseif ($gp) { 'Degraded (faucet down, claims unavailable)' } else { 'Stopped' }
  $linkState = if ($tunnel -ne '(not up)' -and $gp) { "Running  $tunnel" }
               elseif ($tunnel -ne '(not up)') { 'Degraded (gateway down)' } else { 'Stopped' }
  $lines = @(
    '============================================================',
    '  KAT TESTNET DASHBOARD v41 (real testnet - coins NO value)',
    '============================================================',
    "  Node        : $nodeState",
    "  Miner       : $minerState",
    "  Faucet $    : spendable $trusted KAT   immature $immature KAT",
    "  Faucet      : $faucetState",
    "  Gateway     : $gwState",
    "  Public link : $linkState",
    '  Portal      : https://8ie8ieengine.xyz',
    '------------------------------------------------------------'
  )
  if ($null -ne $h -and $h -lt 101) {
    $lines += '  Mining to height 101 so faucet coins mature (100 confirmations).'
    $lines += '  Spendable stays 0 until then - that is correct, keep mining.'
  }
  if ($tunnel -match 'trycloudflare') { $lines += '  Public link ready (above). In the app it is copied for you.' }
  $lines += '  Ctrl+C = close dashboard only (services keep running).'
  $lines += '  App Pause/STOP (or STOP-EVERYTHING.bat) = shut everything down cleanly.'
  $lines += ("  Updated     : {0}" -f (Get-Date -Format 'HH:mm:ss'))
  Clear-Host
  $lines | ForEach-Object { Write-Host $_ }
  Set-Content -Path (Join-Path $logs 'status.txt') -Value ($lines -join "`r`n")
  Start-Sleep -Seconds 5
}
