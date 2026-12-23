# KAT TESTNET STOP (v40; engine v22) - safe stop in reverse dependency order:
# public link -> gateway -> faucet -> miner -> node (graceful RPC stop).
# Every piece is identity-checked before it is stopped:
#   tunnel  = cloudflared.exe tunneling to 127.0.0.1 gateway ports 19887-19896
#             (or the cloudflared.exe inside this package's tunnel folder)
#   gateway = node.exe running testnet-gateway.mjs on a gateway port whose
#             /health says it is ours
#   faucet  = node.exe running faucet server.js on a faucet port whose
#             status API says it is ours
#   miner   = kat-miner.exe from this package, or identity-checked
#             mining this datadir (cookie under the chain folder, RPC 19332)
#             from an older folder - so Pause really pauses (v22)
#   node    = graceful RPC stop on 127.0.0.1:19332 (never force-killed:
#             a hard kill can corrupt the chainstate)
# Unknown programs are NEVER killed. Chain/wallets on disk are untouched.
# Exit codes: 0 = everything down, 2 = something could not be stopped
# (named plainly), 3 = another start/stop already running.
# -Only seed = old numbered tool 6 STOP-SEED inside the app: graceful
# node stop ONLY; miner/faucet/gateway/public link are left running
# (they will show Degraded until the node is back). Default = all.
param([ValidateSet('all','seed')][string]$Only = 'all')
$ErrorActionPreference = 'Continue'
$root    = Split-Path $PSScriptRoot -Parent
# v36: chain folder from the one resolver (KAT_DATADIR > pointer
# file > default, exactly as v35 when neither is set). Invalid
# pointer/env fails closed with a plain message, nothing stopped
# blind and no silent fallback to a fresh folder.
# v37 launch fix: a missing/blocked resolver file must never kill the
# launch silently (hidden window, app just closes). Fall back to an
# inline copy of the same rules and say so in the log/message.
try { . (Join-Path $PSScriptRoot 'resolve-datadir.ps1') }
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
$datadirPattern = [regex]::Escape($datadir)
$conf    = Join-Path $root 'node\kat.conf'
$cli     = Join-Path $root 'node\kat-cli.exe'
$minerExe= Join-Path $root 'miner\kat-miner.exe'
$logs    = Join-Path $root 'logs'
$statusFile = Join-Path $datadir 'app-status.txt'   # shared across versions
$lockFile   = Join-Path $datadir 'backend.lock'     # shared across versions
$cancelFile = Join-Path $datadir 'cancel.flag'      # shared across versions
if (-not (Test-Path $datadir)) { New-Item -ItemType Directory -Path $datadir -Force | Out-Null }
if (-not (Test-Path $logs)) { New-Item -ItemType Directory -Path $logs | Out-Null }
$cliArgs = @("-chain=test", "-datadir=$datadir", "-conf=$conf", '-rpcconnect=127.0.0.1', '-rpcport=19332', '-rpcclienttimeout=3')  # v20: never hang on a dead node
function Write-Status([string]$state, [string]$step, [string]$detail) {
  $tmp = "$statusFile.tmp"
  try {
    Set-Content -Path $tmp -Value @("state=$state", "step=$step", "detail=$detail",
      "updated=$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))")
    Move-Item $tmp $statusFile -Force
  } catch {}
}
# ---- shared backend lock (same as start) ----
if (Test-Path $lockFile) {
  $lockPid = 0; $lockAgeMin = 999
  try {
    $parts = ((Get-Content $lockFile -Raw).Trim() -split '\|')
    $lockPid = [int]$parts[0]
    $lockAgeMin = ((Get-Date) - [DateTime]::Parse($parts[2])).TotalMinutes
  } catch {}
  # v40 lock parity with start-all: only a powershell actually
  # running start-all/stop-all holds the lock. A reused PID after
  # a crash/reboot must not block STOP for 15 minutes.
  $alive = $false
  if ($lockPid -gt 0 -and $lockPid -ne $PID -and $lockAgeMin -lt 15) {
    try {
      $lockProc = Get-CimInstance Win32_Process -Filter "ProcessId=$lockPid" -ErrorAction Stop
      $alive = [bool]($lockProc -and [string]$lockProc.Name -match '^powershell(\.exe)?$' -and
               [string]$lockProc.CommandLine -match 'start-all\.ps1|stop-all\.ps1')
    } catch {
      $proc = Get-Process -Id $lockPid -ErrorAction SilentlyContinue
      $alive = [bool]($proc -and $proc.ProcessName -match '^powershell$')
    }
  }
  if ($alive) {
    # Brief grace wait: a finishing START releases the lock, then
    # this STOP proceeds instead of bouncing off it.
    $waited = 0
    while ($waited -lt 20 -and (Test-Path $lockFile)) { Start-Sleep -Seconds 2; $waited += 2 }
    if (Test-Path $lockFile) {
      Write-Host 'Another START/STOP is already running - wait for it, then press STOP again.'
      Write-Status 'stopping' 'busy' 'Another KAT start/stop is already running - wait for it, then press STOP again.'
      exit 3
    }
  }
  Remove-Item $lockFile -Force -ErrorAction SilentlyContinue
}
Set-Content -Path $lockFile -Value "$PID|stop-$Only|$((Get-Date).ToString('o'))"
function Exit-Backend([int]$code) {
  Remove-Item $lockFile -Force -ErrorAction SilentlyContinue
  Remove-Item $cancelFile -Force -ErrorAction SilentlyContinue
  exit $code
}
function Get-Json($url) {
  try {
    $req = [System.Net.HttpWebRequest]::Create($url)
    $req.Timeout = 600; $req.ReadWriteTimeout = 600
    $resp = $req.GetResponse()
    $reader = New-Object System.IO.StreamReader($resp.GetResponseStream())
    $body = $reader.ReadToEnd(); $reader.Close(); $resp.Close()
    return ($body | ConvertFrom-Json)
  } catch { return $null }
}
function Get-ListenerPids($port) {
  $pids = @()
  try {
    $pids = @(Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction Stop |
      Select-Object -ExpandProperty OwningProcess -Unique)
  } catch {
    foreach ($line in (netstat -ano | Select-String ":$port\s+.*LISTENING")) {
      if ($line -match 'LISTENING\s+(\d+)\s*$') { $pids += [int]$Matches[1] }
    }
    $pids = @($pids | Select-Object -Unique)
  }
  return @($pids | Where-Object { $_ -and $_ -ne 0 })
}
function Get-ProcInfo($procId) {
  try { return Get-CimInstance Win32_Process -Filter "ProcessId=$procId" -ErrorAction Stop }
  catch { return $null }
}
$script:blocked = @()
if ($Only -eq 'seed') {
  Write-Host '6 STOP SEED: stopping the node only (graceful). Miner/faucet/gateway/public link stay up and will show Degraded.'
  Write-Status 'stopping' 'stop-seed' 'Stopping the seed node only...'
} else {
  Write-Host 'Stopping KAT testnet in safe order (chain + wallets stay on disk)...'
  Write-Status 'stopping' 'stop' 'Stopping public link, gateway, faucet, miner, node...'
}

