# KAT gateway tunnel - SAFE + EASY (v22: -TunnelOnly for the app backend;
# default mode keeps the advanced auto-detect behaviour)
# Exposes ONLY the gateway (127.0.0.1, port auto-picked
# from 19887 upward) via Cloudflare. Two modes:
#  - NAMED tunnel (stable, opt-in): if a tunnel token file exists at
#    <chain folder>\tunnel-token.txt (or $env:KAT_TUNNEL_TOKEN_FILE;
#    chain folder from app\resolve-datadir.ps1, default
#    %USERPROFILE%\.kat-testnet exactly as v35),
#    runs cloudflared tunnel run with the token passed ONLY via the
#    TUNNEL_TOKEN environment variable (never on the command line,
#    never logged) and publishes the permanent public link
#    https://gateway.8ie8ieengine.xyz. The Cloudflare dashboard public
#    hostname must point at http://127.0.0.1:19887, so named mode
#    requires the gateway on port 19887 exactly.
#  - QUICK tunnel (default/fallback): trycloudflare, no account,
#    random link every restart. Named mode falls back to this with a
#    loud warning if the token is invalid, the gateway is not on
#    19887, or the named tunnel does not register - the gateway
#    stays reachable either way, nothing breaks.
# The token is a secret: it lives only in that local file, never in
# this package, the repo, or chat. NEVER exposes RPC 19332; faucet
# 18781 loopback only, claim proxied by gateway.
# Faucet stays LOCAL. Unknown programs holding a port are NEVER
# killed - the script skips to the next port and says so.
# (18787 was held by superbot.exe on DeWayn's desktop: that is
# why the gateway moved to 19887+ and auto-detects.)
param([switch]$TunnelOnly, [int]$GatewayPort = 0)
$ErrorActionPreference = 'Stop'
# v21 single-instance: a second tunnel script must never stack -
# it would close the first cloudflared and delete public-url.txt.
$script:tunnelMutex = New-Object System.Threading.Mutex($false, 'KAT-Testnet-Tunnel')
$script:tunnelMutexHeld = $false
try { $script:tunnelMutexHeld = $script:tunnelMutex.WaitOne(0) }
catch [System.Threading.AbandonedMutexException] { $script:tunnelMutexHeld = $true }
if (-not $script:tunnelMutexHeld) {
  Write-Host 'Public link is already starting/running in another window - not starting a second one.'
  Write-Host 'The dashboard shows the link when it is ready. This window can close.'
  if (-not $TunnelOnly) { Start-Sleep -Seconds 3 }
  exit 0
}
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$root = Split-Path $PSScriptRoot -Parent
# v36: chain folder from the one resolver; invalid pointer/env
# fails closed with a plain message, tunnel does not start.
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
$gwDir = Join-Path $root 'gateway'
$exe = Join-Path $PSScriptRoot 'cloudflared.exe'
# v40: package on a read-only/protected external drive must not
# break the public link. If the tunnel folder is not writable,
# cloudflared + its logs live beside the chain instead.
$script:tunnelDir = $PSScriptRoot
try {
  $probe = Join-Path $PSScriptRoot '.kat-write-test'
  Set-Content -LiteralPath $probe -Value 'ok' -ErrorAction Stop
  Remove-Item $probe -Force -ErrorAction Stop
} catch {
  $script:tunnelDir = Join-Path $datadir 'tunnel'
  try { New-Item -ItemType Directory -Path $script:tunnelDir -Force | Out-Null } catch {}
  $exe = Join-Path $script:tunnelDir 'cloudflared.exe'
  Write-Host "Package folder is not writable - public-link helper will live in $script:tunnelDir"
}
$version = '2026.12.0'
$url = "https://github.com/cloudflare/cloudflared/releases/download/$version/cloudflared-windows-amd64.exe"
$sha256 = 'd0e5ea55d46d0d28e5b55029f5a960b08751594634eb75e43652aeeb0082bcba'
$candidatePorts = 19887..19896

