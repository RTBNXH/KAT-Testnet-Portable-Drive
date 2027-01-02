# KAT TESTNET APP (v22 one-click) - clean light dashboard, one window, one Play/START.
# v22: ONE Play/START activates node, wallets, miner, faucet, gateway and
# public link. Beginner never needs the Advanced .bat files (kept in
# advanced\ for advanced users; same tools are buttons in Settings/Plugins).
# Play/Pause label + icon change the moment you tap, then follow real
# service state. Solo seed (0 peers) is never shown as stuck syncing.
# v20: dependency-aware startup, safe stop/restart, bounded crash recovery,
# real per-service status states (Stopped/Starting/Running/Degraded/Failed).
# Big circular Mining control, Dashboard / Devices / Benchmark / Plugins /
# Settings tabs. The old numbered tools 1-9 live inside Settings + Plugins
# as pre-enabled ready buttons wired to the same backend (app\start-all.ps1
# / app\stop-all.ps1) - no separate .bat windows, no prompts, no bypass.
# Benchmark = measured pace/hashrate/difficulty (estimates labelled).
# Devices = real CPU/GPU detection, threads, LIGHT/FULL.
# Safety unchanged: RPC + faucet stay on 127.0.0.1. Tunnel = read-only
# gateway only. Chain + wallets live in the resolved chain folder
# (app\resolve-datadir.ps1: KAT_DATADIR > pointer file > default
# %USERPROFILE%\.kat-testnet, exactly as v35 when neither is set),
# reused, never wiped. v41: first START with app and chain on
# different drives offers one-click 'Move chain to this drive
# (recommended)' vs 'Keep chain here' (copy+progress+verify, old
# folder kept as backup, app restarts itself and starts). Fresh
# installs get no prompt - resolver puts chain beside the app.
# v36 adds Settings > "Move chain to extra
# drive..." (copy + verify + pointer; old folder kept as backup).
# Testnet coins have NO value. Mainnet is not touched.
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
# v37: never die silently in a hidden window. Any terminating launch
# error is written to logs\launch-error.log AND shown in a box.
trap {
  $launchMsg = $_.Exception.Message
  try {
    $launchLogs = Join-Path (Split-Path $PSScriptRoot -Parent) 'logs'
    if (-not (Test-Path $launchLogs)) { New-Item -ItemType Directory -Path $launchLogs -Force | Out-Null }
    Add-Content -Path (Join-Path $launchLogs 'launch-error.log') -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $launchMsg"
  } catch {}
  try { [System.Windows.Forms.MessageBox]::Show("KAT could not start: $launchMsg`r`n`r`nYour chain and wallets were NOT touched. Details were saved to logs\launch-error.log in the KAT folder.", 'KAT - launch problem') | Out-Null } catch {}
  break
}

$root    = Split-Path $PSScriptRoot -Parent
# v36: one resolver for the chain folder. Invalid pointer/env fails
# closed with a plain message - never a silent fresh chain on C:.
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
  [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'KAT - chain folder problem') | Out-Null
  return
}
$conf    = Join-Path $root 'node\kat.conf'
$cli     = Join-Path $root 'node\kat-cli.exe'
$logs    = Join-Path $root 'logs'
# v37 portable: package may sit on a read-only USB / protected folder.
# If its logs folder is not writable, log beside the chain instead of
# failing to launch services with nowhere to write.
try {
  if (-not (Test-Path $logs)) { New-Item -ItemType Directory -Path $logs -Force -ErrorAction Stop | Out-Null }
  $logProbe = Join-Path $logs '.kat-write-test'
  Set-Content -LiteralPath $logProbe -Value 'ok' -ErrorAction Stop; Remove-Item $logProbe -Force
} catch {
  $logs = Join-Path $datadir 'logs'
  try { if (-not (Test-Path $logs)) { New-Item -ItemType Directory -Path $logs -Force | Out-Null } } catch { $logs = Join-Path $env:TEMP 'kat-logs'; try { New-Item -ItemType Directory -Path $logs -Force | Out-Null } catch {} }
}
$urlFile = Join-Path $datadir 'public-url.txt'   # shared across versions (v22)
$legacyUrlFile = Join-Path $root 'tunnel\public-url.txt'
$sharedStatusFile = Join-Path $datadir 'app-status.txt'
$sharedCancelFile = Join-Path $datadir 'cancel.flag'
$sharedLockFile = Join-Path $datadir 'backend.lock'
$settingsFile = Join-Path $datadir 'app-settings.txt'
$legacySettings = Join-Path $PSScriptRoot 'settings.txt'
$firstRunApp = -not (Test-Path $datadir)
# One app window only: two windows would run two self-healers fighting.
$script:appMutex = New-Object System.Threading.Mutex($false, 'Local\KAT-Testnet-App')
$mutexAcquired = $false
# v41: after a beginner chain move the app relaunches itself with
# KAT_AUTOSTART=1 while this window is still closing - wait for the
# old window to release the mutex instead of saying 'already open'.
$mutexWaitMs = if ($env:KAT_AUTOSTART -eq '1') { 20000 } else { 0 }
try { $mutexAcquired = $script:appMutex.WaitOne($mutexWaitMs) }
catch [System.Threading.AbandonedMutexException] { $mutexAcquired = $true }
if (-not $mutexAcquired) {
  $activated = $false
  try {
    $shell = New-Object -ComObject WScript.Shell
    foreach ($title in 'KAT - Killah Audio Tools (Testnet) v46','KAT - Killah Audio Tools (Testnet) v45','KAT - Killah Audio Tools (Testnet) v44','KAT - Killah Audio Tools (Testnet) v43','KAT - Killah Audio Tools (Testnet) v42','KAT - Killah Audio Tools (Testnet) v41','KAT - Killah Audio Tools (Testnet) v40','KAT - Killah Audio Tools (Testnet) v39','KAT - Killah Audio Tools (Testnet) v38','KAT - Killah Audio Tools (Testnet) v37','KAT - Killah Audio Tools (Testnet) v36','KAT - Killah Audio Tools (Testnet) v26') {
      if ($shell.AppActivate($title)) { $activated = $true; break }
    }
  } catch {}
  if (-not $activated) {
    [System.Windows.Forms.MessageBox]::Show('KAT is already open (maybe minimized or behind other windows). Use that window - one START controls everything. If you cannot find it, close KAT in Task Manager (powershell.exe running kat-app.ps1), then reopen KAT-APP.bat.', 'KAT') | Out-Null
  }
  return
}
if (-not (Test-Path $logs)) { New-Item -ItemType Directory -Path $logs | Out-Null }
$cliArgs = @("-chain=test", "-datadir=$datadir", "-conf=$conf", '-rpcconnect=127.0.0.1', '-rpcport=19332', '-rpcclienttimeout=3')

# ---------- palette (clean light, KAT red/orange accent) ----------
$bg      = [System.Drawing.Color]::FromArgb(246,247,250)
$border  = [System.Drawing.Color]::FromArgb(227,230,238)
$ink     = [System.Drawing.Color]::FromArgb(24,26,34)
$muted   = [System.Drawing.Color]::FromArgb(122,128,145)
$red     = [System.Drawing.Color]::FromArgb(216,20,44)
$orange  = [System.Drawing.Color]::FromArgb(245,140,20)
$indigo  = [System.Drawing.Color]::FromArgb(79,70,229)
$green   = [System.Drawing.Color]::FromArgb(22,190,120)
$softBg  = [System.Drawing.Color]::FromArgb(238,240,246)
$fontTitle = New-Object System.Drawing.Font('Segoe UI', 19, [System.Drawing.FontStyle]::Bold)
$fontH   = New-Object System.Drawing.Font('Segoe UI', 12, [System.Drawing.FontStyle]::Bold)
$font    = New-Object System.Drawing.Font('Segoe UI', 10)
$fontSm  = New-Object System.Drawing.Font('Segoe UI', 9)
$fontBig = New-Object System.Drawing.Font('Segoe UI', 20, [System.Drawing.FontStyle]::Bold)
$fontMono= New-Object System.Drawing.Font('Consolas', 9)

$form = New-Object System.Windows.Forms.Form
$form.Text = 'KAT - Killah Audio Tools (Testnet) v46'
$form.ClientSize = New-Object System.Drawing.Size(1100, 800)
$form.MinimumSize = New-Object System.Drawing.Size(1040, 780)
$form.StartPosition = 'CenterScreen'
$form.BackColor = $bg
$form.ForeColor = $ink
$form.Font = $font

function New-Label([string]$t, $x, $y, $w, $h, $f, $c) {
  $l = New-Object System.Windows.Forms.Label
  $l.Text = $t; $l.Location = New-Object System.Drawing.Point($x,$y)
  $l.Size = New-Object System.Drawing.Size($w,$h)
  if ($f) { $l.Font = $f }; if ($c) { $l.ForeColor = $c }
  $l.BackColor = [System.Drawing.Color]::Transparent
  return $l
}
function Get-RoundedPath($w, $h, $r) {
  $p = New-Object System.Drawing.Drawing2D.GraphicsPath
  $d = $r * 2
  $p.AddArc(0, 0, $d, $d, 180, 90)
  $p.AddArc($w - $d - 1, 0, $d, $d, 270, 90)
  $p.AddArc($w - $d - 1, $h - $d - 1, $d, $d, 0, 90)
  $p.AddArc(0, $h - $d - 1, $d, $d, 90, 90)
  $p.CloseFigure()
  return $p
}
function New-Card($x,$y,$w,$h) {
  $p = New-Object System.Windows.Forms.Panel
  $p.Location = New-Object System.Drawing.Point($x,$y)
  $p.Size = New-Object System.Drawing.Size($w,$h)
  $p.BackColor = $bg
  $p.Add_Paint({
    param($s,$e)
    $e.Graphics.SmoothingMode = 'AntiAlias'
    $path = Get-RoundedPath $s.Width $s.Height 14
    $e.Graphics.FillPath([System.Drawing.Brushes]::White, $path)
    $pen = New-Object System.Drawing.Pen($border, 1)
    $e.Graphics.DrawPath($pen, $path)
  })
  return $p
}
function New-Button([string]$t,$x,$y,$w,$h,$back,$fore,$f) {
  $b = New-Object System.Windows.Forms.Button
  $b.Text = $t; $b.Location = New-Object System.Drawing.Point($x,$y)
  $b.Size = New-Object System.Drawing.Size($w,$h)
  $b.BackColor = $back; $b.ForeColor = $fore
  $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0
  $b.Cursor = 'Hand'
  if ($f) { $b.Font = $f }
  return $b
}
function New-Stat($parent, [string]$caption, $x, $y, $w) {
  $parent.Controls.Add((New-Label $caption $x $y $w 18 $fontSm $muted))
  $v = New-Label '-' $x ($y + 20) $w 34 $fontBig $ink
  $parent.Controls.Add($v)
  return $v
}

# ---------- header ----------
$logo = New-Object System.Windows.Forms.Panel
$logo.Location = New-Object System.Drawing.Point(24,12)
$logo.Size = New-Object System.Drawing.Size(54,54)
$logo.BackColor = $bg
$logo.Add_Paint({
  param($s,$e)
  $e.Graphics.SmoothingMode = 'AntiAlias'
  $rect = New-Object System.Drawing.Rectangle(0,0,$s.Width,$s.Height)
  $brush = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect, $red, $orange, 45)
  $path = Get-RoundedPath $s.Width $s.Height 14
  $e.Graphics.FillPath($brush, $path)
  $kf = New-Object System.Drawing.Font('Segoe UI', 26, [System.Drawing.FontStyle]::Bold)
  $sf = New-Object System.Drawing.StringFormat
  $sf.Alignment = 'Center'; $sf.LineAlignment = 'Center'
  $e.Graphics.DrawString('K', $kf, [System.Drawing.Brushes]::White,
    (New-Object System.Drawing.RectangleF(0,2,$s.Width,$s.Height)), $sf)
})
$form.Controls.Add($logo)
$form.Controls.Add((New-Label 'KAT Node' 94 10 180 34 $fontTitle $ink))
$runLabel = New-Label (([char]0x25CF) + ' Stopped') 262 20 170 22 $fontH $muted
$form.Controls.Add($runLabel)
$form.Controls.Add((New-Label 'Killah Audio Tools - Testnet v46 - coins have NO value - mainnet untouched' 94 46 560 20 $fontSm $muted))
$connectBtn = New-Button '+ WALLET / PORTAL' 884 18 128 38 $indigo ([System.Drawing.Color]::White) $fontH
$form.Controls.Add($connectBtn)
$minBtn = New-Button '-' 1024 18 28 38 $bg $muted $fontH
$form.Controls.Add($minBtn)
$closeBtn = New-Button 'X' 1056 18 28 38 $bg $muted $fontH
$form.Controls.Add($closeBtn)

# ---------- tabs ----------
$tabNames = @('Dashboard','Assets','Devices','Benchmark','Plugins','Settings')
$tabBtns = @{}
$tx = 24
foreach ($name in $tabNames) {
  $b = New-Button $name $tx 82 130 36 $bg $muted $fontH
  $b.TextAlign = 'MiddleLeft'
  $form.Controls.Add($b)
  $tabBtns[$name] = $b
  $tx += 138
}
$tabLine = New-Object System.Windows.Forms.Panel
$tabLine.Location = New-Object System.Drawing.Point(24,120)
$tabLine.Size = New-Object System.Drawing.Size(1052,1)
$tabLine.Anchor = 'Top,Left,Right'
$tabLine.BackColor = $border
$form.Controls.Add($tabLine)
$tabMark = New-Object System.Windows.Forms.Panel
$tabMark.Location = New-Object System.Drawing.Point(24,118)
$tabMark.Size = New-Object System.Drawing.Size(104,3)
$tabMark.BackColor = $orange
$form.Controls.Add($tabMark)

$pages = @{}
foreach ($name in $tabNames) {
  $pg = New-Object System.Windows.Forms.Panel
  $pg.Location = New-Object System.Drawing.Point(0,128)
  $pg.Size = New-Object System.Drawing.Size(1100,596)
  $pg.Anchor = 'Top,Bottom,Left,Right'
  $pg.BackColor = $bg
  $pg.Visible = ($name -eq 'Dashboard')
  $form.Controls.Add($pg)
  $pages[$name] = $pg
}
function Show-Page([string]$name) {
  foreach ($n in $tabNames) {
    $pages[$n].Visible = ($n -eq $name)
    $tabBtns[$n].ForeColor = if ($n -eq $name) { $orange } else { $muted }
  }
  $pages[$name].BringToFront()
  foreach ($n in $tabNames) { $tabBtns[$n].BringToFront() }
  $tabMark.BringToFront()
  $tabMark.Location = New-Object System.Drawing.Point($tabBtns[$name].Location.X, 118)
  $tabMark.Size = New-Object System.Drawing.Size($tabBtns[$name].Width, 3)
}
foreach ($name in $tabNames) {
  # v20 FIX: do NOT use GetNewClosure() here - a closure runs in a new
  # session state where script functions (Show-Page) do not exist, so
  # tab clicks silently did nothing. Carry the name in Tag instead.
  $tabBtns[$name].Tag = $name
  $tabBtns[$name].Add_Click({ param($sender, $e) Show-Page ([string]$sender.Tag) })
}
$tabBtns['Dashboard'].ForeColor = $orange

# ================= DASHBOARD =================
$dash = $pages['Dashboard']
$stat = @{}

# ---- left: Blockchain + Latest Blocks ----
$leftCard = New-Card 24 8 330 580
$dash.Controls.Add($leftCard)
$leftCard.Controls.Add((New-Label 'Blockchain' 22 18 200 24 $fontH $ink))
$syncLabel = New-Label 'Faucet maturity' 22 58 160 22 $font $ink
$leftCard.Controls.Add($syncLabel)
$syncPct = New-Label '-' 196 48 112 36 $fontBig $ink
$syncPct.TextAlign = 'MiddleRight'
$leftCard.Controls.Add($syncPct)
$syncTrack = New-Object System.Windows.Forms.Panel
$syncTrack.Location = New-Object System.Drawing.Point(22,92)
$syncTrack.Size = New-Object System.Drawing.Size(286,6)
$syncTrack.BackColor = $softBg
$leftCard.Controls.Add($syncTrack)
$syncFill = New-Object System.Windows.Forms.Panel
$syncFill.Location = New-Object System.Drawing.Point(0,0)
$syncFill.Size = New-Object System.Drawing.Size(0,6)
$syncFill.BackColor = $green
$syncTrack.Controls.Add($syncFill)
$maturity = New-Label 'Press the Mining circle to start your node.' 22 106 286 36 $fontSm $muted
$leftCard.Controls.Add($maturity)
$leftCard.Controls.Add((New-Label 'Latest Blocks' 22 152 200 24 $fontH $ink))
$blockTitle = @(); $blockSub = @(); $blockTime = @()
for ($i = 0; $i -lt 4; $i++) {
  $ry = 186 + ($i * 64)
  $cube = New-Label ([char]0x25A0) 22 $ry 40 40 (New-Object System.Drawing.Font('Segoe UI',18)) $indigo
  $cube.TextAlign = 'MiddleCenter'; $cube.BackColor = $softBg
  $leftCard.Controls.Add($cube)
  $bt = New-Label 'Block -' 74 $ry 150 22 $fontH $ink
  $leftCard.Controls.Add($bt); $blockTitle += $bt
  $bs = New-Label '- transactions' 74 ($ry + 24) 150 20 $fontSm $muted
  $leftCard.Controls.Add($bs); $blockSub += $bs
  $bw = New-Label '' 216 $ry 92 22 $fontSm $muted
  $bw.TextAlign = 'MiddleRight'
  $leftCard.Controls.Add($bw); $blockTime += $bw
}
$stat['chainsize'] = New-Stat $leftCard 'CHAIN SIZE' 22 452 140
$stat['difficulty'] = New-Stat $leftCard 'DIFFICULTY' 172 452 140
$leftCard.Controls.Add((New-Label 'RandomX CPU mining - testnet only' 22 532 286 20 $fontSm $muted))

