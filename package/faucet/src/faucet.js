// Faucet service logic: validate → check limits → dispense via the node's
// own wallet → append to the claim log. Fail-closed everywhere: any limit
// hit, an empty faucet, or an RPC failure returns a clear refusal, never a
// partial send and never a silent failure.
// The dispense path takes the chain/RPC as config (config.json) — no
// hardcoded regtest assumptions — so the same code points at the public
// testnet when it launches.
import { readFileSync, appendFileSync, existsSync } from 'node:fs';
import { randomUUID } from 'node:crypto';
import { join, dirname, isAbsolute } from 'node:path';
import { fileURLToPath } from 'node:url';
import { rpcCall } from './rpc.js';
import { decodeAddress, scriptPubKeyHex } from './bech32.js';
import { checkClaim, summarizeToday } from './limits.js';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');

export function loadConfig(path = join(ROOT, 'config.json')) {
  const cfg = JSON.parse(readFileSync(path, 'utf8'));
  // Expand %USERPROFILE%-style env vars BEFORE deciding absoluteness:
  // "%USERPROFILE%\.kat-testnet" is absolute on Windows once expanded,
  // and joining it under ROOT first produced a bogus nested path
  // (v2 bug, caught 2026-12-16 audit — faucet auth could never find
  // the node cookie).
  // v36: KAT_DATADIR (set by the app/backend and advanced faucet
  // launcher from the one chain-folder resolver) overrides the
  // config.json default, so the faucet finds the node cookie when
  // the chain lives on an extra drive. Unset/empty = config default,
  // exactly as v35.
  const envDatadir = (process.env.KAT_DATADIR || '').trim().replace(/^"(.*)"$/, '$1');
  const expanded = (envDatadir || cfg.node.datadir)
    .replace(/%([^%]+)%/g, (_, name) => process.env[name] || process.env.HOME || '')
    .replace(/\\/g, '/'); // forward slashes work on Windows too
  cfg.node.datadir = isAbsolute(expanded) || /^[A-Za-z]:[\\/]/.test(expanded)
    ? expanded
    : join(ROOT, expanded);
  cfg.claimLogPath = join(ROOT, cfg.claimLog);
  return cfg;
}

export function readClaims(cfg) {
  if (!existsSync(cfg.claimLogPath)) return [];
  const lines = readFileSync(cfg.claimLogPath, 'utf8').split('\n').filter(Boolean);
  return lines.map((l) => JSON.parse(l));
}

function appendClaim(cfg, claim) {
  appendFileSync(cfg.claimLogPath, JSON.stringify(claim) + '\n');
}

export async function getFaucetBalance(cfg) {
  return rpcCall({ host: cfg.node.host, rpcPort: cfg.node.rpcPort, datadir: cfg.node.datadir, wallet: cfg.node.walletName, method: 'getbalance' });
}

export function acceptedPrefixes(cfg) {
  return cfg.addressPrefixes ?? [cfg.addressPrefix];
}