function Test-Gateway($port) {
  try {
    $r = Invoke-WebRequest -Uri "http://127.0.0.1:$port/health" -TimeoutSec 1 -UseBasicParsing
    return ($r.StatusCode -eq 200)
  } catch { return $false }
}
function Get-GatewayHealth($port) {
  try { return Invoke-RestMethod -Uri "http://127.0.0.1:$port/health" -TimeoutSec 1 }
  catch { return $null }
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
# Is this listener OUR gateway (node.exe running testnet-gateway.mjs)?
# Only that exact identity may ever be closed by this script.
function Test-IsOurGateway($procId) {
  $info = Get-ProcInfo $procId
  if (-not $info) { return $false }
  return ([string]$info.Name -match '^node' -and
          [string]$info.CommandLine -match 'testnet-gateway\.mjs')
}
function Stop-OurGatewayOn($port) {
  foreach ($procId in (Get-ListenerPids $port)) {
    if (Test-IsOurGateway $procId) {
      $info = Get-ProcInfo $procId
      Write-Host "Found our old gateway on port $port (PID $procId) - closing it for you..."
      Write-Host '(Your node and mining are NOT touched.)'
      $parent = Get-ProcInfo ([int]$info.ParentProcessId)
      Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue
      if ($parent -and [string]$parent.Name -match '^cmd' -and
          [string]$parent.CommandLine -match '5-START-GATEWAY|testnet-gateway') {
        Stop-Process -Id ([int]$parent.ProcessId) -Force -ErrorAction SilentlyContinue
      }
    }
  }
  for ($i = 0; $i -lt 10; $i++) {
    Start-Sleep -Seconds 1
    if (@(Get-ListenerPids $port).Count -eq 0) { break }
  }
}

# Pick the gateway port: reuse a tunnel-mode gateway if one is
# already up; close OUR old non-tunnel gateway; SKIP any port held
# by an unknown program (never kill it) and try the next port.
$chosenPort = $null
$gatewayAlreadyUp = $false
if ($TunnelOnly) {
  # App backend already started + verified the gateway on this port.
  # Tunnel ONLY that gateway; never start a second gateway here.
  if ($GatewayPort -lt 19887 -or $GatewayPort -gt 19896) {
    Write-Host 'FAILED: tunnel-only mode needs a gateway port 19887-19896.'
    exit 1
  }
  $h = Get-GatewayHealth $GatewayPort
  if (-not ($h -and $h.environment -eq 'desktop-testnet-read-only-gateway-tunnel')) {
    Write-Host "FAILED: gateway is not answering on 127.0.0.1:$GatewayPort - nothing was exposed."
    exit 1
  }
  $chosenPort = $GatewayPort; $gatewayAlreadyUp = $true
  Write-Host "Tunnel-only: gateway verified on 127.0.0.1:$chosenPort."
}
foreach ($port in $candidatePorts) {
  if ($TunnelOnly) { break }
  $health = Get-GatewayHealth $port
  if ($health -and $health.environment -eq 'desktop-testnet-read-only-gateway-tunnel' -and $health.faucetClaim -eq $true) {
    $chosenPort = $port; $gatewayAlreadyUp = $true
    Write-Host "Gateway already up in tunnel mode on port $port - reusing it."
    break
  }
  $listeners = @(Get-ListenerPids $port)
  if ($listeners.Count -eq 0) { $chosenPort = $port; break }
  $allOurs = $true
  foreach ($procId in $listeners) {
    if (-not (Test-IsOurGateway $procId)) {
      $info = Get-ProcInfo $procId
      $name = if ($info) { [string]$info.Name } else { 'unknown' }
      Write-Host "Port $port is held by $name (PID $procId) - not ours, leaving it alone. Trying next port..."
      $allOurs = $false
    }
  }
  if ($allOurs) {
    Stop-OurGatewayOn $port
    if (@(Get-ListenerPids $port).Count -eq 0) { $chosenPort = $port; break }
  }
}
if (-not $chosenPort) {
  Write-Host 'FAILED: every gateway port 19887-19896 is held by other programs.'
  Write-Host 'Nothing was killed. Close one of those programs, then press START in the app.'
  if (-not $TunnelOnly) { Start-Sleep -Seconds 3 }; exit 1
}
Write-Host "Gateway port: $chosenPort"

# Stop a leftover cloudflared from an earlier run of THIS package so
# tunnels never stack (its URL would be stale anyway).
try {
  foreach ($cf in @(Get-CimInstance Win32_Process -Filter "Name='cloudflared.exe'" -ErrorAction Stop)) {
    if ([string]$cf.ExecutablePath -eq $exe -or [string]$cf.CommandLine -match '127\.0\.0\.1:198(8[7-9]|9[0-6])') {
      Write-Host 'Closing leftover tunnel from an earlier run...'
      Stop-Process -Id ([int]$cf.ProcessId) -Force -ErrorAction SilentlyContinue
    }
  }
} catch {}

# 1) Gateway up? Start it in its own window if not. The gateway
# itself also auto-increments if the port gets taken in a race,
# so afterwards we scan the candidates for the answering port.
if (-not $gatewayAlreadyUp) {
  Write-Host 'Gateway not running - starting it in its own window...'
  $env:KAT_RPC_URL = 'http://127.0.0.1:19332'
  $env:KAT_RPC_COOKIE_FILE = Join-Path $datadir 'testnet3\.cookie'
  $env:KAT_RUNE_INDEX_PATH = Join-Path $datadir 'rune-index.jsonl'
  $env:KAT_MARKETS_STORE_PATH = Join-Path $datadir 'markets-store.json'
  $env:KAT_GATEWAY_PORT = "$chosenPort"
  foreach ($fp in 18781..18790) { try { $fs = Invoke-RestMethod -Uri "http://127.0.0.1:$fp/api/faucet/status" -TimeoutSec 1; if ($fs.ok) { $env:KAT_FAUCET_URL = "http://127.0.0.1:$fp"; break } } catch {} }
  $env:KAT_GATEWAY_TRUST_CF_IP = '1'
  $env:KAT_GATEWAY_PUBLIC_TUNNEL = '1'
  $bundledNode = Join-Path $root 'runtime\node.exe'
  $nodeExe = if (Test-Path $bundledNode) { $bundledNode } else { 'node' }
  Start-Process -FilePath $nodeExe -ArgumentList 'testnet-gateway.mjs' -WorkingDirectory $gwDir -WindowStyle Minimized
  $foundPort = $null
  for ($i = 0; $i -lt 25 -and -not $foundPort; $i++) {
    Start-Sleep -Seconds 1
    foreach ($port in $candidatePorts) {
      $health = Get-GatewayHealth $port
      if ($health -and $health.environment -eq 'desktop-testnet-read-only-gateway-tunnel') {
        $foundPort = $port; break
      }
    }
  }
  if (-not $foundPort) {
    Write-Host "FAILED: gateway did not answer on 127.0.0.1 ports 19887-19896."
    Write-Host 'Check: node running (press START in the app) - runtime is bundled, nothing to install,'
    Write-Host 'and read the gateway window error / logs folder.'
    Start-Sleep -Seconds 3
    exit 1
  }
  if ($foundPort -ne $chosenPort) {
    Write-Host "Gateway chose port $foundPort (port $chosenPort was taken). Tunnel follows it."
    $chosenPort = $foundPort
  }
}
Write-Host "Gateway is UP on 127.0.0.1:$chosenPort (read-only)."

# 2) cloudflared present + checksum-verified? Download pinned if not.
function Test-Exe {
  if (-not (Test-Path $exe)) { return $false }
  $marker = "$exe.verified"
  $item = Get-Item $exe
  $stamp = "$($item.Length)|$($item.LastWriteTimeUtc.Ticks)|$sha256"
  if ((Test-Path $marker) -and ((Get-Content $marker -Raw).Trim() -eq $stamp)) { return $true }
  $h = (Get-FileHash -Path $exe -Algorithm SHA256).Hash.ToLower()
  if ($h -eq $sha256) { Set-Content -Path $marker -Value $stamp; return $true }
  return $false
}
if (-not (Test-Exe)) {
  Write-Host "Downloading cloudflared $version from official Cloudflare GitHub..."
  Write-Host '(one time, about 55 MB)'
  $tmp = "$exe.download"
  Invoke-WebRequest -Uri $url -OutFile $tmp -UseBasicParsing -TimeoutSec 600
  $h = (Get-FileHash -Path $tmp -Algorithm SHA256).Hash.ToLower()
  if ($h -ne $sha256) {
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    Write-Host 'FAILED: checksum mismatch - download refused. Nothing was run.'
    Write-Host "Expected $sha256"
    Write-Host "Got      $h"
    Start-Sleep -Seconds 3
    exit 1
  }
  Move-Item $tmp $exe -Force
  try { Unblock-File -LiteralPath $exe -ErrorAction SilentlyContinue } catch {}
  $item = Get-Item $exe
  Set-Content -Path "$exe.verified" -Value "$($item.Length)|$($item.LastWriteTimeUtc.Ticks)|$sha256"
  Write-Host 'Checksum verified OK.'
}

# 3) Tunnel to gateway ONLY. Named mode first if a token file is
# present; any named failure falls back to the quick tunnel below.
$log = Join-Path $script:tunnelDir 'tunnel.log'
$urlFile = Join-Path $script:tunnelDir 'public-url.txt'
$sharedUrlFile = Join-Path $datadir 'public-url.txt'
Remove-Item $urlFile, $sharedUrlFile -Force -ErrorAction SilentlyContinue
$err = Join-Path $script:tunnelDir 'tunnel.err.log'
Remove-Item $log, $err -Force -ErrorAction SilentlyContinue
$stableUrl = 'https://gateway.8ie8ieengine.xyz'
$tokenFile = if ($env:KAT_TUNNEL_TOKEN_FILE) { $env:KAT_TUNNEL_TOKEN_FILE }
             else { Join-Path $datadir 'tunnel-token.txt' }
$public = $null
$proc = $null
if (Test-Path $tokenFile) {
  $token = ''
  try { $token = (Get-Content $tokenFile -Raw).Trim() } catch {}
  if ($token -notmatch '^[A-Za-z0-9+/=_-]{50,}$') {
    Write-Host 'WARNING: tunnel token file found but its contents do not look like a Cloudflare tunnel token.'
    Write-Host 'Falling back to the quick tunnel (random link). Fix the token file to use the permanent link.'
  } elseif ($chosenPort -ne 19887) {
    Write-Host "WARNING: named tunnel needs the gateway on port 19887 (dashboard service http://127.0.0.1:19887),"
    Write-Host "but the gateway is on $chosenPort - port 19887 is held by another program (never killed)."
    Write-Host 'Falling back to the quick tunnel (random link) so the gateway stays reachable.'
  } else {
    Write-Host "Starting NAMED tunnel: permanent public link $stableUrl (gateway 127.0.0.1:19887 ONLY)..."
    $env:TUNNEL_TOKEN = $token
    try {
      $proc = Start-Process -FilePath $exe -ArgumentList @(
        'tunnel','--no-autoupdate','run'
      ) -RedirectStandardOutput $log -RedirectStandardError $err -PassThru -NoNewWindow
    } finally {
      # Child already inherited it; keep the token out of this
      # script's environment and out of every log line.
      Remove-Item Env:TUNNEL_TOKEN -ErrorAction SilentlyContinue
      $token = ''
    }
    for ($i = 0; $i -lt 60; $i++) {
      Start-Sleep -Seconds 1
      if ($proc.HasExited) { break }
      $text = ''
      if (Test-Path $err) { $text += Get-Content $err -Raw -ErrorAction SilentlyContinue }
      if (Test-Path $log) { $text += Get-Content $log -Raw -ErrorAction SilentlyContinue }
      if ($text -match 'Registered tunnel connection|Connection .* registered') {
        $public = $stableUrl; break
      }
    }
    if (-not $public) {
      Write-Host 'WARNING: named tunnel did not register in 60 seconds (bad token, or the dashboard'
      Write-Host 'public hostname is not set up yet). Log tail (token is never logged):'
      if (Test-Path $err) { Get-Content $err -Tail 10 }
      if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force }
      $proc = $null
      Remove-Item $log, $err -Force -ErrorAction SilentlyContinue
      Write-Host 'Falling back to the quick tunnel (random link) so the gateway stays reachable.'
    }
  }
}
if (-not $public) {
  Write-Host "Starting quick tunnel to http://127.0.0.1:$chosenPort ONLY..."
  $proc = Start-Process -FilePath $exe -ArgumentList @(
    'tunnel','--no-autoupdate','--url',"http://127.0.0.1:$chosenPort"
  ) -RedirectStandardOutput $log -RedirectStandardError $err -PassThru -NoNewWindow
  for ($i = 0; $i -lt 60; $i++) {
    Start-Sleep -Seconds 1
    if ($proc.HasExited) { break }
    $text = ''
    if (Test-Path $err) { $text += Get-Content $err -Raw -ErrorAction SilentlyContinue }
    if (Test-Path $log) { $text += Get-Content $log -Raw -ErrorAction SilentlyContinue }
    $m = [regex]::Match($text, 'https://[a-z0-9-]+\.trycloudflare\.com')
    if ($m.Success) { $public = $m.Value; break }
  }
}