# ---- right top: Mining circle + earnings cards ----
$mineCard = New-Card 378 8 698 330
$dash.Controls.Add($mineCard)
$script:miningOn = $false
$script:playState = 'Stopped'  # Stopped|Starting|Running|Stopping|Partial|Degraded (v22)
$circle = New-Object System.Windows.Forms.Panel
$circle.Location = New-Object System.Drawing.Point(36,30)
$circle.Size = New-Object System.Drawing.Size(190,190)
$circle.BackColor = [System.Drawing.Color]::White
$circle.Cursor = 'Hand'
$circle.Add_Paint({
  param($s,$e)
  $e.Graphics.SmoothingMode = 'AntiAlias'
  $rect = New-Object System.Drawing.Rectangle(0,0,$s.Width,$s.Height)
  $brush = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect, $orange, $red, 45)
  $pen = New-Object System.Drawing.Pen($brush, 13)
  $e.Graphics.DrawEllipse($pen, 9, 9, $s.Width - 18, $s.Height - 18)
  $cx = $s.Width / 2; $cy = $s.Height / 2
  if ($script:playState -eq 'Running' -or $script:playState -eq 'Starting') {
    $bar = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(150,155,168))
    $e.Graphics.FillRectangle($bar, $cx - 26, $cy - 34, 17, 68)
    $e.Graphics.FillRectangle($bar, $cx + 9,  $cy - 34, 17, 68)
  } else {
    $pts = @(
      (New-Object System.Drawing.PointF(($cx - 20), ($cy - 36))),
      (New-Object System.Drawing.PointF(($cx - 20), ($cy + 36))),
      (New-Object System.Drawing.PointF(($cx + 40), $cy))
    )
    $e.Graphics.FillPolygon((New-Object System.Drawing.SolidBrush($orange)), $pts)
  }
})
$mineCard.Controls.Add($circle)
$mineState = New-Label 'Paused - press Play' 36 226 190 26 $fontH $muted
$mineState.TextAlign = 'MiddleCenter'
$mineCard.Controls.Add($mineState)
$startBtn = New-Button 'START' 36 256 68 34 $red ([System.Drawing.Color]::White) $fontH
$mineCard.Controls.Add($startBtn)
$restartBtn = New-Button 'RESTART' 108 256 78 34 $softBg $ink $fontSm
$mineCard.Controls.Add($restartBtn)
$stopBtn = New-Button 'STOP' 190 256 56 34 $softBg $ink $fontH
$mineCard.Controls.Add($stopBtn)

$stat['height']    = New-Stat $mineCard 'BLOCK HEIGHT' 262 36 196
$stat['peers']     = New-Stat $mineCard 'PEERS' 472 36 196
$stat['immature']  = New-Stat $mineCard 'FAUCET IMMATURE' 262 118 196
$stat['spendable'] = New-Stat $mineCard 'FAUCET SPENDABLE' 472 118 196
$rewardLine = New-Label 'Reward 12.375 KAT / block' 262 192 406 22 $fontSm $muted
$mineCard.Controls.Add($rewardLine)
$mineCard.Controls.Add((New-Label 'Mining rewards go to (blank = faucet wallet):' 262 222 406 20 $fontSm $muted))
$addrBox = New-Object System.Windows.Forms.TextBox
$addrBox.Location = New-Object System.Drawing.Point(262,246)
$addrBox.Size = New-Object System.Drawing.Size(262,44)
$addrBox.Multiline = $true; $addrBox.WordWrap = $true; $addrBox.ScrollBars = 'None'
$addrBox.Font = New-Object System.Drawing.Font('Consolas', 8); $addrBox.BackColor = [System.Drawing.Color]::White; $addrBox.ForeColor = $ink
$addrBox.BorderStyle = 'FixedSingle'
$mineCard.Controls.Add($addrBox)
$pasteBtn = New-Button 'Paste' 532 246 64 44 $softBg $ink $fontSm
$mineCard.Controls.Add($pasteBtn)
$faucetBtn = New-Button 'Faucet' 602 246 66 44 $softBg $ink $fontSm
$mineCard.Controls.Add($faucetBtn)
$destLine = New-Label 'Rewards go to: faucet wallet' 262 294 406 20 $fontSm $muted
$mineCard.Controls.Add($destLine)

# ---- right bottom: Network + chart ----
$netCard = New-Card 378 354 698 234
$dash.Controls.Add($netCard)
$netCard.Controls.Add((New-Label 'Network' 22 16 200 24 $fontH $ink))
$stat['connections'] = New-Stat $netCard 'CONNECTIONS' 22 48 160
$stat['mempool']     = New-Stat $netCard 'MEMPOOL' 192 48 160
$stat['hashrate']    = New-Stat $netCard 'MINER HASHRATE (MEASURED)' 362 48 170
$stat['netsize']     = New-Stat $netCard 'CHAIN SIZE' 542 48 140
$script:samples = New-Object System.Collections.ArrayList
$chart = New-Object System.Windows.Forms.Panel
$chart.Location = New-Object System.Drawing.Point(22,118)
$chart.Size = New-Object System.Drawing.Size(654,92)
$chart.BackColor = [System.Drawing.Color]::White
$chart.Add_Paint({
  param($s,$e)
  $e.Graphics.SmoothingMode = 'AntiAlias'
  $basePen = New-Object System.Drawing.Pen($border, 1)
  $e.Graphics.DrawLine($basePen, 0, $s.Height - 2, $s.Width, $s.Height - 2)
  if ($script:samples.Count -lt 2) { return }
  $max = 0.0
  foreach ($v in $script:samples) { if ($v -gt $max) { $max = $v } }
  if ($max -le 0) { $max = 1 }
  $pts = New-Object System.Collections.ArrayList
  for ($i = 0; $i -lt $script:samples.Count; $i++) {
    $x = [single]($i * $s.Width / [Math]::Max(1, $script:samples.Count - 1))
    $y = [single]($s.Height - 4 - (($script:samples[$i] / $max) * ($s.Height - 14)))
    [void]$pts.Add((New-Object System.Drawing.PointF($x, $y)))
  }
  $fill = New-Object System.Collections.ArrayList
  foreach ($p in $pts) { [void]$fill.Add($p) }
  [void]$fill.Add((New-Object System.Drawing.PointF($s.Width, $s.Height)))
  [void]$fill.Add((New-Object System.Drawing.PointF(0, $s.Height)))
  $rect = New-Object System.Drawing.Rectangle(0,0,$s.Width,$s.Height)
  $brush = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect,
    [System.Drawing.Color]::FromArgb(120,245,140,20), [System.Drawing.Color]::FromArgb(18,216,20,44), 90)
  $e.Graphics.FillPolygon($brush, [System.Drawing.PointF[]]$fill.ToArray([System.Drawing.PointF]))
  $pen = New-Object System.Drawing.Pen($orange, 2)
  $e.Graphics.DrawLines($pen, [System.Drawing.PointF[]]$pts.ToArray([System.Drawing.PointF]))
})
$netCard.Controls.Add($chart)


# ================= ASSETS (receive / watch + send selector) =================
# Display names (2026-12-29): Runes -> KATRUNES (singular KatRune),
# 1 KAT = 100,000,000 Katoshi. Display only: API routes/JSON fields
# (/runes, runeBalances, balanceSat) and protocol bytes are unchanged.
# This page is RECEIVE / WATCH ONLY. Portable has no proven PSBT
# signing path, so Send is FAIL-CLOSED: the selector + review exist
# so the asset choice is explicit, but review always blocks with a
# plain label and NOTHING is signed or broadcast - never a fake send.
# Protected UTXOs (Katordinals / KatRunes / domains / KATLAS /
# characters riding on them) are never plain-KAT spendable.
$assetsPage = $pages['Assets']
$assetHead = New-Card 24 8 1052 118
$assetHead.Anchor = 'Top,Left,Right'
$assetsPage.Controls.Add($assetHead)
$assetHead.Controls.Add((New-Label 'Assets - receive / watch (testnet, coins have NO value)' 22 14 700 24 $fontH $ink))
$assetHead.Controls.Add((New-Label 'Your tkat1 receive address (watch-only here; no seed, no keys on this page):' 22 42 700 20 $fontSm $muted))
$assetAddrBox = New-Object System.Windows.Forms.TextBox
$assetAddrBox.Location = New-Object System.Drawing.Point(22,64)
$assetAddrBox.Size = New-Object System.Drawing.Size(620,28)
$assetAddrBox.Anchor = 'Top,Left,Right'
$assetAddrBox.Font = $fontMono; $assetAddrBox.BorderStyle = 'FixedSingle'
$assetHead.Controls.Add($assetAddrBox)
$assetPasteBtn = New-Button 'Paste' 652 62 80 32 $softBg $ink $fontSm
$assetPasteBtn.Anchor = 'Top,Right'
$assetHead.Controls.Add($assetPasteBtn)
$assetCopyBtn = New-Button 'Copy receive address' 740 62 170 32 $softBg $ink $fontSm
$assetCopyBtn.Anchor = 'Top,Right'
$assetHead.Controls.Add($assetCopyBtn)
$assetRefreshBtn = New-Button 'Refresh assets' 918 62 112 32 $orange ([System.Drawing.Color]::White) $fontSm
$assetRefreshBtn.Anchor = 'Top,Right'
$assetHead.Controls.Add($assetRefreshBtn)
$assetSource = New-Label 'Not loaded yet. Press Refresh assets (local gateway first, public gateway fallback).' 22 94 1000 20 $fontSm $muted
$assetSource.Anchor = 'Top,Left,Right'
$assetHead.Controls.Add($assetSource)

# Asset cards in a wrapping flow panel: cards reflow when the window
# is resized / maximized instead of clipping at the old fixed size.
$assetFlow = New-Object System.Windows.Forms.FlowLayoutPanel
$assetFlow.Location = New-Object System.Drawing.Point(24,134)
$assetFlow.Size = New-Object System.Drawing.Size(1052,268)
$assetFlow.Anchor = 'Top,Bottom,Left,Right'
$assetFlow.WrapContents = $true
$assetFlow.AutoScroll = $true
$assetFlow.BackColor = $bg
$assetsPage.Controls.Add($assetFlow)
$assetCards = @{}
foreach ($def in @(
  @('kat',       'KAT (spendable)',        'Full KAT + Katoshi. Protected UTXOs excluded.'),
  @('katrunes',  'KATRUNES',               'KatRune balances (technical: etch / mint).'),
  @('katord',    'Katordinals',            'Inscriptions owned by this address.'),
  @('katlas',    'KATLAS',                 'Plots are Katordinals; gateway plot index pending.'),
  @('chars',     'Characters',             'Character Katordinals; gateway index pending.'),
  @('domains',   'Domains .kat/.kom/.rom/.8ie', '.kat indexed here; .kom/.rom/.8ie pending.'),
  @('rare',      'Rare KATs',              'Rare Katoshi (unit: Katoshi). Gateway rare index pending.'),
  @('protected', 'PROTECTED UTXOS',        'Never spend these as plain KAT.')
)) {
  $card = New-Card 0 0 338 122
  $card.Margin = New-Object System.Windows.Forms.Padding(0,0,12,12)
  $card.Controls.Add((New-Label $def[1] 18 12 300 22 $fontH $ink))
  $val = New-Label '-' 18 38 302 34 $fontBig $ink
  $card.Controls.Add($val)
  $det = New-Label $def[2] 18 76 302 42 $fontSm $muted
  $card.Controls.Add($det)
  $assetFlow.Controls.Add($card)
  $assetCards[$def[0]] = @{ Value = $val; Detail = $det }
}
$assetCards['protected'].Value.ForeColor = $red

# ---- Send selector: explicit asset choice, signing fail-closed ----
$sendCard = New-Card 24 414 1052 168
$sendCard.Anchor = 'Bottom,Left,Right'
$assetsPage.Controls.Add($sendCard)
$sendCard.Controls.Add((New-Label 'Send - choose the asset first' 22 14 500 24 $fontH $ink))
$sendBlocked = New-Label 'SEND BLOCKED on Portable: PSBT signing is unproven here, so this app will not sign or broadcast. Nothing is sent from this page - use the portal / extension wallet to send.' 22 40 1008 34 $fontSm $red
$sendBlocked.Anchor = 'Top,Left,Right'
$sendCard.Controls.Add($sendBlocked)
$sendCard.Controls.Add((New-Label 'Asset:' 22 82 60 22 $font $ink))
$sendAssetBox = New-Object System.Windows.Forms.ComboBox
$sendAssetBox.Location = New-Object System.Drawing.Point(84,80)
$sendAssetBox.Size = New-Object System.Drawing.Size(230,28)
$sendAssetBox.DropDownStyle = 'DropDownList'
$sendAssetBox.Font = $font
[void]$sendAssetBox.Items.AddRange(@('KAT','KatRunes (KATRUNES)','Katordinals','KATLAS plot','Character','Rare KATs (rare Katoshi)','Domain (.kat)','Domain (.kom)','Domain (.rom)','Domain (.8ie)'))
$sendAssetBox.SelectedIndex = 0
$sendCard.Controls.Add($sendAssetBox)
$sendCard.Controls.Add((New-Label 'To (tkat1):' 330 82 80 22 $font $ink))
$sendToBox = New-Object System.Windows.Forms.TextBox
$sendToBox.Location = New-Object System.Drawing.Point(412,80)
$sendToBox.Size = New-Object System.Drawing.Size(330,28)
$sendToBox.Anchor = 'Top,Left,Right'
$sendToBox.Font = $fontMono; $sendToBox.BorderStyle = 'FixedSingle'
$sendCard.Controls.Add($sendToBox)
$sendCard.Controls.Add((New-Label 'Amount / item:' 756 82 110 22 $font $ink))
$sendAmtBox = New-Object System.Windows.Forms.TextBox
$sendAmtBox.Location = New-Object System.Drawing.Point(868,80)
$sendAmtBox.Size = New-Object System.Drawing.Size(162,28)
$sendAmtBox.Anchor = 'Top,Right'
$sendAmtBox.Font = $font; $sendAmtBox.BorderStyle = 'FixedSingle'
$sendCard.Controls.Add($sendAmtBox)
$sendHint = New-Label 'KAT send must exclude protected UTXOs (Katordinals/KatRunes/domains). Spendable KAT above already excludes them.' 22 114 760 40 $fontSm $muted
$sendHint.Anchor = 'Top,Left,Right'
$sendCard.Controls.Add($sendHint)
$sendReviewBtn = New-Button 'Review send (blocked)' 868 112 162 36 $softBg $red $fontSm
$sendReviewBtn.Anchor = 'Top,Right'
$sendCard.Controls.Add($sendReviewBtn)

