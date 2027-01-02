KAT TESTNET APP v46 PORTABLE - ONE CLICK - INSTALL + FIRST RUN
======================================================
FOR A NEW PERSON (friend/family): 3 steps, one START.
Testnet only. Testnet coins have NO value. Mainnet is not touched.

WHAT CHANGED IN v46 (2026-12-29 miner seed + katd rebuild)
- kat-miner.exe rebuilt: fixed genesis RandomX key every height,
  wrong 2048-block seed epoch removed (old miner wrong past h2048).
- katd.exe/kat-cli.exe rebuilt Windows x86-64 from canonical source
  genesisfix 10234e1 + GBT longpoll. See RELEASE-NOTES-v46.txt.

UNRELEASED (source only, 2026-12-29): Assets tab - receive/watch
cards for KAT (full KAT + Katoshi; 1 KAT = 100,000,000 Katoshi,
spelled K-A-T-O-S-H-I; fee display Katoshi/vB, never KAT/vB),
KATRUNES (singular KatRune, display only), Katordinals, KATLAS,
characters, Rare KATs (rare Katoshi, unit Katoshi; display
only, API aliases kept), domains .kat/.kom/.rom/.8ie,
protected-UTXO warning.
Send asset selector is fail-closed: Portable PSBT signing unproven,
review blocks, nothing signed/broadcast. No binaries changed; v41
untouched; SHA256SUMS.txt regenerates with the next zip build.

WHAT CHANGED IN v45 (2026-12-25 domain site parser)
- Bundled gateway re-synced to current source: .kat domain site
  parser (siteHistory, owner-authorized single-file websites
  <=65,000 bytes, latest version + history), UTXO pagination,
  token-bucket rate limit. Local gateway now sees domain websites
  same as public gateway. See RELEASE-NOTES-v45.txt.

WHAT CHANGED IN v44 (2026-12-25 seed verdict + bootstrap)
- Settings > Connect Seed Now: exact DNS/TCP/ban/handshake verdict
  + peer table with reasons + exclusive seed-only retry.
- Fork check by best hash vs public chain (behind vs real fork).
- Seed retry never gives up (backoff capped 300s).
- Settings > Import Bootstrap: verified canonical snapshot import,
  wallets backed up, old chain renamed never deleted, rollback on
  mismatch. See RELEASE-NOTES-v44.txt + bootstrap\README-BOOTSTRAP.txt.

WHAT CHANGED IN v43 (2026-12-25 stale-tip recovery fix)
- Seed dial now counts success ONLY when the anchor itself is in
  peerinfo (v42 counted any peer, e.g. the other home PC on a
  stale fork, and never actually joined the seed).
- STALE TIP now self-recovers: app auto-repair force-reconnects
  the seed (drops stale-fork peers + fresh anchor handshake,
  up to 3 cycles) instead of showing All running forever.
- Miner stays held on a stale tip; Safe resync unchanged.

WHAT CHANGED IN v42 (2026-12-25 stale-tip / Step-4 hang fix)
- Gateway starts instantly and indexes in the background; a slow
  indexer can no longer stall START at Step 4 or starve the miner.
- Seed anchor is dialed even if you already have a peer (one peer
  can be another home PC on a stale fork). Peer list, local height,
  best hash, tip age and public height are shown in the log.
- STALE TIP warning when the last block is old / height far behind
  public: one-click miner is held (no mining a stale template);
  8 Mine KAT still solo-mines if you choose.
- Dashboard hashrate is your MEASURED miner rate, not an estimate.
- Settings > Safe resync / reindex: wallet backup copy, dated
  chain-index backup (blocks/keys never deleted), rebuild + seed
  re-dial. Use when height is stuck far behind.
- v41 locked working rules all kept (txindex repair, cookie wait,
  beginner move, portable any drive, miner low threads).

INSTALL (2 minutes, nothing else to install)
1. Unzip this whole folder somewhere simple, e.g. your Desktop or
   C:\KAT. Avoid Program Files (Windows blocks writing there) and
   avoid running it from inside the zip.
