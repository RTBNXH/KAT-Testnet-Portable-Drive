# KAT TESTNET — Portable Drive Edition (v46 current; v41 LOCKED reference)

> **Status — 2026-12-29:** KAT testnet is live; check current height/peers at https://gateway.8ie8ieengine.xyz/api/status and explore at https://8ie8ieengine.xyz. Testnet KAT has no value. KAT mainnet is NOT live and remains NO-GO until independent review. CPU-only RandomX; AuxPoW inert; 12.375 KAT/block; 150-second target. Build functional technology that lasts.


**Run your own KAT testnet full node from an external hard drive, thumb drive,
flash drive, or USB drive.** It also works straight from a regular desktop —
the drive is the point, not a requirement.

By DeWayn, **Pioneer & Creator**, RTBNXH (Recording Tools By NextHustle).
Next Hustle since 1997.

> **TESTNET ONLY.** KAT testnet coins have no value. **Mainnet is NO-GO** —
> not launched, not live. Nothing here is a listing, a price, or a promise.

## Portable Drive vs. regular desktop — what's the difference?

| | Regular desktop install | **Portable Drive Edition (this repo)** |
|---|---|---|
| Where the app lives | Installed/copied on the PC's main drive | Unzipped **on the drive itself** (external HDD, thumb, flash, USB) |
| Where the chain lives | Usually `%USERPROFILE%\.kat-testnet` on C: | **Beside the app, on that same drive** — chain, wallets, and indexes travel with it |
| Moving to another PC | Reinstall, re-sync, move wallets by hand | Plug the drive in, open the folder, press START |
| Drive letter changes | Paths break | Resolver finds the chain on any drive letter; pointer heals itself |
| Existing chain on C: | Stays on C: | First START asks one plain question: **“Move chain to this drive (recommended)”** — copies it over with progress + verification, old folder kept untouched as backup |
| Fresh install | Chain in user profile | No prompt — chain is created beside the app on that drive automatically |

Same engine either way (v46 current; v41 is the locked working reference). This repo exists so people can see the
difference at a glance: **this is the one you put on a drive and carry.**

## Beginner instructions (that's all of them)

1. Download the app zip and verify its SHA-256 below before running
   anything. **v46** (`KAT-TESTNET-APP-v46.zip`, 41,068,417 bytes, SHA-256 `6d5d9966da9c9b0cd379e8ec809efe52d87cf8dea887f03d425680a6b884ea83`) is the current build — miner fixed-genesis seed + katd/kat-cli Windows rebuild, v45 domain-site parser kept. Its GitHub Release asset upload is pending; until attached, use the download link from Ivan/SideKick and verify SHA-256. The locked **v41** zip remains in the
   [v41-testnet Release](https://github.com/RTBNXH/KAT-Testnet-Portable-Drive/releases/tag/v41-testnet).
   A copy whose hash doesn't match is not the build named — don't run it.
2. **Unzip it onto your drive** — external hard drive, thumb drive, flash
   drive, USB, or your desktop. New folder on that drive.
3. Open the folder and double-click **`KAT-APP.bat`**.
4. Press **START** on the main screen. No Advanced menu, no Start Everything,
   no log digging.
5. If it asks, tap **“Move chain to this drive (recommended)”**. Watch the
   progress bar — it verifies the copy, keeps your old folder as backup, then
   restarts itself and starts everything.
6. Leave it through the “Node loading…” progress. External/USB drives can
   take a few minutes on first START. When it shows height + peers, you're a
   full node.
7. Before unplugging: press **STOP** and wait for “Stopped”.

Drive size: a 10 GB flash drive holds it today; 60–100 GB is comfortable
long-term; a 500 GB–1 TB external drive is plenty. The chain grows over time.

## Locked version

v41 is the **locked working reference**, confirmed running on DeWayn's own
desktop/external drive on 2026-12-23 (“Perfect. It works. It runs.”).
Do not re-send v34–v40 as current. Any future version must keep the
never-regress list in [LOCKED.md](LOCKED.md) and be diffed against this zip.

- File: `KAT-TESTNET-APP-v41.zip` (40,821,594 bytes)
- SHA-256: `419f4494a760167ed9bffea5114b7660c112f963bd88307069d37cfe62536143`

Verify before running (PowerShell):

```powershell
Get-FileHash .\KAT-TESTNET-APP-v41.zip -Algorithm SHA256
```

## What's in this repo

- `package/` — the v46 source/scripts/docs exactly as shipped in the v46 zip (app,
  launcher, gateway, faucet, miner source, advanced bats, configs).
  Binaries (`katd.exe`, `kat-cli.exe`, `kat-miner.exe`, `node.exe`) are
  **not** committed here; they ship inside the zip (v41 attached to the
  [v41-testnet Release](https://github.com/RTBNXH/KAT-Testnet-Portable-Drive/releases/tag/v41-testnet),
  whose hash is above; v46 zip hash above, GitHub Release asset pending). `package/SHA256SUMS.txt` covers the files inside the v46 zip (50/50 verified 2026-12-29).
- **Assets tab (source, unreleased):** receive/watch cards for KAT
  (full KAT + Katoshi; 1 KAT = 100,000,000 Katoshi), KATRUNES
  (singular KatRune; display rename only — `/runes` stays canonical,
  `/katrunes` is an alias, JSON/protocol unchanged), Katordinals,
  KATLAS, characters, and domains (.kat indexed; .kom/.rom/.8ie
  labelled pending), plus a protected-UTXO warning. The send asset
  selector (KAT / KatRunes / Katordinals / KATLAS / character /
  Rare KATs (rare Katoshi, unit Katoshi) /
  domain) is **fail-closed**: Portable PSBT signing is unproven, so
  review blocks with a plain label and nothing is signed/broadcast.
  Rare Satoshis display as **Rare KATs** (unit **Katoshi**);
  display only, existing API routes/field names and aliases kept.
  Text/UI/scripts only — no binaries changed, v41 untouched.
  `package/SHA256SUMS.txt` must be regenerated when the next zip is
  built (it still describes the shipped v46 zip); do not hand-edit
  hashes to match unreleased source.
- `LOCKED.md` — what made v41 work and must never regress (txindex
  auto-repair, testnet3 cookie probe, beginner Move-chain prompt, 5-minute
  visible node wait, plain on-screen errors, fail-closed unplugged drive).
- `SHA256.txt` — the locked zip hash.
- `docs/KAT-TESTNET-APP-v41-REPORT.md` — the v41 build/audit report.
- `docs/RELEASE-NOTES-v46.txt` / `docs/RELEASE-NOTES-v45.txt` / `docs/RELEASE-NOTES-v44.txt` — what changed since v41.

## Safety notes

- Testnet only (`chain=test`, `tkat1` addresses). RPC and faucet stay on
  loopback; unknown programs holding ports are named, never killed.
- If the drive is unplugged or the chain folder is missing, the app stops
  with a plain message — it never silently starts a fresh empty chain.
- Miner starts last, at low threads. Your PC stays usable.
- Never share your seed/recovery words or wallet password with anyone,
  including us. Nobody from RTBNXH will ever ask for them.

## Ecosystem

- Portal: https://8ie8ieengine.xyz (8IE8IE Engine, KAT Five Guardians)
- Chain: https://github.com/RTBNXH/Killah-Audio-Tools
- Portal repo: https://github.com/RTBNXH/KAT-Five-Guardians
- Wallet: https://github.com/RTBNXH/KATORDINALS-WALLET

K.A.T. = Killah Audio Tools. Build functional technology that lasts.
