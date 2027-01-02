# KAT APP backend start (v42 gateway-nonblocking + stale-tip/seed-reconnect; v41 beginner-move) - non-interactive, GUI-driven, dependency-aware.
# v22: ONE Play/START activates every piece; beginner never needs the
# Advanced .bat files (kept for advanced users). Services left running
# by an older package folder are adopted when identity-checked (miner
# cookie/rpcport, tunnel gateway port), and lock/cancel/status/link
# state is shared in the datadir so versions cannot stack or go stale.
# Order is enforced: preflight -> node -> wallets -> faucet -> gateway
# -> tunnel -> miner LAST (v25). Miner used to start before faucet/
# gateway/tunnel and saturate every core, so the gateway/public link
# starved (or the PC thermally crashed) before they ever came up.
# Now the link is live first; mining is the last, lightest piece.
# -Only <piece> repairs one piece (and its dependencies) for crash recovery.
# -Only also runs the old numbered tools inside the app (Settings/Plugins):
# node=1, check-seed=2, fund-faucet=3, faucet=4, gateway=5, tunnel=7,
# miner=8, check-earnings=9 (6 stop-seed is stop-all.ps1 -Only seed).
# Same backend, no separate windows, no prompts, no bypass.
# Exit codes: 0 = all running, 2 = degraded (some piece down, named WITH
# its plain reason in the log + app-status.txt), 1 = failed (node/preflight,
# reason in status detail), 3 = another start/stop already running,
# 4 = cancelled by STOP, 5 = node still loading (left running, adopt later).
# v40: every step is visible (STEP n of 6 in log + status line), katd's
# own last error line is IN the status detail (app users have no
# terminal), stale lock/cancel/own-processes are auto-repaired, and a
# katd exit from a corrupt chain index / named wallet / stale lock is
# repaired ONCE automatically (wallets backed up, never deleted).
# Safety: RPC 127.0.0.1:19332 only, faucet 127.0.0.1 only, tunnel exposes
# ONLY the gateway. Chain folder from app\resolve-datadir.ps1
# (KAT_DATADIR > pointer file > default %USERPROFILE%\.kat-testnet,
# exactly as v35 when neither is set), reused, never wiped. An
# invalid pointer/env fails closed - no silent fresh chain on C:.
# Unknown programs holding a port are NEVER killed.
param([string]$Address = '', [int]$Threads = 0, [string]$Mode = '--light',
      [ValidateSet('all','node','miner','faucet','gateway','tunnel',
                   'check-seed','check-earnings','fund-faucet','resync',
                   'connect-seed','import-bootstrap')]
      [string]$Only = 'all', [string]$BootstrapPath = '')
