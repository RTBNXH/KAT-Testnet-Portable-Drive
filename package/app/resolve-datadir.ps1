# KAT chain-folder resolver (v40 data-aware portable) - ONE place decides where
# chain + wallets live. App/backend/launcher/tunnel dot-source this;
# advanced .bat files run it directly and read the printed path.
# PORTABLE: package + chain can live on ANY drive (internal, extra
# hard drive, USB flash) and survive Windows drive-letter changes.
# Order: 1 $env:KAT_DATADIR  2 chain beside app
# (<package>\.kat-testnet with marker/wallets, or KAT-PORTABLE.txt)
# 3 pointer %USERPROFILE%\.kat-testnet-location.txt
# 4 chain at the ROOT of the drive the app is on (<drive>:\.kat-testnet,
#   the layout Move creates - found even on another PC / lost pointer)
# 5 existing default %USERPROFILE%\.kat-testnet chain (never stranded)
# 6 fresh install with app NOT on the system drive: chain beside the
#   app, so a USB/external copy is portable from the first START
# 7 default %USERPROFILE%\.kat-testnet (v35 behaviour on C:).
# v40: an EMPTY/missing folder named by the pointer (or an empty
# beside-app folder) never wins over a chain that actually has
# blocks/wallets elsewhere - that silent fresh chain looked like
# lost wallets and a node that 'did nothing'. The existing chain
# is adopted and $script:KatDatadirNote says so plainly for the
# caller to log. An UNPLUGGED pointer drive still fails closed
# (adopting another copy then could fork the chain).
# Accepted values: D:\.kat-testnet (drive gone -> other drives searched
# for same marked folder), *:\.kat-testnet (any drive letter),
# .\.kat-testnet (relative to package), %USERPROFILE%\... (expanded),
# \\server\share\... (network). FAIL CLOSED on invalid/missing: plain
# message, never a silent fresh empty chain elsewhere.

function Get-KatPackageRoot { return (Split-Path $PSScriptRoot -Parent) }

function Test-KatChainFolder([string]$path) {
  if (-not $path) { return $false }
  if (Test-Path -LiteralPath (Join-Path $path 'kat-chain-marker.txt')) { return $true }
  if (Test-Path -LiteralPath (Join-Path $path 'testnet3\wallets')) { return $true }
  return $false
}

function Test-KatChainHasData([string]$path) {
  # Real chain data, not just a marker/empty wallets folder left by
  # a half-finished copy or a first run that never got going.
  if (-not $path) { return $false }
  try {
    $blocks = Join-Path (Join-Path $path 'testnet3') 'blocks'
    if ((Test-Path -LiteralPath $blocks) -and
        @(Get-ChildItem -LiteralPath $blocks -File -ErrorAction SilentlyContinue).Count -gt 0) { return $true }
    $wallets = Join-Path (Join-Path $path 'testnet3') 'wallets'
    if ((Test-Path -LiteralPath $wallets) -and
        @(Get-ChildItem -LiteralPath $wallets -ErrorAction SilentlyContinue).Count -gt 0) { return $true }
    if (Test-Path -LiteralPath (Join-Path (Join-Path $path 'testnet3') 'chainstate')) { return $true }
  } catch {}
  return $false
}

function Find-KatExistingChain([string]$PackageRoot, [string]$UserProfile, [string]$Exclude) {
  $cands = @((Join-Path $PackageRoot '.kat-testnet'),
             (Join-Path $UserProfile '.kat-testnet'))
  if ($PackageRoot -match '^([A-Za-z]:)\\') { $cands += ($Matches[1] + '\.kat-testnet') }
  foreach ($c in $cands) {
    if ($Exclude -and $c -ieq $Exclude) { continue }
    if (Test-KatChainHasData $c) { return $c }
  }
  return $null
}


function Write-KatChainMarker([string]$path) {
  try {
    if ($path -and (Test-Path -LiteralPath $path)) {
      $marker = Join-Path $path 'kat-chain-marker.txt'
      if (-not (Test-Path -LiteralPath $marker)) {
        Set-Content -LiteralPath $marker -Value @(
          'KAT testnet chain folder. Do not delete - wallets live here.',
          'This marker lets the KAT app find the chain on any drive letter (USB / extra drive).'
        ) -ErrorAction Stop
      }
    }
  } catch {}
}

function Get-KatDriveRoots {
  $roots = @()
  try {
    foreach ($d in [System.IO.DriveInfo]::GetDrives()) {
      try { if ($d.IsReady) { $roots += $d.RootDirectory.FullName } } catch {}
    }
  } catch {}
  return $roots
}