$script:sendHints = @{
  'KAT' = 'KAT send must exclude protected UTXOs (Katordinals/KatRunes/domains/KATLAS/characters). Spendable KAT above already excludes them. Amount in KAT (1 KAT = 100,000,000 Katoshi).'
  'KatRunes (KATRUNES)' = 'KatRune send moves a protected UTXO with a runestone edict (technical: etch/mint/transfer). Never pick its UTXO as plain KAT. Amount in KatRunes.'
  'Katordinals' = 'Katordinal send moves its protected UTXO whole. Item = inscription number or id. It must never be spent as plain KAT or lost to fee.'
  'KATLAS plot' = 'KATLAS plot send moves the plot Katordinal UTXO whole. Item = plot number. Protected: never plain KAT, never lost to fee.'
  'Character' = 'Character send moves the character Katordinal UTXO whole. Item = inscription number or id. Protected: never plain KAT.'
  'Rare KATs (rare Katoshi)' = 'Rare KATs send moves the rare-Katoshi UTXO whole (unit: Katoshi). Item = UTXO / Katoshi position. Protected: never plain KAT, never lost to fee. Verify rarity in the portal first - gateway index pending.'
  'Domain (.kat)' = '.kat domain send transfers the canonical domain inscription UTXO. Item = name.kat. Protected: never plain KAT.'
  'Domain (.kom)' = '.kom domain send transfers its domain inscription UTXO. Item = name.kom. Gateway index pending - verify ownership in the portal first.'
  'Domain (.rom)' = '.rom domain send transfers its domain inscription UTXO. Item = name.rom. Gateway index pending - verify ownership in the portal first.'
  'Domain (.8ie)' = '.8ie domain send transfers its domain inscription UTXO. Item = name.8ie. Gateway index pending - verify ownership in the portal first.'
}
$sendAssetBox.Add_SelectedIndexChanged({
  $sendHint.Text = $script:sendHints[[string]$sendAssetBox.SelectedItem]
})
$assetPasteBtn.Add_Click({
  $t = [System.Windows.Forms.Clipboard]::GetText()
  if ($t) { $assetAddrBox.Text = $t.Trim() }
})
$assetCopyBtn.Add_Click({
  if ($assetAddrBox.Text.Trim()) {
    [System.Windows.Forms.Clipboard]::SetText($assetAddrBox.Text.Trim())
    $assetSource.Text = 'Receive address copied. Share only the tkat1 address - never a seed or password.'
  }
})
$tabBtns['Assets'].Add_Click({
  if (-not $assetAddrBox.Text.Trim() -and $addrBox.Text.Trim()) {
    $assetAddrBox.Text = $addrBox.Text.Trim()
  }
})
function Get-AssetJson([string]$base, [string]$path) {
  return Invoke-RestMethod -Uri ($base + $path) -TimeoutSec 10 -ErrorAction Stop
}
$assetRefreshBtn.Add_Click({
  $addr = $assetAddrBox.Text.Trim()
  if ($addr -notmatch '^tkat1(p[ac-hj-np-z02-9]{58}|q([ac-hj-np-z02-9]{38}|[ac-hj-np-z02-9]{58}))$') {
    $assetSource.Text = 'Paste a full tkat1 receive address first (testnet only). Nothing was loaded.'
    return
  }
  $bases = @()
  try {
    if ($script:state -and $script:state.gatewayPort -gt 0) {
      $bases += ('http://127.0.0.1:' + $script:state.gatewayPort)
    }
  } catch {}
  $bases += 'https://gateway.8ie8ieengine.xyz'
  $view = $null; $usedBase = $null; $lastErr = ''
  foreach ($base in $bases) {
    try {
      $view = Get-AssetJson $base ('/address/' + $addr + '?utxo_limit=500')
      $usedBase = $base; break
    } catch { $lastErr = $_.Exception.Message }
  }
  if (-not $view) {
    $assetSource.Text = "Could not load assets (gateway unreachable / indexer not synced): $lastErr"
    return
  }
  # KAT: full precision KAT + Katoshi; spendable excludes protected.
  $spendSat = [long]$view.spendableSat
  $assetCards['kat'].Value.Text = ('{0:N8} KAT' -f ($spendSat / 100000000.0))
  $assetCards['kat'].Detail.Text = ('{0:N0} Katoshi spendable. Total {1:N8} KAT incl. protected/immature.' -f $spendSat, ([long]$view.balanceSat / 100000000.0))
  $prot = [int]$view.protectedUtxoCount
  $assetCards['protected'].Value.Text = "$prot protected"
  $assetCards['protected'].Detail.Text = if ($prot -gt 0) {
    'WARNING: these UTXOs carry Katordinals/KatRunes/domains. Never select them as plain KAT - spending one can lose the asset to fee.'
  } else { 'No protected UTXOs at this address. Still check before any send.' }
  # Katordinals + honest KATLAS/character classification.
  $insc = @($view.inscriptions | Where-Object { $_ })
  $assetCards['katord'].Value.Text = "$([int]$view.inscriptionCount) Katordinals"
  $assetCards['katord'].Detail.Text = if ($insc.Count) {
    'Latest: #' + (($insc | Select-Object -Last 3 | ForEach-Object { $_.number }) -join ', #')
  } else { 'No Katordinals at this address.' }
  $katlas = @($insc | Where-Object { [string]$_.metaprotocol -match 'katlas' })
  $chars  = @($insc | Where-Object { [string]$_.metaprotocol -match 'character' })
  $assetCards['katlas'].Value.Text = if ($katlas.Count) { "$($katlas.Count) KATLAS" } else { 'Not indexed yet' }
  $assetCards['katlas'].Detail.Text = 'KATLAS plots are Katordinals. This gateway has no plot index yet, so unclassified plots stay counted under Katordinals - check the portal.'
  $assetCards['chars'].Value.Text = if ($chars.Count) { "$($chars.Count) characters" } else { 'Not indexed yet' }
  $assetCards['chars'].Detail.Text = 'Characters are Katordinals. This gateway has no character index yet, so they stay counted under Katordinals - check the portal.'
  # KATRUNES via the display alias, canonical /runes fallback for
  # gateways that predate the alias. JSON fields unchanged either way.
  try {
    try { $kr = Get-AssetJson $usedBase ('/address/' + $addr + '/katrunes') }
    catch { $kr = Get-AssetJson $usedBase ('/address/' + $addr + '/runes') }
    $bals = @($kr.runeBalances | Where-Object { $_ })
    $assetCards['katrunes'].Value.Text = "$($bals.Count) KATRUNES"
    $assetCards['katrunes'].Detail.Text = if ($bals.Count) {
      (($bals | Select-Object -First 3 | ForEach-Object {
        '{0} {1}' -f $_.displayAmount, $(if ($_.spacedName) { $_.spacedName } else { $_.name })
      }) -join '; ')
    } else { 'No KatRune balances. Forge a KatRune (etch) in the portal.' }
  } catch {
    $assetCards['katrunes'].Value.Text = 'Unavailable'
    $assetCards['katrunes'].Detail.Text = 'KATRUNES endpoint did not answer - not shown as zero.'
  }
  # Domains: .kat indexed; .kom/.rom/.8ie labelled pending, not zero.
  try {
    $dom = Get-AssetJson $usedBase ('/address/' + $addr + '/domains')
    $names = @($dom.domains | Where-Object { $_ } | ForEach-Object { $_.name })
    $assetCards['domains'].Value.Text = "$([int]$dom.domainCount) .kat domains"
    $assetCards['domains'].Detail.Text = ($(if ($names.Count) { ($names | Select-Object -First 3) -join ', ' } else { 'No .kat domains.' }) +
      ' .kom/.rom/.8ie index pending - not shown as zero.')
  } catch {
    $assetCards['domains'].Value.Text = 'Unavailable'
    $assetCards['domains'].Detail.Text = 'Domain endpoint did not answer - not shown as zero.'
  }
  $assetCards['rare'].Value.Text = 'Not indexed yet'
  $assetCards['rare'].Detail.Text = 'Rare KATs are rare Katoshi (unit: Katoshi). This gateway has no rare-Katoshi index yet, so they are not shown as zero. Treat any rare-Katoshi UTXO as protected - never plain KAT, never lost to fee.'
  $assetSource.Text = "Loaded from $usedBase (indexer height $($view.indexerHeight)). Receive/watch only - no keys used."
  AppLog "Assets refreshed for $addr from $usedBase (protected UTXOs: $prot)."
})
$sendReviewBtn.Add_Click({
  # FAIL-CLOSED BY DESIGN: validate + summarise, then block. There is
  # no PSBT build/sign/broadcast path in Portable until signing is
  # proven on Windows hardware; a review must never look like a send.
  $asset = [string]$sendAssetBox.SelectedItem
  $to = $sendToBox.Text.Trim(); $amt = $sendAmtBox.Text.Trim()
  if ($to -notmatch '^tkat1(p[ac-hj-np-z02-9]{58}|q([ac-hj-np-z02-9]{38}|[ac-hj-np-z02-9]{58}))$') {
    $sendHint.Text = 'Enter a full tkat1 recipient address first. Nothing was sent.'
    return
  }
  if (-not $amt) {
    $sendHint.Text = "Enter the $asset amount / item first. Nothing was sent."
    return
  }
  if (($asset -eq 'KAT' -or $asset -like 'KatRunes*') -and $amt -notmatch '^[0-9]+(\.[0-9]+)?$') {
    $sendHint.Text = 'Amount must be a plain number. Nothing was sent.'
    return
  }
  $msg = "Review only - SEND BLOCKED.`r`n`r`nAsset: $asset`r`nTo: $to`r`nAmount / item: $amt`r`n`r`nPortable has no proven PSBT signing path yet, so it will not sign or broadcast and no fake send is made. Protected UTXOs must never be spent as plain KAT. Use the portal / extension wallet to send, then Refresh assets here to watch it land."
  [System.Windows.Forms.MessageBox]::Show($msg, 'KAT - send blocked (signing unproven)') | Out-Null
  AppLog "Send review blocked (fail-closed): $asset to $to amount/item $amt - nothing signed or broadcast."
})

# ================= DEVICES =================
# Real detection from Windows (CIM): CPU model/cores/clock, GPU model(s)/
# reported VRAM/driver. Live CPU load + free RAM + running miner mode/
# threads come from the background poller (UI never blocks). KAT RandomX
# mines on CPU by design; GPUs are detected and shown, never used.
$dev = $pages['Devices']
$cpuName = $env:PROCESSOR_IDENTIFIER
$cpuDetail = ''
$gpuNames = @()
$gpuDetail = ''
try {
  $cpus = @(Get-CimInstance Win32_Processor -ErrorAction Stop)
  if ($cpus.Count -gt 0 -and $cpus[0].Name) { $cpuName = $cpus[0].Name.Trim() }
  $cores = 0; $logical = 0; $clock = 0
  foreach ($c in $cpus) {
    if ($c.NumberOfCores) { $cores += [int]$c.NumberOfCores }
    if ($c.NumberOfLogicalProcessors) { $logical += [int]$c.NumberOfLogicalProcessors }
    if ($c.MaxClockSpeed) { $clock = [int]$c.MaxClockSpeed }
  }
  if ($logical -lt 1) { $logical = [Environment]::ProcessorCount }
  $cpuDetail = "$cores physical cores / $logical logical processors"
  if ($clock -gt 0) { $cpuDetail += " - up to $clock MHz (reported by Windows)" }
} catch {
  $cpuDetail = "$([Environment]::ProcessorCount) logical processors (reported by Windows)"
}
try {
  $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction Stop |
    Where-Object { $_.Name })
  $gpuNames = @($gpus | ForEach-Object { $_.Name.Trim() })
  $gpuLines = @()
  foreach ($g in $gpus) {
    $line = $g.Name.Trim()
    if ($g.AdapterRAM -and [double]$g.AdapterRAM -gt 0) {
      $line += (" - {0:N1} GB VRAM reported" -f ([double]$g.AdapterRAM / 1GB))
    }
    if ($g.DriverVersion) { $line += " - driver $($g.DriverVersion)" }
    $gpuLines += $line
  }
  $gpuDetail = $gpuLines -join "`r`n"
} catch {}

$cpuCard = New-Card 24 8 514 348
$dev.Controls.Add($cpuCard)
$cpuCard.Controls.Add((New-Label 'CPU' 22 18 200 24 $fontH $ink))
$cpuCard.Controls.Add((New-Label '1' 22 48 90 52 (New-Object System.Drawing.Font('Segoe UI',32,[System.Drawing.FontStyle]::Bold)) $ink))
$cpuCard.Controls.Add((New-Label 'CPU MINING (RandomX)' 22 106 300 20 $fontSm $muted))
$cpuCard.Controls.Add((New-Label $cpuName 22 130 470 36 $fontSm $muted))
$cpuCard.Controls.Add((New-Label $cpuDetail 22 168 470 20 $fontSm $muted))
$devLive = New-Label 'CPU load / free RAM: measuring...' 22 190 470 20 $fontSm $muted
$cpuCard.Controls.Add($devLive)
$cpuCard.Controls.Add((New-Label 'Threads' 22 222 70 22 $font $ink))
$threadsBox = New-Object System.Windows.Forms.NumericUpDown
$threadsBox.Location = New-Object System.Drawing.Point(96,220)
$threadsBox.Size = New-Object System.Drawing.Size(64,26)
$threadsBox.Minimum = 1
$threadsBox.Maximum = [Math]::Max(1,[Environment]::ProcessorCount)
$threadsBox.Value = 1  # v25 thermal-safe default (was cores-2: thermal crash)
$cpuCard.Controls.Add($threadsBox)
$cpuCard.Controls.Add((New-Label ("of {0} logical cores (recommended {1})" -f [Environment]::ProcessorCount, [Math]::Max(1,[Environment]::ProcessorCount - 2)) 170 222 320 22 $fontSm $muted))
$lightRadio = New-Object System.Windows.Forms.RadioButton
$lightRadio.Text = 'LIGHT (256 MB RAM, safe on any PC)'
$lightRadio.Location = New-Object System.Drawing.Point(22,254)
$lightRadio.Size = New-Object System.Drawing.Size(300,22)
$lightRadio.ForeColor = $ink; $lightRadio.Font = $fontSm; $lightRadio.Checked = $true
$cpuCard.Controls.Add($lightRadio)
$fullRadio = New-Object System.Windows.Forms.RadioButton
$fullRadio.Text = 'FULL (about 2.1 GB RAM, faster per thread)'
$fullRadio.Location = New-Object System.Drawing.Point(22,280)
$fullRadio.Size = New-Object System.Drawing.Size(360,22)
$fullRadio.ForeColor = $ink; $fullRadio.Font = $fontSm
$cpuCard.Controls.Add($fullRadio)
# $fullCheck kept as the single source the rest of the app reads.
$fullCheck = New-Object System.Windows.Forms.CheckBox
$fullCheck.Visible = $false
$cpuCard.Controls.Add($fullCheck)
$fullRadio.Add_CheckedChanged({ $fullCheck.Checked = $fullRadio.Checked })
$lightRadio.Add_CheckedChanged({ if ($lightRadio.Checked) { $fullCheck.Checked = $false } })
$devMiner = New-Label 'Miner: not running. Thread/mode apply on START or 8 Mine KAT.' 22 310 470 20 $fontSm $muted
$cpuCard.Controls.Add($devMiner)

$gpuCard = New-Card 562 8 514 348
$dev.Controls.Add($gpuCard)
$gpuCard.Controls.Add((New-Label 'GPU' 22 18 200 24 $fontH $ink))
$gpuCard.Controls.Add((New-Label ("{0}" -f $gpuNames.Count) 22 48 90 52 (New-Object System.Drawing.Font('Segoe UI',32,[System.Drawing.FontStyle]::Bold)) $ink))
$gpuCard.Controls.Add((New-Label "GPU'S DETECTED" 22 106 300 20 $fontSm $muted))
$gpuList = if ($gpuDetail) { $gpuDetail } else { 'No GPU reported by Windows.' }
$gpuCard.Controls.Add((New-Label $gpuList 22 130 470 110 $fontSm $muted))
$gpuCard.Controls.Add((New-Label 'KAT RandomX mines on CPU by design - GPUs are detected and shown, not used, and stay free for everything else.' 22 252 470 40 $fontSm $muted))
$gpuCard.Controls.Add((New-Label 'VRAM is what Windows reports (some cards report a capped number).' 22 296 470 20 $fontSm $muted))

$devAddrCard = New-Card 24 372 1052 140
$dev.Controls.Add($devAddrCard)
$devAddrCard.Controls.Add((New-Label 'Mining address' 22 18 300 24 $fontH $ink))
$devAddr = New-Label '(faucet wallet)' 22 54 900 24 $fontMono $ink
$devAddrCard.Controls.Add($devAddr)
$devAddrCard.Controls.Add((New-Label 'Edit it on the Dashboard. Blank funds the faucet wallet; paste your tkat1 to mine to yourself.' 22 88 900 20 $fontSm $muted))
$devApplyBtn = New-Button 'Apply threads/mode + mine (8)' 742 92 288 34 $orange ([System.Drawing.Color]::White) $fontSm
$devApplyBtn.Enabled = $true
$devAddrCard.Controls.Add($devApplyBtn)
$devApplyBtn.Add_Click({ Invoke-NumberedAction 8 })
$tabBtns['Devices'].Add_Click({
  $devAddr.Text = if ($addrBox.Text.Trim()) { $addrBox.Text.Trim() } else { '(faucet wallet)' }
})

# ================= BENCHMARK =================
# Real measured numbers, estimates labelled: block pace from the last
# block timestamps on YOUR node, miner hashrate parsed from the miner's
# own log lines (logs\miner.log), difficulty + network hashrate estimate
# from node RPC. Nothing invented; stale/missing data shows '-'.
$benchPage = $pages['Benchmark']
$benchCard = New-Card 24 8 1052 560
$benchPage.Controls.Add($benchCard)
$benchCard.Controls.Add((New-Label 'Benchmark - measured pace + hashrate' 22 18 560 24 $fontH $ink))
$benchCard.Controls.Add((New-Label 'Measured from your node + miner. Estimates are labelled (est.) - testnet coins have NO value.' 22 48 1000 20 $fontSm $muted))
$bench = @{}
$bench['interval'] = New-Stat $benchCard 'AVG BLOCK TIME (MEASURED)' 22 92 240
$bench['perday']   = New-Stat $benchCard 'EST. BLOCKS / DAY' 282 92 240
$bench['katday']   = New-Stat $benchCard 'EST. KAT / DAY (SOLO)' 542 92 260
$bench['eta']      = New-Stat $benchCard 'FAUCET MATURITY ETA (EST.)' 822 92 220
$bench['minerhash'] = New-Stat $benchCard 'MINER HASHRATE (MEASURED)' 22 180 240
$bench['bhash']    = New-Stat $benchCard 'NETWORK HASHRATE (EST.)' 282 180 240
$bench['bdiff']    = New-Stat $benchCard 'DIFFICULTY (NODE)' 542 180 260
$bench['bmode']    = New-Stat $benchCard 'MINER MODE / THREADS' 822 180 220
$bench['expected'] = New-Stat $benchCard 'EXPECTED HASHES / BLOCK' 22 268 240
$bench['estblock'] = New-Stat $benchCard 'EST. TIME / BLOCK (YOUR MINER)' 282 268 240
$bench['found']    = New-Stat $benchCard 'BLOCKS FOUND (THIS MINER)' 542 268 260
$bench['bheight']  = New-Stat $benchCard 'BLOCK HEIGHT' 822 268 220
$benchSource = New-Label 'Press START - benchmark fills in from live node/miner data within seconds.' 22 356 1000 40 $fontSm $muted
$benchCard.Controls.Add($benchSource)
$benchCard.Controls.Add((New-Label 'Solo estimate assumes you mine every block (true while you are the only miner). More miners = blocks arrive at the target pace, rewards split. Any single block can take seconds or many minutes - that variance is normal proof-of-work.' 22 404 1000 40 $fontSm $muted))
$benchBtn = New-Button 'Recalculate' 22 460 160 38 $orange ([System.Drawing.Color]::White) $fontH
$benchBtn.Enabled = $true
$benchCard.Controls.Add($benchBtn)
$benchCard.Controls.Add((New-Label 'Updates automatically every few seconds from the node + miner log.' 196 468 700 22 $fontSm $muted))

# ================= PLUGINS + SETTINGS (numbered tools 1-9) =================
# The old numbered .bat actions live INSIDE the app now: pre-enabled,
# ready buttons in Settings (big) and Plugins (compact), wired to the
# same backend as START/STOP (app\start-all.ps1 / app\stop-all.ps1).
# No separate windows, no prompts, no bypassing app status/self-heal.
# The advanced\ .bat files stay in the package for advanced users only;
# a beginner never needs them - one Play/START does everything.
$numberedDefs = @(
  @(1, '1 Start seed',        'Node only (the chain)'),
  @(2, '2 Check seed',        'Height, peers, IPs - report only'),
  @(3, '3 Mine + fund faucet','Mine to faucet, height 101 goal'),
  @(4, '4 Start faucet',      'Faucet on this PC only'),
  @(5, '5 Start gateway',     'Explorer + faucet claim'),
  @(6, '6 Stop seed',         'Graceful node stop only'),
  @(7, '7 Gateway tunnel',    'Public link (gateway only)'),
  @(8, '8 Mine KAT',          'Mine with address/threads/mode'),
  @(9, '9 Check earnings',    'Faucet + miner balances')
)
$script:actionBtns = @()
function New-NumberedButton($num, [string]$label, $x, $y, $w, $h, $f) {
  $b = New-Button $label $x $y $w $h $softBg $ink $f
  $b.Enabled = $true   # pre-enabled / ready from the moment the app opens
  $b.Tag = [int]$num
  $b.Add_Click({ param($sender, $e) Invoke-NumberedAction ([int]$sender.Tag) })
  $script:actionBtns += $b
  return $b
}

$plug = $pages['Plugins']
$svcCard = New-Card 24 8 1052 110
$plug.Controls.Add($svcCard)
$svcCard.Controls.Add((New-Label 'Services' 22 14 200 24 $fontH $ink))
$dots = @{}; $svcLabels = @{}
$svcDefs = @(@('node','Node'),@('miner','Miner'),@('faucet','Faucet'),@('gateway','Gateway'),@('tunnel','Tunnel (public link)'))
$sx = 22
foreach ($d in $svcDefs) {
  $dot = New-Label ([char]0x25CF) $sx 52 22 22 $fontH $muted
  $svcCard.Controls.Add($dot)
  $w = if ($d[0] -eq 'tunnel') { 215 } else { 150 }
  $svcName = New-Label $d[1] ($sx + 22) 54 $w 20 $font $ink
  $svcCard.Controls.Add($svcName)
  $svcLabels[$d[0]] = $svcName
  $dots[$d[0]] = $dot
  $sx += ($w + 30)
}
$svcCard.Controls.Add((New-Label 'RPC + faucet: 127.0.0.1 only. Tunnel exposes ONLY the gateway.' 22 80 900 20 $fontSm $muted))