2. Double-click KAT-APP.bat. One window opens. That is the app.
   - Windows SmartScreen may warn because the app is unsigned:
     click "More info" -> "Run anyway". Only do this for the
     official KAT package you downloaded.
   - If Windows Firewall asks about katd: Allow on Private networks.
3. Press the big Play circle (or START). Done - one Play does
   EVERYTHING, in order: node -> wallets -> faucet -> gateway ->
   miner (thermal-safe) -> public link LAST (never blocks mining). You never need the Advanced folder
   or any .bat file; those stay for advanced users only, and
   the same tools are buttons in Settings/Plugins inside the app.
   The word under the circle flips the moment you tap:
   Paused - press Play -> Starting all services... ->
   Mining - tap to Pause. Pause stops everything cleanly
   (chain + wallets saved); press Play to resume. Public link
   ready: it is copied for you when it appears.

APP ON A NEW DRIVE, CHAIN ON THE OLD ONE? (v41 - beginner easy)
- If you unzip KAT onto an extra drive / USB stick but your chain
  is still on C:, your first START asks ONE plain question:
    [Move chain to this drive (recommended)]  [Keep chain here]
  Move = one click: KAT copies the chain next to the app with a
  progress bar, verifies every file + your wallets, keeps the old
  folder untouched as a backup (nothing is deleted), restarts
  itself and starts everything. Then app + full-node chain travel
  together on that drive. Keep = start now, chain stays put, and
  KAT will not ask again for that drive (Settings > Move chain
  can still copy it later). No folders to pick, no logs to read.
- Fresh install (no chain yet): NO question. Unzip on any drive,
  press START, and the new chain is created beside the app on
  that drive automatically.

FIRST RUN - WHAT TO EXPECT
- First START creates your chain + wallets in
  %USERPROFILE%\.kat-testnet (or your extra-drive folder, if you
  moved it - see EXTRA DRIVE below). That folder is kept across
  versions and is NEVER wiped by the app. Updating = unzip the new
  version, run it; your chain, wallets and settings carry over.
- First START also downloads cloudflared (official Cloudflare,
  checksum-verified, about 55 MB) for the public link. On a slow
  connection this takes a few minutes; the dashboard says so and
  STOP still works. Everything else is already in this package
  (bundled Node.js runtime - nothing to install).
- Mining rewards need 100 confirmations: faucet spendable stays
  0 until about height 101. That is CORRECT, keep mining.
  The "Faucet maturity" bar shows progress to height 101.
- Peers: Play dials the AWS testnet seed 3.143.3.104:19333 AND
  testnet-seed.8ie8ieengine.xyz:19333, 3 rounds, with DNS/TCP
  diagnostics. Peers should read 1+. If peers stay 0 the app
  says Degraded (seed peer down), self-heal re-dials, and
  diagnostics.log in your chain folder has the evidence
  (DNS answer, TCP reachable?, peer list, package version).
  Local mining continues either way; nothing syncs at 0 peers.
- v38 = external/USB START fix. v37 gave the node 60 seconds to
  answer; loading the chain off an external/thumb drive takes
  longer, so START said "did not answer in 60s" and pointed at
  logs. v38 waits up to 5 minutes, shows "Node loading... Ns"
  progress on screen, and if the node exits it PRINTS its error
  lines right there - no log digging. A still-loading node is
  never killed for being slow; press START again and KAT adopts it.
- v38 is drive-agnostic: unzip it on ANY drive (internal, extra,
  USB thumb) and press START. It finds your chain beside the app,
  at the root of that drive, via the move pointer, or your
  existing %USERPROFILE%\.kat-testnet - in that order, and prints
  "App folder:" / "Chain folder:" so you can see what it used.
  Fresh install on a non-C: drive keeps the chain beside the app
  automatically, so the stick travels to any PC. Existing C:
  chain is never stranded or silently replaced.