if (-not $public) {
  Write-Host 'FAILED: no tunnel URL after 60 seconds. Log tail:'
  if (Test-Path $err) { Get-Content $err -Tail 20 }
  if ($proc -and -not $proc.HasExited) { Stop-Process -Id $proc.Id -Force }
  if (-not $TunnelOnly) { Start-Sleep -Seconds 3 }
  exit 1
}

Set-Content -Path $urlFile -Value $public
try {
  $sharedDir = Split-Path $sharedUrlFile -Parent
  if (-not (Test-Path $sharedDir)) { New-Item -ItemType Directory -Path $sharedDir -Force | Out-Null }
  Set-Content -Path $sharedUrlFile -Value $public
} catch {}
try { Set-Clipboard -Value $public } catch {}
Write-Host ''
Write-Host '============================================================'
Write-Host '  PUBLIC LINK READY - COPIED:'
Write-Host ''
Write-Host "  $public"
Write-Host ''
Write-Host "  (local gateway port $chosenPort - auto-picked, read-only)"
Write-Host '  Test it: open that URL + /status in your browser.'
Write-Host '  LEAVE THIS WINDOW OPEN. Closing it takes the gateway'
if ($public -eq $stableUrl) {
  Write-Host '  offline. This link is PERMANENT (named tunnel) - it'
  Write-Host '  never changes across restarts, no re-wire needed.'
} else {
  Write-Host '  offline. URL changes every restart (quick tunnel).'
}
Write-Host '  Explorer read-only + faucet claim (caps/cooldown). No RPC, no wallet access.'
Write-Host '============================================================'
Write-Host ''
try { Wait-Process -Id $proc.Id } catch {}
Write-Host 'Tunnel stopped. Gateway is offline publicly (node unaffected).'
Remove-Item $urlFile, $sharedUrlFile -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 3