$ErrorActionPreference = 'Continue'
$script:backendStarted = Get-Date
$root    = Split-Path $PSScriptRoot -Parent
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
catch {
  $msg = $_.Exception.Message
  Write-Host $msg
  try {
    $earlyLogs = Join-Path $root 'logs'
    if (-not (Test-Path $earlyLogs)) { New-Item -ItemType Directory -Path $earlyLogs -Force | Out-Null }
    Add-Content -Path (Join-Path $earlyLogs 'app-start.log') -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] [v40] FAILED: $msg"
  } catch {}
  exit 1
}
# v36 identity checks match the RESOLVED chain folder (escaped), so a
# chain on an extra drive under any folder name is still recognised
# as ours; unknown processes are still never killed.
$datadirPattern = [regex]::Escape($datadir)
$conf    = Join-Path $root 'node\kat.conf'
$cli     = Join-Path $root 'node\kat-cli.exe'
$katd    = Join-Path $root 'node\katd.exe'
$minerExe= Join-Path $root 'miner\kat-miner.exe'
$logs    = Join-Path $root 'logs'
$urlFile = Join-Path $datadir 'public-url.txt'          # shared across versions
$legacyUrlFile = Join-Path $root 'tunnel\public-url.txt'
$statusFile = Join-Path $datadir 'app-status.txt'       # shared across versions
$lockFile   = Join-Path $datadir 'backend.lock'         # shared: no cross-version stacking
$cancelFile = Join-Path $datadir 'cancel.flag'          # shared across versions
$firstRunDatadir = -not (Test-Path $datadir)
if ($firstRunDatadir) { New-Item -ItemType Directory -Path $datadir -Force | Out-Null }
$bundledNode = Join-Path $root 'runtime\node.exe'
$nodeExe = if (Test-Path $bundledNode) { $bundledNode } else { (Get-Command node -ErrorAction SilentlyContinue).Source }
if (-not (Test-Path $logs)) { New-Item -ItemType Directory -Path $logs -Force -ErrorAction SilentlyContinue | Out-Null }
# v37 portable: read-only USB / protected package folder must not stop
# node/miner launching just because service logs cannot be written
# beside the app. Fall back to logs beside the chain, then %TEMP%.
try {
  $logProbe = Join-Path $logs '.kat-write-test'
  Set-Content -LiteralPath $logProbe -Value 'ok' -ErrorAction Stop; Remove-Item $logProbe -Force
} catch {
  $logs = Join-Path $datadir 'logs'
  try {
    if (-not (Test-Path $logs)) { New-Item -ItemType Directory -Path $logs -Force -ErrorAction Stop | Out-Null }
    $logProbe = Join-Path $logs '.kat-write-test'
    Set-Content -LiteralPath $logProbe -Value 'ok' -ErrorAction Stop; Remove-Item $logProbe -Force
  } catch { $logs = Join-Path $env:TEMP 'kat-logs'; try { New-Item -ItemType Directory -Path $logs -Force | Out-Null } catch {} }
}
$logFile = Join-Path $logs 'app-start.log'
$script:pkgVersion = 'v46'
# v35/v36 diagnostics: shared across versions in the datadir, so a
# connection failure leaves evidence even if this folder is deleted.
$diagFile = Join-Path $datadir 'diagnostics.log'
if ((Test-Path $diagFile) -and (Get-Item $diagFile).Length -gt 1MB) {
  Move-Item $diagFile "$diagFile.old" -Force -ErrorAction SilentlyContinue
}
if ((Test-Path $logFile) -and (Get-Item $logFile).Length -gt 1MB) {
  Move-Item $logFile "$logFile.old" -Force -ErrorAction SilentlyContinue
}
function Log([string]$m) {
  $line = "[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $m
  Add-Content -Path $logFile -Value $line
  try { Add-Content -Path $diagFile -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] [$script:pkgVersion] $m" } catch {}
  Write-Host $line
}
function Diag([string]$m) {
  try { Add-Content -Path $diagFile -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] [$script:pkgVersion] DIAG $m" } catch {}
}
function Write-Status([string]$state, [string]$step, [string]$detail) {
  $tmp = "$statusFile.tmp"
  $lines = @("state=$state", "step=$step", "detail=$detail",
             "updated=$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))")
  try {
    Set-Content -Path $tmp -Value $lines
    Move-Item $tmp $statusFile -Force
  } catch {}
}
$script:backendDeadline = (Get-Date).AddSeconds(900)  # v38: slow USB node load + tunnel download can exceed the old 330s
$script:deadlineLogged = $false
function Test-Cancelled {
  if (Test-Path $cancelFile) { return $true }
  if ((Get-Date) -gt $script:backendDeadline) {
    if (-not $script:deadlineLogged) {
      $script:deadlineLogged = $true
      Log 'Backend time limit (15 min) reached - ending this job cleanly instead of hanging. Services already up keep running; press START to retry the rest.'
    }
    return $true
  }
  return $false
}
# ---- backend lock: start/stop/heal can never stack or fight ----
# v40: a lock is only held by a powershell actually running
# start-all/stop-all. A reused PID, a dead holder, or a holder whose
# status has not moved in 3 minutes is stale and auto-cleared. A
# genuinely running job gets a 20s grace wait (double-click / heal
# overlap) instead of an instant silent exit 3, and exit 3 now
# writes a plain status the app can show.
$script:lockHeld = $false
function Test-BackendLockAlive([int]$lockPid, [double]$lockAgeMin) {
  if ($lockPid -le 0 -or $lockAgeMin -ge 15) { return $false }
  try {
    $lockProc = Get-CimInstance Win32_Process -Filter "ProcessId=$lockPid" -ErrorAction Stop
    if (-not $lockProc) { return $false }
    return ([string]$lockProc.Name -match '^powershell(\.exe)?$' -and
            [string]$lockProc.CommandLine -match 'start-all\.ps1|stop-all\.ps1')
  } catch {
    $proc = Get-Process -Id $lockPid -ErrorAction SilentlyContinue
    if (-not $proc -or $proc.ProcessName -notmatch '^powershell$') { return $false }
    # Command line unreadable: only trust it while its status moves.
    try {
      if (Test-Path $statusFile) {
        $age = ((Get-Date) - (Get-Item $statusFile).LastWriteTime).TotalSeconds
        return ($age -lt 180)
      }
    } catch {}
    return $false
  }
}
if (Test-Path $lockFile) {
  $lockWaitDeadline = (Get-Date).AddSeconds(20)
  while ($true) {
    $lockPid = 0; $lockAgeMin = 999; $lockWhat = ''
    try {
      $parts = ((Get-Content $lockFile -Raw).Trim() -split '\|')
      $lockPid = [int]$parts[0]; $lockWhat = [string]$parts[1]
      $lockAgeMin = ((Get-Date) - [DateTime]::Parse($parts[2])).TotalMinutes
    } catch {}
    if (-not (Test-BackendLockAlive $lockPid $lockAgeMin)) {
      Log 'Cleared a stale start/stop lock (the earlier job is gone).'
      Remove-Item $lockFile -Force -ErrorAction SilentlyContinue
      break
    }
    if ((Get-Date) -ge $lockWaitDeadline) {
      $busyMsg = "Another KAT start/stop ($lockWhat) is already running - wait for it to finish, then press START again. Nothing was started twice."
      Log $busyMsg
      Write-Status 'starting' 'busy' $busyMsg
      exit 3
    }
    Log 'Another START/STOP is finishing - waiting a few seconds instead of stacking...'
    Start-Sleep -Seconds 2
    if (-not (Test-Path $lockFile)) { break }
  }
}
Set-Content -Path $lockFile -Value "$PID|start-$Only|$((Get-Date).ToString('o'))"
$script:lockHeld = $true
function Exit-Backend([int]$code) {
  if ($script:lockHeld) { Remove-Item $lockFile -Force -ErrorAction SilentlyContinue }
  exit $code
}
# v37: terminating backend errors leave a plain status + log line
# instead of a terminal that closes fast with no connection/no reason.
trap {
  $trapMsg = $_.Exception.Message
  try { Log "FAILED: $trapMsg" } catch {}
  try { Write-Status 'failed' 'backend' "Backend problem: $trapMsg - press START again; if it repeats, the Plugins log has the detail." } catch {}
  Exit-Backend 1
}
Write-KatChainMarker $datadir
# v38: say WHERE things are, on screen, every START - no log digging
# to work out which drive the app/chain actually used.
Log "App folder: $root"
if ($script:KatDatadirNote) { Log $script:KatDatadirNote }
Log "Chain folder: $datadir"
# v40 plain note: app on D: + existing chain on C: is CORRECT
# adoption (never strand wallets by starting fresh beside the app),
# but say so, and name the portable move, instead of looking wrong.
try {
  $appDrive = ([System.IO.Path]::GetPathRoot($root)).TrimEnd('\')
  $chainDrive = ([System.IO.Path]::GetPathRoot($datadir)).TrimEnd('\')
  if ($appDrive -and $chainDrive -and $appDrive -ine $chainDrive) {
    Log "Note: the app is on $appDrive but your existing chain (blocks + wallets) is on $chainDrive at $datadir - KAT is using that chain so nothing is stranded. To carry the chain on the app drive instead, press STOP, then Settings > Move chain to extra drive and pick a folder beside the app; the old folder stays as backup."
  }
} catch {}
try {
  $dd = New-Object System.IO.DriveInfo((Split-Path $datadir -Qualifier))
  if ($dd.DriveType -eq 'Removable') {
    Log 'Chain is on a removable/USB drive: first START can take a few minutes while the node loads - KAT waits and shows progress. Do not unplug until STOPPED.'
  }
} catch {}
# v40: a cancel.flag left by an earlier STOP poisoned every later
# numbered/heal start (instant 'cancelled', node never launched).
# A cancel written BEFORE this backend started is stale - clear it.
# A STOP pressed during THIS run writes a newer file and still wins.
if (Test-Path $cancelFile) {
  try {
    if ((Get-Item $cancelFile).LastWriteTime -lt $script:backendStarted.AddSeconds(-2)) {
      Remove-Item $cancelFile -Force -ErrorAction SilentlyContinue
      Log 'Cleared an old STOP cancel flag from an earlier run.'
    }
  } catch {}
}

# v20 FIX: -rpcclienttimeout=3. Without it kat-cli waits ~900s on an
# unresponsive node, so START hung at 'Starting...' and STOP-cancel
# (checked between calls) never got a chance - 'Cancelling...' forever.
$cliArgs = @("-chain=test", "-datadir=$datadir", "-conf=$conf", '-rpcconnect=127.0.0.1', '-rpcport=19332', '-rpcclienttimeout=3')
function Invoke-Cli([string[]]$a) {
  $out = & $cli @cliArgs @a 2>$null
  return @{ Out = ($out -join "`n"); Code = $LASTEXITCODE }
}
function Test-Rpc {
  # v40: no cookie yet = node not up / still loading. Do not probe
  # with kat-cli and surface its cookie error as a failure reason.
  if (-not (Test-Path -LiteralPath (Join-Path $datadir 'testnet3\.cookie'))) { return $false }
  return ((Invoke-Cli @('getblockcount')).Code -eq 0)
}
# v38: errors are SHOWN, never 'go look at a log'. Last lines of a
# service log / node debug.log go straight into this terminal + the
# app status line.
function Get-LogTail([string]$path, [int]$n = 6) {
  try {
    if (-not (Test-Path -LiteralPath $path)) { return @() }
    return @(Get-Content -LiteralPath $path -Tail $n -ErrorAction Stop |
      ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
  } catch { return @() }
}
function Show-LogTail([string]$label, [string]$path, [int]$n = 6) {
  $tail = @(Get-LogTail $path $n)
  if ($tail.Count -eq 0) { Log "$label : (no error lines - file empty or not created yet)"; return '' }
  Log "$label last lines:"
  foreach ($line in $tail) { Log "  $line" }
  return $tail[-1]
}
function Get-LastErrorLine([string[]]$lines) {
  $clean = @($lines | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
  if ($clean.Count -eq 0) { return '' }
  $hits = @($clean | Where-Object { $_ -match '(?i)error|failed|corrupt|unable|cannot|exception|denied|invalid' })
  if ($hits.Count -gt 0) { return $hits[-1] }
  return $clean[-1]
}
function Get-KatdFailureKind([string]$text) {
  # Classify a katd exit from its own error text so v40 can repair
  # the safe cases once, automatically, and name the rest plainly.
  $wallet = ''
  if ($text -match '(?i)wallet[^\r\n]*\b(faucet|miner)\b|\b(faucet|miner)\b[^\r\n]*wallet') {
    $wallet = if ($Matches[1]) { $Matches[1].ToLower() } else { $Matches[2].ToLower() }
  }
  # v40: 'Error: txindex best block of index not found. Please
  # rebuild the index.' (seen live 2026-12-23, chain on C:, app on
  # D:) matched NO kind, so no repair ran and the secondary cookie
  # error was all the user saw. txindex is a derived index only:
  # rename it to a dated .broken backup, katd rebuilds it from the
  # blocks. Blocks/wallets/chainstate are never touched.
  if ($text -match '(?i)txindex|best block of index not found|rebuild (the )?index|index.*not found') {
    return @{ Kind = 'txindex'; Wallet = $wallet }
  }
  if ($text -match '(?i)corrupted block database|error opening block database|block database.*corrupt|database.*corrupt|chainstate.*corrupt|corrupt.*chainstate') {
    return @{ Kind = 'corrupt-db'; Wallet = $wallet }
  }
  if ($text -match '(?i)error loading wallet|failed to load wallet|wallet.*(corrupt|failed|error)|error.*wallet\.dat') {
    return @{ Kind = 'wallet-load'; Wallet = $wallet }
  }
  if ($text -match '(?i)cannot obtain a lock|unable to lock|lock on data directory|\.lock.*(held|exists)') {
    return @{ Kind = 'datadir-lock'; Wallet = $wallet }
  }
  if ($text -match '(?i)unable to bind|failed to listen|bind.*(failed|error)|address already in use') {
    return @{ Kind = 'bind'; Wallet = $wallet }
  }
  if ($text -match '(?i)access is denied|permission denied|operation did not complete successfully because the file contains a virus') {
    return @{ Kind = 'access-denied'; Wallet = $wallet }
  }
  return @{ Kind = 'unknown'; Wallet = $wallet }
}
# RPC warmup is NOT failure: on an external/USB drive katd can spend
# minutes loading block index / chainstate / txindex / wallets while
# RPC answers error -28 'Loading...'. v37 counted that as 'did not
# answer in 60s' and a second START could kill the loading node.
function Get-RpcState {
  # v40: katd creates testnet3\.cookie only once RPC auth is ready.
  # Probing with kat-cli before that prints 'Could not locate RPC
  # credentials. No authentication cookie...' - that is NORMAL
  # loading, not an error, and it hid the real katd exit reason.
  # Wait for the cookie file; never invoke cli without it.
  $cookieFile = Join-Path $datadir 'testnet3\.cookie'
  if (-not (Test-Path -LiteralPath $cookieFile)) {
    return @{ State = 'waiting-cookie'; Detail = 'waiting for the node to finish loading (RPC cookie not created yet - normal)' }
  }
  $out = & $cli @cliArgs getblockcount 2>&1
  $code = $LASTEXITCODE
  $text = (($out | ForEach-Object { [string]$_ }) -join "`n").Trim()
  if ($code -eq 0) { return @{ State = 'up'; Detail = $text } }
  if ($text -match '(?i)could not locate RPC credentials|no authentication cookie') {
    return @{ State = 'waiting-cookie'; Detail = 'waiting for the node to finish loading (RPC cookie not created yet - normal)' }
  }
  if ($text -match 'error code:\s*-28|Loading|Verifying|Rewinding|Rescanning|warming up|not yet loaded') {
    $line = (($text -split "`n") | Where-Object { $_ -match 'Loading|Verifying|Rewinding|Rescanning|warming|error message' } |
      Select-Object -First 1)
    if (-not $line) { $line = 'node is loading' }
    $line = ([string]$line) -replace '^error message:\s*',''
    return @{ State = 'warmup'; Detail = ([string]$line).Trim() }
  }
  return @{ State = 'down'; Detail = $text }
}
# Wait for RPC with visible progress. $proc (optional) = the katd we
# just launched: if it exits, fail FAST and show its error lines here.
function Wait-NodeRpc([int]$seconds, $proc = $null) {
  $started = Get-Date; $lastNote = [DateTime]::MinValue; $lastDetail = ''
  $downSince = $null; $hungNoted = $false
  $debugLog = Join-Path $datadir 'testnet3\debug.log'
  while (((Get-Date) - $started).TotalSeconds -lt $seconds) {
    if (Test-Cancelled) { return 'cancelled' }
    $st = Get-RpcState
    if ($st.State -eq 'up') { return 'up' }
    if ($st.Detail) { $lastDetail = $st.Detail }
    if ($st.State -eq 'down') {
      if (-not $downSince) { $downSince = Get-Date }
    } else { $downSince = $null }
    # waiting-cookie / warmup = loading. Only a real 'down' (cookie
    # present, RPC refused) can ever count toward hung detection.
    # v40 hung-node repair: a PRE-EXISTING katd that never binds RPC
    # (connection refused, not -28 warmup) and whose debug.log has
    # not moved in 60s is hung, not loading. Waiting the full
    # 5 minutes looked like 'START does nothing'. A fresh katd we
    # just launched is never declared hung here - it may be in
    # early init / AV scan; its exit is fail-fast above.
    # v40: a pre-existing katd stuck BEFORE creating its cookie is
    # also hung if debug.log is stale - waiting-cookie must not
    # disable hung detection, it only stops the cookie error noise.
    $stuckNoCookie = (-not $proc -and $st.State -eq 'waiting-cookie' -and ((Get-Date) - $started).TotalSeconds -gt 90)
    if ((-not $proc -and $downSince -and ((Get-Date) - $downSince).TotalSeconds -gt 90) -or $stuckNoCookie) {
      $debugAge = 9999
      try { if (Test-Path $debugLog) { $debugAge = ((Get-Date) - (Get-Item $debugLog).LastWriteTime).TotalSeconds } } catch {}
      if ($debugAge -gt 60) {
        Log "Existing katd is hung: RPC refused for 90s+ and debug.log has not moved in $([int]$debugAge)s. Restarting that stale KAT node (chain/wallets kept)."
        [void](Show-LogTail 'debug.log' $debugLog 6)
        return 'hung'
      }
    }
    if ($proc) {
      try { $proc.Refresh() } catch {}
      if ($proc.HasExited) {
        Log "Node process exited (code $($proc.ExitCode)) before RPC came up. Its error lines:"
        [void](Show-LogTail 'node.err.log' (Join-Path $logs 'node.err.log'))
        [void](Show-LogTail 'debug.log' (Join-Path $datadir 'testnet3\debug.log') 8)
        return 'exited'
      }
    }
    if (((Get-Date) - $lastNote).TotalSeconds -ge 15) {
      $lastNote = Get-Date
      $elapsed = [int]((Get-Date) - $started).TotalSeconds
      $dbgTail = @(Get-LogTail $debugLog 1)
      # v40: never surface the cookie-missing cli error as the
      # loading note - it is secondary noise while katd loads (or
      # after it exited for a real reason, shown from debug.log).
      $dbgLine = if ($dbgTail.Count -gt 0) { [string]$dbgTail[0] } else { '' }
      if ($dbgLine -match '(?i)could not locate RPC credentials|no authentication cookie') { $dbgLine = '' }
      $note = if ($st.State -eq 'warmup' -or $st.State -eq 'waiting-cookie') { $lastDetail }
              elseif ($dbgLine) { "katd says: $dbgLine" }
              else { 'waiting for node RPC on 127.0.0.1:19332' }
      Log "Node loading... ${elapsed}s elapsed (external/USB drives can take a few minutes on first START). $note"
      Write-Status 'starting' 'node' "Node loading (${elapsed}s) - $note"
    }
    Start-Sleep -Seconds 2
  }
  $st = Get-RpcState
  if ($st.State -eq 'up') { return 'up' }
  if ($st.Detail) { $lastDetail = $st.Detail }
  $script:nodeWaitDetail = $lastDetail
  if ($st.State -eq 'waiting-cookie') { return 'warmup' }
  return $st.State   # 'warmup' = still loading, 'down' = never answered
}
function Get-Json($url) {
  try {
    $req = [System.Net.HttpWebRequest]::Create($url)
    $req.Timeout = 400; $req.ReadWriteTimeout = 400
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
function Get-ProcCmdline($procId) {
  try {
    $p = Get-CimInstance Win32_Process -Filter "ProcessId=$procId" -ErrorAction Stop
    return [string]$p.CommandLine
  } catch { return '' }
}
function Start-Min([string]$file, [string[]]$a, [string]$workdir, [string]$logname) {
  Start-Process -FilePath $file -ArgumentList $a -WorkingDirectory $workdir `
    -WindowStyle Minimized `
    -RedirectStandardOutput (Join-Path $logs "$logname.log") `
    -RedirectStandardError  (Join-Path $logs "$logname.err.log") | Out-Null
}
function Start-MinProc([string]$file, [string[]]$a, [string]$workdir, [string]$logname) {
  return Start-Process -FilePath $file -ArgumentList $a -WorkingDirectory $workdir `
    -WindowStyle Minimized -PassThru `
    -RedirectStandardOutput (Join-Path $logs "$logname.log") `
    -RedirectStandardError  (Join-Path $logs "$logname.err.log")
}
function Wait-Until([scriptblock]$test, [int]$seconds) {
  $deadline = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $deadline) {
    if (Test-Cancelled) { return $false }
    if (& $test) { return $true }
    Start-Sleep -Milliseconds 500
  }
  return [bool](& $test)
}
$script:down = @()
$script:downReasons = @()
function Mark-Down([string]$piece, [string]$why) {
  $script:down += $piece
  $script:downReasons += "$piece - $why"
  Log "DEGRADED: $piece is down - $why"
}

# ================= NUMBERED CHECKS (2 + 9, read-only) =================
# These report only; they start/stop nothing. Results go to the app log
# (Settings/Plugins) and the status line. No send/paste instructions.
if ($Only -eq 'check-seed' -or $Only -eq 'check-earnings') {
  $heightOut = Invoke-Cli @('getblockcount')
  $nodeUp = ($heightOut.Code -eq 0)
  if ($Only -eq 'check-seed') {
    Log '2 CHECK SEED - reporting only, nothing started or stopped.'
    if ($nodeUp) {
      $height = $heightOut.Out.Trim()
      $info = $null; $peers = '?'
      try { $info = (Invoke-Cli @('getblockchaininfo')).Out | ConvertFrom-Json } catch {}
      $pc = Invoke-Cli @('getconnectioncount')
      if ($pc.Code -eq 0) { $peers = $pc.Out.Trim() }
      $chain = if ($info -and $info.chain) { $info.chain } else { 'test' }
      $diff  = if ($info -and $null -ne $info.difficulty) { $info.difficulty } else { '?' }
      Log "Node: Running - chain $chain, height $height, peers $peers, difficulty $diff (RPC 127.0.0.1:19332 only)."
      if ($peers -eq '0') { Log 'Peers 0 = NOT connected to the seed. Press START (v38 dials IP + hostname with retries and writes diagnostics.log in the chain folder). Solo mining still works, but nothing syncs.' }
      try {
        $pi = (Invoke-Cli @('getpeerinfo')).Out | ConvertFrom-Json
        foreach ($peer in @($pi)) { Log "Peer: $($peer.addr) inbound=$($peer.inbound) version=$($peer.subver) height=$($peer.startingheight)" }
      } catch {}
      Diag "check-seed height=$height peers=$peers chain=$chain root=$root datadir=$datadir" 
      $detail = "Seed check: node running, height $height, peers $peers. Full report in the Settings/Plugins log."
    } else {
      Log 'Node: Stopped - RPC 127.0.0.1:19332 is not answering. Press 1 Start seed (or START for everything).'
      $detail = 'Seed check: node is stopped. Press 1 Start seed, or START for everything.'
    }
    $lan = @()
    try {
      $lan = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop |
        Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254*' } |
        Select-Object -ExpandProperty IPAddress)
    } catch {}
    if ($lan.Count -gt 0) { Log "LAN IP (router forwards P2P 19333 to this): $($lan -join ', ')" }
    else { Log 'LAN IP: not found (check your network connection).' }
    $pub = $null
    try { $pub = (Invoke-RestMethod -Uri 'https://api.ipify.org' -TimeoutSec 5).ToString().Trim() } catch {}
    if ($pub -match '^\d+\.\d+\.\d+\.\d+$') { Log "Public IP: $pub (for your own router/port-forward check)" }
    else { Log 'Public IP: unknown (offline, or the lookup timed out). Local mining is unaffected.' }
    Write-Status 'check' 'check-seed' $detail
    Exit-Backend 0
  }
  Log '9 CHECK EARNINGS - reporting only, nothing started or stopped.'
  if (-not $nodeUp) {
    Log 'Node is stopped, so balances cannot be read. Press 1 Start seed (or START), then check again.'
    Write-Status 'check' 'check-earnings' 'Earnings check: node is stopped - start it, then check again.'
    Exit-Backend 0
  }
  Log "Chain height: $($heightOut.Out.Trim()) (faucet coins mature at height 101 / 100 confirmations)."
  $summary = @()
  foreach ($w in 'faucet','miner') {
    Invoke-Cli @('loadwallet', $w) | Out-Null
    $bal = Invoke-Cli @("-rpcwallet=$w", 'getbalances')
    $parsed = $null
    if ($bal.Code -eq 0) { try { $parsed = $bal.Out | ConvertFrom-Json } catch {} }
    if ($parsed -and $parsed.mine) {
      $trusted  = [double]$parsed.mine.trusted
      $immature = [double]$parsed.mine.immature
      Log ("{0} wallet: spendable {1:N3} KAT, immature {2:N3} KAT (immature matures after 100 confirmations)." -f $w, $trusted, $immature)
      $summary += ("{0} {1:N3} spendable / {2:N3} immature KAT" -f $w, $trusted, $immature)
    } else {
      Log "$w wallet: not created yet - press START (or 8 Mine KAT) and it is made for you."
      $summary += "$w not created yet"
    }
  }
  Log 'Mined to your own tkat1 address instead? That balance lives in that wallet.'
  Log 'Each block pays 12.375 KAT. Testnet coins have NO value.'
  Write-Status 'check' 'check-earnings' ("Earnings: " + ($summary -join '; ') + '. Full report in the Settings/Plugins log.')
  Exit-Backend 0
}

# ================= PREFLIGHT =================
Write-Status 'starting' 'preflight' 'Checking the package and your chain folder...'
Log "START ($Only) pressed. Checking first, then starting in dependency order..."
if ($Only -eq 'all') { Log 'ONE START checklist: node -> wallets -> faucet -> gateway -> public link -> miner last (thermal-safe). No Advanced files needed.' }
$required = @('node\katd.exe','node\kat-cli.exe','node\kat.conf','miner\kat-miner.exe',
  'faucet\src\server.js','faucet\config.json','gateway\testnet-gateway.mjs','gateway\runestone.js','gateway\rune-indexer.js','gateway\markets.js','gateway\kat-domains.js',
  'tunnel\start-tunnel.ps1','app\kat-app.ps1','app\resolve-datadir.ps1')
$missing = @($required | Where-Object { -not (Test-Path (Join-Path $root $_)) })
if ($missing.Count -gt 0) {
  $msg = "Package is incomplete - missing: $($missing -join ', '). Re-unzip the full v46 package into a new folder. Your chain in $datadir is untouched."
  Log "FAILED: $msg"; Write-Status 'failed' 'preflight' $msg; Exit-Backend 1
}
$firstRun = $firstRunDatadir
try {
  if ($firstRun) { New-Item -ItemType Directory -Path $datadir | Out-Null }
  $probe = Join-Path $datadir '.kat-write-test'
  Set-Content -Path $probe -Value 'ok'; Remove-Item $probe -Force
} catch {
  $msg = "Cannot write to your chain folder $datadir. Check the folder permissions / antivirus, then press START again."
  Log "FAILED: $msg"; Write-Status 'failed' 'preflight' $msg; Exit-Backend 1
}
if ($firstRun) { Log "First run: created chain + wallet folder $datadir (kept across versions, never wiped)." }
try {
  $drive = New-Object System.IO.DriveInfo((Split-Path $datadir -Qualifier))
  $freeMB = [Math]::Floor($drive.AvailableFreeSpace / 1MB)
  if ($freeMB -lt 200) {
    $msg = "Only $freeMB MB free on this drive - KAT needs room for the chain. Free some space, then press START."
    Log "FAILED: $msg"; Write-Status 'failed' 'preflight' $msg; Exit-Backend 1
  } elseif ($freeMB -lt 1024) { Log "WARNING: only $freeMB MB free on this drive - the chain will grow. Consider freeing space." }
} catch {}
if (-not $nodeExe) {
  Log 'Bundled runtime missing (runtime\node.exe) and no Node.js on this PC - faucet/gateway/public link cannot run. Re-unzip the full v46 package.'
}
# v40: unblock our own binaries/scripts (Mark-of-the-Web from the
# zip download). On a new external/USB folder SmartScreen/AV could
# silently stop katd.exe/miner/node.exe from ever launching while
# the .ps1 files (unblocked since v37) ran fine - app opens, node
# never does. Best effort; a read-only drive just skips it.
try {
  Get-ChildItem -LiteralPath $root -Recurse -Include *.ps1,*.exe,*.dll,*.bat -ErrorAction SilentlyContinue |
    Unblock-File -ErrorAction SilentlyContinue
} catch {}
try {
  $ddInfo = New-Object System.IO.DriveInfo((Split-Path $datadir -Qualifier))
  Log "Chain drive: $($ddInfo.Name) $($ddInfo.DriveType) $($ddInfo.DriveFormat), $([Math]::Floor($ddInfo.AvailableFreeSpace/1GB)) GB free. Write test passed."
  if ($ddInfo.DriveFormat -match 'FAT') {
    Log 'Note: chain is on a FAT/exFAT drive. It works, but NTFS is faster and safer for the chain database - press STOP and wait for Stopped before unplugging, every time.'
  }
} catch {}
Diag "preflight root=$root datadir=$datadir only=$Only"

# ================= NODE =================
# KAT-2026-067 bootstrap peer list: the ONLY public P2P peer today is
# the AWS anchor (IP + hostname = same node). Gateway1/2/3 and the RAK
# Cloudflare tunnels are HTTP read gateways - they do NOT create P2P
# peers and are never dialed as addnode. RAK nodes are LAN/NAT, no
# public P2P address. No home/LAN IP is published; RPC stays local.
# peer-status.ps1 holds the list + safety gate (public, 19333 only);
# fall back to the same two targets if that file is missing.
$script:seedTargets = @('3.143.3.104:19333','testnet-seed.8ie8ieengine.xyz:19333')
try {
  . (Join-Path $PSScriptRoot 'peer-status.ps1')
  $bootstrap = @(Get-KatBootstrapTargets)
  if ($bootstrap.Count -gt 0) { $script:seedTargets = $bootstrap }
} catch {}
function Test-SeedTcp([string]$hostName, [int]$port) {
  # Diagnostic only: proves outbound TCP reachability from this PC.
  # A failure here + peers 0 = firewall/ISP/anchor-down, not katd.
  try {
    $c = New-Object System.Net.Sockets.TcpClient
    $iar = $c.BeginConnect($hostName, $port, $null, $null)
    $ok = $iar.AsyncWaitHandle.WaitOne(3000, $false)
    if ($ok) { $c.EndConnect($iar) }
    $c.Close(); return [bool]$ok
  } catch { return $false }
}
function Dial-Seed {
  # v35 robust dial. v34/v29 dialed ONE hard-coded IP once, waited
  # 12s, then called 0 peers honest/solo and never retried in-run;
  # the app self-heal also ignored 0 peers. Now: IP + hostname,
  # banlist check for the seed, DNS + TCP diagnostics, 3 rounds.
  $pc = Invoke-Cli @('getconnectioncount')
  $peers = if ($pc.Code -eq 0) { [int]$pc.Out.Trim() } else { 0 }
  # v42 ROOT-CAUSE FIX: v41 returned here whenever peers>0. One peer
  # can be the OTHER home PC on the same stale fork (seen live
  # 2026-12-25: h2047 peers=1, canonical h2258+, tip 14.8h old) -
  # the seed was never dialed and stale counted as synced. Now the
  # seed is dialed unless a seed address is already in peerinfo.
  $seedConnected = $false
  try {
    $pi0 = (Invoke-Cli @('getpeerinfo')).Out | ConvertFrom-Json
    foreach ($peer in @($pi0)) {
      Log "Peer: $($peer.addr) inbound=$($peer.inbound) synced_height=$($peer.synced_blocks) starting_height=$($peer.startingheight) version=$($peer.subver)"
      if ([string]$peer.addr -match '^3\.143\.3\.104:') { $seedConnected = $true }
    }
  } catch {}
  if ($seedConnected) {
    Log "Seed peer: anchor already connected (peers $peers)."
    try {
      $pv = ConvertTo-KatPeerListView $pi0
      Log (Format-KatPeerList $pv); Log (Format-KatDiscoveryLabel $pv)
    } catch {}
    return $true
  }
  if ($peers -gt 0) { Log "Peers $peers but the SEED anchor is not one of them - dialing seed anyway (a lone peer can be a stale fork). " }
  try {
    $dns = [System.Net.Dns]::GetHostAddresses('testnet-seed.8ie8ieengine.xyz') |
      ForEach-Object { $_.IPAddressToString }
    Log "Seed DNS testnet-seed.8ie8ieengine.xyz -> $($dns -join ', ')"
  } catch { Log "Seed DNS lookup FAILED: $($_.Exception.Message) (IP dial still tried)" }
  Log "Seed TCP probe 3.143.3.104:19333 reachable=$(Test-SeedTcp '3.143.3.104' 19333)"
  try {
    $banned = (Invoke-Cli @('listbanned')).Out
    if ($banned -match '3\.143\.3\.104') {
      Log 'Seed IP was in this node banlist (datadir banlist.dat) - clearing that ban so it can reconnect.'
      Invoke-Cli @('clearbanned') | Out-Null
    }
  } catch {}
  foreach ($round in 1..3) {
    foreach ($target in $script:seedTargets) {
      $r = Invoke-Cli @('addnode', $target, 'add')
      if ($r.Code -ne 0 -and $r.Out -notmatch 'already') {
        Log "Seed dial note ($target add): $($r.Out.Trim())"
      }
      Invoke-Cli @('addnode', $target, 'onetry') | Out-Null
    }
    Log "Dialing seed round $round/3: $($script:seedTargets -join ' + ') (outbound P2P only)..."
    Write-Status 'starting' 'sync' "Connecting to seed testnet-seed.8ie8ieengine.xyz:19333 (round $round/3) - expect seed peer, then headers climb to public tip, then height follows..."
    $deadline = (Get-Date).AddSeconds(10)
    while ((Get-Date) -lt $deadline) {
      if (Test-Cancelled) { return $false }
      # v43: success = the ANCHOR in peerinfo, never just peers>0.
      # v42 returned 'Seed peer CONNECTED' instantly when the other
      # home PC (stale fork peer) was the only peer - seed never
      # actually joined, tip stayed stale, app said all running.
      try {
        $pi = (Invoke-Cli @('getpeerinfo')).Out | ConvertFrom-Json
        foreach ($peer in @($pi)) {
          if ([string]$peer.addr -match '^3\.143\.3\.104:') {
            Log "Seed peer CONNECTED: anchor $($peer.addr) synced_blocks=$($peer.synced_blocks) startingheight=$($peer.startingheight) (peers $(@($pi).Count))."
            return $true
          }
        }
      } catch {}
      Start-Sleep -Milliseconds 750
    }
  }
  Log 'Seed anchor NOT connected after 3 rounds (other peers may exist - they do not count). See the DNS/TCP lines above lines say whether this PC can reach the anchor at all. Local mining continues; the app self-heal re-dials.'
  Diag 'seed dial FAILED after 3 rounds, peers=0'
  return $false
}
function Force-SeedReconnect {
  # v43 stale-tip recovery: a connected-but-not-serving anchor or a
  # stale-fork peer pair can pin headers forever. Drop the anchor
  # connection, clear bans, disconnect non-anchor peers that are
  # not ahead of us, then dial fresh. Wallets/blocks untouched.
  try { Invoke-Cli @('clearbanned') | Out-Null } catch {}
  try {
    $pi = (Invoke-Cli @('getpeerinfo')).Out | ConvertFrom-Json
    $localH = 0
    try { $localH = [int]((Invoke-Cli @('getblockcount')).Out.Trim()) } catch {}
    foreach ($peer in @($pi)) {
      $addr = [string]$peer.addr
      $ahead = ($null -ne $peer.synced_blocks -and [int]$peer.synced_blocks -gt ($localH + 5)) -or
               ($null -ne $peer.startingheight -and [int]$peer.startingheight -gt ($localH + 5))
      if ($addr -match '^3\.143\.3\.104:') {
        Log "Stale recovery: disconnecting anchor $addr for a fresh handshake (synced_blocks=$($peer.synced_blocks))."
        Invoke-Cli @('disconnectnode', $addr) | Out-Null
      } elseif (-not $ahead) {
        Log "Stale recovery: disconnecting non-anchor peer $addr (synced_blocks=$($peer.synced_blocks), not ahead of local $localH - possible stale fork)."
        Invoke-Cli @('disconnectnode', $addr) | Out-Null
      }
    }
  } catch {}
  foreach ($target in $script:seedTargets) {
    Invoke-Cli @('addnode', $target, 'remove') | Out-Null
  }
  Start-Sleep -Seconds 2
  return Dial-Seed
}

# ================= v44 CONNECT SEED NOW + FORK CHECK =================
# v43 proof (2026-12-25): STALE/FORK local h2047 tip 15.4h, public
# h2277, peers 1, seed force-reconnect x3 failed, miner held. Safe
# resync/reindex cannot fix a peer/fork problem. v44 gives one
# button with an exact verdict per step, and a best-hash fork check
# against the public gateway block at the LOCAL height.
function Get-PublicJson([string]$path) {
  try {
    $req = [System.Net.HttpWebRequest]::Create("https://gateway.8ie8ieengine.xyz$path")
    $req.Timeout = 8000; $req.ReadWriteTimeout = 8000
    $resp = $req.GetResponse()
    $reader = New-Object System.IO.StreamReader($resp.GetResponseStream())
    $body = $reader.ReadToEnd(); $reader.Close(); $resp.Close()
    return ($body | ConvertFrom-Json)
  } catch { return $null }
}
function Get-ForkVerdict {
  # Returns a one-line verdict; logs the evidence. Same hash at the
  # local height on the public chain = behind, NOT a fork (the
  # h2047 case: public block 2047 hash matched the local tip).
  $localH = 0; $localHash = ''
  try {
    $info = (Invoke-Cli @('getblockchaininfo')).Out | ConvertFrom-Json
    $localH = [int]$info.blocks; $localHash = [string]$info.bestblockhash
  } catch { return 'FORK CHECK UNKNOWN: node RPC not answering.' }
  $pub = Get-PublicJson '/status'
  if (-not $pub -or $null -eq $pub.height) {
    return "FORK CHECK UNKNOWN: public gateway unreachable (local h$localH $($localHash.Substring(0,[Math]::Min(16,$localHash.Length)))...). Check internet."
  }
  $pubH = [int]$pub.height
  if ($localH -gt $pubH) {
    $atPub = ''
    try { $atPub = (Invoke-Cli @('getblockhash', "$pubH")).Out.Trim() } catch {}
    if ($atPub -and $pub.bestHash -and $atPub -eq [string]$pub.bestHash) {
      return "SAME CHAIN, LOCAL AHEAD: local h$localH, public h$pubH, hash at public height matches. Your node is ahead of the anchor - peers should sync FROM you."
    }
    return "POSSIBLE FORK: local h$localH is ahead of public h$pubH but hash at h$pubH differs (local $($atPub.Substring(0,[Math]::Min(16,$atPub.Length)))... vs public $([string]$pub.bestHash)). Do not mine until resolved - Import Bootstrap or ask SideKick."
  }
  $blk = Get-PublicJson "/block/$localH"
  if (-not $blk -or -not $blk.block -or -not $blk.block.hash) {
    return "FORK CHECK UNKNOWN: public block $localH not readable (local h$localH, public h$pubH)."
  }
  if ([string]$blk.block.hash -eq $localHash) {
    if ($localH -eq $pubH) { return "IN SYNC: local h$localH = public h$pubH, best hash matches." }
    return "SAME CHAIN, BEHIND: local h$localH hash matches public block $localH; public tip h$pubH ($($pubH-$localH) blocks ahead). Not a fork - this PC just needs a working seed peer or a bootstrap snapshot."
  }
  return "FORK: local h$localH hash $($localHash.Substring(0,[Math]::Min(16,$localHash.Length)))... does NOT match public block $localH hash $([string]$blk.block.hash). Miner stays held. Fix = Settings > Import Bootstrap (canonical snapshot) - reindex alone cannot fix a fork."
}
function Write-PeerTable([int]$localH) {
  try {
    $pi = (Invoke-Cli @('getpeerinfo')).Out | ConvertFrom-Json
    if (@($pi).Count -eq 0) { Log 'Peer table: 0 peers.'; return }
    foreach ($peer in @($pi)) {
      $addr = [string]$peer.addr
      $reason = if ($addr -match '^3\.143\.3\.104:') { 'SEED ANCHOR' }
        elseif ($null -ne $peer.synced_blocks -and [int]$peer.synced_blocks -gt ($localH + 5)) { 'ahead of local - useful sync peer' }
        elseif ($peer.inbound) { 'inbound, not ahead - possible stale-fork/LAN peer' }
        else { 'outbound, not ahead - possible stale-fork/LAN peer' }
      Log "Peer: $addr inbound=$($peer.inbound) synced=$($peer.synced_blocks) starting=$($peer.startingheight) subver=$($peer.subver) [$reason]"
    }
  } catch { Log "Peer table unavailable: $($_.Exception.Message)" }
}
function Wait-AnchorPeer([int]$seconds) {
  $deadline = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $deadline) {
    if (Test-Cancelled) { return $null }
    try {
      $pi = (Invoke-Cli @('getpeerinfo')).Out | ConvertFrom-Json
      foreach ($peer in @($pi)) {
        if ([string]$peer.addr -match '^3\.143\.3\.104:') { return $peer }
      }
    } catch {}
    Start-Sleep -Milliseconds 750
  }
  return $null
}
$script:seedReport = ''
function Connect-SeedNow {
  # Exact-result seed connection. Every step logs PASS/FAIL so the
  # verdict names the broken layer: DNS, TCP (firewall/ISP/anchor
  # port), ban, handshake (anchor P2P not accepting), or sync.
  $localH = 0
  try { $localH = [int]((Invoke-Cli @('getblockcount')).Out.Trim()) } catch {}
  Log "CONNECT SEED NOW: local height $localH. Step 1/6 DNS..."
  $dnsOk = $false; $dnsTxt = ''
  try {
    $dns = [System.Net.Dns]::GetHostAddresses('testnet-seed.8ie8ieengine.xyz') |
      ForEach-Object { $_.IPAddressToString }
    $dnsTxt = ($dns -join ', '); $dnsOk = ($dnsTxt -match '3\.143\.3\.104')
    Log "  DNS testnet-seed.8ie8ieengine.xyz -> $dnsTxt $(if ($dnsOk) {'(matches anchor IP)'} else {'(WARNING: not the anchor IP 3.143.3.104 - stale DNS)'})"
  } catch { Log "  DNS FAILED: $($_.Exception.Message) (IP dial still tried)" }
  Log 'Step 2/6 TCP probe outbound 19333 (firewall/antivirus/ISP/anchor port)...'
  $tcpIp = Test-SeedTcp '3.143.3.104' 19333
  $tcpHost = Test-SeedTcp 'testnet-seed.8ie8ieengine.xyz' 19333
  Log "  TCP 3.143.3.104:19333 reachable=$tcpIp ; testnet-seed.8ie8ieengine.xyz:19333 reachable=$tcpHost"
  Log 'Step 3/6 banlist...'
  try {
    $banned = (Invoke-Cli @('listbanned')).Out
    if ($banned -match '3\.143\.3\.104') {
      Log '  Anchor IP was BANNED in this datadir - clearing bans.'
      Invoke-Cli @('clearbanned') | Out-Null
    } else { Log '  Anchor not banned here. (Anchor-side ban cannot be seen from this PC.)' }
  } catch { Log '  Banlist check unavailable - clearing bans anyway.'; try { Invoke-Cli @('clearbanned') | Out-Null } catch {} }
  Log 'Step 4/6 peer table before dial...'
  Write-PeerTable $localH
  Log 'Step 5/6 addnode + onetry (IP + hostname), wait 20s for anchor handshake...'
  foreach ($target in $script:seedTargets) {
    $r = Invoke-Cli @('addnode', $target, 'add')
    if ($r.Code -ne 0 -and $r.Out -notmatch 'already') { Log "  addnode $target note: $($r.Out.Trim())" }
    Invoke-Cli @('addnode', $target, 'onetry') | Out-Null
  }
  $anchor = Wait-AnchorPeer 20
  if (-not $anchor) {
    Log 'Step 6/6 exclusive retry: disconnect non-anchor peers that are not ahead (stale-fork pair), re-dial seed only, wait 20s...'
    try {
      $pi = (Invoke-Cli @('getpeerinfo')).Out | ConvertFrom-Json
      foreach ($peer in @($pi)) {
        $ahead = ($null -ne $peer.synced_blocks -and [int]$peer.synced_blocks -gt ($localH + 5)) -or
                 ($null -ne $peer.startingheight -and [int]$peer.startingheight -gt ($localH + 5))
        if ([string]$peer.addr -notmatch '^3\.143\.3\.104:' -and -not $ahead) {
          Log "  Disconnecting $($peer.addr) (not ahead of local $localH)."
          Invoke-Cli @('disconnectnode', [string]$peer.addr) | Out-Null
        }
      }
    } catch {}
    try { Invoke-Cli @('clearbanned') | Out-Null } catch {}
    foreach ($target in $script:seedTargets) { Invoke-Cli @('addnode', $target, 'onetry') | Out-Null }
    $anchor = Wait-AnchorPeer 20
  }
  Write-PeerTable $localH
  if ($anchor) {
    $script:seedReport = "SEED CONNECTED: anchor $($anchor.addr) startingheight=$($anchor.startingheight) synced=$($anchor.synced_blocks). Headers should climb to the public tip, then height follows. Miner un-holds once the tip is fresh."
    Log $script:seedReport
    return $true
  }
  if (-not $tcpIp -and -not $tcpHost) {
    $script:seedReport = 'SEED NOT REACHABLE: TCP to 3.143.3.104:19333 failed from this PC. Layers: Windows Firewall/antivirus blocking katd.exe outbound, router/ISP blocking 19333, or anchor P2P port closed (AWS security group - SideKick). Fix: allow katd.exe in Windows Firewall (Private+Public), pause antivirus web-shield test, try another network/hotspot to separate PC vs ISP. Bootstrap snapshot import works without P2P.'
  } elseif ($tcpIp -or $tcpHost) {
    $script:seedReport = 'SEED TCP OPEN BUT NO HANDSHAKE: port answers, katd peer never appears. Anchor P2P is not accepting this node (anchor-side ban, maxconnections full, anchor katd down while gateway stays up, or version/message-start mismatch). SideKick: check anchor getpeerinfo/listbanned/maxconnections and that katd (not just gateway) is running. Bootstrap snapshot import bypasses this.'
  } else {
    $script:seedReport = 'SEED NOT CONNECTED: see DNS/TCP lines above.'
  }
  Log $script:seedReport
  return $false
}
function Wait-NodeSync {
  $seedOk = Dial-Seed
  # v22 honest sync: solo seed (0 peers) has nobody to sync from - say
  # so and move on, never 'syncing' forever. With peers and headers
  # ahead of blocks, wait (bounded, STOP cancels) with progress, so
  # the miner is not started into a half-synced node and left to fail.
  $deadline = (Get-Date).AddSeconds(180); $lastLog = [DateTime]::MinValue  # v38: USB sync gets time
  while ($true) {
    $info = $null
    try { $info = (Invoke-Cli @('getblockchaininfo')).Out | ConvertFrom-Json } catch {}
    if (-not $info) { return }
    $blocks = [int]$info.blocks; $headers = [int]$info.headers
    $pc = Invoke-Cli @('getconnectioncount')
    $peers = if ($pc.Code -eq 0) { [int]$pc.Out.Trim() } else { 0 }
    if ($peers -eq 0) {
      # v35: 0 peers is a named degraded state, not silent solo.
      Mark-Down 'seed peer' "0 peers after dialing IP + hostname (height $blocks local only, nothing syncing). Check internet/firewall; DNS/TCP evidence is in the lines above. App self-heal re-dials."
      return
    }
    if ($headers -le $blocks) {
      # v42: headers==blocks is NOT synced when the tip is old.
      # Tip age + best hash + public height decide stale/fork.
      $tipAge = $null; $bestHash = ''
      try {
        $bestHash = [string]$info.bestblockhash
        $hdr = (Invoke-Cli @('getblockheader', $bestHash)).Out | ConvertFrom-Json
        if ($hdr.time) { $tipAge = [int]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - [long]$hdr.time) }
      } catch {}
      $pubHeight = $null
      try {
        $pub = Get-Json 'https://gateway.8ie8ieengine.xyz/status'
        if ($pub -and $null -ne $pub.height) { $pubHeight = [int]$pub.height }
      } catch {}
      $ageTxt = if ($null -ne $tipAge) { "$([Math]::Round($tipAge/3600,1))h old" } else { 'age unknown' }
      $pubTxt = if ($null -ne $pubHeight) { ", public chain height $pubHeight" } else { '' }
      Log "Node tip: height $blocks besthash $($bestHash.Substring(0,[Math]::Min(16,$bestHash.Length)))... tip $ageTxt, peers $peers$pubTxt."
      $stale = ($null -ne $tipAge -and $tipAge -gt 900) -or
               ($null -ne $pubHeight -and ($pubHeight - $blocks) -gt 5)
      if (-not $stale) {
        Log "Node sync: synced at height $blocks (peers $peers)."
        return
      }
      if ($script:staleCycles -lt 3) {
        $script:staleCycles++
        Log "STALE TIP WARNING (recovery $($script:staleCycles)/3): local height $blocks ($ageTxt$pubTxt) - isolated or fork. Force-reconnecting seed (drop stale peers + fresh anchor handshake), waiting up to 60s for headers to advance..."
        Write-Status 'starting' 'sync' "Stale tip: local height $blocks ($ageTxt$pubTxt). Force-reconnecting seed (try $($script:staleCycles)/3)..."
        [void](Force-SeedReconnect)
        $waitUntil = (Get-Date).AddSeconds(60)
        while ((Get-Date) -lt $waitUntil -and -not (Test-Cancelled)) {
          Start-Sleep -Seconds 3
          try {
            $info2 = (Invoke-Cli @('getblockchaininfo')).Out | ConvertFrom-Json
            if ([int]$info2.headers -gt $blocks) {
              Log "Headers advancing after seed re-dial: $($info2.blocks) of $($info2.headers) - syncing for real now."
              break
            }
          } catch {}
        }
        continue
      }
      $script:nodeStale = $true
      $verdict = Get-ForkVerdict
      Log "Fork check: $verdict"
      Mark-Down 'node sync' "STALE/FORK WARNING: local height $blocks, tip $ageTxt$pubTxt, peers $peers. $verdict Miner is HELD so it does not mine a stale template. Next: Settings > Connect Seed Now (exact DNS/TCP/handshake verdict), or Settings > Import Bootstrap (canonical snapshot, works without P2P). Safe resync/reindex alone cannot fix a peer/fork problem. App keeps retrying the seed with backoff - it does not give up after 3 tries."
      return
    }
    if (Test-Cancelled) { return }
    if ((Get-Date) -gt $deadline) {
      Mark-Down 'node sync' "still syncing $blocks of $headers headers after 3 minutes. Services start anyway; the app keeps repairing the miner until sync finishes."
      return
    }
    if (((Get-Date) - $lastLog).TotalSeconds -ge 10) {
      $lastLog = Get-Date
      Log "Node syncing: $blocks of $headers headers (peers $peers) - waiting, STOP cancels..."
      Write-Status 'starting' 'sync' "Syncing $blocks of $headers headers (peers $peers)..."
    }
    Start-Sleep -Seconds 2
  }
}
$script:nodeStillLoading = $false
$script:nodeStale = $false
$script:staleCycles = 0
$script:nodeExtraArgs = @()
function Stop-StaleOwnKatd {
  # Identity-checked stale-node repair: katd.exe is OUR program name
  # and these are OUR fixed ports. A katd that is not answering RPC
  # (caller verified) and either uses this datadir, lives in a KAT
  # package folder, or holds 19332/19333 is a stale KAT node - close
  # it so a fresh one can bind. Anything else is never touched.
  $stopped = $false
  $portPids = @((Get-ListenerPids 19332) + (Get-ListenerPids 19333))
  try {
    foreach ($kp in @(Get-CimInstance Win32_Process -Filter "Name='katd.exe'" -ErrorAction Stop)) {
      $exe = [string]$kp.ExecutablePath; $cmd = [string]$kp.CommandLine
      if ($cmd -match $datadirPattern -or $exe -match 'KAT-TESTNET-APP|kat-desktop-seed' -or
          $portPids -contains [int]$kp.ProcessId) {
        Log "Closing stale KAT node katd.exe (PID $($kp.ProcessId), $exe) - it was not answering RPC. Chain/wallets kept."
        Stop-Process -Id ([int]$kp.ProcessId) -Force -ErrorAction SilentlyContinue
        $stopped = $true
      } else {
        Log "A katd.exe (PID $($kp.ProcessId), $exe) is running but does not look like this KAT app's node - leaving it alone."
      }
    }
  } catch {
    foreach ($proc in @(Get-Process katd -ErrorAction SilentlyContinue)) {
      if ($portPids -contains $proc.Id) {
        Log "Closing stale KAT node katd.exe (PID $($proc.Id)) holding a KAT port but not answering RPC."
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
        $stopped = $true
      }
    }
  }
  if ($stopped) { Start-Sleep -Seconds 2 }
  return $stopped
}
function Ensure-Node {
  Write-Status 'starting' 'node' 'Step 1 of 6: starting the node (the chain)...'
  Log 'STEP 1 of 6: node.'
  Copy-Item $conf (Join-Path $datadir 'kat.conf') -Force
  if (Test-Rpc) {
    # v35 upgrade trap fix: v34 adopted ANY answering katd, so a
    # node left running from an older folder kept its old binary
    # and old conf (no dnsseed) forever. Identity-checked stale
    # binary (this datadir, different exe path) is stopped cleanly
    # via RPC and restarted from THIS package; chain/wallets in
    # the datadir are reused, never wiped. Unknown = adopted.
    $staleNode = $false
    try {
      foreach ($kp in @(Get-CimInstance Win32_Process -Filter "Name='katd.exe'" -ErrorAction Stop)) {
        $exe = [string]$kp.ExecutablePath; $cmd = [string]$kp.CommandLine
        Diag "running katd pid=$($kp.ProcessId) exe=$exe cmd-datadir-match=$($cmd -match $datadirPattern)"
        if ($exe -and $exe -ne $katd -and $cmd -match $datadirPattern) { $staleNode = $true }
      }
    } catch { Diag "katd identity check unavailable: $($_.Exception.Message)" }
    if ($staleNode) {
      Log 'Old katd from another package folder is running - stopping it cleanly and restarting the v46 node (chain + wallets kept in the datadir).'
      Invoke-Cli @('stop') | Out-Null
      if (-not (Wait-Until { -not (Test-Rpc) } 30)) {
        Log 'Old node did not stop in 30s - adopting it rather than killing anything. STOP everything, then START, to upgrade the node.'
        Wait-NodeSync; return $true
      }
      [void](Wait-Until { @(Get-Process katd -ErrorAction SilentlyContinue).Count -eq 0 } 20)
      Start-Sleep -Seconds 2
      # fall through to fresh start below
    } else {
      Log "Node already running - reusing it (height $((Invoke-Cli @('getblockcount')).Out.Trim()))."
      Wait-NodeSync
      return $true
    }
  }
  if (@(Get-Process katd -ErrorAction SilentlyContinue).Count -gt 0) {
    # v38: a katd still LOADING (external/USB) is not a dead katd.
    # Wait for warmup with progress; never kill it for being slow.
    Log 'A katd.exe is running but RPC is not up yet - it may still be loading (external/USB). Waiting up to 5 minutes...'
    $waited = Wait-NodeRpc 300
    if ($waited -eq 'up') { Log 'Node answered - reusing it.'; Wait-NodeSync; return $true }
    if ($waited -eq 'cancelled') { return $false }
    if ($waited -eq 'warmup') {
      $script:nodeStillLoading = $true
      $msg = "Node is still loading after 5 minutes ($script:nodeWaitDetail). It was left running - wait a minute and press START again; KAT will adopt it. Do not unplug the drive."
      Log "STILL LOADING: $msg"; Write-Status 'starting' 'node' $msg; return $false
    }
    # 'hung' (v40, ~90s) or 'down' (full wait): repair the stale
    # own node and fall through to a fresh launch below.
    [void](Stop-StaleOwnKatd)
    if (@(Get-Process katd -ErrorAction SilentlyContinue).Count -gt 0 -and -not (Test-Rpc)) {
      $msg = 'A katd.exe we cannot identify is running but NOT on RPC 19332. Close its window, then press START again. Nothing unknown was killed.'
      Log "BLOCKED: $msg"; Write-Status 'failed' 'node' $msg; return $false
    }
    if (Test-Rpc) { Wait-NodeSync; return $true }
  }
  foreach ($port in 19332,19333) {
    $holders = @(Get-ListenerPids $port)
    if ($holders.Count -eq 0) { continue }
    # A katd.exe holding our port while RPC is down is a stale KAT
    # node (v38 only checked 19332, so a 19333 bind failure killed
    # the new katd with the reason buried in debug.log).
    $foreign = @()
    foreach ($holderPid in $holders) {
      $proc = Get-Process -Id $holderPid -ErrorAction SilentlyContinue
      if ($proc -and $proc.ProcessName -eq 'katd') { [void](Stop-StaleOwnKatd) }
      else { $foreign += $holderPid }
    }
    $holders = @(Get-ListenerPids $port)
    $foreign = @($holders | Where-Object {
      $proc = Get-Process -Id $_ -ErrorAction SilentlyContinue
      -not ($proc -and $proc.ProcessName -eq 'katd') })
    if ($foreign.Count -gt 0) {
      $names = @($foreign | ForEach-Object {
        $proc = Get-Process -Id $_ -ErrorAction SilentlyContinue
        if ($proc) { "$($proc.ProcessName) (PID $_)" } else { "PID $_" } })
      $what = if ($port -eq 19332) { 'node RPC' } else { 'node P2P' }
      $msg = "Port $port ($what) is held by $($names -join ', ') - not KAT, so it was left alone. Close that program or restart the PC, then press START."
      Log "BLOCKED: $msg"; Write-Status 'failed' 'node' $msg; return $false
    }
    if ($holders.Count -gt 0) {
      $msg = "A stale katd.exe still holds port $port and could not be closed. Close its window in Task Manager (katd.exe), wait 10 seconds, then press START."
      Log "BLOCKED: $msg"; Write-Status 'failed' 'node' $msg; return $false
    }
  }
  Log 'Starting node... If Windows Firewall asks, Allow katd on Private networks.'
  Log "Node loading from $datadir - on an external/USB drive this can take a few minutes. Progress shows here; do not close this or unplug the drive."
  # v40 launch + ONE automatic repair retry. katd's own last error
  # line goes into the status detail (the app has no terminal, so
  # 'error lines are shown above' helped nobody). Safe repairs:
  # corrupt chain index -> -reindex-chainstate (wallets untouched);
  # named faucet/miner wallet load failure -> that wallet folder is
  # renamed to a dated .broken backup (never deleted) and recreated;
  # datadir lock -> stale own katd closed. Everything else fails
  # plainly with the reason named.
  $extraArgs = @($script:nodeExtraArgs); $repairsDone = @{}; $txindexRebuild = $false
  while ($true) {
    $nodeProc = $null
    try {
      $nodeProc = Start-MinProc $katd (@('-chain=test', "`"-datadir=$datadir`"", "`"-conf=$conf`"") + $extraArgs) (Join-Path $root 'node') 'node'
    } catch {
      $msg = "Windows would not launch katd.exe ($katd): $($_.Exception.Message) Antivirus/SmartScreen blocking it on this drive is the usual cause - allow katd.exe in your antivirus, then press START again. Chain/wallets were not touched."
      Log "FAILED: $msg"; Write-Status 'failed' 'node' $msg; return $false
    }
    # txindex rebuild / reindex-chainstate can take a while on a
    # big chain or slow drive; progress shows every 15s meanwhile.
    $waitSec = if ($txindexRebuild -or $extraArgs -contains '-reindex-chainstate') { 900 } else { 300 }
    $waited = Wait-NodeRpc $waitSec $nodeProc
    if ($waited -eq 'up') { break }
    if ($waited -eq 'cancelled' -or (Test-Cancelled)) { return $false }
    if ($waited -eq 'warmup') {
      $script:nodeStillLoading = $true
      $msg = "Node is still loading after $([int]($waitSec/60)) minutes ($script:nodeWaitDetail). It was left running - wait a minute and press START again; KAT will adopt it. Do not unplug the drive."
      Log "STILL LOADING: $msg"; Write-Status 'starting' 'node' $msg; return $false
    }
    $errLines = @(@(Get-LogTail (Join-Path $logs 'node.err.log') 10) +
                  @(Get-LogTail (Join-Path $datadir 'testnet3\debug.log') 12))
    $lastErr = Get-LastErrorLine $errLines
    if ($waited -eq 'exited') {
      $fail = Get-KatdFailureKind ($errLines -join "`n")
      # v40: one repair PER KIND (txindex fix may reveal a second,
      # different problem; the same kind never loops).
      if ($fail.Kind -eq 'txindex' -and -not $repairsDone.ContainsKey('txindex')) {
        $txDir = Join-Path $datadir 'testnet3\indexes\txindex'
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $movedTo = $null; $renameErr = ''
        try {
          if (Test-Path -LiteralPath $txDir) {
            $movedTo = "$txDir.broken-$stamp"
            Move-Item -LiteralPath $txDir -Destination $movedTo -ErrorAction Stop
          }
        } catch { $renameErr = $_.Exception.Message; $movedTo = $null }
        if ($movedTo) {
          $repairsDone['txindex'] = $true; $txindexRebuild = $true; $extraArgs = @()
          Log "REPAIR: transaction index (txindex) was broken (katd said: $lastErr). Renamed it to $movedTo (NOT deleted; blocks, chainstate and wallets untouched). Restarting the node - it rebuilds txindex from your blocks, progress shows here, this can take a few minutes."
          Write-Status 'starting' 'node' 'Step 1 of 6: repairing transaction index (txindex) - blocks/wallets untouched, rebuilding from blocks...'
          continue
        }
        if (-not (Test-Path -LiteralPath $txDir)) {
          $repairsDone['txindex'] = $true; $txindexRebuild = $true; $extraArgs = @()
          Log "REPAIR: katd reported a broken txindex (katd said: $lastErr) and no txindex folder is present to back up. Restarting the node so it rebuilds the index from your blocks. Blocks/wallets untouched."
          Write-Status 'starting' 'node' 'Step 1 of 6: rebuilding transaction index (txindex) from blocks - wallets untouched...'
          continue
        }
        $msg = "Transaction index (txindex) is broken and KAT could not rename $txDir to a backup ($renameErr). katd said: $lastErr Close any katd.exe window, then press START again - KAT will rename it to a dated .broken backup and rebuild. Blocks/wallets were not touched."
        Log "FAILED: $msg"; Write-Status 'failed' 'node' $msg; return $false
      }
      if ($fail.Kind -eq 'corrupt-db' -and -not $repairsDone.ContainsKey('corrupt-db')) {
        $repairsDone['corrupt-db'] = $true; $extraArgs = @('-reindex-chainstate')
        Log "REPAIR: chain index looks corrupted (katd said: $lastErr). Rebuilding the index once - wallets untouched, this can take a few minutes on USB."
        Write-Status 'starting' 'node' 'Step 1 of 6: repairing the chain index (wallets untouched)...'
        continue
      }
      if ($fail.Kind -eq 'wallet-load' -and $fail.Wallet -and -not $repairsDone.ContainsKey('wallet-load')) {
        $wdir = Join-Path $datadir "testnet3\wallets\$($fail.Wallet)"
        $wfile = "$wdir.dat"
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $moved = $false
        try {
          if (Test-Path -LiteralPath $wdir) {
            Move-Item -LiteralPath $wdir -Destination "$wdir.broken-$stamp" -ErrorAction Stop; $moved = $true
          } elseif (Test-Path -LiteralPath $wfile) {
            Move-Item -LiteralPath $wfile -Destination "$wfile.broken-$stamp" -ErrorAction Stop; $moved = $true
          }
        } catch { Log "Wallet backup rename failed: $($_.Exception.Message)" }
        if ($moved) {
          $repairsDone['wallet-load'] = $true
          Log "REPAIR: the $($fail.Wallet) wallet would not load (katd said: $lastErr). It was renamed to a .broken-$stamp backup beside the wallets (NOT deleted) and will be recreated fresh. Testnet coins only."
          Write-Status 'starting' 'node' "Step 1 of 6: $($fail.Wallet) wallet backed up as .broken-$stamp, recreating it..."
          continue
        }
      }
      if ($fail.Kind -eq 'datadir-lock' -and -not $repairsDone.ContainsKey('datadir-lock')) {
        if (Stop-StaleOwnKatd) {
          $repairsDone['wallet-load'] = $true
          Log 'REPAIR: another KAT node held the chain-folder lock - closed that stale node, retrying once.'
          continue
        }
      }
      if ($fail.Kind -eq 'bind') {
        $holderNames = @()
        foreach ($port in 19332,19333) {
          foreach ($holderPid in (Get-ListenerPids $port)) {
            $proc = Get-Process -Id $holderPid -ErrorAction SilentlyContinue
            $holderNames += "port $port held by $(if ($proc) { $proc.ProcessName } else { 'unknown' }) (PID $holderPid)"
          }
        }
        $msg = "Node could not bind its ports ($($holderNames -join '; ')). katd said: $lastErr Close that program, then press START. Nothing unknown was killed."
        Log "FAILED: $msg"; Write-Status 'failed' 'node' $msg; return $false
      }
      if ($fail.Kind -eq 'access-denied') {
        $msg = "Windows/antivirus blocked katd.exe on this drive. katd said: $lastErr Allow katd.exe ($katd) in your antivirus / SmartScreen (More info -> Run anyway), then press START again. Chain/wallets were not touched."
        Log "FAILED: $msg"; Write-Status 'failed' 'node' $msg; return $false
      }
    }
    if ($waited -eq 'exited') {
      $msg = "Node exited while starting. katd said: $lastErr Fix that one thing, then press START again. Chain/wallets were not touched."
      Log "FAILED: $msg"; Write-Status 'failed' 'node' $msg; return $false
    }
    $msg = "Node did not answer RPC in $([int]($waitSec/60)) minutes. Last error: $lastErr Press START again; if it repeats, that line is the reason (antivirus blocking katd.exe on this drive is the usual one - allow it, then START)."
    Log "FAILED: $msg"; Write-Status 'failed' 'node' $msg; return $false
  }
  Log "Node UP (height $((Invoke-Cli @('getblockcount')).Out.Trim()))."
  Wait-NodeSync
  return $true
}

# ================= WALLETS =================
$script:faucetAddr = $null
function Ensure-Wallets {
  Write-Status 'starting' 'wallets' 'Step 2 of 6: opening the miner + faucet wallets...'
  Log 'STEP 2 of 6: wallets.'
  $loaded = (Invoke-Cli @('listwallets')).Out
  foreach ($w in 'miner','faucet') {
    if ($loaded -notmatch ('"' + $w + '"')) {
      $r = Invoke-Cli @('loadwallet', $w)
      if ($r.Code -ne 0) { Invoke-Cli @('createwallet', $w) | Out-Null }
    }
  }
  $loaded = (Invoke-Cli @('listwallets')).Out
  if ($loaded -notmatch '"faucet"') {
    [void](Show-LogTail 'debug.log' (Join-Path $datadir 'testnet3\debug.log') 6)
    $wErr = Get-LastErrorLine @(Get-LogTail (Join-Path $datadir 'testnet3\debug.log') 12)
    Mark-Down 'faucet wallet' "the faucet wallet would not load. Node said: $wErr"
    return $false
  }
  $addrFile = Join-Path $datadir 'faucet-address.txt'
  $legacyAddrFile = Join-Path $root 'launcher\faucet-address.txt'
  foreach ($f in @($addrFile, $legacyAddrFile)) {
    if (-not $script:faucetAddr -and (Test-Path $f)) {
      $saved = ((Get-Content $f -Raw).Trim() -replace '\s','')
      $v = Invoke-Cli @('validateaddress', $saved)
      if ($v.Code -eq 0 -and $v.Out -match '"isvalid"\s*:\s*true') { $script:faucetAddr = $saved }
    }
  }
  if (-not $script:faucetAddr) {
    $r = Invoke-Cli @('-rpcwallet=faucet', 'getnewaddress')
    if ($r.Code -eq 0) { $script:faucetAddr = $r.Out.Trim() }
  }
  if ($script:faucetAddr) {
    Set-Content -Path $addrFile -Value $script:faucetAddr
    Set-Content -Path $legacyAddrFile -Value $script:faucetAddr
    Log "Faucet wallet address: $($script:faucetAddr)"
    return $true
  }
  Mark-Down 'faucet wallet' 'could not get a faucet address from the node.'
  return $false
}

# ================= MINER =================
function Ensure-Miner {
  Write-Status 'starting' 'miner' 'Step 5 of 6: starting the miner (thermal-safe, before public link)...'
  Log 'STEP 5 of 6: miner.'
  $mineAddr = ($Address.Trim() -replace '\s','')
  if ($mineAddr) {
    $v = Invoke-Cli @('validateaddress', $mineAddr)
    if (-not ($mineAddr -match '^tkat1' -and $v.Code -eq 0 -and $v.Out -match '"isvalid"\s*:\s*true')) {
      $msg = "Mining address '$mineAddr' is not a valid full tkat1 address, so the miner was NOT started. Fix the address (or clear it to fund the faucet), then press START."
      Log "BLOCKED: $msg"; Write-Status 'degraded' 'miner' $msg
      $script:down += 'miner'; return $false
    }
  }
  if (-not $mineAddr) { $mineAddr = $script:faucetAddr }
  if (-not $mineAddr) { Mark-Down 'miner' 'no valid mining address yet (faucet wallet problem above).'; return $false }
  # v25 thermal-safe: default 1 thread (was cores-2 = near-total CPU
  # saturation and a thermal crash on the operator PC). One-click
  # 'all' is capped at 2 threads unless FULL mode was explicitly
  # chosen on Devices; numbered 8/fund-faucet keep the shown setting.
  if ($Threads -lt 1) { $Threads = 1 }
  if ($Only -eq 'all' -and $Mode -ne '--full' -and $Threads -gt 2) {
    Log "Thermal-safe: one-click mining capped at 2 threads (was $Threads). Raise it on Devices + FULL only if your cooling can take it."
    $Threads = 2
  }
  if ($Mode -ne '--full') { $Mode = '--light' }
  $configFile = Join-Path $datadir 'miner-config.txt'   # shared across versions
  $wantConfig = "$mineAddr|$Threads|$Mode"
  $prevConfig = ''
  if (Test-Path $configFile) { $prevConfig = (Get-Content $configFile -Raw).Trim() }
  $ours = @(); $foreign = @(); $oursCmd = ''
  try {
    foreach ($mp in @(Get-CimInstance Win32_Process -Filter "Name='kat-miner.exe'" -ErrorAction Stop)) {
      $cmd = [string]$mp.CommandLine
      # v22 adoption: a miner from an older package folder is OURS when
      # it is mining this datadir (cookie under the chain folder, RPC 19332).
      # Before, it counted as foreign, START degraded forever, and the
      # only fix looked like clicking old Advanced files.
      $identityOurs = ([string]$mp.ExecutablePath -eq $minerExe) -or
        ($cmd -match $datadirPattern -and $cmd -match '--rpcport\s+19332')
      if ($identityOurs) { $ours += [int]$mp.ProcessId; $oursCmd = $cmd }
      else { $foreign += [int]$mp.ProcessId }
    }
  } catch {
    $ours = @(Get-Process kat-miner -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
  }
  if ($foreign.Count -gt 0 -and $ours.Count -eq 0) {
    Mark-Down 'miner' 'a kat-miner from another folder is already running and was left alone. Stop it there, then press START.'
    return $false
  }
  $cmdMatches = ($oursCmd -match [regex]::Escape($mineAddr)) -and
    ($oursCmd -match "--threads\s+$Threads(\s|$)") -and ($oursCmd -match [regex]::Escape($Mode))
  if ($ours.Count -eq 1 -and ($prevConfig -eq $wantConfig -or $cmdMatches)) {
    Log 'Miner already running with these settings - reusing it (adopted if from an older folder).'
    Set-Content -Path $configFile -Value $wantConfig
    return $true
  }
  if ($ours.Count -gt 0) {
    Log 'Miner running with different settings (or from an older folder) - restarting it identity-checked with the settings shown...'
    foreach ($procId in $ours) { Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Seconds 2
  }
  Log "Starting miner LAST ($Threads threads, $Mode, below-normal priority, rewards -> $mineAddr)..."
  Start-Min $minerExe @('--address', $mineAddr, '--threads', "$Threads", $Mode,
    '--rpcport', '19332', '--cookie', "`"$(Join-Path $datadir 'testnet3\.cookie')`"") `
    (Join-Path $root 'miner') 'miner'
  try { Get-Process kat-miner -ErrorAction SilentlyContinue |
    ForEach-Object { $_.PriorityClass = 'BelowNormal' } } catch {}
  Set-Content -Path $configFile -Value $wantConfig
  Start-Sleep -Seconds 2
  if (@(Get-Process kat-miner -ErrorAction SilentlyContinue).Count -eq 0) {
    $lastErr = Show-LogTail 'miner.err.log' (Join-Path $logs 'miner.err.log')
    Mark-Down 'miner' "it exited right after starting. Last error: $lastErr"
    return $false
  }
  Log 'Miner UP.'
  return $true
}

# ================= FAUCET =================
$script:faucetPort = $null
function Test-FaucetPort($p) {
  $s = Get-Json "http://127.0.0.1:$p/api/faucet/status"
  return ($s -and $s.ok)
}
function Find-Faucet {
  $portFile = Join-Path $datadir 'faucet-port.txt'   # shared across versions
  if (Test-Path $portFile) {
    $saved = (Get-Content $portFile -Raw).Trim()
    if ($saved -match '^\d+$' -and (Test-FaucetPort ([int]$saved))) { return [int]$saved }
  }
  if (Test-FaucetPort 18781) { return 18781 }
  return $null
}
function Ensure-Faucet {
  Write-Status 'starting' 'faucet' 'Step 3 of 6: starting the faucet (this PC only)...'
  Log 'STEP 3 of 6: faucet.'
  if (-not $nodeExe) { Mark-Down 'faucet' 'bundled runtime\node.exe is missing. Re-unzip the full v46 package.'; return $false }
  $fp = Find-Faucet
  if ($fp) {
    $script:faucetPort = $fp
    Set-Content -Path (Join-Path $datadir 'faucet-port.txt') -Value $fp
    Log "Faucet already running on 127.0.0.1:$fp - reusing it."
    return $true
  }
  Log 'Starting faucet (127.0.0.1 only)...'
  $env:KAT_FAUCET_NO_OPEN = '1'
  $env:KAT_DATADIR = $datadir   # v36: faucet cookie follows the chain folder
  Start-Min $nodeExe @('src\server.js') (Join-Path $root 'faucet') 'faucet'
  $deadline = (Get-Date).AddSeconds(45)  # v38: node.exe first load off USB + AV scan
  while ((Get-Date) -lt $deadline -and -not (Test-Cancelled)) {
    $fp = Find-Faucet
    if (-not $fp) { foreach ($p in 18782..18790) { if (Test-FaucetPort $p) { $fp = $p; break } } }
    if ($fp) { break }
    Start-Sleep -Milliseconds 500
  }
  if ($fp) {
    $script:faucetPort = $fp
    Set-Content -Path (Join-Path $datadir 'faucet-port.txt') -Value $fp
    Log "Faucet UP: http://127.0.0.1:$fp (this PC only; public claim goes through the gateway)"
    return $true
  }
  $lastErr = Show-LogTail 'faucet.err.log' (Join-Path $logs 'faucet.err.log')
  Mark-Down 'faucet' "it did not answer in 45s. Last error: $lastErr"
  return $false
}

# ================= GATEWAY =================
$script:gatewayPort = $null
function Get-GatewayHealth($p) { return (Get-Json "http://127.0.0.1:$p/health") }
function Ensure-Gateway {
  Write-Status 'starting' 'gateway' 'Step 4 of 6: starting the gateway (explorer + faucet claim)...'
  Log 'STEP 4 of 6: gateway.'
  if (-not $nodeExe) { Mark-Down 'gateway' 'bundled runtime\node.exe is missing. Re-unzip the full v46 package.'; return $false }
  $configFile = Join-Path $datadir 'gateway-config.txt'   # shared across versions
  $wantFaucet = if ($script:faucetPort) { "$($script:faucetPort)" } else { 'none' }
  # v35: stamp includes package + gateway file hash. v34 stamped
  # only port|faucet, so an old gateway was adopted forever and a
  # gateway sync never took effect until a manual stop.
  $gwHash = ''
  try { $gwHash = (Get-FileHash (Join-Path $root 'gateway\testnet-gateway.mjs') -Algorithm SHA256).Hash.Substring(0,12) } catch {}
  $wantCfg = "$script:pkgVersion|$gwHash|$wantFaucet"
  Diag "gateway wantCfg=$wantCfg" 
  foreach ($p in 19887..19896) {
    $h = Get-GatewayHealth $p
    if ($h -and $h.environment -eq 'desktop-testnet-read-only-gateway-tunnel') {
      $savedCfg = ''
      if (Test-Path $configFile) { $savedCfg = (Get-Content $configFile -Raw).Trim() }
      if ($savedCfg -eq "$p|$wantCfg") {
        $script:gatewayPort = $p
        Log "Gateway already running on 127.0.0.1:$p - reusing it."
        return $true
      }
      foreach ($procId in (Get-ListenerPids $p)) {
        if ((Get-ProcCmdline $procId) -match 'testnet-gateway\.mjs') {
          Log 'Gateway is stale (old package/hash or old faucet port) - restarting it identity-checked so this version actually runs...'
          Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue
        }
      }
      Start-Sleep -Seconds 1
      break
    }
  }
  $chosen = $null
  foreach ($p in 19887..19896) {
    $listeners = @(Get-ListenerPids $p)
    if ($listeners.Count -eq 0) { $chosen = $p; break }
    $allOurs = $true
    foreach ($procId in $listeners) {
      if ((Get-ProcCmdline $procId) -notmatch 'testnet-gateway\.mjs') {
        $proc = Get-Process -Id $procId -ErrorAction SilentlyContinue
        $name = if ($proc) { $proc.ProcessName } else { 'unknown' }
        Log "Port $p is held by $name - not ours, leaving it alone. Trying next port..."
        $allOurs = $false
      }
    }
    if ($allOurs) {
      foreach ($procId in $listeners) { Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue }
      Start-Sleep -Seconds 1
      if (@(Get-ListenerPids $p).Count -eq 0) { $chosen = $p; break }
    }
  }
  if (-not $chosen) {
    Mark-Down 'gateway' 'every port 19887-19896 is held by other programs (none were killed). Close one, then press START.'
    return $false
  }
  $env:KAT_RPC_URL = 'http://127.0.0.1:19332'
  $env:KAT_RPC_COOKIE_FILE = Join-Path $datadir 'testnet3\.cookie'
  $env:KAT_GATEWAY_PORT = "$chosen"
  if ($script:faucetPort) { $env:KAT_FAUCET_URL = "http://127.0.0.1:$($script:faucetPort)" }
  else { Remove-Item Env:KAT_FAUCET_URL -ErrorAction SilentlyContinue }
  # FORGE service fee recipient (locked 0.05 KAT/KB inscribe,
  # 0.001 KAT etch flat + network, re-locked 2026-12-18):
  # operator's tkat1p address in datadir\forge-fee-recipient.txt
  # (shared across versions). Missing/invalid = portal refuses FORGE
  # signing fail-closed; never invented here.
  $feeFile = Join-Path $datadir 'forge-fee-recipient.txt'
  if (Test-Path $feeFile) {
    $feeAddr = (Get-Content $feeFile -Raw).Trim()
    if ($feeAddr -match '^tkat1p[ac-hj-np-z02-9]{58}$') { $env:KAT_FORGE_FEE_RECIPIENT = $feeAddr }
    else { Remove-Item Env:KAT_FORGE_FEE_RECIPIENT -ErrorAction SilentlyContinue; Log 'forge-fee-recipient.txt is not a tkat1p address - FORGE signing will refuse.' }
  } else { Remove-Item Env:KAT_FORGE_FEE_RECIPIENT -ErrorAction SilentlyContinue }
  # v35 live-gateway stores live in the datadir (reused across
  # versions), not inside the package folder.
  $env:KAT_RUNE_INDEX_PATH = Join-Path $datadir 'rune-index.jsonl'
  $env:KAT_MARKETS_STORE_PATH = Join-Path $datadir 'markets-store.json'
  if ($script:faucetAddr) { $env:KAT_FAUCET_ADDRESS = $script:faucetAddr }
  $env:KAT_GATEWAY_TRUST_CF_IP = '1'
  $env:KAT_GATEWAY_PUBLIC_TUNNEL = '1'
  Log "Starting gateway on 127.0.0.1:$chosen (read-only; faucet claim proxied with caps)..."
  Start-Min $nodeExe @('testnet-gateway.mjs') (Join-Path $root 'gateway') 'gateway'
  $found = $null
  $deadline = (Get-Date).AddSeconds(25)  # v42: gateway listens first, indexes in background - health is fast or it is broken
  while ((Get-Date) -lt $deadline -and -not (Test-Cancelled) -and -not $found) {
    foreach ($p in 19887..19896) {
      $h = Get-GatewayHealth $p
      if ($h -and $h.environment -eq 'desktop-testnet-read-only-gateway-tunnel') { $found = $p; break }
    }
    if (-not $found) { Start-Sleep -Milliseconds 500 }
  }
  if ($found) {
    $script:gatewayPort = $found
    Set-Content -Path $configFile -Value "$found|$wantCfg"
    Log "Gateway UP on 127.0.0.1:$found."
    return $true
  }
  $lastErr = Show-LogTail 'gateway.err.log' (Join-Path $logs 'gateway.err.log')
  $gwLogTail = Get-LastErrorLine @(Get-LogTail (Join-Path $logs 'gateway.log') 6)
  Mark-Down 'gateway' "no /health answer in 25s on port $chosen (indexer state unknown - gateway process may have died; port $chosen may be blocked by antivirus/firewall). Last error: $lastErr $gwLogTail Node/faucet/miner keep running; press START to retry gateway in background."
  return $false
}

# ================= TUNNEL =================
function Test-TunnelScriptRunning {
  try {
    foreach ($pp in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction Stop)) {
      if ($pp.ProcessId -ne $PID -and [string]$pp.CommandLine -match 'start-tunnel\.ps1|KAT_TUNNEL_PS1') { return $true }
    }
  } catch {}
  return $false
}
function Get-KnownTunnelUrl {
  foreach ($uf in @($urlFile, $legacyUrlFile)) {
    if (Test-Path $uf) {
      $raw = Get-Content $uf -Raw -ErrorAction SilentlyContinue
      if ($raw) { $u = $raw.Trim(); if ($u -match 'trycloudflare|gateway\.8ie8ieengine\.xyz') { return $u } }
    }
  }
  return $null
}
function Stop-StaleTunnel {
  # Identity-checked only: cloudflared tunneling to OUR gateway ports.
  # Closing it lets the older folder's tunnel script exit and release
  # the single-instance mutex, so this version can publish a known link.
  $stopped = $false
  try {
    foreach ($cf in @(Get-CimInstance Win32_Process -Filter "Name='cloudflared.exe'" -ErrorAction Stop)) {
      if ([string]$cf.CommandLine -match '127\.0\.0\.1:198(8[7-9]|9[0-6])') {
        Log "Closing a stale public link from an older folder (PID $($cf.ProcessId)) so this version can publish a known link..."
        Stop-Process -Id ([int]$cf.ProcessId) -Force -ErrorAction SilentlyContinue
        $stopped = $true
      }
    }
  } catch {}
  if ($stopped) {
    Remove-Item $urlFile, $legacyUrlFile -Force -ErrorAction SilentlyContinue
    $waited = 0
    while ($waited -lt 12 -and (Test-TunnelScriptRunning)) {
      Start-Sleep -Seconds 1; $waited++
    }
  }
  return $stopped
}
function Ensure-Tunnel {
  Write-Status 'starting' 'tunnel' 'Step 6 of 6: opening the public link (gateway only, last - never blocks miner)...'
  Log 'STEP 6 of 6: public link.'
  if (-not $script:gatewayPort) {
    Mark-Down 'public link' 'the gateway is down, so there is nothing safe to expose. Fix the gateway first.'
    return $false
  }
  $cfUp = (@(Get-Process cloudflared -ErrorAction SilentlyContinue).Count -gt 0)
  $known = Get-KnownTunnelUrl
  if ($cfUp -and $known) {
    # v40: a leftover tunnel to an OLD gateway port looks 'running'
    # while the gateway shows degraded. Verify its target; a named
    # tunnel (token in cmdline, no local port) is adopted as-is.
    $cfTarget = $null
    try {
      foreach ($cf in @(Get-CimInstance Win32_Process -Filter "Name='cloudflared.exe'" -ErrorAction Stop)) {
        if ([string]$cf.CommandLine -match '127\.0\.0\.1:(198\d\d)') { $cfTarget = [int]$Matches[1] }
      }
    } catch {}
    if ($cfTarget -and $cfTarget -ne $script:gatewayPort) {
      Log "Public link points at old gateway port $cfTarget, current gateway is $($script:gatewayPort) - restarting the link so it matches."
      if (Stop-StaleTunnel) { $cfUp = $false; $known = $null }
    }
  }
  if ($cfUp -and $known) {
    Set-Content -Path $urlFile -Value $known
    Log "Public link already up: $known"
    return $true
  }
  if ($cfUp -and -not $known) {
    # v22 stale-link fix: tunnel is up but its link file lives in an
    # older package folder, so the app showed 'starting' forever.
    # Restart that identity-checked tunnel once; link may change once.
    if (-not (Stop-StaleTunnel)) {
      Mark-Down 'public link' 'a cloudflared we cannot identify is running and was left alone. Close it, then press START.'
      return $false
    }
    $cfUp = $false
  }
  $waitSec = 90
  if (-not (Test-Path (Join-Path $root 'tunnel\cloudflared.exe'))) {
    $waitSec = 240
    Log 'First run in this folder: downloading cloudflared (official Cloudflare, checksum-verified, about 55 MB). This can take a few minutes - the dashboard shows progress, STOP still works.'
    Write-Status 'starting' 'tunnel' 'Downloading the public-link helper (one time, about 55 MB)...'
  }
  $relaunched = $false
  while ($true) {
    if (Test-TunnelScriptRunning) {
      Log 'Public link is already starting in the background - waiting for it instead of starting a second one...'
    } else {
      Remove-Item $urlFile, $legacyUrlFile -Force -ErrorAction SilentlyContinue
      $env:KAT_TUNNEL_PS1 = Join-Path $root 'tunnel\start-tunnel.ps1'
      $env:KAT_GATEWAY_PORT = "$($script:gatewayPort)"
      Start-Process -FilePath 'powershell.exe' -WindowStyle Minimized -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command',
        'Unblock-File -LiteralPath $env:KAT_TUNNEL_PS1 -ErrorAction SilentlyContinue; & $env:KAT_TUNNEL_PS1 -TunnelOnly -GatewayPort ([int]$env:KAT_GATEWAY_PORT)'
      ) | Out-Null
      Log 'Opening public link to the gateway only (never RPC, never the faucet directly)...'
    }
    $waitStart = Get-Date
    $deadline = $waitStart.AddSeconds($waitSec)
    $cfSince = $null
    $staleRestart = $false
    while ((Get-Date) -lt $deadline -and -not (Test-Cancelled)) {
      $known = Get-KnownTunnelUrl
      $cfNow = (@(Get-Process cloudflared -ErrorAction SilentlyContinue).Count -gt 0)
      if ($known -and $cfNow) {
        Set-Content -Path $urlFile -Value $known
        Log "Public link ready: $known (the app copies it - Public link ready/copied on the dashboard)."
        return $true
      }
      if ($cfNow -and -not $known) {
        if (-not $cfSince) { $cfSince = Get-Date }
        elseif (((Get-Date) - $cfSince).TotalSeconds -gt 20 -and -not $relaunched) {
          # Tunnel up for 20s with no link this version can read: it
          # belongs to an older folder. Restart it once, cleanly.
          if (Stop-StaleTunnel) { $staleRestart = $true; break }
        }
      } else { $cfSince = $null }
      if (((Get-Date) - $waitStart).TotalSeconds -gt 20 -and -not (Test-TunnelScriptRunning) -and -not $cfNow) {
        Start-Sleep -Seconds 2
        if (-not (Get-KnownTunnelUrl)) { break }
      }
      Start-Sleep -Seconds 1
    }
    if ($staleRestart -and -not $relaunched) {
      $relaunched = $true
      Log 'Re-opening the public link from this version so the dashboard can show and copy it...'
      continue
    }
    break
  }
  if (Test-Cancelled) { return $false }
  if (Test-TunnelScriptRunning) {
    Mark-Down 'public link' 'it is still starting (slow download/network). The dashboard shows elapsed time and repairs it automatically if it stalls - do not press START again.'
  } else {
    $lastErr = Show-LogTail 'tunnel.err.log' (Join-Path $root 'tunnel\tunnel.err.log')
    if (-not $lastErr) { $lastErr = Show-LogTail 'tunnel.err.log' (Join-Path $datadir 'tunnel\tunnel.err.log') }
    Mark-Down 'public link' "it did not come up (internet/firewall). Last error: $lastErr - node, miner, faucet and gateway keep running locally."
  }
  return $false
}

# ================= RUN (dependency order) =================
$want = @{
  node    = ($Only -in 'all','node','miner','faucet','gateway','tunnel','fund-faucet')
  wallets = ($Only -ne 'node')  # faucet/gateway claims need the faucet wallet loaded
  miner   = ($Only -in 'all','miner','fund-faucet')
  faucet  = ($Only -in 'all','faucet','gateway','tunnel')
  gateway = ($Only -in 'all','gateway','tunnel')
  tunnel  = ($Only -in 'all','tunnel')
  resync  = ($Only -eq 'resync')
}
if ($Only -eq 'fund-faucet') {
  # 3 MINE + FUND FAUCET: same kat-miner as 8, rewards forced to the
  # faucet wallet until its coinbase matures (height 101+). Non-blocking:
  # the miner keeps running and the maturity bar shows progress.
  $Address = ''
  Log '3 MINE + FUND FAUCET: mining to the faucet wallet (height 101 goal).'
}

# ================= SAFE RESYNC / REINDEX (v42) =================
# Settings > Safe resync: stop node cleanly, COPY wallets to a dated
# backup, RENAME chainstate + txindex to dated .pre-resync backups
# (never delete blocks, never delete keys), restart with
# -reindex-chainstate, re-dial seed. Recovery = rename back.
if ($Only -eq 'resync') {
  Write-Status 'starting' 'resync' 'Safe resync: backing up wallets, then rebuilding chain index (blocks + keys never deleted)...'
  Log 'SAFE RESYNC requested. Wallets are copied to a dated backup first; blocks and keys are never deleted.'
  if (Test-Rpc) {
    Log 'Stopping node cleanly for resync...'
    Invoke-Cli @('stop') | Out-Null
    [void](Wait-Until { -not (Test-Rpc) } 60)
    [void](Wait-Until { @(Get-Process katd -ErrorAction SilentlyContinue).Count -eq 0 } 30)
  }
  if (@(Get-Process katd -ErrorAction SilentlyContinue).Count -gt 0) {
    $msg = 'Safe resync stopped: katd is still running and would not stop cleanly. Press STOP, wait for Stopped, then Safe resync again. Nothing was moved or deleted.'
    Log "BLOCKED: $msg"; Write-Status 'failed' 'resync' $msg; Exit-Backend 1
  }
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
  $backupRoot = Join-Path $datadir "backups\resync-$stamp"
  try {
    New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null
    $walletsDir = Join-Path $datadir 'testnet3\wallets'
    if (Test-Path $walletsDir) {
      Copy-Item $walletsDir (Join-Path $backupRoot 'wallets') -Recurse -Force -ErrorAction Stop
      Log "Wallets backed up (copy) to $backupRoot\wallets - originals untouched."
    } else { Log 'No wallets folder found to back up (fresh chain) - continuing.' }
    foreach ($rel in @('testnet3\chainstate','testnet3\indexes\txindex')) {
      $src = Join-Path $datadir $rel
      if (Test-Path $src) {
        $dst = "$src.pre-resync-$stamp"
        Move-Item -LiteralPath $src -Destination $dst -ErrorAction Stop
        Log "Renamed $rel -> $dst (backup, NOT deleted)."
      }
    }
  } catch {
    $msg = "Safe resync backup/rename failed: $($_.Exception.Message) Nothing was deleted. Press START to run normally, or check the chain folder permissions."
    Log "FAILED: $msg"; Write-Status 'failed' 'resync' $msg; Exit-Backend 1
  }
  $script:nodeExtraArgs = @('-reindex-chainstate')
  $script:staleRedialed = $false; $script:nodeStale = $false
  Log 'Restarting node with -reindex-chainstate (rebuilds from your blocks; can take minutes on USB, progress shows)...'
  if (-not (Ensure-Node)) {
    if ($script:nodeStillLoading) { Exit-Backend 5 }
    Exit-Backend 1
  }
  $h = (Invoke-Cli @('getblockcount')).Out.Trim()
  $pc2 = (Invoke-Cli @('getconnectioncount')).Out.Trim()
  $detail = "Safe resync done: height $h, peers $pc2. Wallet backup in backups\resync-$stamp; old chainstate kept as .pre-resync-$stamp. Press START for faucet/gateway/miner."
  Log $detail; Write-Status 'running' 'resync' $detail
  Exit-Backend 0
}


# ================= v44 CONNECT SEED NOW (Settings button) =================
if ($Only -eq 'connect-seed') {
  if (-not (Test-Rpc)) {
    $msg = 'Connect Seed Now needs the node running. Press START first (miner stays held while stale), then Settings > Connect Seed Now.'
    Log $msg; Write-Status 'failed' 'connect-seed' $msg; Exit-Backend 1
  }
  Write-Status 'starting' 'connect-seed' 'Connect Seed Now: DNS -> TCP 19333 -> ban clear -> peer table -> addnode handshake -> exclusive retry...'
  $ok = Connect-SeedNow
  $verdict = Get-ForkVerdict
  Log "Fork check: $verdict"
  $detail = "$($script:seedReport) $verdict"
  if ($ok) { Write-Status 'running' 'connect-seed' $detail; Exit-Backend 0 }
  Write-Status 'degraded' 'connect-seed' $detail; Exit-Backend 2
}

# ================= v44 IMPORT BOOTSTRAP SNAPSHOT =================
# Canonical blocks+chainstate snapshot (anchor-made, manifest+SHA256
# verified) for PCs that cannot reach the seed P2P. Wallets are
# COPIED to a dated backup; old blocks/chainstate/indexes are
# RENAMED .pre-bootstrap-<stamp>, never deleted; keys never touched.
# Any verify failure before the swap = nothing moved. Height/hash
# mismatch after import = automatic rollback to the renamed dirs.
if ($Only -eq 'import-bootstrap') {
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
  function Fail-Bootstrap([string]$m) {
    Log "IMPORT BOOTSTRAP BLOCKED: $m"
    Write-Status 'failed' 'import-bootstrap' "Import Bootstrap stopped: $m Nothing was deleted."
    Exit-Backend 1
  }
  if (-not $BootstrapPath -or -not (Test-Path -LiteralPath $BootstrapPath)) {
    Fail-Bootstrap 'no snapshot file chosen (expected a .zip from the anchor, see bootstrap\README-BOOTSTRAP.txt).'
  }
  Write-Status 'starting' 'import-bootstrap' 'Import Bootstrap: verifying manifest + SHA256 of every file before anything moves...'
  $workRoot = Join-Path $datadir "bootstrap-import-$stamp"
  $snapRoot = $null
  try {
    New-Item -ItemType Directory -Path $workRoot -Force | Out-Null
    if ($BootstrapPath -match '\.zip$') {
      Expand-Archive -LiteralPath $BootstrapPath -DestinationPath $workRoot -Force -ErrorAction Stop
      $snapRoot = $workRoot
    } else { $snapRoot = $BootstrapPath }
    $manifestFile = Get-ChildItem -LiteralPath $snapRoot -Recurse -Filter 'manifest.json' -ErrorAction Stop |
      Select-Object -First 1
    if (-not $manifestFile) { Fail-Bootstrap 'manifest.json not found in the snapshot.' }
    $snapRoot = $manifestFile.Directory.FullName
    $man = Get-Content -LiteralPath $manifestFile.FullName -Raw | ConvertFrom-Json
    if ([string]$man.format -ne 'kat-bootstrap-v1') { Fail-Bootstrap "unknown snapshot format '$($man.format)' (expected kat-bootstrap-v1)." }
    if ([string]$man.chain -ne 'test') { Fail-Bootstrap "snapshot chain is '$($man.chain)', not test. Refusing." }
    $expectedGenesis = '0012c65fc8f3f96b0421df4cd5f94a64efa36ca746b473c465ec6bf1575bccbe'
    if ([string]$man.genesisHash -ne $expectedGenesis) { Fail-Bootstrap 'genesis hash mismatch - this is not a KAT testnet snapshot. Refusing.' }
    if (-not $man.height -or -not $man.bestHash -or -not $man.files) { Fail-Bootstrap 'manifest missing height/bestHash/files.' }
    Log "Snapshot manifest: height $($man.height) besthash $($man.bestHash) files $(@($man.files).Count) created $($man.createdUtc) source $($man.source)"
    $hasBlocks = $false; $hasChainstate = $false
    foreach ($f in @($man.files)) {
      $rel = [string]$f.path
      if ($rel -match '\.\.' -or [System.IO.Path]::IsPathRooted($rel)) { Fail-Bootstrap "unsafe path in manifest: $rel" }
      $full = Join-Path $snapRoot ($rel -replace '/', '\')
      if (-not (Test-Path -LiteralPath $full)) { Fail-Bootstrap "snapshot file missing: $rel" }
      $item = Get-Item -LiteralPath $full
      if ($f.bytes -and [long]$item.Length -ne [long]$f.bytes) { Fail-Bootstrap "size mismatch: $rel" }
      $hash = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLower()
      if ($hash -ne ([string]$f.sha256).ToLower()) { Fail-Bootstrap "SHA256 mismatch: $rel (corrupt or tampered snapshot)." }
      if ($rel -match '^testnet3/blocks/blk\d+\.dat$') { $hasBlocks = $true }
      if ($rel -eq 'testnet3/chainstate/CURRENT') { $hasChainstate = $true }
    }
    if (-not $hasBlocks -or -not $hasChainstate) { Fail-Bootstrap 'snapshot lacks testnet3/blocks/blk*.dat or testnet3/chainstate/CURRENT.' }
    Log 'Snapshot verified: manifest, genesis, every SHA256. Stopping node cleanly for the swap...'
  } catch {
    if ($_.Exception.Message -match 'Import Bootstrap') { throw }
    Fail-Bootstrap "verify failed: $($_.Exception.Message)"
  }
  if (Test-Rpc) {
    Invoke-Cli @('stop') | Out-Null
    [void](Wait-Until { -not (Test-Rpc) } 60)
    [void](Wait-Until { @(Get-Process katd -ErrorAction SilentlyContinue).Count -eq 0 } 30)
  }
  if (@(Get-Process katd -ErrorAction SilentlyContinue).Count -gt 0) {
    Fail-Bootstrap 'katd would not stop cleanly. Press STOP, wait for Stopped, then Import Bootstrap again.'
  }
  $backupRoot = Join-Path $datadir "backups\bootstrap-$stamp"
  $renamed = @()
  try {
    New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null
    $walletsDir = Join-Path $datadir 'testnet3\wallets'
    if (Test-Path $walletsDir) {
      Copy-Item $walletsDir (Join-Path $backupRoot 'wallets') -Recurse -Force -ErrorAction Stop
      Log "Wallets backed up (copy) to $backupRoot\wallets - originals untouched, keys never deleted."
    }
    foreach ($rel in @('testnet3\blocks','testnet3\chainstate','testnet3\indexes')) {
      $src = Join-Path $datadir $rel
      if (Test-Path $src) {
        $dst = "$src.pre-bootstrap-$stamp"
        Move-Item -LiteralPath $src -Destination $dst -ErrorAction Stop
        $renamed += ,@($src, $dst)
        Log "Renamed $rel -> $dst (backup, NOT deleted)."
      }
    }
    Copy-Item (Join-Path $snapRoot 'testnet3\blocks') (Join-Path $datadir 'testnet3\blocks') -Recurse -Force -ErrorAction Stop
    Copy-Item (Join-Path $snapRoot 'testnet3\chainstate') (Join-Path $datadir 'testnet3\chainstate') -Recurse -Force -ErrorAction Stop
    Log "Imported snapshot blocks+chainstate at height $($man.height). Starting node to verify..."
  } catch {
    Fail-Bootstrap "swap failed: $($_.Exception.Message) Old chain kept as .pre-bootstrap-$stamp (rename back to restore); wallets untouched."
  }
  $script:staleCycles = 0; $script:nodeStale = $false
  $started = Ensure-Node
  $h = ''; $hashAtMan = ''
  if ($started -and (Test-Rpc)) {
    try { $h = (Invoke-Cli @('getblockcount')).Out.Trim() } catch {}
    try { $hashAtMan = (Invoke-Cli @('getblockhash', "$($man.height)")).Out.Trim() } catch {}
  }
  if (-not $started -or -not $h -or [int]$h -lt [int]$man.height -or $hashAtMan -ne [string]$man.bestHash) {
    Log "IMPORT VERIFY FAILED: node height '$h', hash at $($man.height) '$hashAtMan' vs manifest $($man.bestHash). Rolling back to the renamed old chain..."
    if (Test-Rpc) { Invoke-Cli @('stop') | Out-Null; [void](Wait-Until { -not (Test-Rpc) } 60) }
    [void](Wait-Until { @(Get-Process katd -ErrorAction SilentlyContinue).Count -eq 0 } 30)
    foreach ($rel in @('testnet3\blocks','testnet3\chainstate')) {
      $src = Join-Path $datadir $rel
      if (Test-Path $src) { Move-Item -LiteralPath $src -Destination "$src.failed-bootstrap-$stamp" -ErrorAction SilentlyContinue }
    }
    foreach ($pair in $renamed) {
      if (Test-Path $pair[1]) { Move-Item -LiteralPath $pair[1] -Destination $pair[0] -ErrorAction SilentlyContinue }
    }
    Fail-Bootstrap "imported chain did not verify at height $($man.height) - rolled back to your old chain (imported copy kept as .failed-bootstrap-$stamp, wallets untouched). Snapshot may be corrupt or from another chain."
  }
  $verdict = Get-ForkVerdict
  $detail = "Bootstrap imported + verified: height $h (manifest $($man.height)), best hash matches. $verdict Old chain kept as .pre-bootstrap-$stamp, wallet backup in backups\bootstrap-$stamp. Press START - miner stays held until the tip is fresh/synced."
  Log $detail; Write-Status 'running' 'import-bootstrap' $detail
  Exit-Backend 0
}

if (-not (Ensure-Node)) {
  if (Test-Cancelled) { Log 'START cancelled by STOP.'; Write-Status 'stopped' 'cancelled' 'Start cancelled.'; Exit-Backend 4 }
  if ($script:nodeStillLoading) { Exit-Backend 5 }
  # Node failed: faucet/gateway/miner are NOT started on top of a
  # dead node (that is how 'gateway degraded, everything else
  # stopped' happened). Pieces left from an earlier run stay as-is
  # and will show Degraded until the node is back.
  Log 'Node did not start, so faucet/gateway/public link/miner were not started. Fix the node reason above, then press START.'
  Exit-Backend 1
}
if ($want.wallets) { [void](Ensure-Wallets) }
if (Test-Cancelled) { Log 'START cancelled by STOP - stopping what started.'; Write-Status 'stopped' 'cancelled' 'Start cancelled.'; Exit-Backend 4 }
# v40 RPC gate: only start downstream pieces on a live node RPC.
$rpcUp = Test-Rpc
foreach ($piece in @('faucet','gateway','tunnel','miner')) {
  if ($want[$piece] -and -not $rpcUp) {
    Mark-Down $piece 'node RPC went down after step 1, so it was not started on a dead node. Press START again.'
    $want[$piece] = $false
  }
}
if ($want.faucet)  { [void](Ensure-Faucet) }
if ($want.gateway) { [void](Ensure-Gateway) }  # v42: 25s cap, non-blocking failure
# v42: miner BEFORE tunnel (tunnel download/wait 90-240s starved the
# miner in v41) and HELD on a stale/fork tip for one-click START.
# Explicit 8 Mine KAT (-Only miner) is the solo override.
if ($want.miner -and $script:nodeStale -and $Only -eq 'all') {
  Mark-Down 'miner' 'HELD: local tip is stale/fork (see node sync warning) - mining it would waste power on a template the network will orphan. Fix peers/sync, use Settings > Safe resync, or press 8 Mine KAT to solo-mine anyway.'
} elseif ($want.miner) { [void](Ensure-Miner) }
if ($want.tunnel)  { [void](Ensure-Tunnel) }  # v42: public link last
if (Test-Cancelled) { Log 'START cancelled by STOP - stopping what started.'; Write-Status 'stopped' 'cancelled' 'Start cancelled.'; Exit-Backend 4 }

Diag "run end only=$Only down=$($script:down -join ',') height=$((Invoke-Cli @('getblockcount')).Out.Trim()) peers=$((Invoke-Cli @('getconnectioncount')).Out.Trim()) gatewayPort=$script:gatewayPort faucetPort=$script:faucetPort diagFile=$diagFile"
if ($script:down.Count -eq 0) {
  $detail = switch ($Only) {
    'all'         { 'All running: node, faucet, gateway, public link, miner (thermal-safe).' }
    'node'        { '1 Start seed: node running. Press START for miner/faucet/gateway/link too.' }
    'fund-faucet' { '3 Mine + fund faucet: miner running to the faucet wallet (height 101 goal).' }
    'faucet'      { '4 Start faucet: faucet running on this PC only (public claim via gateway).' }
    'gateway'     { '5 Start gateway: gateway running (explorer + faucet claim, this PC only).' }
    'tunnel'      { '7 Gateway tunnel: public link ready - copied on the dashboard.' }
    'miner'       { '8 Mine KAT: miner running with the address/threads/mode shown.' }
    default       { "$Only repaired and running." }
  }
  Log $detail
  Write-Status 'running' 'done' $detail
  Exit-Backend 0
}
$detail = "Running with a problem: $($script:downReasons -join '; ')"
Log $detail
Write-Status 'degraded' 'done' $detail
Exit-Backend 2