- v40 = txindex auto-repair + honest loading message. If katd
  exits with 'txindex best block of index not found. Please rebuild
  the index', v40 renames testnet3\indexes\txindex to a dated
  txindex.broken-YYYYMMDD-HHMMSS backup (never deleted; blocks,
  chainstate and wallets untouched), restarts the node and it
  rebuilds the transaction index from your blocks with progress
  on screen (up to 15 minutes). The old 'Could not locate RPC
  credentials / no authentication cookie' line was secondary noise
  while the node loaded - v40 waits for testnet3\.cookie before
  probing RPC and never shows that as the error. App on D: with
  your existing chain on C: is correct adoption (wallets never
  stranded); the log says so and names Settings > Move chain if
  you want the chain beside the app instead.
- v39 = visible-step auto-repair START. If START 'did nothing' on
  an external drive with tunnel Running / gateway Degraded /
  node+faucet+miner Stopped, that meant the node failed first and
  old gateway/tunnel pieces were left showing. v39: STEP 1-6 of 6
  shows in the status line + Plugins log as each piece starts;
  katd's own last error line is IN the status message (no log
  digging); binaries are unblocked (SmartScreen/AV on a new drive
  could silently stop katd.exe); stale lock/cancel-flag/stale KAT
  node/tunnel-to-old-port are repaired automatically; a corrupt
  chain index is rebuilt once (-reindex-chainstate, wallets
  untouched) and a broken faucet/miner wallet is renamed to a
  dated .broken backup and recreated; an empty chain folder never
  wins over your existing chain with blocks/wallets; faucet/
  gateway/miner only start after node RPC is up; Degraded always
  says why (e.g. Gateway: Degraded (faucet down)). Advanced
  1/4/5/7 .bat files now run the same backend as the app START.
  Still loading after 5 minutes = node left running, app adopts
  it automatically. Test: unzip v40 in a NEW folder on the
  external/thumb drive, KAT-APP.bat, one START, watch STEP 1-6,
  report height/peers or the exact plain reason it shows.
- v37 = v36 + portable launch fix. v36 could close fast with no
  connection when the chain was on an extra/USB drive whose letter
  changed, or a script was blocked/missing. v37 searches every drive
  for your marked chain folder, unblocks its own scripts, and shows
  a plain message instead of closing silently. With no move made,
  v37 behaves exactly like v35.
- PORTABLE: unzip v40 on ANY drive - internal, extra hard drive, or
  USB flash - and run KAT-APP.bat from there. To carry the chain on
  the same USB stick, use Settings > Move chain to extra drive and
  pick the KAT folder itself (chain goes in .kat-testnet beside the
  app), or create an empty KAT-PORTABLE.txt in the KAT folder before
  first START. The chain then travels with the stick to any PC.
- v35 fixes the upgrade trap: a katd/gateway left running from
  an older folder is identity-checked and restarted from this
  package (chain + wallets in %USERPROFILE%\.kat-testnet are
  reused, never wiped), so new node/gateway code actually runs.
  Gateway is synced to the live gateway: markets, .kat domains,
  mempool/blocks/search/inscriptions endpoints included.
- Faucet pays a 10 KAT drip, tkat1 only, 24h cooldown, caps,
  only after maturity. Public claims reach the faucet ONLY
  through the gateway; the faucet itself stays on this PC.

EXTRA DRIVE / USB - PUT THE CHAIN ON ANOTHER DRIVE (v37)
The chain folder is the big part (blocks, chainstate, wallets,
indexes - around 1 GB and growing). The app itself is small and can
stay on C:; only the chain folder needs the extra drive.
1. Press STOP and wait until everything shows Stopped.
2. Settings tab > Folders + safety > "Move chain to extra drive..."
   The current chain folder path is shown right above the button.
3. Pick a folder on the extra drive. KAT copies the WHOLE chain
   folder into a .kat-testnet folder inside it (for example you
   pick D:\ and the chain goes to D:\.kat-testnet), checks the copy
   (same file count, same total size, wallets present), and only
   then switches to it. It is a copy, never a move: your old folder
   is left untouched as a backup, and nothing is deleted for you.
4. Close the app completely, reopen it, press START, and check your
   height and balance look right. Only after that may you delete
   the old folder yourself to free the space on C:.