export async function getStatus(cfg) {
  const balance = await getFaucetBalance(cfg);
  // Preflight split: spendable (trusted) vs immature coinbase, so step 4
  // can be proven before height 101. getbalances is read-only. If an old
  // node lacks it, fall back to getbalance with immature unknown (null)
  // instead of failing the whole status.
  let spendableBalanceKat = balance;
  let immatureBalanceKat = null;
  let untrustedPendingBalanceKat = null;
  try {
    const balances = await rpcCall({ host: cfg.node.host, rpcPort: cfg.node.rpcPort, datadir: cfg.node.datadir, wallet: cfg.node.walletName, method: 'getbalances' });
    const mine = balances?.mine ?? {};
    if (typeof mine.trusted === 'number') spendableBalanceKat = mine.trusted;
    if (typeof mine.immature === 'number') immatureBalanceKat = mine.immature;
    if (typeof mine.untrusted_pending === 'number') untrustedPendingBalanceKat = mine.untrusted_pending;
  } catch { /* keep getbalance fallback above */ }
  const height = await rpcCall({ host: cfg.node.host, rpcPort: cfg.node.rpcPort, datadir: cfg.node.datadir, method: 'getblockcount' });
  const claims = readClaims(cfg);
  const now = Date.now();
  return {
    network: cfg.network,
    dripAmountKat: cfg.dripAmountKat,
    cooldownHours: cfg.cooldownHours,
    maxClaimsPerIpPerDay: cfg.maxClaimsPerIpPerDay,
    dailyPoolCapKat: cfg.dailyPoolCapKat,
    faucetBalanceKat: balance,
    spendableBalanceKat,
    immatureBalanceKat,
    untrustedPendingBalanceKat,
    maturityNote: 'Immature mined coins mature at 100 confirmations — height 101 goal. Spendable is what the faucet can pay now; do not claim until spendable covers the drip.',
    height,
    addressPrefixes: acceptedPrefixes(cfg),
    label: `${cfg.network} — public claim via gateway, not mainnet, no real funds`,
    ...summarizeToday(claims, now, cfg.dailyPoolCapKat),
    limitsNote: 'Approved 2026-12-16: drip/cooldown/IP+daily caps enforced server-side, tkat1 only',
  };
}

// Gateway-lite read: confirmed balance/UTXOs for any bcrt1/tkat1 address via
// scantxoutset on the raw scriptPubKey — no watch-only import, no keys.
// Confirmed UTXOs only (mempool not counted); labelled local/regtest.
export async function getAddressBalance(cfg, address) {
  const decoded = decodeAddress(address, acceptedPrefixes(cfg));
  if (!decoded) return { ok: false, reason: 'bad-address', detail: `not a valid address (expected ${acceptedPrefixes(cfg).map((h) => h + '1…').join(' or ')})` };
  const scan = await rpcCall({ host: cfg.node.host, rpcPort: cfg.node.rpcPort, datadir: cfg.node.datadir, method: 'scantxoutset', params: ['start', [`raw(${scriptPubKeyHex(decoded)})`]] });
  const height = scan.height;
  const utxos = (scan.unspents ?? []).map((u) => ({
    txid: u.txid, vout: u.vout, amountKat: u.amount, height: u.height,
    confirmations: height - u.height + 1, coinbase: !!u.coinbase,
  }));
  const balanceKat = +utxos.reduce((sum, u) => sum + u.amountKat, 0).toFixed(8);
  return { ok: true, address, hrp: decoded.hrp, network: cfg.network,
    label: `${cfg.network} (local) — confirmed UTXOs only, not mainnet`,
    height, balanceKat, utxoCount: utxos.length, utxos };
}

// Dispense one drip. Returns { ok, txid, amountKat } or { ok:false, reason, detail }.
//
// F-1 fix (Phase 6-8, 2026-12-17): claims are SERIALIZED through a
// single in-flight queue. Before this, N parallel claims all read the
// same claim log, all passed cooldown/IP/daily caps, and all sent
// (reproduced: 7 of 10 parallel claims paid). Now each claim re-reads
// the log only after the previous claim has fully finished, so caps
// see every earlier claim. One process only — the faucet binds
// loopback and runs as a single instance; do not run two faucets
// against one claim log.
let claimQueue = Promise.resolve();
export function claim(cfg, address, ip, now = Date.now()) {
  const run = claimQueue.then(() => claimLocked(cfg, address, ip, now));
  claimQueue = run.then(() => {}, () => {}); // queue survives a failed claim
  return run;
}

