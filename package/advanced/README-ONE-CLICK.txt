KAT TESTNET ADVANCED TOOLS (v24) - FOR ADVANCED USERS
=====================================================
Beginner use: KAT-APP.bat in the package root, one Play/START.
That one button activates node, wallets, miner, faucet, gateway
and public link - a beginner NEVER needs this folder. These
.bat files stay here for advanced users who want one piece at
a time; the same tools are buttons inside the app.
The numbered tools 1-9 live INSIDE the app: Settings tab (big
ready buttons) and Plugins tab, wired to the same backend as
START/STOP - no separate windows, no prompts. The .bat files in
this folder are a fallback only and bypass app status/self-heal.

START-EVERYTHING.bat   Same engine as the app START (dependency
                       order, preflight, plain errors), then a
                       text dashboard with real per-piece states.
STOP-EVERYTHING.bat    Same safe stop as the app STOP.
STATUS-DASHBOARD.bat   Dashboard only, starts nothing.
1-9 in the app         Same numbered actions, in-app buttons.
                       2/9 report only; 6 stops the node only;
                       3 mines to the faucet; 8 uses the
                       address/threads/mode shown in the app.
1-9 numbered .bat      Fallback single-piece tools. Do not run
                       3-MINE/8-MINE while the app miner runs.

Nothing to install: the Node.js runtime is bundled (runtime\).
First tunnel run downloads cloudflared (official, checksum-
verified). Mining rewards go to the faucet wallet by default;
spendable after 100 confirmations (height 101 from genesis).
Public link ready: the app copies it for you when it appears
(it changes on every tunnel restart - free quick tunnel).

SAFETY
- Node RPC: 127.0.0.1:19332 only. Never forwarded/tunneled.
- Faucet: 127.0.0.1:18781+ only. Public claim via gateway only.
- Tunnel exposes ONLY the gateway. No RPC/wallet access.
- P2P 19333 is the only public port. Forward only that.
- Unknown programs holding a port are never killed.
- Chain + wallets: %USERPROFILE%\.kat-testnet by default, reused,
  never wiped. v36: if you moved the chain to an extra drive
  (Settings > Move chain to extra drive...), the pointer file
  %USERPROFILE%\.kat-testnet-location.txt names the real folder
  and every tool here follows it. See README-FIRST.txt.
- Testnet coins have NO value. Mainnet is NOT live.
Logs: logs\ folder - the named log's last lines say what happened.
