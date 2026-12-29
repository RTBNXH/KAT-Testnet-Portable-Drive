# KAT Portable update check (KAT-2026-071) - NOTICE ONLY.
# Fetches the signed release manifest, validates schema/channel/version/
# rollback, and can SHA-256-verify a package you already downloaded.
# It NEVER downloads-and-installs, never replaces files, never touches
# chain/wallet data, and sends no address/telemetry (plain HTTPS GET).
# PowerShell has no Ed25519 verifier: signature is reported UNVERIFIED here
# and this script refuses to bless an install. Verify the signature with
# the Pi/desktop tool (kat_update.py) against Ivan's pinned public key
# before unzipping a new package into a NEW folder; keep the old folder
# as rollback. Offline/unconfigured = silent, exit 0, no nag.
param(
  [string]$ManifestUrl = '',          # https://.../kat-release-manifest.json (empty = unconfigured, silent)
  [string]$CurrentVersion = '46.0.0', # portable package version (v46 => 46.0.0)
  [string]$Channel = 'stable',
  [string]$PackageFile = '',          # optional: verify this downloaded file's SHA-256
  [string]$StateFile = ''             # optional: skip/remind state JSON
)
$ErrorActionPreference = 'Stop'
if (-not $ManifestUrl) { Write-Host 'Update check unconfigured (no manifest URL). Nothing to do.'; exit 0 }
if ($ManifestUrl -notlike 'https://*') { Write-Host 'Refused: manifest URL must be https.'; exit 2 }
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
try {
  $resp = Invoke-WebRequest -Uri $ManifestUrl -UseBasicParsing -TimeoutSec 10
} catch {
  Write-Host 'Update check: offline or endpoint unreachable. No action taken.'
  exit 0   # silent by design - no nag loop
}
if ($resp.Content.Length -gt 262144) { Write-Host 'Refused: manifest too large.'; exit 2 }
try { $m = $resp.Content | ConvertFrom-Json } catch { Write-Host 'Refused: malformed manifest.'; exit 2 }

function Fail($msg) { Write-Host "Refused: $msg"; exit 2 }
if ($m.schema -ne 2) { Fail 'schema must be 2' }
if ($m.surface -ne 'portable') { Fail "surface '$($m.surface)' is not portable" }
if ($m.channel -ne $Channel) { Write-Host "Channel $($m.channel) != $Channel - ignoring."; exit 0 }
if ($m.network -ne 'kat-testnet') { Fail "network '$($m.network)' mismatch" }
if ($m.commit -notmatch '^[0-9a-f]{40}$') { Fail 'commit must be 40-hex' }
if ($m.package_url -notlike 'https://*') { Fail 'package_url must be https' }
if ($m.package_sha256 -notmatch '^[0-9a-f]{64}$') { Fail 'package_sha256 must be 64-hex' }
if ($m.signature -notmatch '^[0-9a-f]{128}$') { Fail 'signature must be 128-hex Ed25519' }
if (-not $m.rollback -or -not $m.rollback.version) { Fail 'rollback version required' }
$now = [int][double]::Parse((Get-Date -UFormat %s))
if ($now -gt [int]$m.expires_at) { Write-Host 'Manifest expired - ignoring stale notice.'; exit 0 }

$state = @{}
if ($StateFile -and (Test-Path $StateFile)) {
  try { $state = Get-Content $StateFile -Raw | ConvertFrom-Json } catch {}
}
if ($state.skipped_version -eq $m.version -or
    ($state.remind_after -and $now -lt [int]$state.remind_after)) {
  Write-Host "Update v$($m.version) skipped/remind-later - not nagging."; exit 0
}
$avail = [version]$m.version; $cur = [version]$CurrentVersion
if ($avail -le $cur) { Write-Host "Up to date ($CurrentVersion >= $($m.version))."; exit 0 }
if ($cur -lt [version]$m.min_version) {
  Write-Host "NOTICE: v$($m.version) needs a manual step-upgrade from $CurrentVersion (min $($m.min_version))."
} else {
  Write-Host "NOTICE: KAT Portable v$($m.version) available (you run $CurrentVersion)."
}
if ($m.classification -eq 'consensus') {
  Write-Host 'CONSENSUS release - review carefully. Nothing installs automatically, ever.'
}
Write-Host "Notes: $($m.release_notes)"
Write-Host "Commit: $($m.commit)  Rollback: v$($m.rollback.version) - $($m.rollback.notes)"
Write-Host "Package: $($m.package_url)"
Write-Host "SHA-256: $($m.package_sha256)"
Write-Host 'Signature: UNVERIFIED on Portable (no Ed25519 in PowerShell). Verify with kat_update.py + pinned key before use.'
Write-Host 'To update after explicit approval: download, verify hash+signature, unzip to a NEW folder, keep this folder as rollback.'
if ($PackageFile) {
  if (-not (Test-Path $PackageFile)) { Fail "package file not found: $PackageFile" }
  $hash = (Get-FileHash -Algorithm SHA256 $PackageFile).Hash.ToLower()
  if ($hash -ne $m.package_sha256) { Fail "package SHA-256 mismatch (got $hash) - do NOT use this file" }
  Write-Host 'Package SHA-256 verified against manifest.'
}
exit 0