- Internal NTFS is fastest. USB flash works too: v38 finds the
  chain even when Windows changes the USB drive letter, and the
  pointer is stored in any-drive form (*:\.kat-testnet). Still:
  press STOP and wait for Stopped before unplugging - disconnecting
  while the node writes can corrupt the chain on any drive.
- How it works: after a verified copy, the app writes one line -
  the new chain-folder path - into
  %USERPROFILE%\.kat-testnet-location.txt in any-drive form
  (*:\.kat-testnet). Every part of v40 (app,
  backend, launcher, tunnel, advanced .bat files, faucet) reads
  that pointer file. No pointer file = the default folder
  %USERPROFILE%\.kat-testnet, exactly like v35.
- Undo: press STOP, delete %USERPROFILE%\.kat-testnet-location.txt,
  reopen the app. Your old folder is still there, so KAT goes back
  to it. (Anything mined while on the extra drive stays in that
  copy - the two folders do not merge.)
- If the extra drive is disconnected or the pointer file is wrong,
  KAT stops with a plain message naming the path. It will NEVER
  quietly start a fresh empty chain on C: - that would look like
  lost wallets. Reconnect the drive, or delete the pointer file to
  go back to the old folder.
- After a move, do NOT run v37 or older: old versions cannot
  follow a drive-letter change and may fail to launch. v35 and
  older only read
  %USERPROFILE%\.kat-testnet and would show the old chain.

MINING ADDRESS (where rewards go)
- Blank, or the Faucet button = rewards fund the faucet wallet.
- Paste your own FULL tkat1 address to mine to yourself. The line
  under the box always says where rewards will go.
- A mistyped/incomplete address is refused with a plain message.
  Rewards are never silently sent somewhere you did not choose.
- Changing address/threads/mode then pressing START restarts the
  miner with the new settings. RESTART stops everything cleanly
  and starts it again.

STOP / CLOSE / RESTART
- STOP (or tap the circle) shuts everything down cleanly in safe
  order. STOP works even while START is still working.
- Closing the window asks: stop everything, or close the window
  only and leave KAT running in the background.
- If a piece crashes while START is on, the app repairs that one
  piece automatically (up to 5 tries with growing waits, then it
  stops and tells you plainly). Press START to retry manually.
- Only one app window opens at a time, on purpose.

STATUS WORDS (dashboard + Plugins/Settings tabs)
- Running  = up and doing its job.
- Starting = coming up (or downloading the public-link helper).
- Degraded = up, but something it needs is down (e.g. gateway up,
  faucet down = public claims unavailable). The status line and
  Plugins/Settings log say exactly what is down and what to do.
- Failed   = auto-repair tried 5 times. Read the Plugins log,
  fix the named thing, press START.
- Stopped  = off. Nothing is hidden behind a green dot.

NUMBERED TOOLS 1-9 (inside the app, Settings + Plugins)
- The old numbered actions are ready buttons inside the app:
  Settings tab (big buttons) and Plugins tab. They are live from
  the moment the app opens - no setup, no prompts, no separate
  windows - and run the same backend as START/STOP.
  1 Start seed (node only)    2 Check seed (report only)
  3 Mine + fund faucet        4 Start faucet (this PC only)
  5 Start gateway             6 Stop seed (node only)
  7 Gateway tunnel (public link, gateway only)
  8 Mine KAT (uses the address/threads/mode shown in the app)
  9 Check earnings (faucet + miner balances, report only)
- Normal use is still one START. Use 1-9 when you want one piece
  at a time; results show in the status line + Plugins log.
  Pressing 6 pauses self-heal so the node stays stopped.
- Devices tab: real CPU/GPU detection (model, cores, reported
  VRAM/driver, live CPU load + free RAM), threads, LIGHT/FULL.
  GPUs are detected, not used - RandomX mines on CPU by design.
- Benchmark tab: measured block pace (last block timestamps),
  measured miner hashrate (miner log), difficulty and network
  hashrate from the node. Day/ETA numbers are labelled
  estimates from that measured pace, not promises.

PLAIN ERRORS - WHAT THEY MEAN
- "Package is incomplete - missing ..."  Re-unzip the full v40
  package into a NEW folder. Your chain folder is untouched.