async function claimLocked(cfg, address, ip, now) {
  const decoded = decodeAddress(address, acceptedPrefixes(cfg));
  if (!decoded) {
    return { ok: false, reason: 'bad-address', detail: `not a valid address (expected ${acceptedPrefixes(cfg).map((h) => h + '1…').join(' or ')})` };
  }
  const nodeHrp = cfg.nodeAddressPrefix ?? cfg.addressPrefix;
  if (decoded.hrp !== nodeHrp) {
    return { ok: false, reason: 'network-mismatch', detail: `${decoded.hrp}1 address is valid but this faucet is on ${cfg.network} (${nodeHrp}1) — nothing sent` };
  }
  const claims = readClaims(cfg);
  const balance = await getFaucetBalance(cfg);
  const check = checkClaim({
    claims,
    now,
    address,
    ip,
    dripKat: cfg.dripAmountKat,
    cooldownMs: cfg.cooldownHours * 3600 * 1000,
    maxPerIpPerDay: cfg.maxClaimsPerIpPerDay,
    dailyCapKat: cfg.dailyPoolCapKat,
    faucetBalanceKat: balance,
  });
  if (!check.ok) return check;
  // F-1: append a PENDING record BEFORE sending. limits.js counts
  // pending records toward cooldown/IP/daily caps, so a crash after
  // broadcast but before the paid record cannot reset the cooldown
  // or lose the spend. The paid/failed record below carries the same
  // claimId and supersedes the pending one (never double-counted).
  // 'failed' is appended only when the RPC call itself throws
  // (explicit node refusal / unreachable before broadcast); that
  // releases the reservation so a fixed faucet can be retried.
  const claimId = randomUUID();
  appendClaim(cfg, { ts: now, address, ip, amountKat: cfg.dripAmountKat, txid: null, status: 'pending', claimId });
  // The node is the final authority on the address; sendtoaddress rejects
  // anything it cannot pay. The tx is broadcast by the node itself.
  let txid;
  try {
    txid = await rpcCall({ host: cfg.node.host, rpcPort: cfg.node.rpcPort, datadir: cfg.node.datadir, wallet: cfg.node.walletName, method: 'sendtoaddress', params: [address, cfg.dripAmountKat] });
  } catch (err) {
    appendClaim(cfg, { ts: now, address, ip, amountKat: cfg.dripAmountKat, txid: null, status: 'failed', claimId });
    throw err;
  }
  appendClaim(cfg, { ts: now, address, ip, amountKat: cfg.dripAmountKat, txid, status: 'paid', claimId });
  // Regtest ONLY: mine one confirmation block (to the sink wallet) so the
  // drip is confirmed in-wallet immediately. Never on testnet/mainnet —
  // there the network confirms. Guarded by network check, not just config.
  let confirmations = 0;
  if (cfg.autoConfirmRegtest && cfg.network === 'regtest') {
    const sink = await rpcCall({ host: cfg.node.host, rpcPort: cfg.node.rpcPort, datadir: cfg.node.datadir, wallet: cfg.node.sinkWallet ?? 'genesis-sink', method: 'getnewaddress' });
    const tipHash = await rpcCall({ host: cfg.node.host, rpcPort: cfg.node.rpcPort, datadir: cfg.node.datadir, method: 'getbestblockhash' });
    const tip = await rpcCall({ host: cfg.node.host, rpcPort: cfg.node.rpcPort, datadir: cfg.node.datadir, method: 'getblockheader', params: [tipHash] });
    await rpcCall({ host: cfg.node.host, rpcPort: cfg.node.rpcPort, datadir: cfg.node.datadir, method: 'setmocktime', params: [Math.max(tip.time + 150, Math.floor(Date.now() / 1000))] }); // >= real now so wallets born after mocktime-mined blocks credit the drip
    await rpcCall({ host: cfg.node.host, rpcPort: cfg.node.rpcPort, datadir: cfg.node.datadir, method: 'generatetoaddress', params: [1, sink, 100000000] });
    const tx = await rpcCall({ host: cfg.node.host, rpcPort: cfg.node.rpcPort, datadir: cfg.node.datadir, wallet: cfg.node.walletName, method: 'gettransaction', params: [txid] });
    confirmations = tx.confirmations ?? 0;
  }
  const height = await rpcCall({ host: cfg.node.host, rpcPort: cfg.node.rpcPort, datadir: cfg.node.datadir, method: 'getblockcount' });
  return { ok: true, txid, amountKat: cfg.dripAmountKat, height, confirmations, network: cfg.network };
}
