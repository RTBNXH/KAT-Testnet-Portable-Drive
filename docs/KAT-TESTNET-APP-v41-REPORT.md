# KAT TESTNET APP v41 — beginner one-click chain move on first START

Date: 2026-12-23. Trigger: DeWayn — app unzipped on D: (extra drive),
chain still on C:. Settings > Move chain + close/reopen is not
beginner-easy. "Will it be easy for a beginner to do this?"

## What changed (app/kat-app.ps1, plus version strings/README)

- First START (Play circle / START button) now checks: app drive
  != chain drive AND chain has wallets AND node not running AND
  no folder already beside the app AND user hasn't chosen Keep
  for this app drive AND KAT_DATADIR not set.
- If so, ONE plain dialog, two big buttons, nothing else to pick:
  - **Move chain to this drive (recommended)** — one click copies
    the whole chain beside the app (`<app folder>\.kat-testnet`)
    file-by-file with a progress bar (% / MB / file count),
    verifies file count + total bytes + wallet entries, writes
    chain marker + any-drive pointer (`*:\...`), keeps the old
    folder untouched as backup (nothing deleted), then the app
    **restarts itself** (KAT_AUTOSTART, mutex wait up to 20s for
    the old window) and **starts everything automatically**.
    No close/reopen by hand, no second START press.
  - **Keep chain here** — starts now with the chain where it is;
    choice remembered in `<chain>\move-prompt-keep.txt` (app drive
    letter), so it never nags again for that drive. Settings >
    Move chain still available later.
  - Closing the dialog (X) = start where it is, ask again next
    START.
- Copy excludes transient run-state (`.cookie`, `backend.lock`,
  `cancel.flag`, keep-file) so the new home can't inherit a stale
  lock/cancel. Free-space check up front (chain size + 100 MB),
  plain refusal naming both numbers. Main window locked + busy
  during copy so a second START can't start the node mid-copy.
  Copy/verify failure = plain message, NOT switched, old chain
  untouched, press START to retry or Keep.
- **Fresh install: no prompt.** No wallets yet = no question;
  resolver already creates a fresh chain beside the app on a
  non-system drive (verified below), same drive as app.
- Settings > "Move chain to extra drive..." unchanged for anyone
  who wants to pick a different folder. Generic for anybody — no
  personal paths/info in the package.
- Version strings: window title/header v41, start-all pkgVersion
  v41, launcher dashboard v41, KAT-APP.bat v41, README section
  "APP ON A NEW DRIVE, CHAIN ON THE OLD ONE?".

## Audit performed

- Real PowerShell 7.4.6 parser: 7/7 .ps1 parse OK (fresh extract).
  Parser caught one `$chainDrive:` interpolation bug pre-ship;
  fixed to `${chainDrive}:`.
- Decision harness (extracted `Get-KatDriveLetter` +
  `Test-KatBeginnerMoveNeeded`, fake C:/D: PSDrives): 15/15 —
  prompt only for app-D/chain-C-with-wallets; no prompt for
  same-drive, fresh-no-wallets, dest-nonempty, KAT_DATADIR set,
  Keep remembered, relaunch skip flag. Copy simulation with the
  exact skip list: count verifies, cookie/lock not copied,
  wallet copied, source untouched.
- Resolver harness: fresh D: install resolves beside app
  (`D:\KAT-APP\.kat-testnet`, no prompt case); existing C: chain
  with app on D: adopted from C: (the prompt case).
- Fresh-extract SHA256SUMS 45/45 OK; file list identical to v40;
  katd/kat-cli/miner/node binaries byte-identical to v40;
  all .bat CRLF. Only 5 files differ from v40 (kat-app.ps1,
  start-all.ps1 version, launcher version, KAT-APP.bat version,
  README-FIRST.txt).
- Honest limit: no Windows/WinForms here — dialog, progress bar
  and self-restart are parse/harness-verified only. His run is
  proof: unzip v41 in a NEW folder on D:, KAT-APP.bat, press
  START, tap "Move chain to this drive (recommended)", watch
  progress, app restarts itself and starts — report height/peers
  and that chain folder now reads D:\...\KAT-TESTNET-APP-v41\
  .kat-testnet. Old C: folder stays as backup; don't run
  v40-or-older after the move (they'd read the old chain).

Zip: KAT-TESTNET-APP-v41.zip, 40,821,594 B,
SHA-256 419f4494a760167ed9bffea5114b7660c112f963bd88307069d37cfe62536143