function Find-KatChainOnDrives([string]$tail, [string[]]$roots) {
  $found = @()
  foreach ($r in @($roots)) {
    if (-not $r) { continue }
    $candidate = $r.TrimEnd('\') + $tail
    if (Test-KatChainFolder $candidate) { $found += $candidate }
  }
  return $found
}

function Resolve-KatDatadir {
  param([string[]]$DriveRoots = $null, [string]$PackageRoot = $null,
        [string]$UserProfile = $null, [string]$SystemDrive = $null)
  if (-not $PackageRoot) { $PackageRoot = Get-KatPackageRoot }
  if (-not $UserProfile) { $UserProfile = $env:USERPROFILE }
  if (-not $SystemDrive) { $SystemDrive = $env:SystemDrive }
  $defaultDir = Join-Path $UserProfile '.kat-testnet'
  $pointerFile = Join-Path $UserProfile '.kat-testnet-location.txt'
  $candidate = $null; $source = $null; $fromPointer = $false
  if ($env:KAT_DATADIR -and $env:KAT_DATADIR.Trim()) {
    $candidate = $env:KAT_DATADIR.Trim(); $source = 'the KAT_DATADIR setting'
  } elseif ((Test-KatChainFolder (Join-Path $PackageRoot '.kat-testnet')) -or
            (Test-Path -LiteralPath (Join-Path $PackageRoot 'KAT-PORTABLE.txt'))) {
    $beside = Join-Path $PackageRoot '.kat-testnet'
    if (-not (Test-KatChainHasData $beside)) {
      $existing = Find-KatExistingChain $PackageRoot $UserProfile $beside
      if ($existing) {
        $script:KatDatadirNote = "The chain folder beside the app ($beside) is empty, so KAT is using your existing chain with blocks/wallets at $existing instead of starting a fresh empty one. Nothing was deleted."
        return $existing
      }
    }
    return $beside
  } elseif (Test-Path -LiteralPath $pointerFile) {
    $raw = $null
    try { $raw = Get-Content -LiteralPath $pointerFile -Raw -Encoding UTF8 -ErrorAction Stop }
    catch { throw "KAT cannot read the chain-location file $pointerFile ($($_.Exception.Message)). Nothing was started. Fix or delete that file, then try again. Your chain was NOT touched." }
    $lines = @()
    if ($raw) { $lines = @($raw -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
    if ($lines.Count -eq 0) {
      throw "The chain-location file $pointerFile is empty, so KAT does not know where your chain is. Nothing was started (starting on the default folder could look like lost wallets). Delete that file to use the default folder $defaultDir, or put the chain-folder path in it on one line, like D:\.kat-testnet or *:\.kat-testnet for any drive letter."
    }
    $candidate = $lines[0]; $source = "the chain-location file $pointerFile"; $fromPointer = $true
  } else {
    # v38 drive-agnostic: no env/beside-app/pointer. A chain at the
    # root of the app's own drive wins (Move layout, any PC), then an
    # existing default chain (wallets never look lost), then a fresh
    # non-system-drive install keeps its chain beside the app so the
    # USB/external copy travels. Plain C: install = v35 default.
    if ($PackageRoot -match '^([A-Za-z]:)\\') {
      $driveRootChain = $Matches[1] + '\.kat-testnet'
      if ($driveRootChain -ine (Join-Path $PackageRoot '.kat-testnet') -and
          (Test-KatChainFolder $driveRootChain)) { return $driveRootChain }
    }
    if (Test-KatChainFolder $defaultDir) { return $defaultDir }
    if ($PackageRoot -match '^[A-Za-z]:\\' -and $SystemDrive -and
        $PackageRoot.Substring(0,2) -ine $SystemDrive) {
      return (Join-Path $PackageRoot '.kat-testnet')
    }
    return $defaultDir
  }

  if ($candidate.Contains('"')) {
    throw "The chain folder in $source has quotes in it: $candidate - remove the quotes so it is just the plain path, like D:\.kat-testnet. Nothing was started and your chain was NOT touched."
  }
  if ($candidate.Contains('%')) { $candidate = [System.Environment]::ExpandEnvironmentVariables($candidate) }
  if ($candidate -match '[<>|?]' -or ($candidate.Contains('*') -and $candidate -notmatch '^\*:[\\/]')) {
    throw "The chain folder in $source contains characters KAT cannot use safely in a folder path: $candidate - fix it to a plain path like D:\.kat-testnet or *:\.kat-testnet. Nothing was started and your chain was NOT touched."
  }
  $candidate = $candidate -replace '/', '\'
  while ($candidate.Length -gt 3 -and $candidate.EndsWith('\')) { $candidate = $candidate.Substring(0, $candidate.Length - 1) }
  if (-not $DriveRoots) { $DriveRoots = Get-KatDriveRoots }

  if ($candidate -match '^\*:(\\.+)$') {
    $tail = $Matches[1]
    $found = @(Find-KatChainOnDrives $tail $DriveRoots)
    if ($found.Count -eq 1) { return $found[0] }
    if ($found.Count -gt 1) {
      $pkgDrive = $null
      try { $pkgDrive = ([System.IO.Path]::GetPathRoot($PackageRoot)).TrimEnd('\') } catch {}
      $sameDrive = @($found | Where-Object { $_.Length -ge 2 -and $_.Substring(0,2) -ieq $pkgDrive })
      if ($sameDrive.Count -eq 1) { return $sameDrive[0] }
      throw "KAT found more than one chain folder matching $candidate : $($found -join ' ; '). Nothing was started, so no chain was touched. Unplug the extra copy, or put the exact full path in $pointerFile."
    }
    throw "Your KAT chain folder is set to $candidate (from $source) but no connected drive has that folder with a KAT chain in it. Nothing was started - KAT will not quietly start a fresh empty chain somewhere else. Plug the USB / extra drive back in, then try again. Or fix/delete $pointerFile to go back to the default folder $defaultDir."
  }
  if ($candidate -match '^\.{1,2}\\') {
    $rel = [System.IO.Path]::GetFullPath((Join-Path $PackageRoot $candidate))
    if (-not (Test-KatChainHasData $rel)) {
      $existing = Find-KatExistingChain $PackageRoot $UserProfile $rel
      if ($existing) {
        $script:KatDatadirNote = "The chain folder in $source ($rel) is missing or empty, so KAT is using your existing chain with blocks/wallets at $existing instead of starting a fresh empty one. Nothing was deleted."
        return $existing
      }
    }
    return $rel
  }
  if ($candidate -match '^\\\\[^\\]+\\[^\\]+') {
    if (Test-Path -LiteralPath $candidate) { return $candidate }
    $shareRoot = ($candidate -split '\\')[0..3] -join '\'
    if (Test-Path -LiteralPath $shareRoot) { return $candidate }
    throw "Your KAT chain folder is set to $candidate (from $source) but that network share is not reachable. Nothing was started and your chain was NOT touched. Reconnect to the network/share, or fix/delete $pointerFile."
  }
  if ($candidate -match '^[A-Za-z]:\\[^\\].*$') {
    if ($candidate.Substring(2).Contains(':')) {
      throw "The chain folder in $source contains characters KAT cannot use safely in a folder path: $candidate - fix it to a plain path like D:\.kat-testnet. Nothing was started and your chain was NOT touched."
    }
    if (Test-Path -LiteralPath $candidate.Substring(0,3)) {
      if (-not (Test-KatChainHasData $candidate)) {
        $existing = Find-KatExistingChain $PackageRoot $UserProfile $candidate
        if ($existing) {
          $script:KatDatadirNote = "The chain folder in $source ($candidate) is missing or empty, so KAT is using your existing chain with blocks/wallets at $existing instead of starting a fresh empty one. Nothing was deleted. Fix or delete $pointerFile if that folder was meant to be a new chain."
          return $existing
        }
      }
      return $candidate
    }
    # Drive letter gone (USB re-lettered): search other drives for the
    # same marked folder before giving up. v36 failed closed here with
    # no search - the app just closed.
    $tail = $candidate.Substring(2)
    $found = @(Find-KatChainOnDrives $tail $DriveRoots)
    if ($found.Count -eq 1) {
      if ($fromPointer) {
        try { [System.IO.File]::WriteAllText($pointerFile, ('*:' + $tail) + "`r`n", (New-Object System.Text.UTF8Encoding($false))) } catch {}
      }
      return $found[0]
    }
    if ($found.Count -gt 1) {
      throw "Drive $($candidate.Substring(0,2)) is gone and KAT found more than one matching chain folder: $($found -join ' ; '). Nothing was started, so no chain was touched. Unplug the extra copy, or put the exact full path in $pointerFile."
    }
    throw "Your KAT chain folder is set to $candidate (from $source) but drive $($candidate.Substring(0,2)) is not connected and no other drive has that chain folder. Nothing was started - KAT will not quietly start a fresh empty chain somewhere else. Reconnect that drive (USB letter changes are OK, KAT searches for it), or fix/delete $pointerFile to go back to the default folder $defaultDir."
  }
  throw "The chain folder in $source is not a path KAT can use: $candidate - use a full path like D:\.kat-testnet, *:\.kat-testnet for any drive letter, or .\.kat-testnet beside the app. Nothing was started and your chain was NOT touched."
}

# Run directly (advanced .bat files): print ONLY the resolved path on
# success; on failure print the plain message to stderr, exit 1.
if ($MyInvocation.InvocationName -ne '.') {
  try { Write-Output (Resolve-KatDatadir); exit 0 }
  catch { [Console]::Error.WriteLine($_.Exception.Message); exit 1 }
}
