V10 (2026-12-16): FAUCET PREFLIGHT - PROVE STEP 4 NOW.
Unzip v10 anywhere (spaces in the folder name are fine).
Your node and mining KEEP RUNNING - do not stop them.
Run 4-START-FAUCET.bat from v10 NOW, at height ~26:
the claim page opens in your browser automatically
(if port 18781 is busy it picks the next free port up
to 18790, prints the URL big, and never kills the
program holding the port). The page now shows chain
height, spendable balance, and immature balance
separately. Expected right now: height ~26, spendable
0 KAT with immature growing per block - that is CORRECT, mined
coins mature at 100 confirmations (height 101 goal).
DO NOT CLAIM YET. Check the page numbers
(height / spendable / immature).
Claim only after height 101, when spendable covers
the drip. Testnet coins have NO value.

V9 (2026-12-16): KAT MINING TOOLS + GATEWAY PORT AUTO-DETECT.

MINING: 8-MINE-KAT.bat is the new miner launcher (replaces
3-MINE - do not run both). Real standalone RandomX miner
(miner\kat-miner.exe, source included): pick threads
(default your cores - 1), destination (1 faucet / 2 miner
wallet / 3 paste tkat1), LIGHT 256 MB or FULL 2.1 GB mode.
Live hashrate + height + BLOCK FOUND lines. Ctrl+C stops
mining only, node keeps running. 9-CHECK-EARNINGS.bat shows
faucet + miner balances (immature matures at 100 confs).
Full guide: README-MINING.txt. Reward 12.375 KAT/block,
testnet coins NO value.

GATEWAY PORT: moved off 18787 (held by superbot.exe on
DeWayn's desktop - correctly never killed). Gateway now
defaults to 19887 and auto-tries the next ports (to 19896)
if held, printing the chosen port; 7 tunnel scans the same
range, skips unknown holders without killing them, and the
tunnel follows the chosen port. Just run 7 - public link ready.

V8 FIX (2026-12-16): TUNNEL LOOP KILLED. If the old gateway
(5-START, no tunnel mode) is holding port 18787, 7 now finds it,
checks it really is our gateway (node.exe running
testnet-gateway.mjs), closes it automatically, and starts fresh
in tunnel mode. No more 'close that window and run again' loop.
It NEVER touches katd.exe / kat-cli.exe - your node and mining
keep running. If some OTHER program holds 18787 it refuses to
kill it and tells you. Leftover tunnels from earlier runs are
closed too so they never stack. The launcher also unblocks the
tunnel script itself, so the PowerShell security warning stops
repeating. Just double-click 7 - public link ready/copied.

V7 (2026-12-16): PUBLIC GATEWAY VIA TUNNEL - SAFE + EASY.
Your node is live; this makes the portal able to READ it.
KillahAudioTools.hub (Unstoppable) cannot host an HTTPS API;
8ie8ieengine.xyz subdomain comes later when account recovered.
Until then: free Cloudflare quick tunnel, no account, no spend.

ONE CLICK:
  7-START-GATEWAY-TUNNEL.bat
  - Starts the gateway for you if needed (tunnel mode).
  - First run downloads cloudflared 2026.12.0 from official
    Cloudflare GitHub (about 55 MB, one time) and VERIFIES its
    SHA-256 before running it. Mismatch = refused, nothing runs.
  - Prints your public https://....trycloudflare.com URL BIG.
  - Public link ready - copied for you.
  - LEAVE THE WINDOW OPEN. Closing it = gateway offline
    (your node/chain are unaffected).
  - Quick-tunnel URL CHANGES every restart; the app copies the
    new one when it is ready. Named tunnel comes later.

SAFETY - WHAT THE TUNNEL EXPOSES:
  ONLY http://127.0.0.1:18787, the gateway:
  GET /health /status /api/mempool /block /tx /address.
  No signing, no broadcast, no wallet/admin methods, no RPC
  passthrough (RPC method allowlist is read-only in code).
  Rate limit 120/min per visitor IP, CORS only for
  rtbnxh.github.io + 8ie8ieengine.xyz.
  NEVER exposed: RPC 19332, faucet 18781. FAUCET STAYS LOCAL
  until you say otherwise - claims are not public yet.
  Testnet coins have NO value. Desktop uptime = gateway uptime.

Old gateway in the way? v8 closes it for you automatically.
Just run 7 - no window hunting. Node/mining never touched.
Prereqs: seed running (1-START). Node.js runtime is bundled in runtime\ - nothing to install.

PORTAL WIRING: set KAT_GATEWAY in portal
build to the tunnel URL (HTTPS required by portal code).
Portal reads /health + /api/mempool; label flips from regtest
proof to live ONLY on real data from your node, genesis
identity check still gates any VERIFIED claim.

V6 FIX (2026-12-16): 3-MINE faucet-address/height steps work from
folders with spaces. for /f spawns cmd /c, which strips the first
and last quote of the command, breaking quoted paths with spaces;
both for /f commands are now double-wrapped in quotes. Bats only -
node stays running, no need to restart it. Unzip v6 anywhere and
run 3-MINE-AND-FUND-FAUCET.bat from v6.

V5 FIX (2026-12-16): THE SEED NOW ACTUALLY STARTS. Root cause of
v1-v4 silent failure: kat.conf put bind/port/rpcbind/rpcport/wallet
in the main section; with chain=test the daemon rejects network
options outside a [test] section and exits before opening
debug.log. kat.conf now has a proper [test] section (verified:
node starts, chain "test", RPC 19332 answers, debug.log written).
1-START-SEED also launches katd in its own visible window that
stays open on error (cmd /k, -printtoconsole) and waits up to 45s
for RPC, printing SUCCESS + height or FAILED + where to look.
IMPORTANT: if you double-clicked katd.exe directly earlier, that
window (default datadir, RPC 29332) must be CLOSED first - v5
detects it and refuses to start a second katd. Same datadir
(%USERPROFILE%\.kat-testnet); no chain/wallet loss.


V3 FIX (2026-12-16 audit): steps 4-5 only. Faucet now expands
%USERPROFILE% before resolving the datadir (v2 nested it under the
faucet folder, so cookie auth could never work), and faucet+gateway
read the cookie from testnet3\.cookie (chain=test subdir), not
testnet\.cookie. Steps 1-3 unchanged from v2: if your v2 node is
already running/mining, DO NOT stop it for v3 - unzip v3 in a
separate folder and run 4/5 from there; the datadir
(%USERPROFILE%\.kat-testnet) is the same, chain+wallets carry over.


V4 NOTE (2026-12-16): all .bat paths quoted - package now works
from folders with spaces in the name. Same datadir/chain/wallets;
no need to stop a running node, just run the bats from v4.