- "Port ... is held by <program>"  Another program has that port.
  The app never kills unknown programs; it skips to the next port
  where it can, or names the program to close.
- "A katd.exe we cannot identify..."  An old node window is open.
  Close it, wait 10 seconds, press START.
- "Mining address ... not valid"  Fix the address or clear it.
- "Public link is down / still starting"  Internet/firewall or a
  slow first download. Node/miner/faucet/gateway keep running
  locally; check tunnel\tunnel.err.log.
- Anything else: Plugins tab log + logs\ folder. The last lines
  of the named log file say what happened.

SAFETY
- Node RPC (19332) and faucet stay on 127.0.0.1 (this PC only),
  never public, never tunneled.
- PERMANENT public link (optional, one-time setup): create a free
  Cloudflare named tunnel with public hostname
  gateway.8ie8ieengine.xyz -> service http://127.0.0.1:19887, save
  ONLY the tunnel token (one line) as tunnel-token.txt inside your
  chain folder (Settings > Folders + safety shows the path; default
  %USERPROFILE%\.kat-testnet), then press Play.
  The app detects the file and publishes
  https://gateway.8ie8ieengine.xyz - same link every restart, no
  pasting, no portal re-wire. The token is a secret: never paste it
  in chat, never put it in this folder. No token file = the usual
  quick tunnel with a random link. If the named tunnel cannot
  start (bad token, port 19887 held by another program), the app
  says so and falls back to the quick link automatically.
- The public link exposes ONLY the gateway: blocks, transactions,
  balances, and faucet claim with caps/cooldown. No wallet, no
  keys, no RPC.
- P2P port 19333 is the only port you may forward (your seed).
- Unknown programs are never killed. Old KAT pieces are closed
  only when identified as ours.
- Bundled runtime: official Node.js v22.14.0 win-x64 node.exe,
  SHA-256 33b1bc1a8aca11fd5a4f2699e51019c63c0af30cf437701d07af69be7706771b
  verified against nodejs.org SHASUMS256.txt.
- Verify this package: SHA256SUMS.txt lists every file. In
  PowerShell: Get-FileHash <file> -Algorithm SHA256

UNINSTALL
Press STOP, close the app, delete this folder. Your chain +
wallets stay in your chain folder (default
%USERPROFILE%\.kat-testnet, or your extra-drive folder) unless you
delete that folder too (deleting it deletes your testnet wallets).
If you moved the chain, also delete
%USERPROFILE%\.kat-testnet-location.txt.