if ($Only -eq 'all') {
# 1) Public link (cloudflared to our gateway ports / our tunnel folder only)
$tunnelExe = Join-Path $root 'tunnel\cloudflared.exe'
try {
  foreach ($cf in @(Get-CimInstance Win32_Process -Filter "Name='cloudflared.exe'" -ErrorAction Stop)) {
    if ([string]$cf.ExecutablePath -eq $tunnelExe -or
        [string]$cf.CommandLine -match '127\.0\.0\.1:198(8[7-9]|9[0-6])') {
      Write-Host "Stopping public link (PID $($cf.ProcessId))..."
      Stop-Process -Id ([int]$cf.ProcessId) -Force -ErrorAction SilentlyContinue
    } else {
      Write-Host "A cloudflared (PID $($cf.ProcessId)) is not tunneling our gateway - leaving it alone."
    }
  }
} catch {}
Remove-Item (Join-Path $datadir 'public-url.txt'), (Join-Path $root 'tunnel\public-url.txt') -Force -ErrorAction SilentlyContinue
# v21/v22: also end tunnel script windows themselves (identity-checked by
# command line), so a still-downloading stacked script cannot later
# launch cloudflared and close a newer tunnel. GUI/backend never match.
try {
  foreach ($tp in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction Stop)) {
    if ($tp.ProcessId -ne $PID -and [string]$tp.CommandLine -match 'start-tunnel\.ps1|KAT_TUNNEL_PS1') {
      Write-Host "Stopping public-link script window (PID $($tp.ProcessId))..."
      Stop-Process -Id ([int]$tp.ProcessId) -Force -ErrorAction SilentlyContinue
    }
  }
} catch {}