$advCard = New-Card 24 132 1052 250
$plug.Controls.Add($advCard)
$advCard.Controls.Add((New-Label 'Numbered tools 1-9 - ready now, same backend as START/STOP (no separate windows)' 22 14 900 24 $fontH $ink))
$ax = 22; $ay = 52; $col = 0
foreach ($d in $numberedDefs) {
  $advCard.Controls.Add((New-NumberedButton $d[0] $d[1] $ax $ay 238 34 $fontSm))
  $col++; $ax += 252
  if ($col -ge 4) { $col = 0; $ax = 22; $ay += 44 }
}
foreach ($extra in @('Start everything','Status dashboard','Stop everything')) {
  $b = New-Button $extra $ax $ay 238 34 $softBg $ink $fontSm
  $b.Enabled = $true
  $b.Tag = $extra
  $b.Add_Click({
    param($sender, $e)
    if ([string]$sender.Tag -eq 'Start everything') { Start-Kat }
    elseif ([string]$sender.Tag -eq 'Stop everything') { Stop-Kat }
    else { Show-Page 'Dashboard'; AppLog "Status: $($svcStrip.Text -replace "`r`n",' ')" }
  })
  $advCard.Controls.Add($b)
  $col++; $ax += 252
  if ($col -ge 4) { $col = 0; $ax = 22; $ay += 44 }
}
$logsBtn = New-Button 'Open logs folder' 22 192 238 34 $softBg $ink $fontSm
$logsBtn.Enabled = $true
$advCard.Controls.Add($logsBtn)
$dataBtn = New-Button 'Open chain data folder' 274 192 238 34 $softBg $ink $fontSm
$dataBtn.Enabled = $true
$advCard.Controls.Add($dataBtn)
$advCard.Controls.Add((New-Label 'Ports: P2P 19333 - RPC 127.0.0.1:19332 (never public)' 526 200 500 20 $fontSm $muted))

$logBox = New-Object System.Windows.Forms.TextBox
$logBox.Location = New-Object System.Drawing.Point(24,398)
$logBox.Size = New-Object System.Drawing.Size(1052,180)
$logBox.Multiline = $true; $logBox.ReadOnly = $true
$logBox.ScrollBars = 'Vertical'
$logBox.Font = $fontMono; $logBox.BackColor = [System.Drawing.Color]::White; $logBox.ForeColor = $muted
$logBox.BorderStyle = 'FixedSingle'
$plug.Controls.Add($logBox)

# ---------- SETTINGS page: same 1-9, big ready buttons ----------
$setPage = $pages['Settings']
$setCard = New-Card 24 8 1052 388
$setPage.Controls.Add($setCard)
$setCard.Controls.Add((New-Label 'Settings - numbered tools 1-9' 22 16 600 24 $fontH $ink))
$setCard.Controls.Add((New-Label 'Ready now - every button is live, no setup and no prompts. Each runs the same backend as START/STOP and reports in the status line + Plugins log.' 22 44 1000 20 $fontSm $muted))
$gx = 22; $gy = 76; $gcol = 0
foreach ($d in $numberedDefs) {
  $label = "$($d[1])`r`n$($d[2])"
  $setCard.Controls.Add((New-NumberedButton $d[0] $label $gx $gy 330 62 $font))
  $gcol++; $gx += 344
  if ($gcol -ge 3) { $gcol = 0; $gx = 22; $gy += 74 }
}
$actionState = New-Label 'Services: Node Stopped - Miner Stopped - Faucet Stopped - Gateway Stopped - Public link Stopped' 22 306 1000 20 $fontSm $muted
$setCard.Controls.Add($actionState)
$settingsSummary = New-Label 'Mining settings: address (faucet wallet) - threads - mode LIGHT. Change them on Dashboard (address) and Devices (threads/mode); 3 and 8 use them as shown.' 22 332 1000 36 $fontSm $muted
$setCard.Controls.Add($settingsSummary)
$settingsStatus = New-Label '' 22 360 1000 20 $fontH $ink
$setCard.Controls.Add($settingsStatus)

$setCard2 = New-Card 24 412 1052 216
$setPage.Controls.Add($setCard2)
$setCard2.Controls.Add((New-Label 'Folders + safety' 22 16 400 24 $fontH $ink))
$setLogsBtn = New-Button 'Open logs folder' 22 52 238 34 $softBg $ink $fontSm
$setLogsBtn.Enabled = $true
$setCard2.Controls.Add($setLogsBtn)
$setDataBtn = New-Button 'Open chain data folder' 274 52 238 34 $softBg $ink $fontSm
$setDataBtn.Enabled = $true
$setCard2.Controls.Add($setDataBtn)
$moveChainBtn = New-Button 'Move chain to extra drive...' 526 52 300 34 $softBg $ink $fontSm
$moveChainBtn.Enabled = $true
$setCard2.Controls.Add($moveChainBtn)
$resyncBtn = New-Button 'Safe resync / reindex...' 526 92 300 34 $softBg $ink $fontSm
$resyncBtn.Enabled = $true
$setCard2.Controls.Add($resyncBtn)
$resyncBtn.Add_Click({
  $ask = [System.Windows.Forms.MessageBox]::Show(
    "Safe resync backs up your wallets (copy), renames the chain index to a dated backup (never deletes blocks or keys), rebuilds it from your blocks, and re-dials the seed.`r`n`r`nUse it when height is stuck far behind / STALE TIP shows. It can take a few minutes on USB.`r`n`r`nContinue?",
    'KAT - Safe resync', 'YesNo', 'Question')
  if ($ask -eq 'Yes') {
    [void](Run-Backend 'start-all.ps1' @('-Only','resync') 'Safe resync: wallet backup + index rebuild + seed re-dial...' 'start')
  }
})
$connectSeedBtn = New-Button 'Connect Seed Now' 22 132 238 34 $softBg $ink $fontSm
$connectSeedBtn.Enabled = $true
$setCard2.Controls.Add($connectSeedBtn)
$connectSeedBtn.Add_Click({
  [void](Run-Backend 'start-all.ps1' @('-Only','connect-seed') 'Connect Seed Now: DNS, TCP 19333, ban clear, peer table, handshake verdict...' 'start')
})
$importBootstrapBtn = New-Button 'Import Bootstrap...' 274 132 238 34 $softBg $ink $fontSm
$importBootstrapBtn.Enabled = $true
$setCard2.Controls.Add($importBootstrapBtn)
$importBootstrapBtn.Add_Click({
  $dlg = New-Object System.Windows.Forms.OpenFileDialog
  $dlg.Title = 'Choose the KAT bootstrap snapshot (.zip from the anchor)'
  $dlg.Filter = 'Bootstrap snapshot (*.zip)|*.zip|All files (*.*)|*.*'
  if ($dlg.ShowDialog() -ne 'OK') { return }
  $ask = [System.Windows.Forms.MessageBox]::Show(
    "Import Bootstrap replaces blocks + chainstate with the verified canonical snapshot (manifest + SHA256 checked first).`r`n`r`nYour wallets are COPIED to a dated backup and never deleted. Your old chain is RENAMED .pre-bootstrap-<date>, never deleted - rollback is automatic if the import does not verify.`r`n`r`nUse it when STALE/FORK shows and Connect Seed Now cannot reach the seed. Continue?",
    'KAT - Import Bootstrap', 'YesNo', 'Question')
  if ($ask -eq 'Yes') {
    [void](Run-Backend 'start-all.ps1' @('-Only','import-bootstrap','-BootstrapPath',('"' + $dlg.FileName + '"')) 'Import Bootstrap: verify manifest/SHA256, backup wallets, swap chain, verify height...' 'start')
  }
})
$chainPathLabel = New-Label "Chain folder now: $datadir (reused, never wiped)" 22 96 1000 20 $fontSm $ink
$setCard2.Controls.Add($chainPathLabel)
$setCard2.Controls.Add((New-Label 'Stale/fork? Connect Seed Now first (exact verdict). Seed unreachable? Import Bootstrap (canonical snapshot). Safe resync/reindex alone cannot fix peers/fork. RPC/faucet stay on this PC. Testnet only - coins have NO value.' 22 174 1000 36 $fontSm $muted))

# ---------- bottom strip: status + public link ----------
$statusLine = New-Label 'Tap the Mining circle. Everything else happens for you.' 24 722 430 40 $fontH $ink
$statusLine.Anchor = 'Bottom,Left'
$form.Controls.Add($statusLine)
$svcStrip = New-Label 'Node: Stopped  Miner: Stopped  Faucet: Stopped  Gateway: Stopped  Link: Stopped' 24 764 430 30 $fontSm $muted
$svcStrip.Anchor = 'Bottom,Left'
$form.Controls.Add($svcStrip)
$form.Controls.Add((New-Label 'Public link:' 466 736 190 22 $fontSm $muted))
$urlBox = New-Object System.Windows.Forms.TextBox
$urlBox.Location = New-Object System.Drawing.Point(466,758)
$urlBox.Size = New-Object System.Drawing.Size(500,28)
$urlBox.Font = $fontMono; $urlBox.BackColor = [System.Drawing.Color]::White; $urlBox.ForeColor = $green
$urlBox.BorderStyle = 'FixedSingle'; $urlBox.ReadOnly = $true
$urlBox.Text = '(appears after START)'
$form.Controls.Add($urlBox)
$copyBtn = New-Button 'Copy' 976 758 100 28 $softBg $ink $fontSm
$copyBtn.Anchor = 'Bottom,Right'
$urlBox.Anchor = 'Bottom,Left,Right'
$form.Controls.Add($copyBtn)
function AppLog([string]$m) {
  if ($logBox.TextLength -gt 60000) { $logBox.Text = $logBox.Text.Substring(30000) }
  $logBox.AppendText(("[{0}] {1}`r`n" -f (Get-Date -Format 'HH:mm:ss'), $m))
}