WHAT CHANGED IN v24 (from v23)
- Gateway now lets the KATORDINALS browser extension READ the
  chain (status, mempool, block, tx, address balance) so the
  wallet popup shows your REAL testnet balance, height and
  mempool instead of a hardcoded 0. Extension origins
  (chrome-extension://, moz-extension://,
  safari-web-extension://) are read-only GET only.
- Faucet CLAIM is unchanged and stricter: exact portal origin
  only (8ie8ieengine.xyz / rtbnxh.github.io). An extension
  origin trying to claim is refused (403) - claims still happen
  on the portal, with the same caps/cooldown/maturity rules.
- Nothing else changed: same node, miner, faucet, tunnel and
  one-Play app as v22. Binaries identical.
- UPDATING FROM v22: in v22 press Pause/STOP once (so the old
  gateway stops), close v22, unzip v24 in a NEW folder, open
  KAT-APP.bat, press Play once. Chain, wallets and height
  carry over. The public link may change once - when the
  bottom strip shows the trycloudflare link, paste it in chat
  so the portal + extension discovery point at the live tunnel.
  Then reload the updated KATORDINALS extension (see report).

WHAT CHANGED IN v22 (from v21)
- ONE Play/START, honestly labelled: the circle icon, the word
  under it, and the START/PAUSE button change the moment you
  tap (Paused -> Starting all services... -> Mining - tap to
  Pause). It no longer sits on 'Paused' after you press Play.
- Beginner never needs Advanced: one Play activates node,
  wallets, miner, faucet, gateway and public link. The
  advanced\ .bat files stay in the package for advanced users;
  the same numbered tools are ready buttons inside the app.
- FIXED stuck 'starting/syncing': pieces left running by an
  older package folder are now adopted when identity-checked
  (miner mining this chain folder; tunnel to our gateway).
  A stale public link whose address file lived in an old
  folder is restarted once so the dashboard can show/copy it
  (the link may change once). Lock/status/link state is now
  shared in %USERPROFILE%\.kat-testnet, so versions cannot
  stack or wait on each other's files. A public link still
  starting after 5 minutes is repaired automatically.
- Solo seed (0 peers) is labelled Running, never syncing.
  With peers, sync waits with real numbers before mining.
- Pause really pauses: an identity-checked miner from an
  older folder is stopped too, not left mining behind you.
- UPDATING FROM v21: close the old app window (services may
  keep running - v22 adopts them), unzip v22 in a NEW folder,
  open KAT-APP.bat, press Play once. Chain, wallets and
  height carry over - nothing is reset. First Play in the new
  folder may re-download the public-link helper (about 55 MB).

WHAT CHANGED IN v21 (from v20)
- FIXED public link never appearing / flickering: the app could
  not see its own tunnel starting, gave up after a few seconds,
  and auto-repair stacked extra tunnel windows that closed each
  other's link. Now: tunnel start is detected, START waits for
  the first download, only ONE tunnel can run at a time, and
  STOP also ends tunnel script windows.
- UPDATING FROM v20: in v20 press STOP once, close v20, unzip
  v21 in a NEW folder, open KAT-APP.bat, press START once.
  First START in the new folder re-downloads the public-link
  helper (about 55 MB) - give it a few minutes, do not press
  STOP/START again while it says downloading/starting. Chain,
  wallets and height carry over - nothing is reset.

WHAT CHANGED IN v20 (from v19)
- FIXED dead tabs: Devices/Benchmark/Plugins/Settings clicks did
  nothing in v19. They work now; numbered tools 1-9 too.
- FIXED START hanging at "Starting..." and STOP hanging at
  "Cancelling...": node checks now time out in 3 seconds, STOP
  cancels within 15 seconds, and no start job can run past 6 minutes.
- Dashboard height/status keep updating even if one check hiccups.
- Same chain folder, wallets and height - nothing is reset.

WHAT CHANGED IN v19 (from v18)
Dependency-ordered startup with preflight checks; gateway wired
to the current faucet port; tunnel never stacks; STOP works
during START; RESTART button; bounded per-piece crash recovery
with backoff; real Running/Starting/Degraded/Failed/Stopped
states; honest faucet-maturity bar (was a fake sync %); mining
address checksum-checked and never silently redirected (also
fixed the tkat1 length check); settings survive updates; one
app window only; close-window prompt; advanced tools run the
same engine as the app.
Same v20, repackaged: numbered tools 1-9 are now pre-enabled
ready buttons inside Settings + Plugins, wired to the same
backend (no .bat windows/prompts); Benchmark shows measured
pace/miner hashrate/difficulty with labelled estimates; Devices
shows real CPU/GPU detection with threads + LIGHT/FULL; public
link wording is now simply Public link ready - copied.

WHAT CHANGED IN v24 SEED UPDATE (2026-12-17)
- AWS testnet seed 3.143.3.104:19333 baked in: addnode in
  node\kat.conf under [test], plus app/start-all.ps1 dials it
  by RPC on Play. Desktop dials OUT; seed holds no wallet or
  keys and does not mine. RPC/faucet stay on this PC only.
  Exact step: STOP/Pause the old app, close it, unzip this
  v27 in a NEW folder, KAT-APP.bat, press Play ONCE, leave it
  running, send a screenshot showing Peers + height + the
  public link. Chain/wallets in %USERPROFILE%\.kat-testnet
  carry over. Do not click Advanced .bat files for this.

WHAT CHANGED IN v25 (2026-12-17, thermal + one-click fix)
- THERMAL-SAFE MINING: default is now 1 thread (was cores-2,
  near-total CPU saturation - it thermally crashed the operator
  PC). One-click Play caps mining at 2 threads unless you
  deliberately pick FULL mode on Devices; a saved high thread
  count from older versions is clamped to 2 on load. Miner runs
  at below-normal priority. Until your thermal paste is sorted,
  leave it at 1 thread - the chain still advances, just slower.
- MINER STARTS LAST: Play order is now node -> wallets ->
  faucet -> gateway -> public link -> miner. Before, the miner
  saturated the CPU before the gateway/tunnel ever started, so
  the public link looked like it needed a manual gateway start.
  It does not: one Play, wait for "Public link ready - copied".
  Self-heal repairs in the same link-first order.
- WALLET BALANCE: gateway now answers the KATORDINALS desktop
  (Tauri) and Android (Capacitor) wallet origins read-only, and
  the wallets read the LOCAL gateway (127.0.0.1:19887) first, so
  balance shows even when the public tunnel link has changed.
  Faucet claim stays portal-origin only.
- Same chain folder/wallets/height carry over. Exact step:
  STOP/Pause the old app, close it, unzip v25 in a NEW folder,
  KAT-APP.bat, press Play ONCE, leave it running, screenshot
  Peers + height + public link. Do not click Advanced .bat
  files - one Play starts every service.

WHAT CHANGED IN v27 (2026-12-17, gateway broadcast, FORGE testnet)
- Gateway adds POST /api/tx/broadcast {txHex}: relays an already
  SIGNED raw transaction to your local testnet node. Exact portal
  origin only (8ie8ieengine.xyz / rtbnxh.github.io), rate-limited,
  hex/size validated, test/regtest chain only - a mainnet
  node is refused.
  The gateway never signs and never holds keys; no RPC passthrough.
  Confirm a broadcast via GET /tx/<txid> on the gateway.
- Everything else is v25 unchanged (thermal-safe 1-thread miner,
  miner last, wallet balance origins). Same chain folder/wallets
  carry over. Exact step: STOP/Pause the old app, close it, unzip
  v27 in a NEW folder, KAT-APP.bat, press Play ONCE, screenshot
  Peers + height + public link.

WHAT CHANGED IN v29 (2026-12-17, FORGE fee recipient; v28 superseded)
- DO NOT RUN v28: it was built from a divergent gateway fork and
  dropped the read-only extension/wallet-app origins, which would
  break the KATORDINALS extension balance. v29 is rebuilt from v27
  (extension + Tauri/Capacitor origins read-only GET only; faucet
  claim and tx broadcast exact portal origin only; broadcast
  test/regtest only, mainnet refused) plus ONLY the v28 forge-fee
  addition below. Mainnet NO-GO; testnet coins have NO value.
- FORGE service fees (locked): inscribe 0.05 KAT/KB + network fee,
  etch 25 KAT flat + network fee. The fee recipient is NOT built
  in and never invented: put YOUR tkat1p address (one line) in
  %USERPROFILE%\.kat-testnet\forge-fee-recipient.txt, then press
  Play. The app passes it to the gateway, which reports it as
  /status forgeFeeRecipient + forgeFeeModel. Missing/invalid file
  = forgeFeeRecipient null and FORGE signing refuses (fail-closed).
- Unchanged safety: miner LAST, 1-thread default (one-click cap 2),
  below-normal priority; node RPC + faucet on 127.0.0.1 only,
  never tunneled; unknown programs holding a port are never killed.
- Exact step: STOP/Pause the old app, close it, unzip v29 in a NEW
  folder, KAT-APP.bat, press Play ONCE, screenshot Peers + height +
  public link. Chain/wallets in %USERPROFILE%\.kat-testnet carry
  over. Do not click Advanced .bat files for this.

WHAT CHANGED IN v30 (2026-12-17, KAT runes gateway; v29 zip superseded)
- The v29 ZIP predated the rune gateway files, so it is stale - use
  v30. Gateway now also serves the KAT rune indexer:
  GET /runes, GET /rune/<id-or-name>,
  GET /address/<address>/runes, plus the existing
  /inscription/<id> read-back. Rune journal persists beside the
  gateway (gateway\rune-index.jsonl, created on first run).
- Everything else is v29 unchanged: extension/wallet-app origins
  read-only GET only; faucet claim + tx broadcast exact portal
  origin only; broadcast test/regtest only, mainnet refused;
  FORGE fees inscribe 0.05 KAT/KB + network, etch 25 KAT flat +
  network, fee recipient from
  %USERPROFILE%\.kat-testnet\forge-fee-recipient.txt (missing =
  signing refuses, fail-closed); miner LAST, thermal-safe.
  Testnet only; mainnet NO-GO; testnet coins have NO value.
- Exact step: STOP/Pause the old app, close it, unzip v30 in a NEW
  folder, KAT-APP.bat, press Play ONCE, screenshot Peers + height +
  public link. Chain/wallets in %USERPROFILE%\.kat-testnet carry
  over. Do not click Advanced .bat files for this.

WHAT CHANGED IN v31 (2026-12-17, wallet portfolio + Send gateway)
- Gateway address view now marks protected (inscription/rune) UTXOs,
  spendable excludes protected + immature coinbase, and confirmed
  activity is returned - powers Wallet Portfolio in portal + wallets.
- Signed-tx broadcast relay accepts wallet shells (extension/desktop/
  Android origins) as well as the portal. It still cannot sign;
  faucet claim stays exact-portal-origin only.
- Exact step: STOP/Pause the old app, close it, unzip v31 in a NEW
  folder, Play once. Same datadir, chain/wallets carry over.

WHAT CHANGED IN v33 (2026-12-18, etch fee re-locked; v32 superseded)
- FORGE etch service fee is now 0.001 KAT flat + network fee
  (locked by DeWayn 2026-12-18, superseding the 25 KAT flat etch
  fee in the v29/v30 notes above). Inscribe is unchanged:
  0.05 KAT/KB + network fee. The gateway reports this as
  /status forgeFeeModel "inscribe 0.05 KAT/KB + network sat/vB;
  etch 0.001 KAT flat + network". (Historical v33 wording;
  current display is Katoshi/vB + forge a KatRune (etch).)
