KAT MINING TOOLS (v9, 2026-12-16)
=================================

WHAT THIS IS
------------
8-MINE-KAT.bat launches miner\kat-miner.exe, a real standalone
RandomX CPU miner built for KAT. It asks your node for a block
template (getblocktemplate), builds the coinbase paying the
address you pick, searches for proof-of-work across the threads
you pick, and submits found blocks to your node (submitblock).
Your node validates them like any peer block. No simulation.

This replaces 3-MINE-AND-FUND-FAUCET.bat (which used the node's
single-threaded generatetoaddress). Do NOT run both at once -
they compete for the same blocks and split your CPU. To fund
the faucet, run 8 and pick destination 1 (Faucet wallet).

START / STOP
------------
1. Seed node running first (1-START-SEED.bat, SUCCESS line).
2. Double-click 8-MINE-KAT.bat.
3. Threads: Enter accepts the recommendation (your cores - 1).
4. Destination: 1 faucet / 2 miner wallet / 3 paste tkat1.
5. Mode: 1 LIGHT first (256 MB). Try 2 FULL later (2.1 GB).
6. Press a key to start. LEAVE seed + miner windows open.
Stop: Ctrl+C in the miner window. Mining stops, node keeps
running, chain/peers/gateway unaffected. Restart 8 anytime -
it resumes from the current height automatically.

WHAT YOU WILL SEE
-----------------
  Mining height 7 | bits ... | ~N hashes/block expected
  height 7 | 123.4 H/s | ... hashes | blocks found 0 | uptime
  *** BLOCK FOUND + ACCEPTED at height 7 - 12.375 KAT ... ***
H/s is your real RandomX hashrate. "Hashes/block expected" is
the average work the current difficulty demands; any single
block can take seconds or many minutes - that variance is
normal proof-of-work, not a hang.

THREADS, HEAT, RAM
------------------
- Default = cores - 1, leaving Windows + node responsive.
- Every thread is a CPU core at 100%: fans will spin up and
  the PC will get warm. That is mining. If it is too loud/hot,
  Ctrl+C and restart with fewer threads.
- LIGHT mode: 256 MB RAM total (shared cache), slower.
- FULL mode: about 2.1 GB RAM (RandomX dataset), much faster
  per thread. First start spends about a minute building the
  dataset. If RAM is tight it falls back to LIGHT and says so.
- Measured on A.I.M.'s test VM (slow shared CPU): LIGHT about
  14 H/s per thread. A real desktop CPU should do better per
  core, and FULL mode is several times LIGHT. Your window
  prints YOUR number - trust that, not this page.

DIFFICULTY (DigiShield)
----------------------
KAT retargets difficulty every block toward 2.5-minute block
spacing. Early testnet blocks at the difficulty floor are
fast; as you mine, difficulty rises toward the spacing target,
so 101 blocks is hours, not minutes. If miners leave,
difficulty eases back down. More miners = blocks stay near
2.5 minutes but each miner wins a smaller share.

REWARDS + MATURITY
------------------
- 12.375 KAT per block, paid to the address you picked.
- Coinbase matures after 100 confirmations: until then it
  shows as "immature" and cannot be spent (faucet included).
  That is why the faucet goal is height 101+.
- Check anytime: 9-CHECK-EARNINGS.bat (faucet + miner wallet
  balances, immature vs spendable).
- Testnet coins have NO value. This is for building/testing.

SAFETY
------
- Miner talks only to your node on 127.0.0.1:19332 (cookie
  auth from your datadir). It never sees wallet keys, never
  moves coins, never stops the node, opens no ports.
- Pasted addresses must start with tkat1 and are validated
  by the node itself before mining starts.
- Source is in miner\src\kat-miner.cpp; build steps in
  miner\BUILD-MINER.txt. SHA256SUMS.txt covers the exe.

XMRIG / OTHER MINERS?
---------------------
XMRig cannot mine KAT as-is: it speaks Monero's blob/stratum
format, KAT headers are 80-byte Bitcoin-style headers with a
KAT seed-epoch rule. kat-miner is the KAT-native tool. A
stratum pool server is roadmap, not built - solo mining to
your own node is the real path today.