# 2) Gateway (health identity + command-line identity)
foreach ($port in 19887..19896) {
  $h = Get-Json "http://127.0.0.1:$port/health"
  if ($h -and $h.environment -like 'desktop-testnet-read-only-gateway*') {
    $stopped = $false
    foreach ($procId in (Get-ListenerPids $port)) {
      $info = Get-ProcInfo $procId
      if ($info -and [string]$info.CommandLine -match 'testnet-gateway\.mjs') {
        Write-Host "Stopping gateway (port $port, PID $procId)..."
        Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue
        $stopped = $true
      }
    }
    if (-not $stopped) {
      $script:blocked += 'gateway'
      Write-Host "Gateway on port $port answered as ours but its process could not be verified - NOT killed. Close its window manually."
    }
  }
}
# 3) Faucet (status identity + command-line identity)
foreach ($port in 18781..18790) {
  $s = Get-Json "http://127.0.0.1:$port/api/faucet/status"
  if ($s -and $s.ok) {
    $stopped = $false
    foreach ($procId in (Get-ListenerPids $port)) {
      $info = Get-ProcInfo $procId
      if ($info -and [string]$info.CommandLine -match 'server\.js') {
        Write-Host "Stopping faucet (port $port, PID $procId)..."
        Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue
        $stopped = $true
      }
    }
    if (-not $stopped) {
      $script:blocked += 'faucet'
      Write-Host "Faucet on port $port answered as ours but its process could not be verified - NOT killed. Close its window manually."
    }
  }
}
# 4) Miner (this package, or identity-checked mining this datadir)
try {
  foreach ($mp in @(Get-CimInstance Win32_Process -Filter "Name='kat-miner.exe'" -ErrorAction Stop)) {
    $cmd = [string]$mp.CommandLine
    $identityOurs = ([string]$mp.ExecutablePath -eq $minerExe) -or
      ($cmd -match $datadirPattern -and $cmd -match '--rpcport\s+19332')
    if ($identityOurs) {
      Write-Host "Stopping miner (PID $($mp.ProcessId))..."
      Stop-Process -Id ([int]$mp.ProcessId) -Force -ErrorAction SilentlyContinue
    } else {
      $script:blocked += 'miner'
      Write-Host "A kat-miner we cannot identify (PID $($mp.ProcessId)) was left alone - close it manually if it is yours."
    }
  }
} catch {
  foreach ($p in @(Get-Process kat-miner -ErrorAction SilentlyContinue)) {
    Write-Host "Stopping miner (PID $($p.Id))..."
    Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
  }
}
} # end -Only all (link/gateway/faucet/miner)
# 5) Node (graceful RPC stop, verified down; never force-killed)
$out = & $cli @cliArgs getblockcount 2>$null
if ($LASTEXITCODE -eq 0) {
  Write-Host "Stopping node gracefully (height $($out -join '')) - this can take a few seconds..."
  & $cli @cliArgs stop 2>$null | Out-Null
  $down = $false
  for ($i = 0; $i -lt 30; $i++) {
    Start-Sleep -Seconds 1
    & $cli @cliArgs getblockcount >$null 2>&1
    if ($LASTEXITCODE -ne 0) { $down = $true; break }
  }
  if ($down) { Write-Host 'Node is down cleanly.' }
  else {
    $script:blocked += 'node'
    Write-Host 'Node is still shutting down after 30s. Wait a minute before pressing START; do not force-kill katd (chain safety).'
  }
} else {
  Write-Host 'Node RPC not answering - node already down.'
  $stray = @(Get-Process katd -ErrorAction SilentlyContinue)
  if ($stray.Count -gt 0) {
    $script:blocked += 'node'
    Write-Host 'NOTE: a katd.exe is still running but not on RPC 19332.'
    Write-Host 'It was NOT killed (could not verify it / chain safety). Close its window manually.'
  }
}
if ($script:blocked.Count -eq 0) {
  Write-Host ''
  if ($Only -eq 'seed') {
    Write-Host 'Done. Seed node is DOWN. Chain + wallets saved; press 1 Start seed or START to bring it back.'
    Write-Status 'stopped' 'done' '6 Stop seed: node stopped cleanly. Press 1 or START to restart it.'
  } else {
    Write-Host 'Done. Everything is DOWN. Your chain height and wallets are saved and resume on START.'
    Write-Status 'stopped' 'done' 'Stopped cleanly. Chain + wallets saved.'
  }
  Exit-Backend 0
}
$detail = "Mostly stopped, but still up: $($script:blocked -join ', '). The log lines above say what to close manually."
Write-Host $detail
Write-Status 'degraded' 'stop' $detail
Exit-Backend 2