- Everything else is v32 unchanged: miner LAST, 1-thread default
  (one-click cap 2), below-normal priority; node RPC + faucet on
  127.0.0.1 only, never tunneled; faucet claim exact portal
  origin only; broadcast test/regtest only, mainnet refused;
  fee recipient from
  %USERPROFILE%\.kat-testnet\forge-fee-recipient.txt (missing =
  signing refuses, fail-closed). Testnet only; mainnet NO-GO;
  testnet coins have NO value.
- Exact step: STOP/Pause the old app, close it, unzip v33 in a NEW
  folder, KAT-APP.bat, press Play ONCE, screenshot Peers + height +
  public link. Chain/wallets in %USERPROFILE%\.kat-testnet carry
  over. Do not click Advanced .bat files for this.

WHAT CHANGED IN v34 (2026-12-18, vSeeds + premine fix; v33 superseded)
- katd rebuilt from current source: testnet DNS seed discovery ON
  (dnsseed=1, vSeeds testnet-seed.8ie8ieengine.xyz; the AWS addnode
  stays as fallback). Fresh nodes can find the network by name.
- Premine lock script corrected to DeWayn's address
  kat1pq78g5yzw72v239uq4wpl32q6cswkdje5tj40tzve0uqqkj4jv54qgpgpsg
  (one wrong byte fixed before any tranche height; D13-C schedule
  unchanged). Mainnet still NO-GO, no mainnet block.
- Exact step: STOP/Pause old app, close it, unzip v34 in a NEW
  folder, KAT-APP.bat, press Play ONCE, screenshot Peers + height.
  Chain/wallets in %USERPROFILE%\.kat-testnet carry over.

UPDATE NOTICES (KAT-2026-071): update\check-update.ps1 is notice-only.
It never auto-downloads or installs. Unconfigured/offline = silent.
Verify SHA-256 + Ed25519 signature (Pi/desktop kat_update.py, pinned key)
before unzipping any new package into a NEW folder; keep this folder as
rollback. See docs\UPDATE-MANIFEST-SPEC.md in the repo.
