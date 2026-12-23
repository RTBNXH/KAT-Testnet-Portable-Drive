# LOCKED WORKING VERSION — KAT TESTNET APP v41 (2026-12-23)

DeWayn confirmed on his desktop 2026-12-23 ~12:12 EST: "Perfect. It works. It runs."
Working on external/extra drive (D:), app unzipped onto D:, one START on main screen
(no Advanced / no Start Everything needed).

- File: KAT-TESTNET-APP-v41.zip (40,821,594 B)
- SHA-256: 419f4494a760167ed9bffea5114b7660c112f963bd88307069d37cfe62536143
- Report: KAT-TESTNET-APP-v41-REPORT.md (in this folder)

## What made v41 work (never regress these)
1. txindex auto-repair: classifier matches "txindex: best block of the index not
   found. Please rebuild the index" FIRST; renames testnet3/indexes/txindex to
   txindex.broken-<datetime> (never deleted; blocks/chainstate/wallets untouched),
   restarts katd, rebuilds with visible progress, 15-min wait, one repair per kind.
2. Cookie probe waits for testnet3/.cookie before kat-cli; cookie-missing is
   "waiting (normal)", never shown as the error. Explicit -chain=test -datadir
   -conf on katd + every kat-cli site.
3. Beginner move prompt: first START with app drive != chain drive (wallets exist)
   asks one plain question — "Move chain to this drive (recommended)" / "Keep
   chain here". Copy beside app with progress, verify count+bytes+wallets, old
   folder kept as backup, app restarts itself and starts everything. Fresh
   install: no prompt, chain beside app automatically (portable USB/thumb/any drive).
4. 5-minute node wait, RPC state up/warmup/down distinguished, visible progress;
   slow katd never killed for loading; retries adopt still-loading node.
5. Plain reason in status itself; katd error lines shown in app, no log digging.
   Unblocks exe/dll/bat/ps1. Stale lock/cancel.flag auto-repair, unknown port
   holders named never killed. Miner last/low, loopback RPC/faucet.
6. Chain adoption: empty beside/pointer folder never beats existing chain with
   blocks/wallets; unplugged pointer fail-closed, never silent fresh chain.

## Rules
- v41 is the reference. Any v42+ must keep 1-6 and be diffed against this zip.
- Never re-send v34/v36/v37/v38/v39/v40 as current.
- Generic for anybody: no DeWayn personal info in package; Move-chain is a
  Settings/first-START feature for any user/drive.
- His desktop run is proof; harness passes alone do not outrank it.