# ---------- handlers ----------
$connectBtn.Add_Click({ Start-Process 'https://8ie8ieengine.xyz' })
$minBtn.Add_Click({ $form.WindowState = 'Minimized' })
$closeBtn.Add_Click({ $form.Close() })
$logsBtn.Add_Click({ Start-Process explorer.exe $logs })
$setLogsBtn.Add_Click({ Start-Process explorer.exe $logs })
$setDataBtn.Add_Click({ Start-Process explorer.exe $datadir })
$dataBtn.Add_Click({ Start-Process explorer.exe $datadir })
# ---------- v36: move chain to an extra drive (copy, never move) ----------
# Copies the WHOLE chain folder to <chosen>\.kat-testnet, verifies
# file count + total bytes + testnet3 wallets, and only then writes
# the pointer file the resolver reads. The old folder is left
# untouched as a backup - this code never deletes anything.
function Move-ChainToExtraDrive {
  $title = 'Move chain to extra drive'
  function Refuse([string]$m) {
    [System.Windows.Forms.MessageBox]::Show($m, $title) | Out-Null
    AppLog "Move chain refused: $m"
  }
  if ($env:KAT_DATADIR -and $env:KAT_DATADIR.Trim()) {
    Refuse "The KAT_DATADIR setting is in charge of the chain folder right now ($($env:KAT_DATADIR.Trim())), so the move button cannot change it. Remove that setting first, reopen the app, then use this button."
    return
  }
  $lockAlive = $false
  if (Test-Path $sharedLockFile) {
    try {
      $lockPid = [int](((Get-Content $sharedLockFile -Raw).Trim() -split '\|')[0])
      if ($lockPid -gt 0 -and (Get-Process -Id $lockPid -ErrorAction SilentlyContinue)) { $lockAlive = $true }
    } catch {}
  }
  $st = $script:state
  if ($script:busy -or $script:wantRunning -or $lockAlive -or
      ($script:playState -eq 'Running' -or $script:playState -eq 'Starting' -or $script:playState -eq 'Stopping') -or
      ($st -and ($st.nodeUp -or $st.minerOn -or $st.faucetOn -or $st.gatewayOn -or $st.cfOn)) -or
      @(Get-Process katd -ErrorAction SilentlyContinue).Count -gt 0 -or
      @(Get-Process kat-miner -ErrorAction SilentlyContinue).Count -gt 0) {
    Refuse 'KAT is running. Press STOP first and wait until everything shows Stopped, then press "Move chain to extra drive..." again. Copying a live chain could copy half-written files.'
    return
  }
  if (-not (Test-Path -LiteralPath (Join-Path $datadir 'testnet3\wallets'))) {
    Refuse "There is no chain to move yet - $datadir has no testnet3 wallets folder. Press START once so the chain and wallets are created, press STOP, then use this button."
    return
  }
  $picker = New-Object System.Windows.Forms.FolderBrowserDialog
  $picker.Description = 'Pick a folder on your extra drive. KAT will copy the whole chain into a .kat-testnet folder inside it. The app itself stays where it is.'
  $picker.ShowNewFolderButton = $true
  if ($picker.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
  $chosen = $picker.SelectedPath
  if ($chosen.Length -gt 3) { $chosen = $chosen.TrimEnd('\') }
  $dest = Join-Path $chosen '.kat-testnet'
  $srcNorm = $datadir.TrimEnd('\').ToLowerInvariant()
  $dstNorm = $dest.TrimEnd('\').ToLowerInvariant()
  if ($dstNorm -eq $srcNorm) {
    Refuse "Your chain is already in $dest - nothing to move."
    return
  }
  if ($dstNorm.StartsWith($srcNorm + '\') -or $srcNorm.StartsWith($dstNorm + '\')) {
    Refuse "That folder is inside your current chain folder (or contains it), so copying would copy into itself. Pick a folder on the extra drive instead. Nothing was copied."
    return
  }
  if (Test-Path -LiteralPath $dest) {
    $existing = @(Get-ChildItem -LiteralPath $dest -Force -ErrorAction SilentlyContinue)
    if ($existing.Count -gt 0) {
      Refuse "$dest already exists and is not empty, so KAT will not copy over it (it might be another chain). Pick a different folder, or rename that folder yourself first. Nothing was copied."
      return
    }
  }
  $srcFiles = @(Get-ChildItem -LiteralPath $datadir -Recurse -Force -File -ErrorAction Stop)
  $srcBytes = [long](($srcFiles | Measure-Object -Property Length -Sum).Sum)
  try {
    $drive = New-Object System.IO.DriveInfo($dest.Substring(0, 2))
    if ($drive.AvailableFreeSpace -lt ($srcBytes + 100MB)) {
      Refuse ("Drive {0} does not have enough free space: the chain is about {1:N0} MB and the drive has {2:N0} MB free. Free some space or pick another drive. Nothing was copied." -f $dest.Substring(0,2), ($srcBytes / 1MB), ($drive.AvailableFreeSpace / 1MB))
      return
    }
  } catch {}
  $ask = [System.Windows.Forms.MessageBox]::Show(
    ("Copy your whole KAT chain folder?`r`n`r`nFrom:  $datadir`r`nTo:      $dest`r`n`r`n" +
     "This copies everything - blocks, chainstate, wallets and indexes (about {0:N0} MB). " +
     "It is a COPY, not a move: the old folder stays untouched as your backup. " +
     "The app itself stays where it is; only the chain data goes to the extra drive.`r`n`r`n" +
     "The window may not respond while copying - do not close it. Use an internal drive if you can; " +
     "a USB drive that disconnects mid-write can corrupt the chain.`r`n`r`nCopy now?" -f ($srcBytes / 1MB)),
    $title, [System.Windows.Forms.MessageBoxButtons]::YesNo)
  if ($ask -ne [System.Windows.Forms.DialogResult]::Yes) { return }
  $moveChainBtn.Enabled = $false
  $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
  $statusLine.Text = "Copying chain to $dest - do not close the app..."
  AppLog "Copying chain folder $datadir -> $dest ($($srcFiles.Count) files, $srcBytes bytes)..."
  $form.Refresh()
  try {
    if (Test-Path -LiteralPath $dest) {
      Get-ChildItem -LiteralPath $datadir -Force | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination $dest -Recurse -Force -ErrorAction Stop
      }
    } else {
      Copy-Item -LiteralPath $datadir -Destination $dest -Recurse -Force -ErrorAction Stop
    }
    $dstFiles = @(Get-ChildItem -LiteralPath $dest -Recurse -Force -File -ErrorAction Stop)
    $dstBytes = [long](($dstFiles | Measure-Object -Property Length -Sum).Sum)
    $srcWallets = @(Get-ChildItem -LiteralPath (Join-Path $datadir 'testnet3\wallets') -Force -ErrorAction Stop)
    $dstWalletDir = Join-Path $dest 'testnet3\wallets'
    $dstWallets = if (Test-Path -LiteralPath $dstWalletDir) {
      @(Get-ChildItem -LiteralPath $dstWalletDir -Force -ErrorAction Stop) } else { @() }
    if ($dstFiles.Count -ne $srcFiles.Count -or $dstBytes -ne $srcBytes -or
        $dstWallets.Count -eq 0 -or $dstWallets.Count -ne $srcWallets.Count) {
      Refuse ("The copy did not verify (old folder: $($srcFiles.Count) files / $srcBytes bytes; copy: $($dstFiles.Count) files / $dstBytes bytes; wallets in copy: $($dstWallets.Count)). " +
        "KAT has NOT switched to the copy - your chain is still $datadir and untouched. " +
        "The incomplete copy is at $dest; delete it yourself, then try again.")
      $moveChainBtn.Enabled = $true
      return
    }
    Write-KatChainMarker $dest
    $pointerFile = Join-Path $env:USERPROFILE '.kat-testnet-location.txt'
    # v37 portable pointer: any-drive form, so a USB / extra drive
    # keeps working when Windows changes its letter.
    $pointerValue = if ($dest -match '^[A-Za-z]:(\\.+)$') { '*:' + $Matches[1] } else { $dest }
    [System.IO.File]::WriteAllText($pointerFile, $pointerValue + "`r`n",
      (New-Object System.Text.UTF8Encoding($false)))
    $script:chainMoved = $true
    $chainPathLabel.Text = "Chain folder now: $dest (close and reopen the app to use it)"
    $statusLine.Text = 'Chain copied and verified. Close and reopen the app, then press START.'
    AppLog "Chain copy verified ($($dstFiles.Count) files, $dstBytes bytes, $($dstWallets.Count) wallet entries). Pointer file $pointerFile now says $dest. Old folder $datadir kept as backup."
    [System.Windows.Forms.MessageBox]::Show(
      ("Done - your chain was copied and verified.`r`n`r`nNew chain folder:  $dest`r`nOld folder (backup, untouched):  $datadir`r`n`r`n" +
       "Next: close this app completely, reopen it, press START, and check your height and balance look right.`r`n`r`n" +
       "Only after you have verified that, you may delete the old folder yourself to free the space. " +
       "Do NOT run v35 or older after this move - old versions only read the old folder and would show the old chain."),
      $title) | Out-Null
  } catch {
    Refuse ("The copy failed: $($_.Exception.Message)`r`n`r`nKAT has NOT switched folders - your chain is still $datadir and untouched. " +
      "A partial copy may be at $dest; delete it yourself before trying again.")
    $moveChainBtn.Enabled = $true
  } finally {
    $form.Cursor = [System.Windows.Forms.Cursors]::Default
  }
}
$moveChainBtn.Add_Click({ Move-ChainToExtraDrive })
$pasteBtn.Add_Click({
  $t = [System.Windows.Forms.Clipboard]::GetText()
  if ($t -match '(tkat1[qpzry9x8gf2tvdw0s3jn54khce6mua7l]{38,59})') { $addrBox.Text = $Matches[1] }
  elseif ($t) { $addrBox.Text = ($t.Trim() -replace '\s','') }
  $addrBox.SelectionStart = 0
})
$faucetBtn.Add_Click({
  $fa = Get-FaucetAddress
  if ($fa) { $addrBox.Text = $fa; $addrBox.SelectionStart = 0; AppLog "Mining rewards -> faucet wallet $fa" }
  else { $addrBox.Text = ''; AppLog 'Mining rewards will fund the faucet wallet (address fills in after first START).' }
})
$copyBtn.Add_Click({
  if ($urlBox.Text -match 'trycloudflare|gateway\.8ie8ieengine\.xyz') {
    [System.Windows.Forms.Clipboard]::SetText($urlBox.Text)
    AppLog 'Public link ready - copied.'
    $statusLine.Text = 'Public link ready - copied.'
  }
})

# ---------- address repair / faucet auto-fill (v17) ----------
function Test-TkatAddress([string]$a) {
  # Full bech32 checksum check (not just length/charset): a typo'd address
  # must never quietly receive mining rewards. Node validateaddress in the
  # backend is the second, authoritative check.
  if ($a -notmatch '^tkat1[qpzry9x8gf2tvdw0s3jn54khce6mua7l]{38,59}$') { return $false }
  # tkat1 lengths: P2WPKH = 44, P2WSH/taproot = 64 (v18 wrongly used 43, the bc1 length)
  if ($a.Length -ne 44 -and $a.Length -ne 64) { return $false }
  $charset = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l'
  $gen = @(0x3b6a57b2, 0x26508e6d, 0x1ea119fa, 0x3d4233dd, 0x2a1462b3)
  $chk = 1
  foreach ($ch in 'tkat'.ToCharArray()) {
    $top = $chk -shr 25
    $chk = (($chk -band 0x1ffffff) -shl 5) -bxor ([int]$ch -shr 5)
    for ($i = 0; $i -lt 5; $i++) { if (($top -shr $i) -band 1) { $chk = $chk -bxor $gen[$i] } }
  }
  $top = $chk -shr 25
  $chk = (($chk -band 0x1ffffff) -shl 5) -bxor 0
  for ($i = 0; $i -lt 5; $i++) { if (($top -shr $i) -band 1) { $chk = $chk -bxor $gen[$i] } }
  foreach ($ch in 'tkat'.ToCharArray()) {
    $top = $chk -shr 25
    $chk = (($chk -band 0x1ffffff) -shl 5) -bxor ([int]$ch -band 31)
    for ($i = 0; $i -lt 5; $i++) { if (($top -shr $i) -band 1) { $chk = $chk -bxor $gen[$i] } }
  }
  foreach ($ch in $a.Substring(5).ToCharArray()) {
    $v = $charset.IndexOf($ch)
    if ($v -lt 0) { return $false }
    $top = $chk -shr 25
    $chk = (($chk -band 0x1ffffff) -shl 5) -bxor $v
    for ($i = 0; $i -lt 5; $i++) { if (($top -shr $i) -band 1) { $chk = $chk -bxor $gen[$i] } }
  }
  # witness v0 ('q') = bech32 (chk 1); v1+ taproot ('p') = bech32m
  if ($chk -lt 0) { $chk = $chk + 4294967296 }  # PS hex literals are signed; compare unsigned
  if ($a[5] -eq 'q') { return ($chk -eq 1) }
  if ($a[5] -eq 'p') { return ($chk -eq 734539939) }  # bech32m constant 0x2bc830a3
  return $false
}
function Update-DestLine {
  $a = ($addrBox.Text.Trim() -replace '\s','')
  $fa = Get-FaucetAddress
  if (-not $a) { $destLine.Text = 'Rewards go to: faucet wallet (blank = faucet)' }
  elseif ($fa -and $a -eq $fa) { $destLine.Text = 'Rewards go to: faucet wallet' }
  elseif (Test-TkatAddress $a) { $destLine.Text = "Rewards go to: YOUR address ...$($a.Substring($a.Length - 6))" }
  else { $destLine.Text = 'Address looks incomplete/invalid - START will refuse it. Fix or clear it.' }
}
function Get-FaucetAddress {
  foreach ($f in @((Join-Path $datadir 'faucet-address.txt'), (Join-Path $root 'launcher\faucet-address.txt'))) {
    if (Test-Path $f) {
      $v = ((Get-Content $f -Raw).Trim() -replace '\s','')
      if (Test-TkatAddress $v) { return $v }
    }
  }
  return $null
}
$script:addrNote = $null
function Repair-Address {
  # Load-time only: a saved incomplete address is cleared (with a note),
  # never silently swapped for a different destination at START time.
  $a = ($addrBox.Text.Trim() -replace '\s','')
  if (Test-TkatAddress $a) { $addrBox.Text = $a; $addrBox.SelectionStart = 0; Update-DestLine; return $a }
  if ($a) {
    $script:addrNote = 'Saved mining address was incomplete/invalid and was cleared. Blank = faucet wallet; paste your full tkat1 to mine to yourself.'
    $addrBox.Text = ''
  } else {
    $fa = Get-FaucetAddress
    if ($fa) { $addrBox.Text = $fa }
  }
  $addrBox.SelectionStart = 0
  Update-DestLine
  return $addrBox.Text
}

# ---------- settings ----------
$settingsSource = if (Test-Path $settingsFile) { $settingsFile }
                  elseif (Test-Path $legacySettings) { $legacySettings } else { $null }
if ($settingsSource) {
  foreach ($line in (Get-Content $settingsSource)) {
    if ($line -match '^address=(.*)$') { $addrBox.Text = $Matches[1] }
    if ($line -match '^threads=(\d+)$') {
      $v = [int]$Matches[1]
      # v25: a saved high thread count from v24- is clamped to 2 on
      # load (thermal crash); raise it deliberately on Devices.
      if ($v -ge 1 -and $v -le $threadsBox.Maximum) { $threadsBox.Value = [Math]::Min($v, 2) }
    }
    if ($line -match '^full=1$') { $fullCheck.Checked = $true; $fullRadio.Checked = $true }
  }
}
[void](Repair-Address)
function Save-Settings {
  # Settings live with the chain (the resolved chain folder) so they
  # survive package updates and read-only install folders.
  try {
    if (-not (Test-Path $datadir)) { New-Item -ItemType Directory -Path $datadir | Out-Null }
    $lines = @("address=$($addrBox.Text.Trim())", "threads=$($threadsBox.Value)",
               "full=$(if ($fullCheck.Checked) {1} else {0})")
    Set-Content -Path $settingsFile -Value $lines
  } catch {}
}
$addrBox.Add_TextChanged({ Update-DestLine })

# ---------- Play/Pause state (v22) ----------
# One state drives the circle icon, the word under it, and the primary
# button, and it changes IMMEDIATELY on tap - it never sits on 'Paused'
# after Play is pressed while services are still coming up. The poller
# then reconciles it with real service state every few seconds.
function Update-PlayState([string]$state) {
  $script:playState = $state
  $script:miningOn = ($state -eq 'Running' -or $state -eq 'Starting')
  $mineState.Text = switch ($state) {
    'Starting' { 'Starting all services...' }
    'Running'  { 'Mining - tap to Pause' }
    'Stopping' { 'Stopping...' }
    'Partial'  { 'Partly running - press Play' }
    'Degraded' { 'Needs attention - see log' }
    default    { 'Paused - press Play' }
  }
  $mineState.ForeColor = if ($state -eq 'Running') { $ink }
                         elseif ($state -eq 'Degraded') { $red } else { $muted }
  $startBtn.Text = if ($state -eq 'Running' -or $state -eq 'Starting') { 'PAUSE' } else { 'START' }
  $startBtn.Enabled = ($state -ne 'Stopping')
  $circle.Invalidate()
}

# ---------- backend jobs ----------
$script:busy = $false
$script:jobKind = $null        # 'start' | 'stop' | 'heal'
$script:pendingStop = $false   # STOP pressed during START: cancel + queue stop
$script:pendingRestart = $false
$script:cancelAt = $null      # when STOP-during-START was pressed
$script:jobKilled = $false    # watchdog had to end a hung backend job
$script:healAttempts = 0
$script:healNextAt = [DateTime]::MinValue
$script:healGaveUp = $false
function Run-Backend([string]$script, [string[]]$extra, [string]$label, [string]$kind) {
  if ($script:busy) { AppLog 'Already working - give it a moment.'; return $false }
  $script:busy = $true
  $script:jobKind = $kind
  # v22: primary button becomes PAUSE and stays live during START, so
  # tapping Play again pauses/cancels. Only a stop job disables it.
  $restartBtn.Enabled = $false
  $stopBtn.Enabled = $true   # STOP always works, even mid-START (v20)
  if ($kind -eq 'stop') { Update-PlayState 'Stopping' }
  elseif ($kind -ne 'check') { Update-PlayState 'Starting' }
  $statusLine.Text = $label
  $ps1 = Join-Path $PSScriptRoot $script
  $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$ps1`""
  foreach ($e in $extra) { $argLine += " $e" }
  $logName = if ($script -like 'start*') { 'app-start.log' } else { 'app-stop.log' }
  $script:jobLog = Join-Path $logs $logName
  $script:jobLogSeen = 0
  $script:jobLogLen = -1
  $script:jobStarted = Get-Date
  $script:watchdogNoted = $false
  $script:cancelAt = $null
  $script:jobKilled = $false
  Remove-Item $script:jobLog -Force -ErrorAction SilentlyContinue
  # v37: ALWAYS capture backend stderr. Before, a backend that died
  # early (bad path, blocked script) left no trace anywhere and the
  # node/miner simply never launched.
  $errName = if ($script -like 'start*') { 'app-start.err.log' } else { 'app-stop.err.log' }
  $script:jobErrLog = Join-Path $logs $errName
  Remove-Item $script:jobErrLog -Force -ErrorAction SilentlyContinue
  if ($script -like 'stop*') {
    $script:jobLogSeen = 0
    $script:job = Start-Process powershell.exe -ArgumentList $argLine -WindowStyle Hidden -PassThru `
      -RedirectStandardOutput $script:jobLog -RedirectStandardError $script:jobErrLog
  } else {
    $script:job = Start-Process powershell.exe -ArgumentList $argLine -WindowStyle Hidden -PassThru `
      -RedirectStandardError $script:jobErrLog
  }
  AppLog $label
  return $true
}
$script:wantRunning = $false
$script:copiedUrl = $null
function Get-StartArgs([string]$only) {
  $addr = ($addrBox.Text.Trim() -replace '\s','')
  $mode = if ($fullCheck.Checked) { '--full' } else { '--light' }
  return @("-Address `"$addr`"", "-Threads $($threadsBox.Value)", "-Mode $mode", "-Only $only")
}

# ---------- v41: beginner one-click chain move on first START ----------
# App unzipped on D:/USB but existing chain still on C: used to need
# Settings > Move chain + close/reopen - too much for a beginner.
# Now the first START asks ONE plain question with two big buttons:
# 'Move chain to this drive (recommended)' copies the chain beside
# the app with a progress bar, verifies it, restarts the app by
# itself and starts everything. 'Keep chain here' is remembered for
# that app drive, so it never nags. Fresh install = no prompt at
# all (resolver already puts a fresh chain beside the app).
function Get-KatDriveLetter([string]$path) {
  if ($path -match '^([A-Za-z]:)\\') { return $Matches[1].ToUpperInvariant() }
  return $null
}
function Test-KatBeginnerMoveNeeded {
  if ($env:KAT_DATADIR -and $env:KAT_DATADIR.Trim()) { return $false }
  if ($env:KAT_SKIP_MOVE_PROMPT -eq '1') { return $false }
  $appDrive = Get-KatDriveLetter $root
  $chainDrive = Get-KatDriveLetter $datadir
  if (-not $appDrive -or -not $chainDrive -or $appDrive -eq $chainDrive) { return $false }
  # Fresh install / nothing to move yet: no prompt, chain is created
  # beside the app by the resolver (or where it already is).
  if (-not (Test-Path -LiteralPath (Join-Path $datadir 'testnet3\wallets'))) { return $false }
  # Never copy a live chain.
  if ($script:busy -or @(Get-Process katd -ErrorAction SilentlyContinue).Count -gt 0 -or
      @(Get-Process kat-miner -ErrorAction SilentlyContinue).Count -gt 0) { return $false }
  $dest = Join-Path $root '.kat-testnet'
  if ((Test-Path -LiteralPath $dest) -and
      @(Get-ChildItem -LiteralPath $dest -Force -ErrorAction SilentlyContinue).Count -gt 0) {
    AppLog "Chain is on $chainDrive and a folder already sits beside the app at $dest, so KAT is not offering the one-click move (it might be another chain). Starting with your existing chain at $datadir. Settings > Move chain can still copy it somewhere you pick."
    return $false
  }
  $keepFile = Join-Path $datadir 'move-prompt-keep.txt'
  if (Test-Path -LiteralPath $keepFile) {
    try { if (((Get-Content -LiteralPath $keepFile -Raw).Trim()) -ieq $appDrive) { return $false } } catch {}
  }
  return $true
}
function Copy-KatChainWithProgress([string]$dest) {
  # Copy (never move/delete), progress bar, verify count+bytes+wallets.
  # Transient run-state files are NOT copied: a stale cookie/lock/
  # cancel flag in the new home could poison the first START there.
  $skipNames = @('.cookie', 'backend.lock', 'cancel.flag', 'move-prompt-keep.txt')
  $srcFiles = @(Get-ChildItem -LiteralPath $datadir -Recurse -Force -File -ErrorAction Stop |
    Where-Object { $skipNames -notcontains $_.Name })
  $srcBytes = [long](($srcFiles | Measure-Object -Property Length -Sum).Sum)
  try {
    $drive = New-Object System.IO.DriveInfo($dest.Substring(0, 2))
    if ($drive.AvailableFreeSpace -lt ($srcBytes + 100MB)) {
      throw ("Drive {0} does not have enough free space: the chain is about {1:N0} MB and the drive has {2:N0} MB free. Nothing was copied. Free some space, or press START and choose 'Keep chain here'." -f $dest.Substring(0,2), ($srcBytes / 1MB), ($drive.AvailableFreeSpace / 1MB))
    }
  } catch {
    if ($_.Exception.Message -like '*does not have enough free space*') { throw }
    # Free space unknown on this drive type - copy itself will
    # fail plainly if it runs out; chain stays untouched either way.
  }
  $prog = New-Object System.Windows.Forms.Form
  $prog.Text = 'Moving your KAT chain'
  $prog.ClientSize = New-Object System.Drawing.Size(560, 190)
  $prog.StartPosition = 'CenterScreen'
  $prog.FormBorderStyle = 'FixedDialog'
  $prog.ControlBox = $false
  $prog.TopMost = $true
  $prog.BackColor = $bg; $prog.ForeColor = $ink; $prog.Font = $font
  $prog.Controls.Add((New-Label "Copying your chain next to the app - do not close KAT or unplug the drive." 20 16 520 36 $fontH $ink))
  $bar = New-Object System.Windows.Forms.ProgressBar
  $bar.Location = New-Object System.Drawing.Point(20, 62)
  $bar.Size = New-Object System.Drawing.Size(520, 28)
  $bar.Minimum = 0; $bar.Maximum = 100; $bar.Value = 0
  $prog.Controls.Add($bar)
  $detail = New-Label 'Starting copy...' 20 102 520 44 $fontSm $muted
  $prog.Controls.Add($detail)
  $prog.Show(); $prog.Refresh()
  try {
    if (-not (Test-Path -LiteralPath $dest)) {
      New-Item -ItemType Directory -Path $dest -Force -ErrorAction Stop | Out-Null
    }
    $doneBytes = [long]0; $doneFiles = 0
    $srcRoot = (Get-Item -LiteralPath $datadir).FullName.TrimEnd('\')
    foreach ($f in $srcFiles) {
      $rel = $f.FullName.Substring($srcRoot.Length).TrimStart('\')
      $target = Join-Path $dest $rel
      $targetDir = Split-Path $target -Parent
      if (-not (Test-Path -LiteralPath $targetDir)) {
        New-Item -ItemType Directory -Path $targetDir -Force -ErrorAction Stop | Out-Null
      }
      Copy-Item -LiteralPath $f.FullName -Destination $target -Force -ErrorAction Stop
      $doneBytes += $f.Length; $doneFiles++
      $pct = if ($srcBytes -gt 0) { [int](100 * $doneBytes / $srcBytes) } else { 100 }
      $bar.Value = [Math]::Min(100, $pct)
      $detail.Text = ("{0}% - {1:N0} of {2:N0} MB ({3} of {4} files)`r`nTo: {5}" -f $pct, ($doneBytes / 1MB), ($srcBytes / 1MB), $doneFiles, $srcFiles.Count, $dest)
      [System.Windows.Forms.Application]::DoEvents()
    }
    $detail.Text = 'Copy done - verifying every file and your wallets...'
    $bar.Value = 100; $prog.Refresh(); [System.Windows.Forms.Application]::DoEvents()
    $dstFiles = @(Get-ChildItem -LiteralPath $dest -Recurse -Force -File -ErrorAction Stop |
      Where-Object { $skipNames -notcontains $_.Name })
    $dstBytes = [long](($dstFiles | Measure-Object -Property Length -Sum).Sum)
    $srcWallets = @(Get-ChildItem -LiteralPath (Join-Path $datadir 'testnet3\wallets') -Force -ErrorAction Stop)
    $dstWalletDir = Join-Path $dest 'testnet3\wallets'
    $dstWallets = if (Test-Path -LiteralPath $dstWalletDir) {
      @(Get-ChildItem -LiteralPath $dstWalletDir -Force -ErrorAction Stop) } else { @() }
    if ($dstFiles.Count -ne $srcFiles.Count -or $dstBytes -ne $srcBytes -or
        $dstWallets.Count -eq 0 -or $dstWallets.Count -ne $srcWallets.Count) {
      throw ("The copy did not verify (old folder: $($srcFiles.Count) files / $srcBytes bytes; copy: $($dstFiles.Count) files / $dstBytes bytes; wallets in copy: $($dstWallets.Count)). KAT has NOT switched - your chain is still $datadir and untouched. The incomplete copy is at $dest; delete it yourself, then press START again.")
    }
    Write-KatChainMarker $dest
    $pointerFile = Join-Path $env:USERPROFILE '.kat-testnet-location.txt'
    $pointerValue = if ($dest -match '^[A-Za-z]:(\\.+)$') { '*:' + $Matches[1] } else { $dest }
    [System.IO.File]::WriteAllText($pointerFile, $pointerValue + "`r`n",
      (New-Object System.Text.UTF8Encoding($false)))
    return @{ Files = $dstFiles.Count; Bytes = $dstBytes; Wallets = $dstWallets.Count }
  } finally {
    $prog.Close(); $prog.Dispose()
  }
}
function Invoke-KatBeginnerMoveCheck {
  # Returns $true = go ahead and START in this window.
  # Returns $false = do not start here (move failed, or the app is
  # restarting itself onto the moved chain and will auto-START).
  if (-not (Test-KatBeginnerMoveNeeded)) { return $true }
  $appDrive = Get-KatDriveLetter $root
  $chainDrive = Get-KatDriveLetter $datadir
  $dest = Join-Path $root '.kat-testnet'
  $srcBytes = [long]0
  try {
    $srcBytes = [long]((Get-ChildItem -LiteralPath $datadir -Recurse -Force -File -ErrorAction SilentlyContinue |
      Measure-Object -Property Length -Sum).Sum)
  } catch {}
  $ask = New-Object System.Windows.Forms.Form
  $ask.Text = 'Where should your KAT chain live?'
  $ask.ClientSize = New-Object System.Drawing.Size(660, 330)
  $ask.StartPosition = 'CenterScreen'
  $ask.FormBorderStyle = 'FixedDialog'
  $ask.MaximizeBox = $false; $ask.MinimizeBox = $false
  $ask.TopMost = $true
  $ask.BackColor = $bg; $ask.ForeColor = $ink; $ask.Font = $font
  $msg = ("Your KAT app is on $appDrive, but your chain (blocks + wallets) is on ${chainDrive}:`r`n$datadir`r`n`r`n" +
    "Recommended: copy the chain next to the app at:`r`n$dest`r`n`r`n" +
    ("That way the whole full node travels together on this drive / USB stick. " +
     "It copies about {0:N0} MB with a progress bar and verifies it. " +
     "Your old folder stays untouched as a backup - nothing is deleted. " +
     "Then KAT restarts itself and starts everything for you.`r`n`r`n" +
     "Or keep the chain where it is and start now. KAT will not ask again for this drive." -f ($srcBytes / 1MB)))
  $lbl = New-Label $msg 22 18 616 196 $font $ink
  $ask.Controls.Add($lbl)
  $script:beginnerMoveChoice = 'closed'
  $moveBtn = New-Button 'Move chain to this drive (recommended)' 22 232 396 52 $green ([System.Drawing.Color]::White) $fontH
  $moveBtn.Add_Click({ $script:beginnerMoveChoice = 'move'; $ask.Close() })
  $ask.Controls.Add($moveBtn)
  $keepBtn = New-Button 'Keep chain here' 434 232 204 52 $softBg $ink $fontH
  $keepBtn.Add_Click({ $script:beginnerMoveChoice = 'keep'; $ask.Close() })
  $ask.Controls.Add($keepBtn)
  [void]$ask.ShowDialog()
  $ask.Dispose()
  if ($script:beginnerMoveChoice -eq 'keep') {
    try { Set-Content -LiteralPath (Join-Path $datadir 'move-prompt-keep.txt') -Value $appDrive -ErrorAction Stop } catch {}
    AppLog "Chain stays on $chainDrive at $datadir (your choice - KAT will not ask again for app drive $appDrive). Settings > Move chain can copy it later."
    return $true
  }
  if ($script:beginnerMoveChoice -ne 'move') {
    AppLog 'Move question closed without choosing - starting with the chain where it is. KAT will ask again next START.'
    return $true
  }
  $statusLine.Text = "Copying chain to $dest - watch the progress bar..."
  AppLog "Beginner move: copying chain $datadir -> $dest ..."
  $form.Refresh()
  # Lock the main window during the copy: a second START mid-copy
  # must never start the node on the chain being copied.
  $script:busy = $true
  $form.Enabled = $false
  try {
    $r = Copy-KatChainWithProgress $dest
  } catch {
    $script:busy = $false
    $form.Enabled = $true
    $m = $_.Exception.Message
    AppLog "Beginner move failed: $m"
    $statusLine.Text = 'Chain copy did not finish - nothing was switched. See the message.'
    [System.Windows.Forms.MessageBox]::Show(
      "$m`r`n`r`nPress START again to retry the copy, or choose 'Keep chain here' to start with the chain on $chainDrive.",
      'KAT - chain copy problem') | Out-Null
    return $false
  }
  AppLog "Chain copy verified ($($r.Files) files, $($r.Bytes) bytes, $($r.Wallets) wallet entries). New chain folder: $dest. Old folder $datadir kept as backup. Restarting KAT onto the new folder and starting everything..."
  $statusLine.Text = 'Chain moved and verified - KAT is restarting itself and will start everything...'
  $script:closingConfirmed = $true
  $env:KAT_AUTOSTART = '1'
  $env:KAT_SKIP_MOVE_PROMPT = '1'
  $env:KAT_ROOT = $root + '\'
  $env:KAT_APP = Join-Path $PSScriptRoot 'kat-app.ps1'
  Start-Process powershell.exe -WindowStyle Hidden -ArgumentList @(
    '-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden',
    '-Command', '"try { & $env:KAT_APP } catch { Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.MessageBox]::Show((''KAT could not restart after the chain move: '' + $_.Exception.Message + [Environment]::NewLine + [Environment]::NewLine + ''Your chain copy is verified at the new folder and the old folder is untouched. Just double-click KAT-APP.bat and press START.''), ''KAT - launch problem'') | Out-Null }"')
  $form.Close()
  return $false
}

function Start-Kat {
  if ($script:chainMoved) {
    $statusLine.Text = 'Chain moved - close and reopen the app, then press START.'
    AppLog 'START refused in this window: the chain was just copied to the extra drive and this window still points at the old folder. Close and reopen the app first.'
    return
  }
  $addr = ($addrBox.Text.Trim() -replace '\s','')
  if ($addr -and -not (Test-TkatAddress $addr)) {
    # Plain refusal, never a silent redirect of mining rewards.
    $statusLine.Text = 'Mining address is incomplete/invalid - fix it or clear it (blank = faucet).'
    AppLog 'START refused: mining address failed the bech32 checksum/length check. Nothing was started, rewards were NOT redirected.'
    $addrBox.Focus(); return
  }
  if ($script:busy) { AppLog 'Already working - give it a moment, then press Play again.'; return }
  # v41 beginner move: app drive != chain drive on first START asks
  # Move (recommended) / Keep, one click. $false = move failed or
  # the app is restarting itself onto the moved chain.
  if (-not (Invoke-KatBeginnerMoveCheck)) { return }
  $script:wantRunning = $true
  Update-PlayState 'Starting'   # label/icon flip now, not when miner appears
  $script:healAttempts = 0; $script:healGaveUp = $false
  $script:healNextAt = (Get-Date).AddSeconds(30)  # let START finish/settle before any heal
  Save-Settings
  [void](Run-Backend 'start-all.ps1' (Get-StartArgs 'all') `
    'Starting everything: node, wallets, faucet, gateway, public link, miner last...' 'start')
}
function Stop-Kat {
  $script:wantRunning = $false
  Update-PlayState 'Stopping'
  $script:healGaveUp = $false
  if ($script:busy -and $script:jobKind -ne 'stop') {
    # STOP during START/heal: tell the backend to cancel at its next
    # checkpoint, then queue the real stop. Never a dead button.
    try { Set-Content -Path $sharedCancelFile -Value 'stop' } catch {}
    $script:pendingStop = $true; $script:pendingRestart = $false
    $script:cancelAt = Get-Date
    $statusLine.Text = 'Cancelling start, then stopping cleanly...'
    AppLog 'STOP pressed during start - cancelling, then stopping what started.'
    return
  }
  [void](Run-Backend 'stop-all.ps1' @() 'Stopping cleanly (chain + wallets stay saved)...' 'stop')
}
function Restart-Kat {
  if ($script:busy) { AppLog 'Already working - RESTART after it finishes.'; return }
  Update-PlayState 'Stopping'
  $script:pendingRestart = $true
  $script:wantRunning = $false
  [void](Run-Backend 'stop-all.ps1' @() 'Restarting: stopping cleanly first...' 'stop')
}

function Invoke-NumberedAction([int]$num) {
  if ($script:chainMoved) {
    $statusLine.Text = 'Chain moved - close and reopen the app first.'
    AppLog 'Numbered tool refused in this window: close and reopen the app after the chain move, so every tool uses the new folder.'
    return
  }
  # Old numbered tools 1-9, inside the app, same backend as START/STOP.
  # Buttons are pre-enabled/ready; if a job is already running the click
  # is answered plainly instead of stacking a second job.
  if ($script:busy) {
    AppLog "Numbered tool $num not started: another job is already running - give it a moment, then press $num again. (STOP stops everything now.)"
    $statusLine.Text = 'Already working - give it a moment, then press again.'
    return
  }
  switch ($num) {
    1 { [void](Run-Backend 'start-all.ps1' (Get-StartArgs 'node') '1 Start seed: starting the node only...' 'action') }
    2 { [void](Run-Backend 'start-all.ps1' (Get-StartArgs 'check-seed') '2 Check seed: reading height/peers/IPs...' 'check') }
    3 {
      # Rewards go to the faucet wallet for this run - make the address
      # box say so honestly instead of silently overriding a typed one.
      $fa = Get-FaucetAddress
      $addrBox.Text = if ($fa) { $fa } else { '' }
      $addrBox.SelectionStart = 0
      Save-Settings
      AppLog '3 Mine + fund faucet: mining rewards go to the faucet wallet until height 101+.'
      [void](Run-Backend 'start-all.ps1' (Get-StartArgs 'fund-faucet') '3 Mine + fund faucet: starting miner to the faucet wallet...' 'action')
    }
    4 { [void](Run-Backend 'start-all.ps1' (Get-StartArgs 'faucet') '4 Start faucet: starting the faucet (this PC only)...' 'action') }
    5 { [void](Run-Backend 'start-all.ps1' (Get-StartArgs 'gateway') '5 Start gateway: starting the gateway...' 'action') }
    6 {
      # Stop-seed only. Pause self-heal, or it would restart the node
      # within a minute and the button would look broken.
      $script:wantRunning = $false
      $script:healGaveUp = $false
      AppLog '6 Stop seed: stopping the node only. Self-heal paused - press 1 or START to bring it back.'
      [void](Run-Backend 'stop-all.ps1' @('-Only seed') '6 Stop seed: stopping the node cleanly...' 'stop')
    }
    7 { [void](Run-Backend 'start-all.ps1' (Get-StartArgs 'tunnel') '7 Gateway tunnel: opening the public link (gateway only)...' 'action') }
    8 {
      $addr = ($addrBox.Text.Trim() -replace '\s','')
      if ($addr -and -not (Test-TkatAddress $addr)) {
        $statusLine.Text = 'Mining address is incomplete/invalid - fix it or clear it (blank = faucet).'
        AppLog '8 Mine KAT refused: mining address failed the checksum/length check. Nothing was started, rewards were NOT redirected.'
        $addrBox.Focus(); return
      }
      Save-Settings
      $modeTxt = if ($fullCheck.Checked) { 'FULL' } else { 'LIGHT' }
      AppLog "8 Mine KAT: $($threadsBox.Value) threads, $modeTxt mode, rewards -> $(if ($addr) { $addr } else { 'faucet wallet' })."
      [void](Run-Backend 'start-all.ps1' (Get-StartArgs 'miner') '8 Mine KAT: starting the miner...' 'action')
    }
    9 { [void](Run-Backend 'start-all.ps1' (Get-StartArgs 'check-earnings') '9 Check earnings: reading faucet + miner balances...' 'check') }
  }
}
function Toggle-Kat {
  # Play = start EVERYTHING. Pause = stop everything cleanly (chain and
  # wallets saved; press Play to resume). One control, honest label.
  if ($script:playState -eq 'Running' -or $script:playState -eq 'Starting') { Stop-Kat }
  elseif ($script:playState -ne 'Stopping') { Start-Kat }
}
$startBtn.Add_Click({ Toggle-Kat })
$stopBtn.Add_Click({ Stop-Kat })
$restartBtn.Add_Click({ Restart-Kat })
$circle.Add_Click({ Toggle-Kat })
$benchBtn.Add_Click({ $script:renderedVersion = -1; AppLog 'Benchmark recalculated from live node + miner data (it also updates automatically).' })

# ---------- live polling (v16: BACKGROUND runspace, UI never blocks) ----------
# v15 froze: every 3s the UI thread spawned 5+ kat-cli.exe processes and up
# to 20 sequential HTTP probes (900ms timeouts). Now one background runspace
# talks HTTP JSON-RPC (cookie auth, loopback) and writes a shared state bag;
# the UI timer only renders cached values.
function Format-Hash([double]$h) {
  if ($h -ge 1000000) { return ('{0:N2} MH/s' -f ($h / 1000000)) }
  if ($h -ge 1000) { return ('{0:N2} KH/s' -f ($h / 1000)) }
  return ('{0:N1} H/s' -f $h)
}
function Format-Ago([long]$unix) {
  $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
  $s = [Math]::Max(0, $now - $unix)
  if ($s -lt 90) { return "$s sec ago" }
  if ($s -lt 5400) { return ('{0} min ago' -f [Math]::Round($s / 60)) }
  return ('{0} hr ago' -f [Math]::Round($s / 3600, 1))
}
$script:state = [hashtable]::Synchronized(@{ version = 0; nodeUp = $false; minerOn = $false })
$script:poller = [powershell]::Create()
[void]$script:poller.AddScript({
  param($state, $datadir, $urlFile, $legacyUrlFile)
  $cookieFile = Join-Path $datadir 'testnet3\.cookie'
  $script:auth = $null
  function Get-Auth {
    try {
      $c = (Get-Content $cookieFile -Raw).Trim()
      return 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($c))
    } catch { return $null }
  }
  function Rpc($method, $params, $wallet) {
    if (-not $script:auth) { $script:auth = Get-Auth }
    if (-not $script:auth) { return $null }
    $uri = 'http://127.0.0.1:19332/'
    if ($wallet) { $uri += "wallet/$wallet" }
    $body = @{ jsonrpc = '1.0'; id = 'kat-app'; method = $method; params = @($params) } | ConvertTo-Json -Compress -Depth 5
    try {
      $r = Invoke-RestMethod -Uri $uri -Method Post -Body $body -TimeoutSec 2 `
        -Headers @{ Authorization = $script:auth } -ContentType 'text/plain'
      return $r.result
    } catch {
      if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 401) { $script:auth = $null }
      return $null
    }
  }
  function Probe($url, $needle) {
    try {
      $req = [System.Net.HttpWebRequest]::Create($url)
      $req.Timeout = 300; $req.ReadWriteTimeout = 300
      $resp = $req.GetResponse()
      $reader = New-Object System.IO.StreamReader($resp.GetResponseStream())
      $body = $reader.ReadToEnd(); $reader.Close(); $resp.Close()
      return ($body -match $needle)
    } catch { return $false }
  }
  $tick = 0; $lastHeight = -1; $faucetPort = 0; $gwPort = 0
  $rootDir0 = Split-Path (Split-Path $legacyUrlFile -Parent) -Parent  # package root (miner log), not datadir
  $minerLog = Join-Path $rootDir0 'logs\miner.log'
  $cpuCounter = $null
  try {
    $cpuCounter = New-Object System.Diagnostics.PerformanceCounter('Processor', '% Processor Time', '_Total')
    [void]$cpuCounter.NextValue()
  } catch { $cpuCounter = $null }
  while ($true) {
    $tick++
    try {
      $state.minerOn = (@(Get-Process kat-miner -ErrorAction SilentlyContinue).Count -gt 0)
      # Measured miner stats from the miner's own log lines (written by
      # kat-miner every 5s). No log / miner off = cleared, never stale.
      if ($state.minerOn -and (Test-Path $minerLog)) {
        try {
          $tail = @(Get-Content $minerLog -Tail 60 -ErrorAction Stop)
          $state.minerLogAgeSec = [int]((Get-Date) - (Get-Item $minerLog).LastWriteTime).TotalSeconds
          foreach ($line in $tail) {
            if ($line -match 'Threads\s+:\s+(\d+) of (\d+) cores') {
              $state.minerThreads = [int]$Matches[1]
            }
            if ($line -match 'Mode\s+:\s+(FULL|LIGHT)') { $state.minerMode = $Matches[1] }
            if ($line -match 'Mining height \d+ \| bits \w+ \| ~([\d.]+) hashes/block expected') {
              $state.expectedHashes = [double]$Matches[1]
            }
            if ($line -match '\|\s+([\d.]+) H/s \| (\d+) hashes \| blocks found (\d+)') {
              $state.minerHashps = [double]$Matches[1]
              $state.minerHashes = [double]$Matches[2]
              $state.minerFound = [int]$Matches[3]
            }
          }
        } catch {}
      } elseif (-not $state.minerOn) {
        $state.minerHashps = $null; $state.minerHashes = $null
        $state.minerFound = $null; $state.minerMode = $null
        $state.minerThreads = $null; $state.expectedHashes = $null
        $state.minerLogAgeSec = $null
      }
      if ($tick % 6 -eq 0) {
        if ($cpuCounter) { try { $state.cpuLoad = [Math]::Round($cpuCounter.NextValue()) } catch {} }
        try {
          $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
          $state.ramTotalGB = [Math]::Round(([double]$os.TotalVisibleMemorySize / 1MB), 1)
          $state.ramFreeGB = [Math]::Round(([double]$os.FreePhysicalMemory / 1MB), 1)
        } catch {}
      }
      $info = Rpc 'getblockchaininfo' @() $null
      if ($info) {
        $state.nodeUp = $true
        $state.height = [int]$info.blocks
        $state.headers = [int]$info.headers
        $state.ibd = [bool]$info.initialblockdownload
        $state.sizeOnDisk = [double]$info.size_on_disk
        $state.difficulty = [double]$info.difficulty
        $pc = Rpc 'getconnectioncount' @() $null
        if ($null -ne $pc) { $state.peers = [int]$pc }
        $mp = Rpc 'getmempoolinfo' @() $null
        if ($mp) { $state.mempoolBytes = [double]$mp.bytes }
        $hr = Rpc 'getnetworkhashps' @() $null
        if ($null -ne $hr) { $state.hashps = [double]$hr }
        if ($tick % 3 -eq 1) {
          $bal = Rpc 'getbalances' @() 'faucet'
          if ($bal) { $state.trusted = [double]$bal.mine.trusted; $state.immature = [double]$bal.mine.immature }
        }
        if ($state.height -ne $lastHeight) {
          $lastHeight = $state.height
          $blocks = @(); $times = @()
          for ($i = 0; $i -lt 4; $i++) {
            $bh = $state.height - $i
            if ($bh -lt 0) { $blocks += ,@($bh, 0, 0); continue }
            $hash = Rpc 'getblockhash' @($bh) $null
            $blk = if ($hash) { Rpc 'getblock' @($hash, 1) $null } else { $null }
            if ($blk) {
              $ntx = if ($blk.nTx) { [int]$blk.nTx } else { @($blk.tx).Count }
              $blocks += ,@($bh, $ntx, [long]$blk.time); $times += [long]$blk.time
            } else { $blocks += ,@($bh, 0, 0) }
          }
          # Extend measured pace sample to the last 20 block timestamps
          # (headers only, on height change, background thread).
          for ($i = 4; $i -lt 20; $i++) {
            $bh = $state.height - $i
            if ($bh -lt 0) { break }
            $hash = Rpc 'getblockhash' @($bh) $null
            $hdr = if ($hash) { Rpc 'getblockheader' @($hash) $null } else { $null }
            if ($hdr -and $hdr.time) { $times += [long]$hdr.time } else { break }
          }
          $state.blocks = $blocks; $state.blockTimes = $times
        }
      } else {
        $state.nodeUp = $false; $script:auth = $null
        $state.peers = $null; $state.hashps = $null; $state.trusted = $null; $state.immature = $null
      }
      if ($tick % 2 -eq 0) {
        # probe remembered port first; full scan only when it fails (300ms cap)
        if (-not ($faucetPort -and (Probe "http://127.0.0.1:$faucetPort/api/faucet/status" '"ok"\s*:\s*true'))) {
          $faucetPort = 0
          foreach ($p in 18781..18790) { if (Probe "http://127.0.0.1:$p/api/faucet/status" '"ok"\s*:\s*true') { $faucetPort = $p; break } }
        }
        $state.faucetOn = ($faucetPort -gt 0); $state.faucetPort = $faucetPort
        if (-not ($gwPort -and (Probe "http://127.0.0.1:$gwPort/health" 'desktop-testnet-read-only-gateway'))) {
          $gwPort = 0
          foreach ($p in 19887..19896) { if (Probe "http://127.0.0.1:$p/health" 'desktop-testnet-read-only-gateway') { $gwPort = $p; break } }
        }
        $state.gatewayOn = ($gwPort -gt 0); $state.gatewayPort = $gwPort
        $state.gatewayClaim = ($gwPort -gt 0 -and (Probe "http://127.0.0.1:$gwPort/health" '"faucetClaim"\s*:\s*true'))
      }
      if ($tick % 6 -eq 0) {
        # Is a tunnel start already in flight? Then heal must wait, not stack.
        $state.tunnelStarting = $false
        try {
          foreach ($pp in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction Stop)) {
            if ([string]$pp.CommandLine -match 'start-tunnel\.ps1|KAT_TUNNEL_PS1') { $state.tunnelStarting = $true; break }
          }
        } catch {}
      }
      $cfOn = (@(Get-Process cloudflared -ErrorAction SilentlyContinue).Count -gt 0)
      $state.cfOn = $cfOn
      $state.tunnelUrl = $null
      if ($cfOn) {
        # v22: shared datadir link first (survives version folders),
        # then this package's legacy tunnel\public-url.txt.
        foreach ($uf in @($urlFile, $legacyUrlFile)) {
          if (Test-Path $uf) {
            $raw = Get-Content $uf -Raw -ErrorAction SilentlyContinue
            if ($raw) { $u = $raw.Trim(); if ($u -match 'trycloudflare|gateway\.8ie8ieengine\.xyz') { $state.tunnelUrl = $u; break } }
          }
        }
      }
      $rootDir = Split-Path (Split-Path $legacyUrlFile -Parent) -Parent
      foreach ($f in @((Join-Path $datadir 'faucet-address.txt'), (Join-Path $rootDir 'launcher\faucet-address.txt'))) {
        if (Test-Path $f) {
          $v = ((Get-Content $f -Raw).Trim() -replace '\s','')
          if ($v -match '^tkat1' -and ($v.Length -eq 44 -or $v.Length -eq 64)) { $state.faucetAddr = $v; break }
        }
      }
    } catch {} finally {
      # Always advance: a poller error must never freeze the dashboard
      # (blank height) - the UI re-renders honest last-known/stopped state.
      $state.version = [int]$state.version + 1
      $state.polledAt = (Get-Date).ToString('HH:mm:ss')
    }
    Start-Sleep -Seconds 4
  }
}).AddArgument($script:state).AddArgument($datadir).AddArgument($urlFile).AddArgument($legacyUrlFile)
$script:pollerHandle = $script:poller.BeginInvoke()

$script:tunnelStartingSince = $null
$script:renderedVersion = -1
$script:jobLogLen = -1
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 1000
$timer.Add_Tick({
 try {
  if ($settingsStatus.Text -ne $statusLine.Text) { $settingsStatus.Text = $statusLine.Text }
  # job log: only when file changed. v40: also flushed on job exit
  # below, so the final STEP/error lines always reach the Plugins
  # log (before, a fast-failing backend could end between ticks
  # and its reason never showed - START looked like it did nothing).
  if ($script:busy -and $script:jobLog -and (Test-Path $script:jobLog)) {
    $len = (Get-Item $script:jobLog).Length
    if ($len -ne $script:jobLogLen) {
      $script:jobLogLen = $len
      $lines = @(Get-Content $script:jobLog)
      if ($lines.Count -gt $script:jobLogSeen) {
        foreach ($l in $lines[$script:jobLogSeen..($lines.Count - 1)]) { AppLog $l }
        $script:jobLogSeen = $lines.Count
      }
    }
  }
  if ($script:busy -and $script:job -and -not $script:job.HasExited -and $script:jobStarted) {
    $jobSecs = ((Get-Date) - $script:jobStarted).TotalSeconds
    if ($jobSecs -gt 120 -and -not $script:watchdogNoted) {
      $script:watchdogNoted = $true
      $stopBtn.Enabled = $true
      AppLog 'Still working after 2 min (external/USB node load or first-run download can do this - STEP lines above show where it is). STOP cancels; hard limit 16 min.'
    }
    # v20 hard bounds - 'Starting...' / 'Cancelling...' can never hang
    # forever. Only the backend PowerShell WE spawned is ended (by its
    # exact PID); katd/miner/faucet/gateway are never touched here, and
    # the queued clean STOP still runs after a cancel.
    $cancelSecs = if ($script:cancelAt) { ((Get-Date) - $script:cancelAt).TotalSeconds } else { 0 }
    if (($script:pendingStop -and $cancelSecs -gt 15) -or $jobSecs -gt 960) {  # v38: node load off USB + tunnel download
      $script:jobKilled = $true
      AppLog "WATCHDOG: backend job did not finish in time - ending that job only (PID $($script:job.Id)). Chain/miner untouched; clean STOP follows if you pressed STOP."
      try { Stop-Process -Id $script:job.Id -Force -ErrorAction Stop } catch {}
      Remove-Item $sharedLockFile -Force -ErrorAction SilentlyContinue
    }
  }
  if ($script:busy -and $script:job -and $script:job.HasExited) {
    # flush any backend log lines not yet shown (final error lines)
    try {
      if ($script:jobLog -and (Test-Path $script:jobLog)) {
        $lines = @(Get-Content $script:jobLog)
        if ($lines.Count -gt $script:jobLogSeen) {
          foreach ($l in $lines[$script:jobLogSeen..($lines.Count - 1)]) { AppLog $l }
          $script:jobLogSeen = $lines.Count
        }
      }
    } catch {}
    $script:busy = $false
    $stopBtn.Enabled = $true; $restartBtn.Enabled = $true
    $script:renderedVersion = -1   # re-derive Play/Pause from real state now
    $code = $script:job.ExitCode
    $finishedKind = $script:jobKind
    $script:jobKind = $null
    $detail = ''
    $statusPath = $sharedStatusFile
    if (Test-Path $statusPath) {
      foreach ($l in (Get-Content $statusPath)) {
        if ($l -match '^detail=(.*)$') { $detail = $Matches[1] }
      }
    }
    if ($script:pendingStop) {
      $script:pendingStop = $false
      if ($script:jobKilled) { AppLog 'Start job ended by watchdog - now stopping cleanly.' }
      else { AppLog 'Start cancelled - now stopping cleanly.' }
      [void](Run-Backend 'stop-all.ps1' @() 'Stopping cleanly (chain + wallets stay saved)...' 'stop')
    } elseif ($script:jobKilled) {
      $script:wantRunning = $false
      $statusLine.Text = 'That job took too long and was ended safely. Check Plugins log, then press START again.'
      AppLog 'WATCHDOG ended a hung job. Nothing else was killed; dashboard shows real service state.'
    } elseif ($script:pendingRestart -and $finishedKind -eq 'stop') {
      $script:pendingRestart = $false
      AppLog 'Stopped. Restarting...'
      Start-Kat
    } elseif ($code -eq 0) {
      $statusLine.Text = if ($detail) { $detail } else { 'Ready. Dashboard updates in the background.' }
      AppLog 'Done.'
      if ($finishedKind -ne 'stop') { [void](Repair-Address) }
    } elseif ($code -eq 2) {
      $statusLine.Text = if ($detail) { $detail } else { 'Running with a problem - see Plugins log.' }
      AppLog "DEGRADED (exit 2): $detail"
    } elseif ($code -eq 3) {
      $statusLine.Text = if ($detail) { $detail } else { 'Another START/STOP was already running - nothing was doubled.' }
      AppLog 'Busy (exit 3): backend lock held by another job.'
      if ($script:wantRunning) { $script:healNextAt = (Get-Date).AddSeconds(20) }
    } elseif ($code -eq 5) {
      # Node still loading, left running: keep wantRunning so
      # self-heal adopts it instead of showing Stopped/Failed.
      $statusLine.Text = if ($detail) { $detail } else { 'Node is still loading - wait a minute, KAT adopts it automatically.' }
      AppLog "Still loading (exit 5): $detail"
      $script:healNextAt = (Get-Date).AddSeconds(45)
    } elseif ($code -eq 4) {
      $statusLine.Text = 'Start cancelled.'
      AppLog 'Cancelled (exit 4).'
    } else {
      # v37: surface the backend's own error lines, never a bare code.
      $errTail = ''
      try {
        if ($script:jobErrLog -and (Test-Path $script:jobErrLog)) {
          $errTail = ((Get-Content $script:jobErrLog -Tail 6 -ErrorAction Stop) -join ' | ').Trim()
        }
      } catch {}
      if ($errTail -and -not $detail) { $detail = $errTail }
      $statusLine.Text = if ($detail) { $detail } else { 'Hit a problem - see Plugins log, fix, press START again.' }
      AppLog "FAILED (exit $code): $detail"
      if ($errTail) { AppLog "Backend error detail: $errTail" }
      if ($finishedKind -eq 'start') { $script:wantRunning = $false }
    }
  }
  # live backend step while busy (preflight/node/miner/.../download)
  if ($script:busy) {
    $statusPath = $sharedStatusFile
    if (Test-Path $statusPath) {
      foreach ($l in (Get-Content $statusPath)) {
        if ($l -match '^detail=(.*)$' -and $Matches[1]) {
          $elapsed = if ($script:jobStarted) { [int]((Get-Date) - $script:jobStarted).TotalSeconds } else { 0 }
          $statusLine.Text = "$($Matches[1]) (${elapsed}s - STOP cancels)"
        }
      }
    }
  }
  $st = $script:state
  if ([int]$st.version -eq $script:renderedVersion) { return }
  $script:renderedVersion = [int]$st.version
  $minerOn = [bool]$st.minerOn
  # v22: Play/Pause label is NOT set from the miner process alone here -
  # that left 'Paused' showing after Play while services started, and
  # flipped back if an old-folder miner was still running. It is derived
  # once, below, from busy + all real service states.
  $dots['miner'].ForeColor = if ($minerOn) { $green } else { $muted }
  $selMode = if ($fullCheck.Checked) { 'FULL' } else { 'LIGHT' }
  if ($minerOn -and $st.minerMode) {
    $bench['bmode'].Text = "$($st.minerMode) / $($st.minerThreads) thr"
    $devMiner.Text = "Miner running: $($st.minerMode) mode, $($st.minerThreads) threads (from miner log). Selected for next START/8: $selMode, $($threadsBox.Value) threads."
  } elseif ($minerOn) {
    $bench['bmode'].Text = "$selMode (sel.)"
    $devMiner.Text = "Miner running (mode/threads appear once its log writes). Selected: $selMode, $($threadsBox.Value) threads."
  } else {
    $bench['bmode'].Text = "$selMode (sel.)"
    $devMiner.Text = "Miner: not running. Selected: $selMode, $($threadsBox.Value) threads - applies on START or 8 Mine KAT."
  }
  $liveBits = @()
  if ($null -ne $st.cpuLoad) { $liveBits += "CPU load $($st.cpuLoad)%" }
  if ($null -ne $st.ramFreeGB) { $liveBits += "free RAM $($st.ramFreeGB) of $($st.ramTotalGB) GB" }
  if ($liveBits.Count -gt 0) { $devLive.Text = ($liveBits -join ' - ') + ' (live, measured)' }
  $addrTxt = $addrBox.Text.Trim()
  $settingsSummary.Text = "Mining settings: address $(if ($addrTxt) { $addrTxt } else { '(faucet wallet)' }) - threads $($threadsBox.Value) - mode $selMode. Change address on Dashboard, threads/mode on Devices; 3 and 8 use them as shown."
  if ($minerOn -and $null -ne $st.minerHashps -and [double]$st.minerHashps -gt 0) {
    $bench['minerhash'].Text = Format-Hash ([double]$st.minerHashps)
  } else { $bench['minerhash'].Text = '-' }
  if ($minerOn -and $null -ne $st.expectedHashes -and [double]$st.expectedHashes -gt 0) {
    $bench['expected'].Text = '{0:N0}' -f [double]$st.expectedHashes
    if ($null -ne $st.minerHashps -and [double]$st.minerHashps -gt 0) {
      $estSec = [double]$st.expectedHashes / [double]$st.minerHashps
      $bench['estblock'].Text = if ($estSec -ge 90) { '~{0:N1} min' -f ($estSec / 60) } else { '~{0:N0} sec' -f $estSec }
    } else { $bench['estblock'].Text = '-' }
  } else { $bench['expected'].Text = '-'; $bench['estblock'].Text = '-' }
  $bench['found'].Text = if ($minerOn -and $null -ne $st.minerFound) { "$($st.minerFound)" } else { '-' }
  $dots['faucet'].ForeColor = if ($st.faucetOn) { $green } else { $muted }
  $dots['gateway'].ForeColor = if ($st.gatewayOn) { $green } else { $muted }
  if ($st.tunnelUrl) {
    $urlBox.Text = [string]$st.tunnelUrl; $dots['tunnel'].ForeColor = $green
    if ($script:copiedUrl -ne [string]$st.tunnelUrl) {
      $script:copiedUrl = [string]$st.tunnelUrl
      try { [System.Windows.Forms.Clipboard]::SetText([string]$st.tunnelUrl) } catch {}
      AppLog "Public link ready - copied: $($st.tunnelUrl)"
      $statusLine.Text = 'Public link ready - copied.'
    }
  }
  else { $urlBox.Text = '(appears after START)'; $dots['tunnel'].ForeColor = $muted }
  if ($st.faucetAddr -and -not $addrBox.Text.Trim()) {
    # Fill only a BLANK box - never overwrite an address being typed.
    $addrBox.Text = [string]$st.faucetAddr; $addrBox.SelectionStart = 0
  }
  $script:tipStale = $false
  if ($st.nodeUp) {
    $height = [int]$st.height
    $runLabel.Text = ([char]0x25CF) + ' Running'; $runLabel.ForeColor = $green
    $dots['node'].ForeColor = $green
    $stat['height'].Text = "$height"; $bench['bheight'].Text = "$height"
    $pct = [Math]::Min(100, [Math]::Round($height * 100 / 101))  # faucet maturity, not sync
    $syncPct.Text = "$pct %"; $syncFill.Width = [int](286 * $pct / 100)
    # v22 honest sync words: a solo seed has nobody to sync FROM, so it
    # must never sit on 'syncing'. Real sync = peers + headers ahead.
    $headers = if ($null -ne $st.headers) { [int]$st.headers } else { $height }
    $peerN = if ($null -ne $st.peers) { [int]$st.peers } else { 0 }
    if ($peerN -gt 0 -and $headers -gt $height) {
      $runLabel.Text = ([char]0x25CF) + " Syncing - height $height of $headers headers, peers $peerN (headers first, height follows)"
      $runLabel.ForeColor = $orange
    } elseif ($peerN -eq 0) {
      $runLabel.Text = ([char]0x25CF) + " Connecting - height $height / headers $headers, 0 peers, dialing seed testnet-seed.8ie8ieengine.xyz:19333 (auto-retry; if 0 peers after 3 min, check internet/firewall outbound 19333, then START once)"
      $runLabel.ForeColor = $green
    }
    # v42 stale/fork warning: tip block time old = not synced, however
    # many peers. Best hash + peer max height shown in Plugins log.
    if ($st.blocks -and $st.blocks[0] -and [long]$st.blocks[0][2] -gt 0) {
      $tipAgeSec = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - [long]$st.blocks[0][2]
      if ($tipAgeSec -gt 900 -and $headers -le $height) {
        $script:tipStale = $true
        $runLabel.Text = ([char]0x25A0) + " STALE TIP - local height $height / headers $headers, last block $(Format-Ago ([long]$st.blocks[0][2])), peers $peerN - connecting to seed testnet-seed.8ie8ieengine.xyz:19333, auto-repair force-reconnects. Expect: seed peer appears -> headers climb to public tip -> height follows -> stale clears."
        $runLabel.ForeColor = $orange
      }
    }
    $sizeB = [double]$st.sizeOnDisk
    $sizeTxt = if ($sizeB -ge 1GB) { '{0:N2} GB' -f ($sizeB / 1GB) }
      elseif ($sizeB -ge 1MB) { '{0:N2} MB' -f ($sizeB / 1MB) }
      elseif ($sizeB -ge 1KB) { '{0:N0} KB' -f ($sizeB / 1KB) }
      else { '{0:N0} B' -f $sizeB }
    $stat['chainsize'].Text = $sizeTxt; $stat['netsize'].Text = $sizeTxt
    $diffV = [double]$st.difficulty
    $diffTxt = if ($diffV -ge 0.01) { '{0:N4}' -f $diffV } elseif ($diffV -gt 0) { '{0:G3}' -f $diffV } else { '0' }
    $stat['difficulty'].Text = $diffTxt; $bench['bdiff'].Text = $diffTxt
    $maturity.Text = if ($height -lt 101) {
      'Mining to height 101 so faucet coins mature (100 confirmations). Spendable 0 until then is correct.'
    } else { 'Faucet coins are mature - real testnet drips can send.' }
    if ($null -ne $st.peers) { $stat['peers'].Text = "$($st.peers)"; $stat['connections'].Text = "$($st.peers)" }
    if ($null -ne $st.mempoolBytes) { $stat['mempool'].Text = ('{0:N1} KB' -f ([double]$st.mempoolBytes / 1KB)) }
    # v42: dashboard hashrate is the MEASURED miner rate from its log
    # (fresh <30s), never the static-looking network estimate (the
    # 46.7 H/s that never moved). Network est. stays in Benchmark.
    if ($minerOn -and $null -ne $st.minerHashps -and
        ($null -eq $st.minerLogAgeSec -or [int]$st.minerLogAgeSec -lt 30)) {
      $stat['hashrate'].Text = Format-Hash ([double]$st.minerHashps)
    } elseif ($minerOn) { $stat['hashrate'].Text = 'measuring...' }
    else { $stat['hashrate'].Text = '-' }
    if ($st.hashps -and [double]$st.hashps -gt 0) {
      $bench['bhash'].Text = Format-Hash ([double]$st.hashps)
      [void]$script:samples.Add([double]$st.hashps)
      if ($script:samples.Count -gt 60) { $script:samples.RemoveAt(0) }
      $chart.Invalidate()
    }
    if ($null -ne $st.trusted) {
      $stat['spendable'].Text = ('{0:N3} KAT' -f [double]$st.trusted)
      $stat['immature'].Text = ('{0:N3} KAT' -f [double]$st.immature)
    }
    if ($st.blocks) {
      for ($i = 0; $i -lt 4; $i++) {
        $b = $st.blocks[$i]
        if (-not $b -or [int]$b[0] -lt 0) {
          $blockTitle[$i].Text = 'Block -'; $blockSub[$i].Text = '-'; $blockTime[$i].Text = ''
        } else {
          $blockTitle[$i].Text = "Block $($b[0])"
          $blockSub[$i].Text = "$($b[1]) transactions"
          $blockTime[$i].Text = if ([long]$b[2] -gt 0) { Format-Ago ([long]$b[2]) } else { '' }
        }
      }
      $times = @($st.blockTimes)
      if ($times.Count -ge 2 -and $times[0] -gt $times[$times.Count - 1]) {
        $interval = ($times[0] - $times[$times.Count - 1]) / ($times.Count - 1)
        $perDay = 86400 / $interval
        $bench['interval'].Text = if ($interval -ge 90) { '{0:N1} min' -f ($interval / 60) } else { '{0:N0} sec' -f $interval }
        $bench['perday'].Text = '{0:N1}' -f $perDay
        $bench['katday'].Text = '{0:N1} KAT' -f ($perDay * 12.375)
        $rewardLine.Text = ('Reward 12.375 KAT / block - est. {0:N1} KAT/day at current pace (solo)' -f ($perDay * 12.375))
        $bench['eta'].Text = if ($height -lt 101) {
          $etaH = (101 - $height) * $interval / 3600
          if ($etaH -ge 1) { '~{0:N1} hr' -f $etaH } else { '~{0:N0} min' -f ($etaH * 60) }
        } else { 'Mature' }
        $minerSrc = if ($minerOn -and $null -ne $st.minerHashps) {
          "miner $(Format-Hash ([double]$st.minerHashps)) measured from its log$(
            if ($null -ne $st.minerLogAgeSec) { " (updated $($st.minerLogAgeSec)s ago)" } else { '' })"
        } elseif ($minerOn) { 'miner running, hashrate appears after its first log line (about 5s)' }
        else { 'miner not running, so no measured miner hashrate' }
        $benchSource.Text = "Measured: pace from the last $($times.Count - 1) block interval(s) on your node; $minerSrc; difficulty + network hashrate (est.) from node RPC. Day/ETA numbers are estimates from that measured pace, not promises."
      } else {
        $benchSource.Text = 'Need at least 2 blocks on your node to measure pace. Miner hashrate/difficulty above are live where shown; estimates fill in as blocks land.'
      }
    }
  } else {
    $runLabel.Text = ([char]0x25CF) + ' Stopped'; $runLabel.ForeColor = $muted
    $syncPct.Text = '-'; $syncFill.Width = 0
    foreach ($k in @('height','peers','connections','mempool','hashrate','chainsize','netsize','difficulty','spendable','immature')) {
      $stat[$k].Text = '-'
    }
    foreach ($k in @('interval','perday','katday','eta','bhash','bdiff','bheight')) { $bench[$k].Text = '-' }
    $benchSource.Text = 'Node is stopped - press START (or 1 Start seed + 8 Mine KAT). Benchmark then measures your real pace, miner hashrate and difficulty; estimates are labelled.'
    for ($i = 0; $i -lt 4; $i++) { $blockTitle[$i].Text = 'Block -'; $blockSub[$i].Text = '-'; $blockTime[$i].Text = '' }
    $maturity.Text = 'Node is stopped. Press START - your chain and wallets resume where they left off.'
  }
  # ---- v20 real per-service states + bounded crash recovery ----
  # States: Running / Starting / Degraded / Failed / Stopped. A piece that
  # is up but missing what it depends on is Degraded, never "OK".
  # v22: 'public link starting' gets a clock. A tunnel script left by an
  # older folder can hold the single-instance mutex with its link file
  # in THAT folder, so this app waited forever ('starting/syncing'
  # stuck). After 5 minutes with no link, it is Degraded and self-heal
  # repairs it (backend adopts/restarts the stale tunnel cleanly).
  if ($st.tunnelUrl -or -not $st.tunnelStarting) { $script:tunnelStartingSince = $null }
  elseif (-not $script:tunnelStartingSince) { $script:tunnelStartingSince = Get-Date }
  $tunnelStartSecs = if ($script:tunnelStartingSince) {
    [int]((Get-Date) - $script:tunnelStartingSince).TotalSeconds } else { 0 }
  $tunnelStale = ($st.tunnelStarting -and -not $st.tunnelUrl -and $tunnelStartSecs -gt 300)
  $svc = @{}
  $svc['node']    = if ($st.nodeUp) { 'Running' } elseif ($script:busy -or $script:wantRunning) { 'Starting' } else { 'Stopped' }
  $svc['miner']   = if ($minerOn -and $st.nodeUp) { 'Running' } elseif ($minerOn) { 'Degraded' }
                    elseif ($script:busy -or $script:wantRunning) { 'Starting' } else { 'Stopped' }
  $svc['faucet']  = if ($st.faucetOn -and $st.nodeUp) { 'Running' } elseif ($st.faucetOn) { 'Degraded' }
                    elseif ($script:busy -or $script:wantRunning) { 'Starting' } else { 'Stopped' }
  $svc['gateway'] = if ($st.gatewayOn -and $st.faucetOn -and $st.gatewayClaim) { 'Running' }
                    elseif ($st.gatewayOn) { 'Degraded' }
                    elseif ($script:busy -or $script:wantRunning) { 'Starting' } else { 'Stopped' }
  $svc['tunnel']  = if ($st.tunnelUrl -and $st.gatewayOn) { 'Running' }
                    elseif ($st.tunnelUrl) { 'Degraded' }
                    elseif ($tunnelStale) { 'Degraded' }
                    elseif ($st.tunnelStarting) { 'Starting' }
                    elseif ($script:busy -or $script:wantRunning) { 'Starting' } else { 'Stopped' }
  if ($script:healGaveUp) {
    foreach ($k in @('node','miner','faucet','gateway','tunnel')) {
      if ($svc[$k] -eq 'Starting') { $svc[$k] = 'Failed' }
    }
  }
  $stateColor = @{ Running = $green; Starting = $orange; Degraded = $orange; Failed = $red; Stopped = $muted }
  $svcNames = @{ node = 'Node'; miner = 'Miner'; faucet = 'Faucet'; gateway = 'Gateway'; tunnel = 'Tunnel (public link)' }
  foreach ($k in @('node','miner','faucet','gateway','tunnel')) {
    $dots[$k].ForeColor = $stateColor[$svc[$k]]
    $svcLabels[$k].Text = "$($svcNames[$k]): $($svc[$k])"
  }
  # v40: Degraded always says WHY (gateway orange alone told nobody
  # that the faucet/node under it was down).
  $gwWhy = if ($svc['gateway'] -ne 'Degraded') { '' }
           elseif (-not $st.nodeUp) { ' (node down)' }
           elseif (-not $st.faucetOn) { ' (faucet down)' }
           else { ' (claims off)' }
  $tunWhy = if ($svc['tunnel'] -eq 'Degraded' -and -not $st.gatewayOn) { ' (gateway down)' }
            elseif ($svc['tunnel'] -eq 'Degraded') { ' (link stale)' } else { '' }
  $nodeWhy = if ($svc['miner'] -eq 'Degraded' -or $svc['faucet'] -eq 'Degraded') { ' (node down)' } else { '' }
  $svcStrip.Text = "Node: $($svc['node'])  Miner: $($svc['miner'])$(if ($svc['miner'] -eq 'Degraded') { $nodeWhy })  Faucet: $($svc['faucet'])$(if ($svc['faucet'] -eq 'Degraded') { $nodeWhy })`r`nGateway: $($svc['gateway'])$gwWhy  Public link: $($svc['tunnel'])$tunWhy"
  $actionState.Text = "Services: Node $($svc['node']) - Miner $($svc['miner']) - Faucet $($svc['faucet']) - Gateway $($svc['gateway'])$gwWhy - Public link $($svc['tunnel'])$tunWhy"
  # v22 Play/Pause derivation from REAL state (busy wins during a job):
  $anyUp = ($st.nodeUp -or $minerOn -or $st.faucetOn -or $st.gatewayOn -or $st.tunnelUrl)
  if ($script:pendingStop -or ($script:busy -and $script:jobKind -eq 'stop')) {
    Update-PlayState 'Stopping'
  } elseif ($script:busy -and $script:jobKind -ne 'check') {
    Update-PlayState 'Starting'
  } elseif ($minerOn -and $st.nodeUp) {
    Update-PlayState 'Running'
  } elseif ($script:healGaveUp) {
    Update-PlayState 'Degraded'
  } elseif ($script:wantRunning) {
    Update-PlayState 'Starting'   # self-heal is completing the rest
  } elseif ($anyUp) {
    Update-PlayState 'Partial'    # e.g. old Advanced files started some pieces
  } else {
    Update-PlayState 'Stopped'
  }
  $allOk = ((-not $script:tipStale) -and ($null -eq $st.peers -or [int]$st.peers -gt 0) -and $svc['node'] -eq 'Running' -and $svc['miner'] -eq 'Running' -and
            $svc['faucet'] -eq 'Running' -and $svc['gateway'] -eq 'Running' -and
            $svc['tunnel'] -eq 'Running')
  if ($allOk) {
    if ($script:healAttempts -gt 0) { AppLog 'Self-heal worked - all pieces running again.' }
    $script:healAttempts = 0; $script:healGaveUp = $false
    if (-not $script:busy) { $statusLine.Text = 'All running. Public link ready - copied.' }
  } elseif ($script:wantRunning -and -not $script:busy -and -not $script:healGaveUp) {
    # Repair ONLY the first missing piece, in dependency order, with
    # backoff (30/60/120/240s) and a hard cap. No stacked restarts.
    $missing = $null
    if (-not $st.nodeUp) { $missing = 'node' }
    elseif ($null -ne $st.peers -and [int]$st.peers -eq 0) { $missing = 'node' }  # v35: 0 peers re-dials seed (was ignored)
    elseif ($script:tipStale) { $missing = 'node' }  # v43: stale tip force-reconnects seed (was 'All running')
    elseif (-not $st.faucetOn) { $missing = 'faucet' }
    elseif (-not $st.gatewayOn -or -not $st.gatewayClaim) { $missing = 'gateway' }
    elseif (-not $st.tunnelUrl -and (-not $st.tunnelStarting -or $tunnelStale)) { $missing = 'tunnel' }
    elseif (-not $minerOn) { $missing = 'miner' }  # v25: link before miner
    if ($missing -and (Get-Date) -ge $script:healNextAt) {
      if ($script:healAttempts -ge 5 -and $missing -ne 'node') {
        $script:healGaveUp = $true
        $statusLine.Text = "Could not fix the $missing after 5 tries - see Plugins log, then press START to retry."
        AppLog "Self-heal gave up on $missing after 5 tries (backoff-capped, nothing stacked). Press START to retry manually."
      } else {
        # v44: node/seed sync NEVER gives up (v43 stopped after 3 seed
        # tries + 5 heals and sat stale). Persistent retry, backoff
        # 30/60/120/240 then 300s cap, one repair at a time.
        $script:healAttempts++
        $backoff = if ($script:healAttempts -le 5) { @(30, 60, 120, 240, 240)[$script:healAttempts - 1] } else { 300 }
        $script:healNextAt = (Get-Date).AddSeconds($backoff)
        $statusLine.Text = "Fixing the $missing automatically (try $($script:healAttempts)$(if ($missing -eq 'node') { ', seed retry never gives up' } else { ' of 5' }))..."
        AppLog "Self-heal: repairing $missing only (try $($script:healAttempts), next try in ${backoff}s if needed)."
        [void](Run-Backend 'start-all.ps1' (Get-StartArgs $missing) "Repairing $missing..." 'heal')
      }
    } elseif ($missing) {
      $wait = [Math]::Max(1, [Math]::Ceiling(($script:healNextAt - (Get-Date)).TotalSeconds))
      $statusLine.Text = "Degraded: $missing is down - auto-repair retries in ${wait}s (try $($script:healAttempts) done$(if ($missing -eq 'node') { ', persistent' }))."
    } elseif ($st.tunnelStarting) {
      $statusLine.Text = "Public link is starting (${tunnelStartSecs}s - download/network) - dashboard shows it when it appears."
    }
  }
 } catch {
   if (-not $script:tickErrLogged) {
     $script:tickErrLogged = $true
     try { AppLog "Display update hiccup (app keeps running): $($_.Exception.Message)" } catch {}
   }
 }
})
$timer.Start()
if ($script:addrNote) { AppLog $script:addrNote }
if ($script:KatDatadirNote) {
  AppLog $script:KatDatadirNote
  $statusLine.Text = 'Using your existing chain (see Plugins log) - press START.'
}
if ($firstRunApp) {
  $statusLine.Text = 'First run: press START. It creates your chain + wallets and starts everything.'
  AppLog 'First run. One START does everything: node, miner, faucet, gateway, public link.'
} else {
  AppLog 'KAT app ready. Tap the Mining circle / START - or STOP if already running. Numbered tools 1-9 are ready in Settings + Plugins.'
}
$form.Add_FormClosing({
  param($sender, $e)
  Save-Settings
  $anyUp = ($script:state.nodeUp -or $script:state.minerOn -or $script:busy)
  if ($anyUp -and -not $script:closingConfirmed) {
    $r = [System.Windows.Forms.MessageBox]::Show(
      "KAT is running.`r`n`r`nYES = stop everything cleanly, then close.`r`nNO = close this window only (node/miner keep running in the background).`r`nCANCEL = stay in the app.",
      'KAT is running', 'YesNoCancel', 'Question')
    if ($r -eq 'Cancel') { $e.Cancel = $true; return }
    if ($r -eq 'Yes') {
      $e.Cancel = $true
      $script:closingConfirmed = $true
      Stop-Kat
      AppLog 'Stopping everything, then close the window when the log says Done.'
      $statusLine.Text = 'Stopping... close the window when it says stopped.'
      return
    }
    AppLog 'Window closed only - KAT keeps running in the background. Reopen KAT-APP.bat to control it.'
  }
  try { $script:appMutex.ReleaseMutex() } catch {}
})
# v41: relaunched after a beginner chain move - press START for them.
$form.Add_Shown({
  if ($env:KAT_AUTOSTART -eq '1') {
    $env:KAT_AUTOSTART = $null
    AppLog 'Chain is now beside the app. Starting everything for you...'
    $statusLine.Text = 'Chain moved - starting everything...'
    Start-Kat
  }
})
[void]$form.ShowDialog()
