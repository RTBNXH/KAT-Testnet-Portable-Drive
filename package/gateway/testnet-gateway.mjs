#!/usr/bin/env node
/* KAT read-only testnet gateway / indexer — LOCAL PROOF ONLY.
 *
 * Honest label: this serves whatever chain the local katd reports
 * (regtest in the proof run). It is NOT a public testnet gateway:
 * public deployment still needs a host, TLS termination, auth /
 * abuse controls beyond loopback, a persistent indexer, and the
 * outside audit. Nothing here signs or holds keys. The ONE write
 * is POST /api/tx/broadcast (FORGE testnet signing, authorized
 * 2026-12-17): it relays an already wallet-signed raw tx to the
 * node, and ONLY when the node reports chain=test — a mainnet or
 * regtest node refuses, so this can never broadcast real funds.
 *
 * Security posture (fail-closed):
 *  - binds 127.0.0.1 only (hardcoded, not configurable);
 *  - GET for reads; the only POSTs are the faucet claim proxy and
 *    /api/tx/broadcast, both exact-Origin gated with preflight.
 *    Every other method/route combination is refused (405);
 *  - exact Origin allowlist. A present-but-unlisted Origin is
 *    refused (403) and never receives CORS headers. No Origin
 *    (curl / health checks) is allowed because loopback bind is
 *    the boundary — Origin is a browser gate, not authentication;
 *  - per-IP token-bucket rate limit (429 + Retry-After +
 *    retryAfterMs; edge throttle, never a node rejection);
 *  - RPC target must be loopback http; RPC method allowlist is
 *    read-only; cookie/env credentials are used for the RPC call
 *    only, never returned, never logged;
 *  - RPC/indexer failure => generic 502, no upstream detail leak;
 *  - unknown route 404, malformed params 400, oversized URL 414.
 *
 * Indexer: in-memory block scan from genesis to tip, polling RPC.
 * UTXO set + tx index + per-address balance are derived locally.
 * A reorg/shrink rolls back incrementally to the fork point via
 * a per-height undo journal (binary-search fork probe, tip
 * re-probe before "synced", bounded retries, REORG_DURING_SCAN
 * label); full genesis rebuild only if undo state is absent.
 * Scan is capped (KAT_GATEWAY_MAX_BLOCKS,
 * default 20000); past the cap the gateway reports indexerState
 * "too_large" and refuses data endpoints rather than lying.
 *
 * Config (env):
 *  KAT_GATEWAY_PORT          default 19887 (18787 was held by an
 *                            unknown program on the desktop;
 *                            if busy, tries next ports up to +9
 *                            and prints the chosen port - it
 *                            never kills the holder)
 *  KAT_RPC_URL               default http://127.0.0.1:18443
 *  KAT_RPC_COOKIE_FILE       path to katd .cookie (preferred), or
 *  KAT_RPC_USER + KAT_RPC_PASSWORD
 *  KAT_GATEWAY_ORIGINS       comma list of EXACT origins replacing
 *                            the defaults below
 *  KAT_GATEWAY_ALLOW_LOCAL_ORIGIN=1
 *                            also allow http://127.0.0.1:<port>
 *                            (any port) for local portal dev
 *  KAT_GATEWAY_RATE_LIMIT    requests/min/IP, default 120
 *  KAT_GATEWAY_POLL_MS       indexer poll, default 2000
 *  KAT_GATEWAY_MAX_BLOCKS    scan cap, default 20000
 *  KAT_RUNE_INDEX_PATH       rune journal JSONL (default
 *                            ./rune-index.jsonl beside gateway;
 *                            'off' = in-memory only)
 *  KAT_TX_BROADCAST_PUBLIC=0 kill switch for /api/tx/broadcast
 *                            (default on, testnet chain only)
 *  KAT_TX_BROADCAST_RATE     broadcasts/min/IP, default 5
 *  KAT_MARKETS_PUBLIC=0      kill switch for /markets/* (src/markets.js)
 *  KAT_MARKETS_FEE_RECIPIENT 1.5% buyer-side fee tkat1p (operator default)
 *  KAT_MARKETS_STORE_PATH    listings/trades JSON store ('off' = memory)
 *  KAT_MARKETS_WRITE_RATE    list+cancel/min/IP, default 10
 *
 * Endpoints (all GET, JSON):
 *  /health            liveness + indexer height + rpc reachability
 *  /status            chain, height, best hash, peers, mempool,
 *                     indexer state, honest environment label
 *  /block/<height|hash>  detail: confirmations, miner, fees,
 *                     subsidy, prev/next, tx summaries[]
 *  /blocks?limit=N    latest blocks (max 50)
 *  /txs?limit=N       latest confirmed txs (max 50)
 *  /search/<q>        height | txid | block hash | address |
 *                     inscription id | name.kat
 *                     -> {kind, ...detail}
 *  /api/mempool       fee-band buckets + projected blocks +
 *                     unconfirmed tx list (mempool cubes)
 *  /tx/<txid>         confirmed (indexer: inputs w/ prevout
 *                     address+value, fee, fee rate, size/vsize)
 *                     or mempool (RPC + getmempoolentry fee,
 *                     confirmations 0) — confirmation polling
 *  /address/<address> balance (sat + KAT), UTXOs (keyset
 *                     pagination: ?utxo_limit=1..500&
 *                     utxo_cursor=<utxosNextCursor>; default
 *                     first 100, utxosTruncated=more remain),
 *                     inscriptions,
 *                     runeBalances, etchedRunes (runes etched by
 *                     this address, incl. premine-0), activity[]
 *                     typed coinbase|etch|mint|inscribe|transfer|
 *                     burn|faucet (faucet only when the sender is
 *                     the configured KAT_FAUCET_ADDRESS; a bare
 *                     10 KAT receive is possibleFaucetClaim only)
 *  /address/<address>/inscriptions  owned inscriptions
 *  /domains?limit=N   canonical .kat domains, latest claim
 *                     first (cap 100) — inscription registry
 *                     (src/kat-domains.js): first valid claim
 *                     wins, duplicates non-canonical
 *  /domain/<name.kat> resolve {available, owner, inscriptionId,
 *                     number, height, records, duplicates, ...};
 *                     reserved = available:false, invalid = 400;
 *                     burned/lost/unbound canonical = owner null,
 *                     records {}, never re-claimable
 *  /address/<address>/domains  canonical .kat domains currently
 *                     owned by the address (cap 100)
 *  /runes             all etched KatRunes (KATRUNES display;
 *                     /katrunes alias, same handler/JSON),
 *                     latest first (etch
 *                     height desc, then rune number desc); each
 *                     rune carries number + lastActivityHeight
 *  /rune/<id-or-name> one rune, e.g. /rune/101:1 or /rune/KILLAH
 *  /address/<address>/runes  rune balances + outpoints + etchedRunes
 *  /inscriptions      all indexed inscriptions, latest first (cap 100)
 *  Inscription views (list, single, per-address, and the
 *  inscriptionNumber/inscriptionNumbers on activity entries)
 *  carry number + inscriptionNumber (same value): sequential
 *  from 0 in chain order (height, tx order, envelope index),
 *  reassigned from 0 on a reset/reorg rebuild.
 *  /inscription/<txid>i<n>  metadata + contentBase64
 *  /inscription/<txid>i<n>/content  raw inscribed bytes
 *  /content/<id>  raw bytes, inscribed content-type preserved
 *                 (incl. safe params e.g. charset), CSP sandbox
 *  /preview/<id>  sandboxed HTML preview by content-type
 *  /r/inscription/<id>  JSON metadata (recursive-endpoint shape)
 * Rune views (/runes, /rune/<id>, etchedRunes, runeBalances)
 * carry logo + logoInscriptionId: an inscription in the etching
 * tx, or a later etcher-created declaration inscription
 * {kind:"rune-logo",rune:<name|spaced|id>,logoText} (text),
 * {kind:"rune-logo",rune:...,inscriptionId:<id>} (file), or a
 * file inscription whose metadata field (tag 5) is that JSON.
 * Third-party declarations never link (creator must be etcher);
 * no logo on chain = logo:null, never invented. Rune outpoints
 * carry valueSat/height/confirmations/protected for send coin
 * selection (protected = never spend as plain KAT).
 *  POST /api/tx/broadcast {txHex} -> {ok,txid,network:'testnet'}
 *                     exact https portal Origin required, JSON
 *                     only, chain=test verified before relay
 *  GET  /markets/listings, GET /markets/trades (read Origin gate)
 *  POST /markets/list {sellerAddress, assetType, assetId,
 *       runeAmount?, priceSat, expiresAt, psbtBase64,
 *       sellerSigHex?} — wallet dummy-template PSBT (asset
 *       input 1 signed 0x83 over price output 1, fee output 2
 *       exact ceil(1.5%)); legacy 1-input form also accepted.
 *       Listing stores sellerSigHex + psbtModel server-side
 *       only: listing views never carry the bearer sig/PSBT
 *       (any status); sellerSigPresent is the only flag.
 *  POST /markets/reveal {listingId, buyerAddress} — reveals
 *       sellerSigHex/psbtBase64 only while active+unexpired+
 *       UTXO unspent (exact-Origin + write rate limit).
 *       Cancelled/expired/sold reveal nothing; cancel purges
 *       the stored sig and is off-chain delist only (a sig
 *       already revealed stays fillable until UTXO moves).
 *  POST /markets/cancel {listingId, sellerAddress, message,
 *       nonce, expiresAt, signatureHex} wallet canonical
 *       BIP340 proof (legacy issuedAt form also accepted)
 *                     markets writes: exact-Origin like broadcast,
 *                     chain=test + indexer synced, rate-limited;
 *                     sale detection via indexer (src/markets.js)
 */
import { createServer } from 'node:http';
import { readFileSync, appendFileSync, writeFileSync, existsSync } from 'node:fs';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createHash } from 'node:crypto';
import { RuneIndexer } from './rune-indexer.js';
import { createMarkets, MARKETS_FEE_RECIPIENT_DEFAULT }
  from './markets.js';
import { buildKatDomainRegistry, listKatDomains as listKatDomainViews,
  resolveKatDomain as resolveKatDomainView,
  addressKatDomains as addressKatDomainViews,
  normalizeKatDomainLookup } from './kat-domains.js';
export { RuneIndexer };

export const DEFAULT_ORIGINS = [
  'https://rtbnxh.github.io',
  'https://8ie8ieengine.xyz',
  'https://www.8ie8ieengine.xyz',
  // Interim while the custom-domain HTTPS cert provisions: the
  // portal may be served over http, and its exact Origin must be
  // allowlisted or every browser fetch is CORS-blocked (gateway
  // unreachable). Read-only GET gateway only; exact origins,
  // never wildcards. Drop the http entries once HTTPS is enforced.
  'http://8ie8ieengine.xyz',
  'http://www.8ie8ieengine.xyz',
];
const LOCAL_ORIGIN_RE = /^http:\/\/127\.0\.0\.1:\d{1,5}$/;
// Wallet shells (extension/desktop/Android) may READ portfolio
// data and relay an already wallet-signed tx (broadcast). They
// may never claim the faucet. Mirrors the desktop app gateway.
const EXTENSION_ORIGIN_RE =
  /^(?:chrome-extension|moz-extension|safari-web-extension):\/\/[a-z0-9][a-z0-9-]{2,127}$/;
export function isExtensionOrigin(origin) {
  return typeof origin === 'string' && EXTENSION_ORIGIN_RE.test(origin);
}
export const WALLET_APP_ORIGINS = new Set([
  'tauri://localhost', 'http://tauri.localhost',
  'https://tauri.localhost', 'https://localhost', 'http://localhost',
]);
export function isWalletAppOrigin(origin) {
  return typeof origin === 'string' && WALLET_APP_ORIGINS.has(origin);
}
const LOOPBACK_HOSTS = new Set(['127.0.0.1', 'localhost', '::1', '[::1]']);
const RPC_READ_METHODS = new Set([
  'getblockchaininfo', 'getblockcount', 'getbestblockhash',
  'getblockhash', 'getblock', 'getrawtransaction',
  'getmempoolinfo', 'getrawmempool', 'getmempoolentry',
  'getnetworkinfo', 'estimatesmartfee',
]);
// The single write method, reachable only from the broadcast route
// after its Origin/chain/rate gates. Never exposed as raw RPC.
const RPC_WRITE_METHODS = new Set(['sendrawtransaction']);
const COINBASE_MATURITY = 100;
const UTXO_LIST_CAP = 100;
const UTXO_PAGE_MAX = 500;

// Keyset cursor over the deterministic UTXO order
// (height, txid, vout). Opaque to clients: base64url of
// "height:txid:vout". Strictly validated; anything else is a
// 400, never a silent restart from page 1 (fail-closed: a
// wallet sweeping on a truncated/garbled page could miss or
// double-count UTXOs).
export function encodeUtxoCursor(u) {
  return Buffer.from(u.height + ':' + u.txid + ':' + u.vout, 'utf8')
    .toString('base64url');
}
export function decodeUtxoCursor(raw) {
  if (typeof raw !== 'string' || raw.length < 8 || raw.length > 160
      || !/^[A-Za-z0-9_-]+$/.test(raw)) return null;
  let text;
  try { text = Buffer.from(raw, 'base64url').toString('utf8'); }
  catch { return null; }
  const m = /^(\d{1,10}):([0-9a-f]{64}):(\d{1,7})$/.exec(text);
  if (!m) return null;
  return { height: Number(m[1]), txid: m[2], vout: Number(m[3]) };
}
const utxoKeyCmp = (a, b) => a.height - b.height
  || (a.txid < b.txid ? -1 : a.txid > b.txid ? 1 : 0)
  || a.vout - b.vout;

// Token-bucket rate limiter (replaces fixed windows 2026-12-23):
// sustained rate = limitPerMin, burst = full bucket, smooth
// refill so one client cannot double-burst across a window
// boundary and starve others sharing the gateway. check()
// returns exact retryAfterMs so 429s can carry Retry-After and
// clients back off instead of hammering. Per-key (per-IP)
// buckets: fairness is per client, limits unchanged.
export function createRateLimiter(limitPerMin, nowFn = Date.now) {
  const limit = Math.max(1, Number(limitPerMin) || 1);
  const refillPerMs = limit / 60000;
  const buckets = new Map();
  return {
    limit,
    check(key) {
      const now = nowFn();
      if (buckets.size > 10000) {
        for (const [k, b] of buckets) {
          if (now - b.last >= 60000) buckets.delete(k);
        }
      }
      let b = buckets.get(key);
      if (!b) { b = { tokens: limit, last: now }; buckets.set(key, b); }
      b.tokens = Math.min(limit, b.tokens + (now - b.last) * refillPerMs);
      b.last = now;
      if (b.tokens >= 1) {
        b.tokens -= 1;
        return { ok: true, limit, remaining: Math.floor(b.tokens),
          retryAfterMs: 0 };
      }
      return { ok: false, limit, remaining: 0,
        retryAfterMs: Math.max(1,
          Math.ceil((1 - b.tokens) / refillPerMs)) };
    },
  };
}

// Plain-language node rejection reasons. The node's raw RPC
// message is never relayed; known substrings map to a stable
// reason code + sentence a beginner can act on. Unknown stays
// honest UNKNOWN. This is a NODE rejection (consensus/mempool
// policy, rpcCode -26 etc.) — distinct from a 429 edge
// throttle, which never reaches the node.
const NODE_REJECT_REASONS = [
  [/txn-mempool-conflict|txn-already-in-mempool|already have transaction/,
    'CONFLICT', 'This spends a coin that is already being spent by another pending transaction. Wait for that one to confirm, then try again.'],
  [/inputs-missingorspent|missingorspent|bad-txns-inputs/,
    'INPUT_SPENT_OR_UNKNOWN', 'One of the coins this transaction spends is already spent or does not exist. Refresh your balance and rebuild the transaction.'],
  [/too-long-mempool-chain|too many.*descendant|descendant/,
    'TOO_MANY_UNCONFIRMED', 'Too many unconfirmed transactions are chained together (node limit 25). Wait for the next block to confirm some, then continue.'],
  [/min relay fee not met|insufficient fee|fee.*too low|mempool min fee/,
    'FEE_TOO_LOW', 'The fee is below what the network accepts right now. Raise the fee rate and try again.'],
  [/dust/,
    'DUST_OUTPUT', 'An output is too small (dust) for the node to relay. Send a larger amount or merge small coins first.'],
  [/non-final|locktime|non-BIP68-final/,
    'NOT_FINAL_YET', 'This transaction is timelocked and cannot be mined yet. Wait until its locktime passes.'],
  [/script|witness|signature|sigops|non-mandatory/,
    'BAD_SIGNATURE_OR_SCRIPT', 'The signature or script did not verify. Re-sign the transaction in your wallet and try again.'],
  [/bad-txns|tx-size|oversize|too large|vout-empty|vin-empty|duplicate/,
    'MALFORMED_TX', 'The transaction itself is malformed (empty, duplicate, or oversized parts). Rebuild it in your wallet.'],
  [/mempool full|mempool.*full/,
    'MEMPOOL_FULL', 'The mempool is full right now. Wait for blocks to clear space, then retry.'],
];
export function plainNodeReject(rpcCode, rpcMessage) {
  const msg = typeof rpcMessage === 'string'
    ? rpcMessage.toLowerCase() : '';
  for (const [re, reason, detail] of NODE_REJECT_REASONS) {
    if (re.test(msg)) return { reason, detail };
  }
  return { reason: 'NODE_REJECTED_UNKNOWN',
    detail: 'The node rejected this transaction'
      + (Number.isInteger(rpcCode) ? ' (code ' + rpcCode + ')' : '')
      + '. Nothing was broadcast; your coins did not move. '
      + 'Refresh your balance and try again.' };
}

export function parseOrigins(raw, allowLocal) {
  const list = raw
    ? raw.split(',').map((s) => s.trim()).filter(Boolean)
    : [...DEFAULT_ORIGINS];
  for (const o of list) {
    let u;
    try { u = new URL(o); } catch { throw new Error('BAD_ORIGIN:' + o); }
    // Exact origin only: scheme://host[:port], no path/query/wildcard.
    if (u.origin !== o || o.includes('*')) throw new Error('BAD_ORIGIN:' + o);
  }
  return { exact: new Set(list), allowLocal: !!allowLocal };
}

export function originAllowed(origin, policy) {
  if (!origin) return true; // non-browser; loopback is the boundary
  if (policy.exact.has(origin)) return true;
  if (isExtensionOrigin(origin) || isWalletAppOrigin(origin)) return true;
  return policy.allowLocal && LOCAL_ORIGIN_RE.test(origin);
}
// Faucet claim stays exact-portal-origin only.
export function claimOriginAllowed(origin, policy) {
  return !!origin && policy.exact.has(origin);
}

export function validateRpcUrl(raw) {
  const u = new URL(raw);
  if (u.protocol !== 'http:' || !LOOPBACK_HOSTS.has(u.hostname)
      || u.username || u.password) {
    throw new Error('RPC_URL_MUST_BE_LOOPBACK_HTTP_WITHOUT_CREDENTIALS');
  }
  return u;
}

function rpcAuthHeader(cfg) {
  // Credentials come from cookie file or env; never logged/returned.
  if (cfg.cookieFile) {
    const line = readFileSync(cfg.cookieFile, 'utf8').trim();
    if (!line.includes(':')) throw new Error('BAD_COOKIE_FILE');
    return 'Basic ' + Buffer.from(line).toString('base64');
  }
  if (cfg.rpcUser && cfg.rpcPass) {
    return 'Basic ' + Buffer.from(cfg.rpcUser + ':' + cfg.rpcPass)
      .toString('base64');
  }
  return null;
}


/* Mempool cubes view (mempool.space-style, KAT-native): bucket
   unconfirmed txs by ancestor fee rate (CPFP-aware), project the
   next blocks by filling 1,000,000 vB (4M weight units) in
   ancestor-feerate order. Pure function over getrawmempool(true)
   + getmempoolinfo so it is unit-testable without a node. Caps:
   tx list 500 (highest ancestor feerate first), truncated flag
   honest. Empty mempool returns empty buckets/projected blocks
   with zero counts — never invented congestion. */
export const MEMPOOL_TX_CAP = 500;
export const BLOCK_VSIZE_CAP = 1000000;
const FEE_BANDS = [[0,1],[1,2],[2,5],[5,10],[10,20],[20,50],[50,Infinity]];
export function buildMempoolView(raw, info) {
  const entries = raw && typeof raw === 'object' ? Object.entries(raw) : [];
  const txs = [];
  for (const [txid, e] of entries) {
    if (!e || typeof e !== 'object') continue;
    const vsize = Number(e.vsize) > 0 ? Number(e.vsize) : null;
    const feeSat = e.fees && typeof e.fees.base === 'number'
      ? Math.round(e.fees.base * 1e8) : null;
    const ancFeeSat = e.fees && typeof e.fees.ancestor === 'number'
      ? Math.round(e.fees.ancestor * 1e8) : feeSat;
    const ancVsize = Number(e.ancestorsize) > 0 ? Number(e.ancestorsize) : vsize;
    txs.push({
      txid, vsize, feeSat,
      feeRate: vsize && feeSat !== null ? feeSat / vsize : null,
      ancestorFeeRate: ancVsize && ancFeeSat !== null
        ? ancFeeSat / ancVsize : null,
      ancestorCount: Number(e.ancestorcount) || 1,
      descendantCount: Number(e.descendantcount) || 1,
      depends: Array.isArray(e.depends) ? e.depends.length : 0,
      time: typeof e.time === 'number' ? e.time : null,
      bip125Replaceable: e['bip125-replaceable'] === true,
    });
  }
  const rate = (t) => t.ancestorFeeRate ?? t.feeRate ?? 0;
  txs.sort((a, b) => rate(b) - rate(a));
  const buckets = FEE_BANDS.map(([lo, hi]) => {
    const inBand = txs.filter((t) => rate(t) >= lo && rate(t) < hi);
    return {
      minFeeRate: lo, maxFeeRate: hi === Infinity ? null : hi,
      txCount: inBand.length,
      totalVsize: inBand.reduce((n, t) => n + (t.vsize || 0), 0),
      totalFeeSat: inBand.reduce((n, t) => n + (t.feeSat || 0), 0),
    };
  }).filter((b) => b.txCount > 0);
  const projectedBlocks = [];
  let rest = txs.slice();
  for (let i = 0; i < 3; i++) {
    const picked = []; let v = 0;
    for (const t of rest) {
      const tv = t.vsize || 0;
      if (v + tv > BLOCK_VSIZE_CAP && picked.length) continue;
      picked.push(t); v += tv;
      if (v >= BLOCK_VSIZE_CAP) break;
    }
    const pickedIds = new Set(picked.map((t) => t.txid));
    rest = rest.filter((t) => !pickedIds.has(t.txid));
    const rates = picked.map(rate);
    projectedBlocks.push({
      index: i, label: i === 0 ? 'Next block' : 'Block +' + i,
      txCount: picked.length, totalVsize: v,
      totalFeeSat: picked.reduce((n, t) => n + (t.feeSat || 0), 0),
      minFeeRate: rates.length ? Math.min(...rates) : null,
      maxFeeRate: rates.length ? Math.max(...rates) : null,
      medianFeeRate: rates.length
        ? rates.slice().sort((a, b) => a - b)[Math.floor(rates.length / 2)]
        : null,
      fillPct: Math.min(100, Math.round(v / BLOCK_VSIZE_CAP * 1000) / 10),
    });
    if (!rest.length) break;
  }
  while (projectedBlocks.length < 3) {
    const i = projectedBlocks.length;
    projectedBlocks.push({ index: i,
      label: i === 0 ? 'Next block' : 'Block +' + i, txCount: 0,
      totalVsize: 0, totalFeeSat: 0, minFeeRate: null,
      maxFeeRate: null, medianFeeRate: null, fillPct: 0 });
  }
  const allRates = txs.map(rate).filter((r) => r > 0);
  const minRelay = info && typeof info.minrelaytxfee === 'number'
    ? info.minrelaytxfee * 1e5 : null;
  const mempoolMin = info && typeof info.mempoolminfee === 'number'
    ? info.mempoolminfee * 1e5 : null;
  /* Live priority-tier fee estimation (mempool.space-style, from
     THIS node's actual mempool — never invented): sort by ancestor
     fee rate (CPFP-aware), walk cumulative vsize; the cutoff for
     confirming within T blocks is the ancestor rate of the last tx
     that fits in T x BLOCK_VSIZE_CAP. If the whole mempool fits,
     the node relay floor suffices. If congested, bid one 0.1
     Katoshi/vB step above the cutoff to displace the marginal tx.
     Floor = max(minrelaytxfee, mempoolminfee) from getmempoolinfo;
     if the node reports neither, tiers are null (UNKNOWN). */
  const floorRate = [minRelay, mempoolMin].filter(
    (r) => typeof r === 'number' && r > 0);
  const floor = floorRate.length ? Math.max(...floorRate) : null;
  const round1 = (r) => Math.ceil(r * 10) / 10;
  const cutoffRate = (targetBlocks) => {
    if (floor === null) return null;
    const cap = targetBlocks * BLOCK_VSIZE_CAP;
    let cum = 0, marginal = null;
    for (const t of txs) {
      cum += t.vsize || 0;
      if (cum > cap) { marginal = rate(t); break; }
    }
    if (marginal === null) return round1(floor);
    return round1(Math.max(floor, marginal + 0.1));
  };
  const feeEstimate = {
    method: 'projected-block-cutoff',
    basis: { txCount: txs.length,
      totalVsize: txs.reduce((n, t) => n + (t.vsize || 0), 0),
      blockVsizeCap: BLOCK_VSIZE_CAP,
      minRelayFeeSatPerVb: minRelay,
      mempoolMinFeeSatPerVb: mempoolMin },
    tiers: [
      { id: 'economy', label: 'Economy', targetBlocks: 3,
        satPerVb: cutoffRate(3) },
      { id: 'normal', label: 'Normal', targetBlocks: 2,
        satPerVb: cutoffRate(2) },
      { id: 'fast', label: 'Fast', targetBlocks: 1,
        satPerVb: cutoffRate(1) },
    ],
    note: floor === null
      ? 'UNKNOWN — node reported no relay floor; no rate invented.'
      : txs.length === 0
        ? 'Mempool empty: tiers are the node relay floor (minrelaytxfee/mempoolminfee), not a market rate.'
        : 'Cutoff ancestor fee rate from projected blocks; assumes no new higher-fee txs arrive.',
  };
  return {
    total: info && typeof info.size === 'number' ? info.size : txs.length,
    bytes: info && typeof info.bytes === 'number' ? info.bytes : null,
    usage: info && typeof info.usage === 'number' ? info.usage : null,
    maxMempool: info && typeof info.maxmempool === 'number'
      ? info.maxmempool : null,
    mempoolMinFeeSatPerVb: info && typeof info.mempoolminfee === 'number'
      ? info.mempoolminfee * 1e5 : null,
    minRelayFeeSatPerVb: info && typeof info.minrelaytxfee === 'number'
      ? info.minrelaytxfee * 1e5 : null,
    totalVsize: txs.reduce((n, t) => n + (t.vsize || 0), 0),
    totalFeeSat: txs.reduce((n, t) => n + (t.feeSat || 0), 0),
    feeRate: allRates.length ? {
      min: Math.min(...allRates), max: Math.max(...allRates),
      median: allRates.slice().sort((a, b) => a - b)[
        Math.floor(allRates.length / 2)],
    } : null,
    buckets, projectedBlocks, feeEstimate,
    txs: txs.slice(0, MEMPOOL_TX_CAP),
    truncated: txs.length > MEMPOOL_TX_CAP,
  };
}

export function createRpcClient(cfg, fetchImpl = fetch) {
  const url = validateRpcUrl(cfg.rpcUrl);
  let id = 0;
  return async function rpc(method, params = []) {
    if (!RPC_READ_METHODS.has(method) && !RPC_WRITE_METHODS.has(method)) {
      throw new Error('RPC_METHOD_REFUSED');
    }
    const headers = { 'content-type': 'application/json' };
    const auth = rpcAuthHeader(cfg); // re-read: cookie rotates on restart
    if (auth) headers.authorization = auth;
    const res = await fetchImpl(url, {
      method: 'POST', headers,
      body: JSON.stringify({ jsonrpc: '1.0', id: ++id, method, params }),
      signal: AbortSignal.timeout(cfg.rpcTimeoutMs || 10000),
    });
    const body = await res.json().catch(() => null);
    if (!res.ok || !body || body.error) {
      const e = new Error('RPC_FAILED');
      e.rpcCode = body && body.error ? body.error.code : res.status;
      // Internal only: mapped to a plain reason by
      // plainNodeReject(); the raw node message is never relayed.
      e.rpcMessage = body && body.error
        && typeof body.error.message === 'string'
        ? body.error.message.slice(0, 256) : null;
      throw e;
    }
    return body.result;
  };
}

/* ---------------- inscription indexer (ord envelope) ----------------
 * Parses taproot reveal envelopes from witness scripts in blocks
 * the indexer already scans (getblock verbosity 2 txinwitness).
 * No ord binary, no --index-sats: this is KAT's own read-back.
 * Envelope: OP_FALSE OP_IF "ord" <tag> <value> ... OP_0 <body
 * chunks...> OP_ENDIF. Tag 1 = content-type, tag 0 (OP_0, a
 * one-byte push of 0x00, or PUSHDATA of 0x00 — all the same tag)
 * starts the body; the chunk after it is body, never a tag value.
 * Inscription id = <reveal txid>i<index within tx>. The inscribed
 * sat is the first sat of the reveal input, unless a pointer
 * field (tag 2, little-endian sat offset into the reveal tx's
 * OUTPUT sat space, ord semantics) below the total output value
 * redirects it; a pointer at/past total output is ignored (ord
 * rule) and the default placement stands. Owner/location then
 * follow that sat through later spends by sat-offset accounting
 * over input/output values (no-address/OP_RETURN output = burned,
 * offset past total output value = paid to fee; owner null both).
 * Fail-closed (redteam 2026-12-22): a well-formed envelope ord
 * leaves unbound (unrecognized even tag, duplicate singleton
 * field, over-long pointer, zero-value reveal input) is indexed
 * with owner/location null + unbound:true, and the output that
 * would have carried it stays protected; an envelope-like
 * (OP_FALSE OP_IF "ord") script that cannot be fully classified
 * (truncated, bad tag, non-push in fields/body) is NOT indexed
 * as an inscription but its candidate output is protected and
 * tracked through spends (unclassifiedEnvelopes), so no wallet
 * coin selection silently spends/burns it as plain KAT.
 * Only witness_v1_taproot prevouts count (ord rule): envelope
 * bytes in a P2WSH witness script are not an inscription. Content
 * is held in memory with the rest of the alpha indexer; bodies
 * over the cap keep metadata only (contentOversized, no bytes).
 * Routes: GET /inscription/<id> (JSON + contentBase64),
 * GET /inscription/<id>/content (raw bytes, CSP sandbox),
 * GET /address/<address>/inscriptions. Read-only, same Origin
 * gate as /block|/tx|/address; 502 until indexer synced.
 */
export const INSCRIPTION_CONTENT_CAP = 1048576;
const INSCRIPTION_ID_RE = /^[0-9a-f]{64}i\d{1,6}$/;
export function isInscriptionId(s) {
  return typeof s === 'string' && INSCRIPTION_ID_RE.test(s);
}
/* Inscribed content-type for the raw /content response: keep the
 * exact type incl. safe parameters (text/plain;charset=utf-8 is
 * 15+ live inscriptions; dropping the param to octet-stream
 * broke text/HTML rendering). Anything that is not a bare
 * type/subtype plus token/quoted params (CRLF/header injection,
 * whitespace tricks) falls back to octet-stream. */
export function safeContentType(ct) {
  if (typeof ct !== 'string') return 'application/octet-stream';
  const v = ct.trim();
  const re = /^[a-z0-9!#$&^_.+-]+\/[a-z0-9!#$&^_.+-]+(?:\s*;\s*[a-z0-9!#$&^_.+-]+=(?:[a-z0-9!#$&^_.+-]+|"[a-z0-9!#$&^_.+ -]+"))*$/i;
  return re.test(v) ? v : 'application/octet-stream';
}
export function contentTypeBase(ct) {
  return safeContentType(ct).split(';')[0].trim().toLowerCase();
}
function scriptTokens(buf) {
  const tokens = [];
  let i = 0;
  while (i < buf.length) {
    const op = buf[i++];
    if (op === 0) { tokens.push({ op, data: Buffer.alloc(0) }); continue; }
    if (op < 0x4c) {
      if (i + op > buf.length) return null;
      tokens.push({ op, data: buf.subarray(i, i + op) }); i += op; continue;
    }
    if (op === 0x4c || op === 0x4d || op === 0x4e) {
      const lenBytes = op === 0x4c ? 1 : op === 0x4d ? 2 : 4;
      if (i + lenBytes > buf.length) return null;
      const len = lenBytes === 1 ? buf[i]
        : lenBytes === 2 ? buf.readUInt16LE(i) : buf.readUInt32LE(i);
      i += lenBytes;
      if (i + len > buf.length) return null;
      tokens.push({ op, data: buf.subarray(i, i + len) }); i += len; continue;
    }
    tokens.push({ op, data: null });
  }
  return tokens;
}
// Ord field tags this indexer understands. Even tags are
// "must-understand" in ord: an unrecognized even tag makes the
// inscription unbound; unrecognized odd tags are ignored.
// Singleton tags may not repeat (parent 3 / metadata 5 may:
// multiple parents, chunked metadata); a duplicate singleton is
// ambiguous, so it is unbound rather than first-wins guessed.
const KNOWN_ENVELOPE_TAGS = new Set([0, 1, 2, 3, 5, 7, 9, 11, 13, 15]);
const SINGLETON_ENVELOPE_TAGS = new Set([1, 2, 7, 9, 11, 13, 15]);
// Tag of a token, any encoding: OP_0/push([0]) = 0, OP_1..OP_16,
// or a one-byte data push. Anything else is not a tag.
function envelopeTag(t) {
  if (!t) return null;
  if (t.op === 0) return 0;
  if (t.op >= 0x51 && t.op <= 0x60) return t.op - 0x50;
  if (t.data && t.data.length === 1) return t.data[0];
  return null;
}
// Pointer field: little-endian u64 sat offset. Empty value = 0
// (OP_0 value push). Over 8 bytes cannot be a u64: null + flag.
function decodePointer(buf) {
  if (!buf || buf.length > 8) return null;
  let v = 0n;
  for (let i = buf.length - 1; i >= 0; i--) v = (v << 8n) | BigInt(buf[i]);
  return v;
}
// Parent/delegate value: 32-byte txid + 4-byte LE index (36 B),
// surfaced for provenance; NOT validated against ownership here
// (ord parent/delegate authorization is not enforced — labelled
// in the view, never silently claimed).
function decodeInscriptionIdField(buf) {
  if (!buf || buf.length !== 36) return null;
  const txid = Buffer.from(buf.subarray(0, 32)).reverse().toString('hex');
  return txid + 'i' + buf.readUInt32LE(32);
}
/* Detailed parse: { envelopes, malformed }.
 * envelopes: well-formed OP_FALSE OP_IF "ord" ... OP_ENDIF, each
 *   {contentType, content, fields, fieldList, pointer (BigInt|null),
 *    parents, delegate, unbound, unboundReason}
 * malformed: envelope-like starts that could not be fully
 *   classified [{reason}] in script order — the indexer protects
 *   their candidate output instead of dropping them fail-open.
 * Never throws on arbitrary script bytes (fuzz boundary). */
export function parseInscriptionEnvelopesDetailed(scriptHex) {
  const envelopes = [], malformed = [];
  if (typeof scriptHex !== 'string' || scriptHex.length % 2 !== 0
      || !/^[0-9a-fA-F]*$/.test(scriptHex)) return { envelopes, malformed };
  const tokens = scriptTokens(Buffer.from(scriptHex, 'hex'));
  if (!tokens) {
    // Truncated push somewhere: if an "ord" envelope start is
    // still visible in the raw bytes, fail closed on it.
    if (Buffer.from(scriptHex, 'hex').includes(
      Buffer.from([0x00, 0x63, 0x03, 0x6f, 0x72, 0x64]))) {
      malformed.push({ reason: 'TRUNCATED_SCRIPT' });
    }
    return { envelopes, malformed };
  }
  for (let i = 0; i + 2 < tokens.length; i++) {
    if (tokens[i].op !== 0 || tokens[i + 1].op !== 0x63
        || !tokens[i + 2].data
        || tokens[i + 2].data.toString('utf8') !== 'ord') continue;
    const fields = new Map();       // tag -> first value (compat)
    const fieldList = [];           // [[tag, Buffer], ...] in order
    const chunks = [];
    let inBody = false, ok = false, reason = null, j = i + 3;
    while (j < tokens.length) {
      const t = tokens[j];
      if (t.op === 0x68) { ok = true; j++; break; } // OP_ENDIF
      if (inBody) {
        if (!t.data) { reason = 'NON_PUSH_IN_BODY'; break; }
        chunks.push(t.data); j++; continue;
      }
      const tag = envelopeTag(t);
      if (tag === 0) { inBody = true; j++; continue; } // body tag
      const v = tokens[j + 1];
      if (tag === null) { reason = 'BAD_TAG'; break; }
      if (!v || !v.data) { reason = 'MISSING_FIELD_VALUE'; break; }
      fieldList.push([tag, v.data]);
      if (!fields.has(tag)) fields.set(tag, v.data);
      j += 2;
    }
    if (!ok) {
      malformed.push({ reason: reason || 'UNTERMINATED_ENVELOPE' });
      continue; // keep scanning: a later envelope may still parse
    }
    let unboundReason = null;
    const seen = new Set();
    for (const [tag] of fieldList) {
      if (!KNOWN_ENVELOPE_TAGS.has(tag) && tag % 2 === 0) {
        unboundReason = unboundReason || 'UNRECOGNIZED_EVEN_TAG_' + tag;
      }
      if (SINGLETON_ENVELOPE_TAGS.has(tag) && seen.has(tag)) {
        unboundReason = unboundReason || 'DUPLICATE_TAG_' + tag;
      }
      seen.add(tag);
    }
    let pointer = null;
    if (fields.has(2)) {
      pointer = decodePointer(fields.get(2));
      if (pointer === null) {
        unboundReason = unboundReason || 'POINTER_TOO_LONG';
      }
    }
    const ct = fields.get(1);
    envelopes.push({
      contentType: ct ? ct.toString('utf8') : null,
      content: Buffer.concat(chunks),
      fields, fieldList, pointer,
      parents: fieldList.filter(([t]) => t === 3)
        .map(([, v]) => decodeInscriptionIdField(v)).filter(Boolean),
      metaprotocol: fields.has(7)
        ? fields.get(7).toString('utf8') : null,
      metadata: fieldList.some(([t]) => t === 5)
        ? Buffer.concat(fieldList.filter(([t]) => t === 5)
            .map(([, v]) => v)) : null,
      delegate: fields.has(11)
        ? decodeInscriptionIdField(fields.get(11)) : null,
      unbound: !!unboundReason, unboundReason,
    });
    i = j - 1;
  }
  return { envelopes, malformed };
}
// Returns [{contentType, content:Buffer, fields:Map<int,Buffer>,
// pointer, unbound, ...}] — well-formed envelopes only.
// Malformed envelope-like scripts are reported by the Detailed
// variant (and protected by the indexer), never half-indexed.
export function parseInscriptionEnvelopes(scriptHex) {
  return parseInscriptionEnvelopesDetailed(scriptHex).envelopes;
}

/* ---------------- in-memory block-scan indexer ---------------- */
/* Rune index persistence: JSONL journal of per-height snapshots
 * (KAT_RUNE_INDEX_PATH; 'off' disables). Restart rescan skips
 * journal heights with matching hash; mismatch truncates the
 * journal to height-1 (reorg rollback) and re-applies. Write
 * failures fail soft: in-memory state stays authoritative and
 * runeIndexer.persistenceError reports the journal problem. */
export function runeJournalPersist(path) {
  if (!path || path === 'off') return null;
  return {
    load() {
      if (!existsSync(path)) return [];
      return readFileSync(path, 'utf8').split('\n').filter(Boolean)
        .map((line) => { try { return JSON.parse(line); } catch { return null; } })
        .filter(Boolean);
    },
    append(entry) { appendFileSync(path, JSON.stringify(entry) + '\n'); },
    truncate(height) {
      const keep = this.load().filter((e) => e.height <= height);
      writeFileSync(path, keep.map((e) => JSON.stringify(e)).join('\n')
        + (keep.length ? '\n' : ''));
    },
  };
}

export class BlockIndexer {
  constructor(rpc, { maxBlocks = 20000, runeIndexPath = null,
      faucetAddress = null } = {}) {
    this.rpc = rpc;
    this.maxBlocks = maxBlocks;
    // Operator faucet wallet address (KAT_FAUCET_ADDRESS), used
    // ONLY to label activity type 'faucet' when a tx's sender is
    // exactly this address. Unset = never labelled faucet.
    this.faucetAddress = faucetAddress || null;
    this.runeIndexer = new RuneIndexer(
      { persist: runeJournalPersist(runeIndexPath) });
    this._syncInFlight = null; // F-2: syncOnce re-entrancy guard
    this.reset();
  }
  reset() {
    this.height = -1;
    this.hashByHeight = new Map();
    this.blocks = new Map();   // hash -> summary
    this.txs = new Map();      // txid -> {height, blockHash, tx}
    this.utxos = new Map();    // "txid:vout" -> {txid,vout,address,valueSat,height,coinbase}
    this.inscriptions = new Map(); // id -> inscription record (content Buffer|null)
    this.inscriptionLocations = new Map(); // "txid:vout" -> Set of inscription ids
    // Fail-closed candidates (redteam 2026-12-22): unbound
    // inscriptions and unclassified envelope-like scripts keep a
    // candidateLocation whose UTXO stays protected (never plain
    // KAT coin selection) and is tracked through spends, even
    // though owner/location are null / no inscription is claimed.
    this.unclassifiedEnvelopes = new Map(); // id -> {id,txid,height,reason,candidateLocation}
    this.protectedLocations = new Map(); // "txid:vout" -> Set of candidate keys
    // Per-height undo journal for incremental reorg rollback:
    // applying a block records before-images of everything it
    // touches, so rollbackTo(fork) is O(reorg depth), not a
    // genesis rescan (full rescan per shallow reorg was a
    // gateway-liveness DoS lever growing with height).
    this.undoByHeight = new Map();
    // Sequential inscription numbers from 0, assigned in
    // applyBlock in chain order (height, tx order in block,
    // envelope index). Rollback restores the counter, so a fork
    // renumbers from the fork point, never continuing the
    // orphaned fork's counter. Clients must key on id, not #N.
    this.nextInscriptionNumber = 0;
    if (this.runeIndexer) this.runeIndexer.reset();
    this.state = 'empty';      // empty|syncing|synced|too_large|error
    this.chain = null;
    this.bestHash = null;
    this.lastError = null;
    this.updatedAt = null;
  }
  _rebuildLocationMaps() {
    this.inscriptionLocations = new Map();
    this.protectedLocations = new Map();
    const add = (map, loc, key) => {
      if (!loc) return;
      const k = loc.txid + ':' + loc.vout;
      if (!map.has(k)) map.set(k, new Set());
      map.get(k).add(key);
    };
    for (const insc of this.inscriptions.values()) {
      add(this.inscriptionLocations, insc.location, insc.id);
      add(this.protectedLocations, insc.candidateLocation,
        'insc:' + insc.id);
    }
    for (const rec of this.unclassifiedEnvelopes.values()) {
      add(this.protectedLocations, rec.candidateLocation,
        'unclass:' + rec.id);
    }
  }
  /* Incremental rollback to `height` (inclusive) using the undo
   * journal; rune state rolls back via its snapshots/journal.
   * Returns true, or false after a fail-closed full reset when
   * no undo exists for a height (state injected without
   * applyBlock) — caller then rescans from genesis. */
  rollbackTo(height) {
    const target = Math.max(-1, height);
    if (target >= this.height) return true;
    while (this.height > target) {
      const undo = this.undoByHeight.get(this.height);
      if (!undo) { this.reset(); return false; }
      this._applyUndo(undo);
      this.undoByHeight.delete(this.height);
      this.height -= 1;
    }
    this.bestHash = target >= 0
      ? (this.hashByHeight.get(target) || null) : null;
    if (this.runeIndexer && this.runeIndexer.height > target) {
      this.runeIndexer.rollbackTo(target);
    }
    this._rebuildLocationMaps();
    return true;
  }
  _applyUndo(undo) {
    for (const [k, before] of undo.utxosBefore) {
      if (before === null) this.utxos.delete(k);
      else this.utxos.set(k, before);
    }
    for (const [k, before] of undo.txsBefore) {
      if (before === null) this.txs.delete(k);
      else this.txs.set(k, before);
    }
    for (const id of undo.inscriptionsCreated) {
      this.inscriptions.delete(id);
    }
    for (const [id, before] of undo.inscriptionsBefore) {
      const insc = this.inscriptions.get(id);
      if (insc) Object.assign(insc, before);
    }
    for (const id of undo.unclassifiedCreated) {
      this.unclassifiedEnvelopes.delete(id);
    }
    for (const [id, before] of undo.unclassifiedBefore) {
      const rec = this.unclassifiedEnvelopes.get(id);
      if (rec) Object.assign(rec, before);
    }
    for (const [k, before] of undo.blocksBefore) {
      if (before === null) this.blocks.delete(k);
      else this.blocks.set(k, before);
    }
    for (const [k, before] of undo.hashByHeightBefore) {
      if (before === null) this.hashByHeight.delete(k);
      else this.hashByHeight.set(k, before);
    }
    this.nextInscriptionNumber = undo.prevNextInscriptionNumber;
  }
  applyBlock(block) {
    // Shape validation before ANY mutation (fuzz boundary): a
    // malformed block from RPC must fail closed, never splice
    // partial UTXO/inscription state into the index.
    if (!block || typeof block !== 'object'
        || !Number.isInteger(block.height) || block.height < 0
        || typeof block.hash !== 'string' || !block.hash
        || !Array.isArray(block.tx)) {
      throw new Error('BAD_BLOCK');
    }
    for (const tx of block.tx) {
      if (!tx || typeof tx.txid !== 'string' || !tx.txid
          || !Array.isArray(tx.vin) || !Array.isArray(tx.vout)) {
        throw new Error('BAD_BLOCK');
      }
      for (const vin of tx.vin) {
        if (!vin || typeof vin !== 'object') throw new Error('BAD_BLOCK');
      }
      for (const o of tx.vout) {
        if (!o || typeof o !== 'object'
            || typeof o.value !== 'number' || !Number.isFinite(o.value)
            || o.value < 0) throw new Error('BAD_BLOCK');
      }
    }
    const h = block.height;
    // F-2: prevhash continuity. A block that does not extend the
    // indexed tip exactly (height+1, previousblockhash == our tip
    // hash) is refused before any UTXO/tx mutation, so a reorg
    // racing the scan can never splice two forks into one UTXO set.
    // Genesis (h=0) must be applied to an empty indexer.
    if (h === 0) {
      if (this.height !== -1) throw new Error('HEIGHT_MISMATCH');
    } else if (h !== this.height + 1
        || block.previousblockhash !== this.hashByHeight.get(h - 1)) {
      throw new Error('PREVHASH_MISMATCH');
    }
    const undo = {
      utxosBefore: new Map(), txsBefore: new Map(),
      inscriptionsCreated: [], inscriptionsBefore: new Map(),
      unclassifiedCreated: [], unclassifiedBefore: new Map(),
      blocksBefore: new Map(), hashByHeightBefore: new Map(),
      prevNextInscriptionNumber: this.nextInscriptionNumber,
    };
    const touch = (map, store, key) => {
      if (!store.has(key)) store.set(key, map.get(key) ?? null);
    };
    const runeHeightBefore = this.runeIndexer.height;
    // Pre-block rune state clone: restores a rune apply that
    // threw mid-block (state mutated, no snapshot/journal yet)
    // without changing src/rune-indexer.js (desktop-copy parity).
    const runeStateBefore = runeHeightBefore === h - 1
      ? structuredClone(this.runeIndexer.state) : null;
    let runeApplied = false;
    try {
      this._applyBlockInner(block, undo, touch,
        () => { runeApplied = true; });
    } catch (e) {
      // Atomicity: undo every partial mutation of this block,
      // including a rune apply that threw mid-block.
      this._applyUndo(undo);
      if (runeApplied && this.runeIndexer.height === h) {
        // Snapshot + journal entry exist: normal rollback.
        this.runeIndexer.rollbackTo(h - 1);
      } else if (runeStateBefore
          && this.runeIndexer.height === h - 1) {
        this.runeIndexer.state = runeStateBefore;
      }
      this._rebuildLocationMaps();
      throw e;
    }
    this.undoByHeight.set(h, undo);
  }
  _applyBlockInner(block, undo, touch, markRuneApplied) {
    const h = block.height;
    // Prevout addresses per tx for etcher/minter derivation
    // (rune-indexer header): from the tx index plus earlier txs
    // in this same block. Address only, no values/keys.
    const blockOutAddr = new Map();
    for (const tx of block.tx) {
      blockOutAddr.set(tx.txid, tx.vout.map((o) => {
        const spk = o.scriptPubKey || {};
        return spk.address || (spk.addresses && spk.addresses[0]) || null;
      }));
    }
    const inputAddresses = {};
    for (const tx of block.tx) {
      inputAddresses[tx.txid] = (tx.vin || []).map((vin) => {
        if (!vin.txid) return null; // coinbase
        const inBlock = blockOutAddr.get(vin.txid);
        if (inBlock) return inBlock[vin.vout] || null;
        const prev = this.txs.get(vin.txid);
        const po = prev && prev.tx.vout[vin.vout];
        if (!po) return null;
        const spk = po.scriptPubKey || {};
        return spk.address || (spk.addresses && spk.addresses[0]) || null;
      });
    }
    if (this.runeIndexer.applyBlock(block, { inputAddresses })
        === 'applied') markRuneApplied();
    for (const tx of block.tx) {
      const outSat = tx.vout.map((o) => Math.round(o.value * 1e8));
      const totalOutSat = outSat.reduce((s, v) => s + v, 0);
      const outAddr = tx.vout.map((o) => {
        const spk = o.scriptPubKey || {};
        return spk.address || (spk.addresses && spk.addresses[0]) || null;
      });
      // Output containing sat offset `pos` in this tx (ord sat
      // accounting): no-address output burns it, past-the-end
      // means the sat was paid to the miner as fee.
      const locate = (pos) => {
        let cum = 0;
        for (let vout = 0; vout < outSat.length; vout++) {
          if (pos < cum + outSat[vout]) {
            return outAddr[vout]
              ? { owner: outAddr[vout], burned: false, lostToFee: false,
                  location: { txid: tx.txid, vout, offset: pos - cum } }
              : { owner: null, location: null, burned: true, lostToFee: false };
          }
          cum += outSat[vout];
        }
        return { owner: null, location: null, burned: false, lostToFee: true };
      };
      const touchInsc = (insc) => {
        if (!undo.inscriptionsBefore.has(insc.id)
            && !undo.inscriptionsCreated.includes(insc.id)) {
          undo.inscriptionsBefore.set(insc.id, {
            owner: insc.owner, location: insc.location,
            candidateLocation: insc.candidateLocation ?? null,
            burned: insc.burned, lostToFee: insc.lostToFee,
            creator: insc.creator,
          });
        }
      };
      const place = (insc, placed) => {
        touchInsc(insc);
        if (insc.location) {
          const k = insc.location.txid + ':' + insc.location.vout;
          const s = this.inscriptionLocations.get(k);
          if (s) { s.delete(insc.id); if (!s.size) this.inscriptionLocations.delete(k); }
        }
        insc.owner = placed.owner; insc.location = placed.location;
        insc.burned = placed.burned; insc.lostToFee = placed.lostToFee;
        if (placed.location) {
          const k = placed.location.txid + ':' + placed.location.vout;
          if (!this.inscriptionLocations.has(k)) {
            this.inscriptionLocations.set(k, new Set());
          }
          this.inscriptionLocations.get(k).add(insc.id);
        }
      };
      // Move a fail-closed candidate (unbound inscription or
      // unclassified envelope) with its candidate sat.
      const placeCandidate = (rec, key, placed) => {
        if (rec.candidateLocation) {
          const k = rec.candidateLocation.txid + ':'
            + rec.candidateLocation.vout;
          const s = this.protectedLocations.get(k);
          if (s) { s.delete(key); if (!s.size) this.protectedLocations.delete(k); }
        }
        rec.candidateLocation = placed.location;
        if (placed.location) {
          const k = placed.location.txid + ':' + placed.location.vout;
          if (!this.protectedLocations.has(k)) {
            this.protectedLocations.set(k, new Set());
          }
          this.protectedLocations.get(k).add(key);
        }
      };
      let inputOffset = 0;
      const inputInfo = tx.vin.map((vin) => {
        if (!vin.txid) return { valueSat: null, type: null, offset: 0,
          prevKnown: false };
        const prev = this.utxos.get(vin.txid + ':' + vin.vout);
        const info = {
          valueSat: prev ? prev.valueSat : null,
          type: prev ? prev.type : null,
          offset: inputOffset,
          prevKnown: !!prev,
        };
        const sitting = this.inscriptionLocations.get(vin.txid + ':' + vin.vout);
        if (sitting) {
          for (const id of [...sitting]) {
            const insc = this.inscriptions.get(id);
            if (insc && insc.location) {
              place(insc, locate(inputOffset + insc.location.offset));
            }
          }
        }
        const candidates = this.protectedLocations
          .get(vin.txid + ':' + vin.vout);
        if (candidates) {
          for (const key of [...candidates]) {
            const isInsc = key.startsWith('insc:');
            const rec = isInsc
              ? this.inscriptions.get(key.slice(5))
              : this.unclassifiedEnvelopes.get(key.slice(8));
            if (!rec || !rec.candidateLocation) continue;
            if (isInsc) touchInsc(rec);
            else if (!undo.unclassifiedBefore.has(rec.id)
                && !undo.unclassifiedCreated.includes(rec.id)) {
              undo.unclassifiedBefore.set(rec.id,
                { candidateLocation: rec.candidateLocation });
            }
            placeCandidate(rec, key,
              locate(inputOffset + rec.candidateLocation.offset));
          }
        }
        touch(this.utxos, undo.utxosBefore, vin.txid + ':' + vin.vout);
        this.utxos.delete(vin.txid + ':' + vin.vout);
        if (prev) inputOffset += prev.valueSat;
        return info;
      });
      tx.vout.forEach((out, vout) => {
        const spk = out.scriptPubKey || {};
        const address = spk.address || (spk.addresses && spk.addresses[0]);
        if (!address) return; // OP_RETURN etc: not spendable to an address
        touch(this.utxos, undo.utxosBefore, tx.txid + ':' + vout);
        this.utxos.set(tx.txid + ':' + vout, {
          txid: tx.txid, vout, address, type: spk.type || null,
          valueSat: Math.round(out.value * 1e8),
          height: h, coinbase: !!(tx.vin[0] && tx.vin[0].coinbase),
        });
      });
      // New inscriptions: ord envelopes in taproot script-path
      // witnesses. Witness is [..., script, controlBlock]; an
      // annex (last item starts 0x50) shifts the script by one.
      let inscIndex = 0, unclassIndex = 0;
      tx.vin.forEach((vin, vinIdx) => {
        const wit = vin.txinwitness;
        if (!Array.isArray(wit) || wit.length < 2) return;
        const prevType = inputInfo[vinIdx].type;
        // Known non-taproot prevout: ord-definitively not an
        // inscription. Unknown prevout: cannot classify, so an
        // envelope-like witness fails closed below instead of
        // being dropped (its output stays protected).
        if (prevType && prevType !== 'witness_v1_taproot') return;
        let scriptHex = wit[wit.length - 2];
        if (wit.length >= 3 && typeof wit[wit.length - 1] === 'string'
            && wit[wit.length - 1].startsWith('50')) {
          scriptHex = wit[wit.length - 3];
        }
        const { envelopes, malformed } =
          parseInscriptionEnvelopesDetailed(scriptHex);
        const addUnclassified = (reason) => {
          const rec = {
            id: tx.txid + 'u' + (unclassIndex++),
            txid: tx.txid, height: h, reason,
            candidateLocation: null,
          };
          this.unclassifiedEnvelopes.set(rec.id, rec);
          undo.unclassifiedCreated.push(rec.id);
          placeCandidate(rec, 'unclass:' + rec.id,
            locate(inputInfo[vinIdx].offset));
        };
        if (!inputInfo[vinIdx].prevKnown) {
          for (const env of envelopes) {
            void env; addUnclassified('UNKNOWN_PREVOUT');
          }
          for (const m of malformed) addUnclassified(m.reason);
          return;
        }
        for (const m of malformed) addUnclassified(m.reason);
        for (const env of envelopes) {
          const index = inscIndex++;
          const id = tx.txid + 'i' + index;
          const number = this.nextInscriptionNumber++;
          const oversized = env.content.length > INSCRIPTION_CONTENT_CAP;
          // Pointer (tag 2): output-space sat offset when below
          // total output value; at/past it, ord ignores it.
          let pos = inputInfo[vinIdx].offset;
          let pointerApplied = false, pointerIgnored = false;
          if (env.pointer !== null && env.pointer !== undefined) {
            if (env.pointer < BigInt(totalOutSat)) {
              pos = Number(env.pointer); pointerApplied = true;
            } else pointerIgnored = true;
          }
          let unboundReason = env.unboundReason || null;
          if (inputInfo[vinIdx].valueSat === 0) {
            unboundReason = unboundReason || 'ZERO_VALUE_INPUT';
          }
          const insc = {
            id, number, inscriptionNumber: number,
            txid: tx.txid, index, height: h, blockHash: block.hash,
            contentType: env.contentType, size: env.content.length,
            sha256: createHash('sha256').update(env.content).digest('hex'),
            content: oversized ? null : env.content,
            contentOversized: oversized,
            owner: null, location: null, candidateLocation: null,
            burned: false, lostToFee: false,
            creator: null,
            pointer: env.pointer === null || env.pointer === undefined
              ? null : env.pointer.toString(),
            pointerApplied, pointerIgnored,
            unbound: !!unboundReason, unboundReason,
            parents: env.parents || [], delegate: env.delegate ?? null,
            metaprotocol: env.metaprotocol ?? null,
            metadata: env.metadata ?? null,
          };
          this.inscriptions.set(id, insc);
          undo.inscriptionsCreated.push(id);
          if (insc.unbound) {
            // Indexed, owner null (ord unbound), candidate
            // output protected fail-closed.
            const placed = locate(pos);
            placeCandidate(insc, 'insc:' + id, placed);
            insc.creator = placed.owner;
          } else {
            place(insc, locate(pos));
            // Creator = initial owner (reveal destination); owner
            // moves with later transfers, creator does not. Used
            // to label the reveal tx 'inscribe' in activity.
            insc.creator = insc.owner;
          }
        }
      });
      touch(this.txs, undo.txsBefore, tx.txid);
      this.txs.set(tx.txid, { height: h, blockHash: block.hash, tx });
    }
    touch(this.hashByHeight, undo.hashByHeightBefore, h);
    this.hashByHeight.set(h, block.hash);
    touch(this.blocks, undo.blocksBefore, block.hash);
    this.blocks.set(block.hash, {
      height: h, hash: block.hash, previousblockhash: block.previousblockhash || null,
      time: block.time, mediantime: block.mediantime || null,
      nTx: block.tx.length,
      txids: block.tx.map((t) => t.txid), size: block.size || null,
      weight: block.weight || null,
      difficulty: typeof block.difficulty === 'number' ? block.difficulty : null,
      nonce: typeof block.nonce === 'number' ? block.nonce : null,
      version: typeof block.version === 'number' ? block.version : null,
      merkleroot: block.merkleroot || null,
      chainwork: block.chainwork || null,
      bits: block.bits || null,
    });
    this.height = h;
    this.bestHash = block.hash;
  }
  // F-2: in-flight guard. The 2s poll can fire during a long scan;
  // overlapping syncs double-applied blocks and raced height/reset.
  // Concurrent callers share the one in-flight sync instead.
  syncOnce() {
    if (this._syncInFlight) return this._syncInFlight;
    this._syncInFlight = this._syncOnceInner()
      .finally(() => { this._syncInFlight = null; });
    return this._syncInFlight;
  }
  async _syncOnceInner() {
    // Bounded retries: a reorg racing the scan re-runs fork
    // detection + incremental rollback in the same poll instead
    // of serving an orphan tip as synced; persistent churn
    // surfaces as error/REORG_DURING_SCAN (data routes 502).
    for (let attempt = 0; attempt < 3; attempt++) {
      try {
        const info = await this.rpc('getblockchaininfo');
        this.chain = info.chain;
        const tip = info.blocks;
        if (!Number.isInteger(tip) || tip < 0) {
          throw new Error('RPC_UNAVAILABLE');
        }
        if (tip + 1 > this.maxBlocks) {
          this.state = 'too_large';
          this.lastError = 'SCAN_CAP_EXCEEDED';
          return this.state;
        }
        // Fork detection: largest height <= min(height,tip) whose
        // canonical hash still matches ours. Fast path one probe;
        // on mismatch binary-search the fork point (match is
        // monotone below the fork), then roll back incrementally
        // to it — shrink and reorg both, O(depth) undo + O(log n)
        // hash probes, never a genesis rescan per shallow reorg.
        if (this.height >= 0) {
          const probe = Math.min(this.height, tip);
          const canonical = await this.rpc('getblockhash', [probe]);
          if (canonical !== this.hashByHeight.get(probe)) {
            let lo = -1, hi = probe; // lo matches, hi mismatches
            while (hi - lo > 1) {
              const mid = (lo + hi) >> 1;
              const hash = await this.rpc('getblockhash', [mid]);
              if (hash === this.hashByHeight.get(mid)) lo = mid;
              else hi = mid;
            }
            this.rollbackTo(lo);
          } else if (tip < this.height) {
            this.rollbackTo(tip); // pure shrink to an ancestor
          }
        }
        this.state = 'syncing';
        while (this.height < tip) {
          const next = this.height + 1;
          const hash = await this.rpc('getblockhash', [next]);
          const block = await this.rpc('getblock', [hash, 2]);
          if (!block || block.height !== next
              || block.hash !== hash) {
            throw new Error('REORG_DURING_SCAN');
          }
          this.applyBlock(block);
        }
        if (this.runeIndexer.height > this.height) {
          this.runeIndexer.rollbackTo(this.height);
        }
        // Re-probe before declaring synced: a reorg between the
        // first getblockchaininfo and scan end must not leave an
        // orphan tip served as synced for a poll interval.
        const info2 = await this.rpc('getblockchaininfo');
        const canonicalTip = await this.rpc('getblockhash', [tip]);
        if (info2.blocks !== tip || canonicalTip !== this.bestHash) {
          this.lastError = 'REORG_DURING_SCAN';
          continue;
        }
        this.state = 'synced';
        this.lastError = null;
        this.updatedAt = new Date().toISOString();
        return this.state;
      } catch (e) {
        const msg = e && e.message;
        const reorg = msg === 'PREVHASH_MISMATCH'
          || msg === 'HEIGHT_MISMATCH' || msg === 'REORG_DURING_SCAN'
          || msg === 'RUNE_HEIGHT_MISMATCH';
        if (reorg && attempt < 2) {
          this.lastError = 'REORG_DURING_SCAN';
          continue;
        }
        this.state = this.height >= 0 ? 'error' : 'empty';
        this.lastError = reorg ? 'REORG_DURING_SCAN'
          : msg === 'BAD_BLOCK' ? 'BAD_BLOCK' : 'RPC_UNAVAILABLE';
        return this.state;
      }
    }
    this.state = this.height >= 0 ? 'error' : 'empty';
    this.lastError = 'REORG_DURING_SCAN';
    return this.state;
  }
  addressView(address, page = {}) {
    const mine = [...this.utxos.values()]
      .filter((u) => u.address === address)
      .sort(utxoKeyCmp);
    const balanceSat = mine.reduce((s, u) => s + u.valueSat, 0);
    const insc = this.addressInscriptions(address);
    const runes = this.addressRunes(address);
    // Protected UTXOs carry an inscription or rune balance and
    // must NEVER be selected as plain KAT by Send/FORGE coin
    // selection. Mark them here, at the indexer, so every wallet
    // (portal/extension/desktop/Android) sees the same truth.
    const runeOutpoints = new Set((runes.runeOutpoints || [])
      .map((o) => o.txid + ':' + o.vout));
    const isProtected = (u) => {
      const k = u.txid + ':' + u.vout;
      return runeOutpoints.has(k)
        || (this.inscriptionLocations
          && this.inscriptionLocations.has(k))
        // Fail-closed candidates: unbound inscriptions and
        // unclassified envelope-like scripts protect their
        // candidate UTXO exactly like a bound inscription.
        || (this.protectedLocations
          && this.protectedLocations.has(k));
    };
    const unclassified = [...(this.unclassifiedEnvelopes
      ? this.unclassifiedEnvelopes.values() : [])]
      .filter((rec) => rec.candidateLocation
        && this.utxos.get(rec.candidateLocation.txid + ':'
          + rec.candidateLocation.vout)?.address === address)
      .map((rec) => ({ id: rec.id, txid: rec.txid,
        height: rec.height, reason: rec.reason,
        candidateLocation: rec.candidateLocation }));
    const isSpendable = (u) => !isProtected(u)
      && (!u.coinbase || (this.height - u.height) >= COINBASE_MATURITY);
    const spendableSat = mine.filter(isSpendable)
      .reduce((s, u) => s + u.valueSat, 0);
    return {
      address,
      found: mine.length > 0 || (runes.etchedRunes || []).length > 0,
      runeBalances: runes.runeBalances,
      runeOutpoints: runes.runeOutpoints,
      etchedRunes: runes.etchedRunes || [],
      inscriptionCount: insc.inscriptionCount,
      inscriptions: insc.inscriptions,
      unclassifiedEnvelopeCount: unclassified.length,
      unclassifiedEnvelopes: unclassified,
      balanceSat, balanceKat: balanceSat / 1e8,
      spendableSat, utxoCount: mine.length,
      protectedUtxoCount: mine.filter(isProtected).length,
      // Keyset pagination (2026-12-23): default page = first
      // 100 exactly as before (backward compatible); pass
      // ?utxo_cursor=<utxosNextCursor>&utxo_limit=<1..500> to
      // drain the full set. utxosTruncated keeps its old meaning
      // (more remain after this page) so existing wallets that
      // fail closed on truncation keep working.
      ...(() => {
        const limit = Math.min(UTXO_PAGE_MAX, Math.max(1,
          Number.isInteger(page.limit) ? page.limit : UTXO_LIST_CAP));
        const after = page.cursor
          ? mine.filter((u) => utxoKeyCmp(u, page.cursor) > 0)
          : mine;
        const slice = after.slice(0, limit);
        const hasMore = after.length > slice.length;
        return {
          utxos: slice.map((u) => ({
            txid: u.txid, vout: u.vout, valueSat: u.valueSat,
            height: u.height, coinbase: u.coinbase,
            confirmations: this.height - u.height + 1,
            protected: isProtected(u),
            spendable: isSpendable(u),
          })),
          utxosReturned: slice.length,
          utxosHasMore: hasMore,
          utxosNextCursor: hasMore && slice.length
            ? encodeUtxoCursor(slice[slice.length - 1]) : null,
          utxosTruncated: hasMore,
        };
      })(),
      activity: this.addressActivity(address),
    };
  }
  // Confirmed activity for the wallet portfolio: net delta per
  // tx touching the address, newest first, capped. Derived only
  // from indexed blocks — mempool txs are not invented here.
  // Each entry is typed, honestly derived:
  //  coinbase  coinbase tx paying this address
  //  etch      rune indexer recorded a successful etching by
  //            this address in this tx (incl. premine-0)
  //  mint      successful rune mint by this address (over-cap /
  //            closed-window mint attempts are NOT labelled mint)
  //  inscribe  inscription reveal tx whose initial owner
  //            (creator) is this address
  //  burn      rune balance carried in by this address burned
  //            (cenotaph / OP_RETURN pointer), no transfer out
  //  faucet    sender is the configured KAT_FAUCET_ADDRESS
  //            (operator-set; unset = never used)
  //  transfer  everything else touching the address, incl.
  //            rune transfers (runeEvents carries the detail)
  // A bare 10 KAT receive with no sends is only flagged
  // possibleFaucetClaim:true — the sender is not verified as
  // the faucet, so type stays 'transfer'. Priority when a tx
  // does several things: coinbase > etch > mint > inscribe >
  // burn > faucet > transfer; runeEvents[] / inscriptionId
  // still carry every sub-action. Entries also include txs
  // where this address etched/minted/inscribed even if its
  // net KAT delta is zero.
  addressActivity(address, cap = 50) {
    const out = [];
    const runeEventsByTx = new Map();
    for (const ev of this.runeIndexer.events()) {
      if (!runeEventsByTx.has(ev.txid)) runeEventsByTx.set(ev.txid, []);
      runeEventsByTx.get(ev.txid).push(ev);
    }
    const inscByTx = new Map();
    for (const insc of this.inscriptions.values()) {
      if (!inscByTx.has(insc.txid)) inscByTx.set(insc.txid, []);
      inscByTx.get(insc.txid).push(insc);
    }
    const entries = [...this.txs.values()]
      .sort((a, b) => b.height - a.height);
    for (const { height, tx } of entries) {
      let received = 0, sent = 0;
      const senders = new Set();
      for (const o of tx.vout) {
        const spk = o.scriptPubKey || {};
        const a = spk.address || (spk.addresses && spk.addresses[0]);
        if (a === address) received += Math.round(o.value * 1e8);
      }
      for (const vin of tx.vin) {
        if (!vin.txid) continue;
        const prev = this.txs.get(vin.txid);
        const po = prev && prev.tx.vout[vin.vout];
        if (!po) continue;
        const spk = po.scriptPubKey || {};
        const a = spk.address || (spk.addresses && spk.addresses[0]);
        if (a) senders.add(a);
        if (a === address) sent += Math.round(po.value * 1e8);
      }
      const coinbase = !!(tx.vin[0] && tx.vin[0].coinbase);
      const txRuneEvents = runeEventsByTx.get(tx.txid) || [];
      const myRuneEvents = txRuneEvents.filter(
        (ev) => ev.address === address);
      const myInscriptions = (inscByTx.get(tx.txid) || [])
        .filter((i) => i.creator === address);
      const touched = received > 0 || sent > 0
        || myRuneEvents.length > 0 || myInscriptions.length > 0;
      if (!touched) continue;
      const has = (t) => myRuneEvents.some((ev) => ev.type === t);
      const fromFaucet = !!this.faucetAddress
        && senders.has(this.faucetAddress) && received > 0;
      let type = 'transfer';
      if (coinbase) type = 'coinbase';
      else if (has('etch')) type = 'etch';
      else if (has('mint')) type = 'mint';
      else if (myInscriptions.length) type = 'inscribe';
      else if (has('burn') && !has('transfer')) type = 'burn';
      else if (fromFaucet) type = 'faucet';
      const primary = myRuneEvents.find((ev) => ev.type === type)
        || myRuneEvents[0] || null;
      const possibleFaucetClaim = !coinbase && !fromFaucet
        && received === 1000000000 && sent === 0;
      const label = {
        coinbase: 'Coinbase (mined)',
        etch: 'Forged KatRune (etch) ' + (primary?.spacedName || ''),
        mint: 'Minted KatRune ' + (primary?.spacedName || ''),
        inscribe: 'Inscribed ' + (myInscriptions[0]?.id || ''),
        burn: 'Burned KatRune ' + (primary?.spacedName || ''),
        faucet: 'Faucet claim',
        transfer: possibleFaucetClaim
          ? 'Received 10 KAT (possible faucet claim — sender not verified)'
          : (received && sent ? 'Transfer'
            : received ? 'Received' : 'Sent'),
      }[type];
      out.push({ txid: tx.txid, height,
        confirmations: this.height - height + 1,
        type, label,
        receivedSat: received, sentSat: sent,
        deltaSat: received - sent, coinbase,
        ...(primary ? { runeId: primary.runeId,
          runeName: primary.runeName, spacedName: primary.spacedName,
          runeAmount: primary.amount } : {}),
        ...(myRuneEvents.length ? { runeEvents: myRuneEvents } : {}),
        ...(myInscriptions.length
          ? { inscriptionId: myInscriptions[0].id,
              inscriptionIds: myInscriptions.map((i) => i.id),
              inscriptionNumber: myInscriptions[0].number ?? null,
              inscriptionNumbers: myInscriptions
                .map((i) => i.number ?? null) } : {}),
        ...(possibleFaucetClaim ? { possibleFaucetClaim: true } : {}),
      });
      if (out.length >= cap) break;
    }
    return out;
  }
  /* ---- rune logo linking (see header) ---- */
  _logoDeclaration(insc) {
    // Parsed {kind:"rune-logo",...} from JSON body or tag-5
    // metadata JSON; cached by id+sha (content is immutable).
    if (!this._logoDeclCache) this._logoDeclCache = new Map();
    const key = insc.id + ':' + (insc.sha256 || '');
    if (this._logoDeclCache.has(key)) return this._logoDeclCache.get(key);
    let decl = null;
    const tryParse = (buf) => {
      if (!buf || buf.length > 65536) return null;
      try {
        const j = JSON.parse(buf.toString('utf8'));
        return j && j.kind === 'rune-logo' && typeof j.rune === 'string'
          ? j : null;
      } catch { return null; }
    };
    if (contentTypeBase(insc.contentType) === 'application/json') {
      decl = tryParse(insc.content);
    }
    if (!decl) decl = tryParse(insc.metadata);
    this._logoDeclCache.set(key, decl);
    return decl;
  }
  _logoView(insc, mode, extra = {}) {
    return {
      inscriptionId: insc.id, mode,
      contentType: insc.contentType ?? null,
      size: insc.size ?? null, sha256: insc.sha256 ?? null,
      contentUrl: '/content/' + insc.id,
      previewUrl: '/preview/' + insc.id,
      recursiveUrl: '/r/inscription/' + insc.id,
      ...extra,
    };
  }
  /* Map runeId -> logo view. Etch-tx inscription wins first;
   * otherwise latest etcher-created declaration wins (etcher can
   * update their logo; third parties cannot hijack it). */
  runeLogoMap() {
    const runes = this.runeIndexer.listRunes();
    const byKey = new Map();
    for (const r of runes) {
      byKey.set(r.id, r); byKey.set(r.name, r);
      byKey.set(r.spacedName, r);
    }
    const inscs = [...this.inscriptions.values()]
      .sort((a, b) => (a.number ?? 0) - (b.number ?? 0));
    const logos = new Map();
    for (const r of runes) {
      const inEtch = inscs.find((i) => i.txid === r.etchingTxid
        && !i.unbound);
      if (inEtch) logos.set(r.id, this._logoView(inEtch, 'etch-tx'));
    }
    for (const insc of inscs) {
      if (insc.unbound) continue;
      const decl = this._logoDeclaration(insc);
      if (!decl) continue;
      const rune = byKey.get(decl.rune)
        || byKey.get(decl.rune.replace(/•/g, '').toUpperCase());
      if (!rune || !rune.etcher || insc.creator !== rune.etcher) continue;
      const targetId = decl.inscriptionId || decl.logoInscriptionId;
      if (typeof targetId === 'string' && isInscriptionId(targetId)) {
        const target = this.inscriptions.get(targetId);
        if (target && !target.unbound
            && (target.creator === rune.etcher
              || target.owner === rune.etcher)) {
          logos.set(rune.id, this._logoView(target, 'file',
            { declarationInscriptionId: insc.id }));
        }
        continue;
      }
      if (typeof decl.logoText === 'string') {
        logos.set(rune.id, this._logoView(insc, 'text',
          { logoText: decl.logoText.slice(0, 65536) }));
      } else if (insc.metadata && decl === this._logoDeclaration(insc)
          && contentTypeBase(insc.contentType) !== 'application/json') {
        // File inscription carrying the declaration in tag-5 metadata.
        logos.set(rune.id, this._logoView(insc, 'file'));
      }
    }
    return logos;
  }
  runeViewWithLogo(rune, logos = null) {
    if (!rune) return null;
    const logo = (logos || this.runeLogoMap()).get(rune.id) || null;
    return { ...rune, logo,
      logoInscriptionId: logo ? logo.inscriptionId : null };
  }
  listRunes() {
    const logos = this.runeLogoMap();
    return this.runeIndexer.listRunes()
      .map((r) => this.runeViewWithLogo(r, logos));
  }
  getRune(idOrName) {
    return this.runeViewWithLogo(this.runeIndexer.getRune(idOrName));
  }
  /* Rune balances + send-ready outpoints: every outpoint carries
   * its KAT value/height/confirmations and protected:true so a
   * wallet can build a rune send (edict + pointer) without a
   * second lookup, and never selects it as plain KAT. Balances
   * carry logo + etching/mintable metadata for display/send UI. */
  addressRunes(address) {
    const base = this.runeIndexer.addressRunes(address);
    const logos = this.runeLogoMap();
    const runeById = new Map(this.runeIndexer.listRunes()
      .map((r) => [r.id, r]));
    const enrichBal = (b) => {
      const r = runeById.get(b.id);
      const logo = logos.get(b.id) || null;
      return { ...b, number: r ? r.number : null,
        etchingTxid: r ? r.etchingTxid : null,
        etchHeight: r ? r.height : null,
        mintable: r && r.terms ? r.terms.mintable : false,
        logo, logoInscriptionId: logo ? logo.inscriptionId : null };
    };
    return {
      address,
      runeBalances: base.runeBalances.map(enrichBal),
      runeOutpoints: base.runeOutpoints.map((o) => {
        const u = this.utxos.get(o.txid + ':' + o.vout);
        return { ...o, address,
          valueSat: u ? u.valueSat : null,
          height: u ? u.height : null,
          confirmations: u ? this.height - u.height + 1 : null,
          coinbase: u ? !!u.coinbase : null,
          protected: true, spendableAsPlainKat: false,
          balances: o.balances.map((b) => {
            const r = runeById.get(b.id);
            const logo = logos.get(b.id) || null;
            return { ...b, name: r ? r.name : null,
              spacedName: r ? r.spacedName : null,
              symbol: r ? r.symbol : null,
              divisibility: r ? r.divisibility : 0,
              logoInscriptionId: logo ? logo.inscriptionId : null };
          }) };
      }),
      etchedRunes: (base.etchedRunes || [])
        .map((r) => this.runeViewWithLogo(r, logos)),
    };
  }
  inscriptionView(insc, { withContent = false } = {}) {
    return {
      id: insc.id,
      number: insc.number ?? insc.inscriptionNumber ?? null,
      inscriptionNumber: insc.inscriptionNumber ?? insc.number ?? null,
      txid: insc.txid, index: insc.index,
      contentType: insc.contentType, size: insc.size,
      sha256: insc.sha256, height: insc.height,
      blockHash: insc.blockHash,
      confirmations: this.height - insc.height + 1,
      owner: insc.owner, creator: insc.creator ?? null,
      location: insc.location,
      burned: insc.burned, lostToFee: insc.lostToFee,
      pointer: insc.pointer ?? null,
      pointerApplied: !!insc.pointerApplied,
      pointerIgnored: !!insc.pointerIgnored,
      unbound: !!insc.unbound,
      unboundReason: insc.unboundReason ?? null,
      candidateLocation: insc.candidateLocation ?? null,
      parents: insc.parents || [], delegate: insc.delegate ?? null,
      // Parent/delegate are surfaced, not authorization-checked.
      parentDelegateValidated: false,
      metaprotocol: insc.metaprotocol ?? null,
      metadataBase64: insc.metadata
        ? insc.metadata.toString('base64') : null,
      contentOversized: insc.contentOversized,
      contentUrl: '/content/' + insc.id,
      previewUrl: '/preview/' + insc.id,
      recursiveUrl: '/r/inscription/' + insc.id,
      ...(withContent && insc.content
        ? { contentBase64: insc.content.toString('base64') } : {}),
    };
  }
  allInscriptions(cap = UTXO_LIST_CAP) {
    // Latest first = highest inscription number first (number
    // already encodes height/tx/envelope order). Height/index
    // fallback only for records injected without a number.
    const all = [...this.inscriptions.values()]
      .sort((a, b) => ((b.number ?? -1) - (a.number ?? -1))
        || b.height - a.height
        || (b.index || 0) - (a.index || 0)
        || (a.id < b.id ? 1 : a.id > b.id ? -1 : 0));
    return {
      inscriptionCount: all.length,
      inscriptions: all.slice(0, cap)
        .map((i) => this.inscriptionView(i)),
      inscriptionsTruncated: all.length > cap,
    };
  }
  addressInscriptions(address) {
    const mine = [...this.inscriptions.values()]
      .filter((i) => i.owner === address)
      .sort((a, b) => ((a.number ?? Number.MAX_SAFE_INTEGER)
          - (b.number ?? Number.MAX_SAFE_INTEGER))
        || a.height - b.height || (a.id < b.id ? -1 : 1));
    return {
      address, inscriptionCount: mine.length,
      inscriptions: mine.slice(0, UTXO_LIST_CAP)
        .map((i) => this.inscriptionView(i)),
      inscriptionsTruncated: mine.length > UTXO_LIST_CAP,
    };
  }
  /* ---- .kat domains (src/kat-domains.js) ----
   * Derived on read from confirmed inscriptions only (mempool
   * claims claim nothing); parse results memoized by id+sha,
   * ownership always read live so transfers move the domain. */
  katDomainRegistry() {
    if (!this._katDomainClaimCache) this._katDomainClaimCache = new Map();
    if (this._katDomainClaimCache.size > 10000) {
      this._katDomainClaimCache.clear();
    }
    return buildKatDomainRegistry(this.inscriptions.values(),
      { cache: this._katDomainClaimCache });
  }
  listKatDomains(cap) {
    return listKatDomainViews(this.katDomainRegistry(), cap,
      { indexerHeight: this.height });
  }
  resolveKatDomain(name) {
    return resolveKatDomainView(this.katDomainRegistry(), name,
      { indexerHeight: this.height, withDuplicates: true,
        withSiteData: true });
  }
  addressKatDomains(address) {
    return addressKatDomainViews(this.katDomainRegistry(), address,
      undefined, { indexerHeight: this.height });
  }
  /* ---- Bitcoin-style explorer views (2026-12-18) ----
   * Derived only from indexed blocks: input values/addresses
   * from prevouts in the tx index, fee = inputs - outputs
   * (null for coinbase or when a prevout is unknown — never
   * invented). */
  prevOut(txid, vout) {
    const prev = this.txs.get(txid);
    const o = prev && prev.tx.vout[vout];
    if (!o) return null;
    const spk = o.scriptPubKey || {};
    return {
      address: spk.address || (spk.addresses && spk.addresses[0]) || null,
      type: spk.type || null,
      valueSat: Math.round(o.value * 1e8),
    };
  }
  txView(txid) {
    const hit = this.txs.get(txid);
    if (!hit) return null;
    const tx = hit.tx;
    const coinbase = !!(tx.vin[0] && tx.vin[0].coinbase);
    let totalInSat = coinbase ? null : 0;
    const vin = tx.vin.map((v) => {
      if (v.coinbase) return { coinbase: true };
      const prev = this.prevOut(v.txid, v.vout);
      if (prev) totalInSat += prev.valueSat;
      else totalInSat = null;
      return {
        txid: v.txid, vout: v.vout,
        address: prev ? prev.address : null,
        type: prev ? prev.type : null,
        valueSat: prev ? prev.valueSat : null,
        sequence: typeof v.sequence === 'number' ? v.sequence : null,
      };
    });
    const vout = tx.vout.map((o, i) => {
      const spk = o.scriptPubKey || {};
      return {
        n: i, valueSat: Math.round(o.value * 1e8),
        address: spk.address || (spk.addresses && spk.addresses[0]) || null,
        type: spk.type || null,
        spent: !this.utxos.has(txid + ':' + i)
          && !!(spk.address || (spk.addresses && spk.addresses[0])),
      };
    });
    const totalOutSat = vout.reduce((s, o) => s + o.valueSat, 0);
    const feeSat = !coinbase && totalInSat !== null
      ? totalInSat - totalOutSat : null;
    const vsize = typeof tx.vsize === 'number' ? tx.vsize : null;
    const summary = this.blocks.get(hit.blockHash);
    return {
      txid, height: hit.height, blockHash: hit.blockHash,
      blockTime: summary ? summary.time : null,
      confirmations: this.height - hit.height + 1,
      inMempool: false, coinbase,
      size: typeof tx.size === 'number' ? tx.size : null,
      vsize, weight: typeof tx.weight === 'number' ? tx.weight : null,
      version: typeof tx.version === 'number' ? tx.version : null,
      locktime: typeof tx.locktime === 'number' ? tx.locktime : null,
      totalInSat, totalOutSat, feeSat,
      feeRateSatPerVb: feeSat !== null && vsize
        ? Math.round(feeSat / vsize * 100) / 100 : null,
      vin, vout,
    };
  }
  txSummary(txid) {
    const v = this.txView(txid);
    if (!v) return null;
    return {
      txid: v.txid, height: v.height, blockHash: v.blockHash,
      blockTime: v.blockTime, confirmations: v.confirmations,
      coinbase: v.coinbase, vsize: v.vsize,
      totalOutSat: v.totalOutSat, feeSat: v.feeSat,
      feeRateSatPerVb: v.feeRateSatPerVb,
      // Katoshi display alias (1 KAT = 100,000,000 Katoshi);
      // feeRateSatPerVb kept for existing clients.
      feeRateKatoshiPerVb: v.feeRateSatPerVb,
      inputCount: v.vin.length, outputCount: v.vout.length,
    };
  }
  blockView(hash) {
    const s = this.blocks.get(hash);
    if (!s) return null;
    const txs = s.txids.map((id) => this.txSummary(id)).filter(Boolean);
    const totalFeesSat = txs.reduce(
      (n, t) => n + (t.feeSat || 0), 0);
    const coinbaseTx = txs.find((t) => t.coinbase) || null;
    const nextHash = this.hashByHeight.get(s.height + 1) || null;
    return {
      ...s,
      confirmations: this.height - s.height + 1,
      nextblockhash: nextHash,
      miner: coinbaseTx ? (() => {
        const cb = this.txs.get(coinbaseTx.txid);
        const o = cb && cb.tx.vout[0];
        const spk = (o && o.scriptPubKey) || {};
        return spk.address || (spk.addresses && spk.addresses[0]) || null;
      })() : null,
      coinbaseTxid: coinbaseTx ? coinbaseTx.txid : null,
      coinbaseOutSat: coinbaseTx ? coinbaseTx.totalOutSat : null,
      totalFeesSat,
      subsidySat: coinbaseTx
        ? coinbaseTx.totalOutSat - totalFeesSat : null,
      totalOutSat: txs.reduce((n, t) => n + t.totalOutSat, 0),
      txs,
    };
  }
  latestBlocks(limit = 10) {
    const out = [];
    for (let h = this.height; h >= 0 && out.length < limit; h--) {
      const hash = this.hashByHeight.get(h);
      const s = hash && this.blocks.get(hash);
      if (!s) continue;
      const view = this.blockView(hash);
      out.push({
        height: s.height, hash: s.hash, time: s.time, nTx: s.nTx,
        size: s.size, weight: s.weight,
        confirmations: this.height - s.height + 1,
        miner: view.miner, totalFeesSat: view.totalFeesSat,
        coinbaseOutSat: view.coinbaseOutSat,
      });
    }
    return out;
  }
  latestTxs(limit = 10) {
    const out = [];
    for (let h = this.height; h >= 0 && out.length < limit; h--) {
      const hash = this.hashByHeight.get(h);
      const s = hash && this.blocks.get(hash);
      if (!s) continue;
      for (let i = s.txids.length - 1; i >= 0 && out.length < limit; i--) {
        const sum = this.txSummary(s.txids[i]);
        if (sum) out.push(sum);
      }
    }
    return out;
  }
}

/* ---------------- HTTP gateway ---------------- */
const HEX64 = /^[0-9a-f]{64}$/;
// Shape gate: bech32/bech32m testnet (tkat1) or regtest-proof
// (bcrt1) only, bech32 charset (no 1/b/i/o in data part).
// A garbage address is a plain 400, never a 200 empty view
// (watchdog finding 2026-12-23). Checksum validity is the
// wallet/faucet's job; unknown-but-wellformed = found:false.
const ADDRESS_RE = /^(?:tkat1|bcrt1)[ac-hj-np-z02-9]{8,84}$/;

export function configFromEnv(env = process.env) {
  return {
    port: Number(env.KAT_GATEWAY_PORT || 18787),
    rpcUrl: env.KAT_RPC_URL || 'http://127.0.0.1:18443',
    cookieFile: env.KAT_RPC_COOKIE_FILE || null,
    rpcUser: env.KAT_RPC_USER || null,
    rpcPass: env.KAT_RPC_PASSWORD || null,
    origins: parseOrigins(env.KAT_GATEWAY_ORIGINS,
      env.KAT_GATEWAY_ALLOW_LOCAL_ORIGIN === '1'),
    rateLimit: Number(env.KAT_GATEWAY_RATE_LIMIT || 120),
    // Tunnel mode (v7): gateway still binds loopback; cloudflared
    // is the only ingress. CF-Connecting-IP is set by Cloudflare
    // edge, so per-IP rate buckets work behind the tunnel instead
    // of one shared 127.0.0.1 bucket. Only enable behind tunnel.
    trustCfIp: env.KAT_GATEWAY_TRUST_CF_IP === '1',
    publicTunnel: env.KAT_GATEWAY_PUBLIC_TUNNEL === '1',
    publicAnchor: env.KAT_GATEWAY_PUBLIC_ANCHOR === '1',
    // Public faucet (approved 2026-12-16): gateway proxies ONLY
    // claim/status/balance to the loopback faucet service. RPC
    // is never exposed; faucet caps/cooldown enforce server-side.
    faucetUrl: env.KAT_FAUCET_URL || 'http://127.0.0.1:18781',
    faucetEnabled: env.KAT_FAUCET_PUBLIC !== '0',
    faucetClaimRate: Number(env.KAT_FAUCET_CLAIM_RATE || 5),
    broadcastEnabled: env.KAT_TX_BROADCAST_PUBLIC !== '0',
    broadcastRate: Number(env.KAT_TX_BROADCAST_RATE || 5),
    // FORGE service fee recipient (inscribe 0.05 KAT/KB +
    // network locked 2026-12-17; etch 0.001 KAT flat + network
    // re-locked 2026-12-18, superseding 25 KAT). Operator
    // sets KAT_FORGE_FEE_RECIPIENT to a tkat1p address; unset/invalid
    // reports null and the portal refuses to sign (fail closed).
    forgeFeeRecipient: /^tkat1p[ac-hj-np-z02-9]{58}$/.test(env.KAT_FORGE_FEE_RECIPIENT || '')
      ? env.KAT_FORGE_FEE_RECIPIENT : null,
    // Operator faucet wallet address, activity labelling only
    // (type 'faucet' when sender matches exactly). Unset/invalid
    // = null = faucet type never used, honest transfer label.
    faucetAddress: /^tkat1[ac-hj-np-z02-9]{38,59}$/.test(env.KAT_FAUCET_ADDRESS || '')
      ? env.KAT_FAUCET_ADDRESS : null,
    pollMs: Number(env.KAT_GATEWAY_POLL_MS || 2000),
    maxBlocks: Number(env.KAT_GATEWAY_MAX_BLOCKS || 20000),
    // Rune journal beside this gateway file unless overridden;
    // KAT_RUNE_INDEX_PATH=off disables persistence.
    runeIndexPath: env.KAT_RUNE_INDEX_PATH
      || fileURLToPath(new URL('./rune-index.jsonl', import.meta.url)),
    // Markets (src/markets.js): listings/trades, 1.5% buyer-side
    // fee. Kill switch KAT_MARKETS_PUBLIC=0; fee recipient
    // defaults to the operator address, tkat1p override only;
    // store beside this gateway unless KAT_MARKETS_STORE_PATH
    // ('off' = in-memory only).
    marketsEnabled: env.KAT_MARKETS_PUBLIC !== '0',
    marketsFeeRecipient: env.KAT_MARKETS_FEE_RECIPIENT
      || MARKETS_FEE_RECIPIENT_DEFAULT,
    marketsStorePath: env.KAT_MARKETS_STORE_PATH
      || fileURLToPath(new URL('./markets-store.json', import.meta.url)),
    marketsWriteRate: Number(env.KAT_MARKETS_WRITE_RATE || 10),
  };
}

export function createGateway(cfg, deps = {}) {
  const rpc = deps.rpc || createRpcClient(cfg);
  const indexer = deps.indexer || new BlockIndexer(rpc, { maxBlocks: cfg.maxBlocks, runeIndexPath: cfg.runeIndexPath, faucetAddress: cfg.faucetAddress || null });
  let timer = null;
  const markets = deps.markets || createMarkets({
    indexer,
    feeRecipient: cfg.marketsFeeRecipient
      || MARKETS_FEE_RECIPIENT_DEFAULT,
    storePath: cfg.marketsStorePath || 'off',
    enabled: cfg.marketsEnabled !== false,
  });

  const label = () => cfg.publicAnchor ? ({
    environment: 'aws-anchor-testnet-gateway',
    network: indexer.chain || 'UNKNOWN',
    warning: 'Live read-only view of the KAT testnet AWS anchor '
      + 'node via TLS gateway. Testnet coins have NO value. '
      + 'Explorer read-only; faucet claim proxied with '
      + 'caps/cooldown. Broadcast relays wallet-signed testnet '
      + 'txs only (chain=test verified). No RPC, no signing, '
      + 'no keys, no wallet/admin methods. Outside audit pending.',
  }) : cfg.publicTunnel ? ({
    environment: 'desktop-testnet-read-only-gateway-tunnel',
    network: indexer.chain || 'UNKNOWN',
    warning: 'Live read-only view of the operator desktop testnet '
      + 'node via tunnel. Testnet coins have NO value. Desktop '
      + 'uptime = gateway uptime. Explorer read-only; faucet '
      + 'claim proxied with caps/cooldown. Broadcast relays '
      + 'wallet-signed testnet txs only (chain=test verified). '
      + 'No RPC, no signing, no keys, no wallet/admin methods. '
      + 'Outside audit still pending.',
  }) : ({
    environment: 'local-read-only-gateway',
    network: indexer.chain || 'UNKNOWN',
    warning: 'Local proof only. Public use needs host, TLS, auth, '
      + 'persistent indexer and outside audit. Chain label is '
      + 'whatever the local node reports (regtest in proof runs).',
  });

  const readLimiter = createRateLimiter(cfg.rateLimit || 120);
  const rateCheck = (ip) => readLimiter.check(ip);
  const rateOk = (ip) => rateCheck(ip).ok;

  function send(req, res, status, obj, extraHeaders) {
    const body = JSON.stringify(obj);
    const headers = {
      'content-type': 'application/json',
      'x-content-type-options': 'nosniff',
      'cache-control': 'no-store',
      'content-security-policy': "default-src 'none'",
      vary: 'Origin',
    };
    const origin = req.headers.origin;
    if (origin && originAllowed(origin, cfg.origins)) {
      headers['access-control-allow-origin'] = origin; // exact echo, never *
      headers['access-control-allow-methods'] = 'GET, POST, OPTIONS';
      headers['access-control-allow-headers'] = 'Content-Type';
    }
    if (extraHeaders) Object.assign(headers, extraHeaders);
    res.writeHead(status, headers);
    res.end(body);
  }
  const fail = (req, res, status, code, extra, headers) =>
    send(req, res, status,
      { ok: false, error: code, ...label(), ...(extra || {}) }, headers);
  // 429 = EDGE throttle: the request never reached the node, the
  // tx was not judged invalid. Say so plainly, with exact
  // Retry-After (seconds, ceil) + retryAfterMs for backoff UX.
  const rateLimited = (req, res, check) => {
    const retryAfterMs = check && check.retryAfterMs
      ? check.retryAfterMs : 1000;
    return fail(req, res, 429, 'RATE_LIMITED', {
      errorClass: 'edge-throttle',
      retryAfterMs,
      detail: 'Too many requests from your connection right now '
        + '— this is the gateway pacing traffic, not the chain '
        + 'rejecting anything. Nothing was broadcast. Wait '
        + Math.ceil(retryAfterMs / 1000) + 's and retry; '
        + 'back off a little more each time if it repeats.',
    }, {
      'retry-after': String(Math.max(1, Math.ceil(retryAfterMs / 1000))),
      'x-ratelimit-limit': String(check ? check.limit : ''),
      'x-ratelimit-remaining': '0',
    });
  };

  const claimLimiter = createRateLimiter(cfg.faucetClaimRate || 5);
  const claimRateCheck = (ip) => claimLimiter.check(ip);
  function faucetBase() {
    const u = new URL(cfg.faucetUrl || 'http://127.0.0.1:18781');
    if (u.protocol !== 'http:' || !LOOPBACK_HOSTS.has(u.hostname)
        || u.username || u.password) throw new Error('FAUCET_URL_MUST_BE_LOOPBACK');
    return u.origin;
  }
  async function faucetProxy(req, res, path, clientIp, bodyObj) {
    let base;
    try { base = faucetBase(); } catch { return fail(req, res, 502, 'FAUCET_UNAVAILABLE'); }
    try {
      const r = await (deps.fetchImpl || fetch)(base + path, {
        method: bodyObj ? 'POST' : 'GET',
        headers: { 'content-type': 'application/json',
          'x-kat-client-ip': clientIp },
        body: bodyObj ? JSON.stringify(bodyObj) : undefined,
        signal: AbortSignal.timeout(20000),
      });
      const text = (await r.text()).slice(0, 65536);
      let obj; try { obj = JSON.parse(text); } catch { obj = null; }
      if (!obj || typeof obj !== 'object') return fail(req, res, 502, 'FAUCET_UNAVAILABLE');
      return send(req, res, r.status, obj);
    } catch { return fail(req, res, 502, 'FAUCET_UNAVAILABLE'); }
  }

  const broadcastLimiter = createRateLimiter(cfg.broadcastRate || 5);
  const broadcastRateCheck = (ip) => broadcastLimiter.check(ip);
  const marketsWriteLimiter = createRateLimiter(cfg.marketsWriteRate || 10);
  const marketsWriteRateCheck = (ip) => marketsWriteLimiter.check(ip);
  // Broadcast is state-changing: stricter than reads. Exact https
  // portal origins from the allowlist only (the interim http portal
  // entries never qualify); local dev origin only when opted in.
  function broadcastOriginAllowed(origin) {
    if (!origin) return false;
    if (cfg.origins.exact.has(origin) && origin.startsWith('https://')) {
      return true;
    }
    // Wallet shells relay their own already-signed Send tx.
    // Broadcast cannot sign or move funds by itself; chain=test
    // + rate limits still gate every relay.
    if (isExtensionOrigin(origin) || isWalletAppOrigin(origin)) return true;
    return cfg.origins.allowLocal && LOCAL_ORIGIN_RE.test(origin);
  }
  async function broadcastTx(req, res, clientIp) {
    if (req.method !== 'POST') return fail(req, res, 405, 'METHOD_NOT_ALLOWED');
    if (!broadcastOriginAllowed(req.headers.origin)) {
      return fail(req, res, 403, 'ORIGIN_NOT_ALLOWED');
    }
    const readGate = rateCheck(clientIp);
    if (!readGate.ok) return rateLimited(req, res, readGate);
    const bcGate = broadcastRateCheck(clientIp);
    if (!bcGate.ok) return rateLimited(req, res, bcGate);
    if (!/^application\/json\b/.test(req.headers['content-type'] || '')) {
      return fail(req, res, 415, 'JSON_ONLY');
    }
    // 65 KB inscription reveal tx is ~131k hex chars; cap with room
    // for commit/reveal overhead, refuse anything larger unread.
    let raw = '';
    for await (const chunk of req) {
      raw += chunk;
      if (raw.length > 270000) return fail(req, res, 413, 'BODY_TOO_LARGE');
    }
    let body; try { body = JSON.parse(raw); } catch { body = null; }
    const badHex = () => fail(req, res, 400, 'BAD_TX_HEX', {
      errorClass: 'client-format',
      detail: 'That is not a complete signed transaction in hex '
        + 'form, so nothing was sent to the node. Rebuild/sign '
        + 'it in your wallet and try again.',
    });
    if (!body || typeof body !== 'object' || Array.isArray(body)
        || Object.keys(body).length !== 1 || typeof body.txHex !== 'string') {
      return badHex();
    }
    const txHex = body.txHex.trim().toLowerCase();
    if (txHex.length < 120 || txHex.length > 262144
        || txHex.length % 2 !== 0 || !/^[0-9a-f]+$/.test(txHex)) {
      return badHex();
    }
    // TESTNET ONLY, verified against the node itself on every call:
    // a mainnet/regtest node behind this gateway refuses outright.
    let info;
    try { info = await rpc('getblockchaininfo'); }
    catch { return fail(req, res, 502, 'UPSTREAM_UNAVAILABLE'); }
    if (!info || info.chain !== 'test') {
      return send(req, res, 403, { ok: false,
        error: 'CHAIN_NOT_TESTNET', ...label(),
        detail: 'broadcast refused: node chain is '
          + (info && info.chain ? String(info.chain) : 'UNKNOWN')
          + ', not test — nothing broadcast' });
    }
    try {
      const txid = await rpc('sendrawtransaction', [txHex]);
      if (typeof txid !== 'string' || !HEX64.test(txid)) {
        return fail(req, res, 502, 'UPSTREAM_UNAVAILABLE');
      }
      return send(req, res, 200, { ok: true, ...label(), txid,
        network: 'testnet', chain: 'test' });
    } catch (e) {
      // Node rejected the tx (bad signature, fee, dust, ...).
      // Relay the RPC code + a plain-language mapped reason —
      // never the raw upstream message. errorClass separates
      // this node rejection (-26 etc.) from a 429 edge throttle.
      const rpcCode = e && Number.isInteger(e.rpcCode) ? e.rpcCode : null;
      const plain = plainNodeReject(rpcCode, e && e.rpcMessage);
      return send(req, res, 400, { ok: false,
        error: 'BROADCAST_REJECTED', ...label(),
        errorClass: 'node-rejection',
        rpcCode, reason: plain.reason, detail: plain.detail });
    }
  }

  async function handle(req, res) {
    if ((req.url || '').length > 512) return fail(req, res, 414, 'URI_TOO_LONG');
    let path;
    try { path = new URL(req.url, 'http://127.0.0.1').pathname; }
    catch { return fail(req, res, 400, 'BAD_URL'); }
    const clientIp = (cfg.trustCfIp
      && typeof req.headers['cf-connecting-ip'] === 'string'
      && /^[0-9a-fA-F.:]{3,45}$/.test(req.headers['cf-connecting-ip']))
      ? req.headers['cf-connecting-ip']
      : (req.socket.remoteAddress || 'unknown');
    const faucetRoute = path === '/api/faucet/claim'
      || path === '/api/faucet/status'
      || /^\/api\/address\/tkat1[a-z0-9]+\/balance$/.test(path);
    if (path.startsWith('/markets/')) {
      let query;
      try { query = new URL(req.url, 'http://127.0.0.1').searchParams; }
      catch { query = new URLSearchParams(); }
      return markets.handle(req, res, path, {
        send, fail, label, clientIp, query, rateOk,
        rateCheck, writeRateCheck: marketsWriteRateCheck,
        rateLimited,
        writeRateOk: (ip) => marketsWriteRateCheck(ip).ok,
        readOriginOk: (o) => originAllowed(o, cfg.origins),
        // State-changing: same exact-Origin gate as broadcast
        // (https portal + wallet shells; never missing/local
        // unless local origin was explicitly opted in).
        writeOriginOk: (o) => broadcastOriginAllowed(o),
      });
    }
    if (path === '/api/tx/broadcast' && cfg.broadcastEnabled !== false) {
      if (req.method === 'OPTIONS') {
        if (!broadcastOriginAllowed(req.headers.origin)) {
          return fail(req, res, 403, 'ORIGIN_NOT_ALLOWED');
        }
        return send(req, res, 204, {});
      }
      return broadcastTx(req, res, clientIp);
    }
    if (req.method === 'OPTIONS' && faucetRoute) {
      if (!req.headers.origin || !originAllowed(req.headers.origin, cfg.origins)) {
        return fail(req, res, 403, 'ORIGIN_NOT_ALLOWED');
      }
      return send(req, res, 204, {});
    }
    if (faucetRoute && cfg.faucetEnabled !== false) {
      // Claim is state-changing: exact allowlisted Origin required
      // (CSRF gate), tkat1 only, strict claim rate, caps/cooldown
      // enforced by the faucet service itself.
      if (!req.headers.origin || !originAllowed(req.headers.origin, cfg.origins)) {
        return fail(req, res, 403, 'ORIGIN_NOT_ALLOWED');
      }
      const faucetGate = rateCheck(clientIp);
      if (!faucetGate.ok) return rateLimited(req, res, faucetGate);
      if (path === '/api/faucet/claim') {
        if (!claimOriginAllowed(req.headers.origin, cfg.origins)) {
          return fail(req, res, 403, 'ORIGIN_NOT_ALLOWED');
        }
        if (req.method !== 'POST') return fail(req, res, 405, 'METHOD_NOT_ALLOWED');
        const claimGate = claimRateCheck(clientIp);
        if (!claimGate.ok) return rateLimited(req, res, claimGate);
        if (!/^application\/json\b/.test(req.headers['content-type'] || '')) {
          return fail(req, res, 415, 'JSON_ONLY');
        }
        let raw = '';
        for await (const chunk of req) {
          raw += chunk;
          if (raw.length > 1024) return fail(req, res, 413, 'BODY_TOO_LARGE');
        }
        let body; try { body = JSON.parse(raw); } catch { body = null; }
        const address = body && typeof body.address === 'string'
          ? body.address.trim() : '';
        // tkat1p taproot (64 chars) or tkat1q segwit v0 P2WPKH
        // (44) / P2WSH (64) — shape gate only; the faucet does the
        // real bech32/bech32m checksum validation (F-5).
        if (!/^tkat1(?:p[ac-hj-np-z02-9]{58}|q(?:[ac-hj-np-z02-9]{38}|[ac-hj-np-z02-9]{58}))$/.test(address)) {
          return send(req, res, 400, { ok: false, reason: 'bad-address',
            detail: 'tkat1 testnet address only — nothing sent' });
        }
        return faucetProxy(req, res, path, clientIp, { address });
      }
      if (req.method !== 'GET') return fail(req, res, 405, 'METHOD_NOT_ALLOWED');
      return faucetProxy(req, res, path, clientIp, null);
    }
    if (req.method !== 'GET') return fail(req, res, 405, 'METHOD_NOT_ALLOWED');
    if (!originAllowed(req.headers.origin, cfg.origins)) {
      return fail(req, res, 403, 'ORIGIN_NOT_ALLOWED');
    }
    const readGate2 = rateCheck(clientIp);
    if (!readGate2.ok) return rateLimited(req, res, readGate2);
    const parts = path.split('/').filter(Boolean).map(decodeURIComponent);

    try {
      if (path === '/health') {
        return send(req, res, 200, {
          ok: indexer.state === 'synced', ...label(),
          indexerState: indexer.state, indexerHeight: indexer.height,
          bestHash: indexer.bestHash, updatedAt: indexer.updatedAt,
          chains: indexer.chain ? [indexer.chain] : [],
          readOnly: cfg.broadcastEnabled === false,
          txBroadcast: cfg.broadcastEnabled !== false,
          faucetClaim: cfg.faucetEnabled !== false,
        });
      }
      if (path === '/api/mempool') {
        const [mempool, raw] = await Promise.all([
          rpc('getmempoolinfo'),
          rpc('getrawmempool', [true]).catch(() => ({})),
        ]);
        return send(req, res, 200, {
          ok: true, ...label(), ...buildMempoolView(raw, mempool),
          readOnly: cfg.broadcastEnabled === false,
          txBroadcast: cfg.broadcastEnabled !== false,
        });
      }
      if (path === '/status' || path === '/api/status') {
        const [info, mempool, net, fee] = await Promise.all([
          rpc('getblockchaininfo'), rpc('getmempoolinfo'),
          rpc('getnetworkinfo').catch(() => null),
          rpc('estimatesmartfee', [6]).catch(() => null),
        ]);
        // feerate is KAT/kvB; Katoshi/vB = feerate * 1e5 (display;
        // feeRateSatPerVb JSON field kept for compatibility). Null when the
        // node has no estimate (quiet testnet) — never invented.
        const feeRateSatPerVb = fee && typeof fee.feerate === 'number'
          && fee.feerate > 0 ? Math.ceil(fee.feerate * 1e5 * 100) / 100
          : null;
        return send(req, res, 200, {
          ok: true, ...label(), chain: info.chain,
          height: info.blocks, headers: info.headers,
          bestHash: info.bestblockhash,
          initialBlockDownload: info.initialblockdownload,
          peers: net ? net.connections : null,
          mempoolTx: mempool.size,
          // Global indexed inscription count (Explorer card);
          // 0 is honest when none indexed yet.
          inscriptionCount: indexer.inscriptions
            ? indexer.inscriptions.size : 0,
          indexerState: indexer.state, indexerHeight: indexer.height,
          indexerUpdatedAt: indexer.updatedAt,
          feeRateSatPerVb,
          feeRateKatoshiPerVb: feeRateSatPerVb,
          forgeFeeRecipient: cfg.forgeFeeRecipient || null,
          forgeFeeModel: 'inscribe 0.05 KAT/KB + network Katoshi/vB; forge a KatRune (etch) 0.001 KAT flat + network',
          readOnly: cfg.broadcastEnabled === false,
          txBroadcast: cfg.broadcastEnabled !== false,
          faucetClaim: cfg.faucetEnabled !== false,
          markets: markets.counts(),
        });
      }
      // Data endpoints refuse unless the indexer is synced: stale
      // or partial answers dressed as truth are worse than a 502.
      const dataRoute = ['block', 'blocks', 'txs', 'search', 'address', 'inscription', 'inscriptions', 'runes', 'rune', 'katrunes', 'katrune', 'content', 'preview', 'r', 'domains', 'domain'].includes(parts[0]);
      if (dataRoute && indexer.state !== 'synced') {
        return fail(req, res, 502, 'INDEXER_NOT_SYNCED');
      }
      const limitParam = () => {
        let n = 10;
        try {
          const raw = new URL(req.url, 'http://127.0.0.1')
            .searchParams.get('limit');
          if (raw !== null && /^\d{1,3}$/.test(raw)) n = Number(raw);
        } catch { /* default */ }
        return Math.min(50, Math.max(1, n));
      };
      if (parts[0] === 'blocks' && parts.length === 1) {
        return send(req, res, 200, {
          ok: true, ...label(), indexerHeight: indexer.height,
          blocks: indexer.latestBlocks(limitParam()),
        });
      }
      if (parts[0] === 'txs' && parts.length === 1) {
        return send(req, res, 200, {
          ok: true, ...label(), indexerHeight: indexer.height,
          txs: indexer.latestTxs(limitParam()),
        });
      }
      if (parts[0] === 'search' && parts.length === 2) {
        const q = parts[1].trim();
        if (/^\d{1,10}$/.test(q)) {
          const hash = indexer.hashByHeight.get(Number(q));
          if (!hash) return fail(req, res, 404, 'BLOCK_NOT_FOUND');
          return send(req, res, 200, { ok: true, ...label(),
            kind: 'block', block: indexer.blockView(hash) });
        }
        if (q.toLowerCase().endsWith('.kat')) {
          const domain = indexer.resolveKatDomain(q);
          if (!domain) {
            return send(req, res, 400, { ok: false,
              error: 'BAD_DOMAIN_NAME', ...label(),
              reason: normalizeKatDomainLookup(q).reason });
          }
          return send(req, res, 200, { ok: true, ...label(),
            kind: 'domain', indexerHeight: indexer.height, domain });
        }
        if (isInscriptionId(q.toLowerCase())) {
          const insc = indexer.inscriptions
            ? indexer.inscriptions.get(q.toLowerCase()) : null;
          if (!insc) return fail(req, res, 404, 'INSCRIPTION_NOT_FOUND');
          return send(req, res, 200, { ok: true, ...label(),
            kind: 'inscription', indexerHeight: indexer.height,
            inscription: indexer.inscriptionView(insc) });
        }
        if (HEX64.test(q.toLowerCase())) {
          const hex = q.toLowerCase();
          if (indexer.txs.has(hex)) {
            return send(req, res, 200, { ok: true, ...label(),
              kind: 'tx', tx: indexer.txView(hex) });
          }
          if (indexer.blocks.has(hex)) {
            return send(req, res, 200, { ok: true, ...label(),
              kind: 'block', block: indexer.blockView(hex) });
          }
          return fail(req, res, 404, 'NOT_FOUND');
        }
        if (/^(tkat1|kat1)[a-zA-Z0-9]{8,84}$/.test(q)) {
          return send(req, res, 200, { ok: true, ...label(),
            kind: 'address', indexerHeight: indexer.height,
            ...indexer.addressView(q) });
        }
        return fail(req, res, 400, 'BAD_SEARCH_QUERY');
      }
      if (parts[0] === 'block' && parts.length === 2) {
        const q = parts[1];
        let hash = null;
        if (/^\d{1,10}$/.test(q)) hash = indexer.hashByHeight.get(Number(q));
        else if (HEX64.test(q)) hash = q;
        else return fail(req, res, 400, 'BAD_BLOCK_REF');
        const view = hash && indexer.blockView(hash);
        if (!view) return fail(req, res, 404, 'BLOCK_NOT_FOUND');
        return send(req, res, 200, {
          ok: true, ...label(), block: view,
        });
      }
      if (parts[0] === 'tx' && parts.length === 2) {
        const txid = parts[1].toLowerCase();
        if (!HEX64.test(txid)) return fail(req, res, 400, 'BAD_TXID');
        const hit = indexer.state === 'synced'
          ? indexer.txs.get(txid) : null;
        if (!hit) {
          // Confirmation polling: a just-broadcast tx lives in the
          // mempool before the indexer sees it in a block. Ask the
          // node directly; 0 confirmations is the honest answer.
          let rawTx = null;
          try { rawTx = await rpc('getrawtransaction', [txid, true]); }
          catch { rawTx = null; }
          if (!rawTx || rawTx.txid !== txid) {
            return fail(req, res, 404, 'TX_NOT_FOUND');
          }
          const conf = Number.isInteger(rawTx.confirmations)
            ? rawTx.confirmations : 0;
          let entry = null;
          if (conf === 0) {
            try { entry = await rpc('getmempoolentry', [txid]); }
            catch { entry = null; }
          }
          const vin = rawTx.vin.map((v) => {
            if (v.coinbase) return { coinbase: true };
            const prev = indexer.prevOut
              ? indexer.prevOut(v.txid, v.vout) : null;
            return { txid: v.txid, vout: v.vout,
              address: prev ? prev.address : null,
              type: prev ? prev.type : null,
              valueSat: prev ? prev.valueSat : null };
          });
          const vout = rawTx.vout.map((o, i) => ({
            n: i, valueSat: Math.round(o.value * 1e8),
            address: (o.scriptPubKey || {}).address
              || ((o.scriptPubKey || {}).addresses || [])[0] || null,
            type: (o.scriptPubKey || {}).type || null,
          }));
          const totalOutSat = vout.reduce((s, o) => s + o.valueSat, 0);
          const feeSat = entry && entry.fees
            && typeof entry.fees.base === 'number'
            ? Math.round(entry.fees.base * 1e8) : null;
          const vsize = typeof rawTx.vsize === 'number'
            ? rawTx.vsize
            : (entry && typeof entry.vsize === 'number'
              ? entry.vsize : null);
          return send(req, res, 200, {
            ok: true, ...label(),
            tx: {
              txid, height: null, blockHash: rawTx.blockhash || null,
              blockTime: rawTx.blocktime || null,
              confirmations: conf, inMempool: conf === 0,
              coinbase: !!(rawTx.vin[0] && rawTx.vin[0].coinbase),
              size: typeof rawTx.size === 'number' ? rawTx.size : null,
              vsize,
              weight: typeof rawTx.weight === 'number'
                ? rawTx.weight : null,
              totalInSat: feeSat !== null ? totalOutSat + feeSat : null,
              totalOutSat, feeSat,
              feeRateSatPerVb: feeSat !== null && vsize
                ? Math.round(feeSat / vsize * 100) / 100 : null,
              ancestorFeeRateSatPerVb: entry && entry.fees
                && typeof entry.fees.ancestor === 'number'
                && entry.ancestorsize
                ? Math.round(entry.fees.ancestor * 1e8
                  / entry.ancestorsize * 100) / 100 : null,
              mempoolTime: entry && typeof entry.time === 'number'
                ? entry.time : null,
              bip125Replaceable: entry
                ? entry['bip125-replaceable'] === true : null,
              vin, vout,
            },
          });
        }
        return send(req, res, 200, {
          ok: true, ...label(), tx: indexer.txView(txid),
        });
      }
      if (parts[0] === 'address' && parts.length === 2) {
        const address = parts[1];
        if (!ADDRESS_RE.test(address)) return fail(req, res, 400, 'BAD_ADDRESS', {
          errorClass: 'client-format',
          detail: 'That is not a valid KAT testnet address '
            + '(tkat1...). Check for typos and try again.',
        });
        const q = new URL(req.url, 'http://127.0.0.1').searchParams;
        let page = {};
        const rawLimit = q.get('utxo_limit');
        if (rawLimit !== null) {
          if (!/^\d{1,4}$/.test(rawLimit) || Number(rawLimit) < 1) {
            return fail(req, res, 400, 'BAD_UTXO_LIMIT', {
              errorClass: 'client-format',
              detail: 'utxo_limit must be a whole number 1-500.',
            });
          }
          page.limit = Math.min(UTXO_PAGE_MAX, Number(rawLimit));
        }
        const rawCursor = q.get('utxo_cursor');
        if (rawCursor !== null) {
          const cursor = decodeUtxoCursor(rawCursor);
          if (!cursor) return fail(req, res, 400, 'BAD_UTXO_CURSOR', {
            errorClass: 'client-format',
            detail: 'That pagination cursor is not valid. Start '
              + 'again without utxo_cursor, then follow '
              + 'utxosNextCursor page by page — do not sweep from '
              + 'a partial UTXO list.',
          });
          page.cursor = cursor;
        }
        return send(req, res, 200, {
          ok: true, ...label(), indexerHeight: indexer.height,
          ...indexer.addressView(address, page),
        });
      }
      const inscRoute = (parts[0] === 'inscription'
            && (parts.length === 2
              || (parts.length === 3 && parts[2] === 'content')))
          || ((parts[0] === 'content' || parts[0] === 'preview')
            && parts.length === 2)
          || (parts[0] === 'r' && parts.length === 3
            && parts[1] === 'inscription');
      if (inscRoute) {
        const id = (parts[0] === 'r' ? parts[2] : parts[1]).toLowerCase();
        if (!isInscriptionId(id)) {
          return fail(req, res, 400, 'BAD_INSCRIPTION_ID');
        }
        const insc = indexer.inscriptions
          ? indexer.inscriptions.get(id) : null;
        if (!insc) return fail(req, res, 404, 'INSCRIPTION_NOT_FOUND');
        if (parts[0] === 'r') {
          return send(req, res, 200, {
            ok: true, ...label(), indexerHeight: indexer.height,
            inscription: indexer.inscriptionView(insc),
          });
        }
        if (parts[0] === 'preview') {
          if (!insc.content) {
            return fail(req, res, 413, 'CONTENT_OVERSIZED_NOT_STORED');
          }
          const pct = contentTypeBase(insc.contentType);
          const src = '/content/' + id;
          if (pct === 'text/html' || pct === 'application/xhtml+xml') {
            // Reveal preview: raw single-file HTML, scripts allowed
            // ONLY inside an opaque-origin sandbox (no
            // allow-same-origin anywhere: portal iframe is
            // sandbox="allow-scripts", this CSP repeats it).
            // Inline code + same-gateway /content recursion only;
            // no external network, forms, or base hijack.
            res.writeHead(200, {
              'content-type': 'text/html;charset=utf-8',
              'content-length': insc.content.length,
              'x-content-type-options': 'nosniff',
              'cache-control': 'no-store',
              'content-security-policy': "sandbox allow-scripts; "
                + "default-src 'none'; script-src 'unsafe-inline' 'self'; "
                + "style-src 'unsafe-inline' 'self'; "
                + "img-src 'self' data: blob:; media-src 'self' data: blob:; "
                + "font-src 'self' data:; connect-src 'self'; "
                + "frame-src 'self'; base-uri 'none'; form-action 'none'",
              'access-control-allow-origin': '*',
              vary: 'Origin', 'x-kat-inscription-id': id,
              'x-kat-content-type': safeContentType(insc.contentType),
            });
            return res.end(insc.content);
          }
          // Full-viewport render + real Preview/Content links on
          // the page itself (2026-12-24, matches reveal service).
          const bar = '<div style="display:flex;gap:14px;align-items:center;'
            + 'padding:10px 14px;background:#0b0b0b;'
            + 'border-bottom:1px solid #222;font:700 14px system-ui">'
            + `<a href="/preview/${id}" aria-current="page" style="color:#fff;background:#e10618;padding:7px 16px;border-radius:8px;text-decoration:none">Preview</a>`
            + `<a href="${src}" style="color:#fff;border:2px solid #e10618;padding:5px 14px;border-radius:8px;text-decoration:none">Content / Raw</a>`
            + '<span style="color:#888;font-weight:400;overflow:hidden;'
            + `text-overflow:ellipsis;white-space:nowrap">${id}</span></div>`;
          const fill = 'width:100%;height:calc(100vh - 45px);border:0;'
            + 'display:block;background:#000';
          const body = pct === 'image/svg+xml'
            ? `<iframe sandbox="allow-scripts" src="${src}" style="${fill}"></iframe>`
            : /^image\//.test(pct)
            ? '<div style="display:grid;place-items:center;'
              + 'height:calc(100vh - 45px);background:#000">'
              + `<img src="${src}" alt="inscription content" `
              + 'style="max-width:100%;max-height:100%;object-fit:contain"></div>'
            : /^audio\//.test(pct)
              ? '<div style="display:grid;place-items:center;'
                + `height:calc(100vh - 45px)"><audio controls src="${src}"></audio></div>`
              : /^video\//.test(pct)
                ? `<video controls playsinline src="${src}" style="${fill};object-fit:contain"></video>`
                : /^(text\/|application\/(json|javascript))/.test(pct)
                  ? '<pre style="white-space:pre-wrap;word-break:break-word;'
                    + 'margin:0;padding:18px;font:14px/1.65 ui-monospace,monospace">'
                    + `${insc.content.toString('utf8')
                      .replace(/&/g, '&amp;').replace(/</g, '&lt;')
                      .slice(0, 65536)}</pre>`
                  : `<p>Content type ${pct.replace(/[<>&"]/g, '') || 'UNKNOWN'}`
                    + ` \u2014 <a href="${src}">Content / Raw</a></p>`;
          const page = '<!doctype html><meta charset="utf-8">'
            + '<meta name="viewport" content="width=device-width,initial-scale=1">'
            + `<title>Preview ${id}</title>`
            + '<body style="margin:0;background:#000;color:#cffafe;font-family:system-ui">'
            + bar + body + '</body>';
          const pHeaders = {
            'content-type': 'text/html;charset=utf-8',
            'content-length': Buffer.byteLength(page),
            'x-content-type-options': 'nosniff',
            'cache-control': 'no-store',
            'content-security-policy': "sandbox allow-scripts; default-src 'none'; "
              + "img-src 'self' data:; media-src 'self'; "
              + "frame-src 'self'; style-src 'unsafe-inline'",
            vary: 'Origin', 'x-kat-inscription-id': id,
            'x-kat-content-type': safeContentType(insc.contentType),
          };
          const pOrigin = req.headers.origin;
          if (pOrigin && originAllowed(pOrigin, cfg.origins)) {
            pHeaders['access-control-allow-origin'] = pOrigin;
            pHeaders['access-control-allow-methods'] = 'GET, OPTIONS';
            pHeaders['access-control-allow-headers'] = 'Content-Type';
          }
          res.writeHead(200, pHeaders);
          return res.end(page);
        }
        if (parts[0] === 'content'
            || (parts.length === 3 && parts[2] === 'content')) {
          if (!insc.content) {
            return fail(req, res, 413, 'CONTENT_OVERSIZED_NOT_STORED');
          }
          // Raw inscribed bytes: exact content-type only when it is
          // a bare type/subtype, CSP sandbox so inscribed HTML can
          // never run in the gateway/portal origin.
          const ct = safeContentType(insc.contentType);
          const headers = {
            'content-type': ct, 'content-length': insc.content.length,
            'x-content-type-options': 'nosniff',
            'cache-control': 'no-store',
            'content-security-policy': 'sandbox', vary: 'Origin',
            'x-kat-inscription-id': id,
            'x-kat-content-sha256': insc.sha256,
          };
          headers['access-control-allow-origin'] = '*';
          const origin = req.headers.origin;
          if (origin && originAllowed(origin, cfg.origins)) {
            headers['access-control-allow-origin'] = origin;
            headers['access-control-allow-methods'] = 'GET, OPTIONS';
            headers['access-control-allow-headers'] = 'Content-Type';
          }
          res.writeHead(200, headers);
          return res.end(insc.content);
        }
        return send(req, res, 200, {
          ok: true, ...label(), indexerHeight: indexer.height,
          inscription: indexer.inscriptionView(insc, { withContent: true }),
        });
      }
      if (parts[0] === 'inscriptions' && parts.length === 1) {
        return send(req, res, 200, {
          ok: true, ...label(), indexerHeight: indexer.height,
          ...(indexer.allInscriptions
            ? indexer.allInscriptions()
            : { inscriptionCount: 0, inscriptions: [],
                inscriptionsTruncated: false }),
        });
      }
      if (parts[0] === 'domains' && parts.length === 1) {
        let cap = 100;
        try {
          const raw = new URL(req.url, 'http://127.0.0.1')
            .searchParams.get('limit');
          if (raw !== null && /^\d{1,3}$/.test(raw)) {
            cap = Math.min(100, Math.max(1, Number(raw)));
          }
        } catch { /* default cap */ }
        return send(req, res, 200, {
          ok: true, ...label(), indexerHeight: indexer.height,
          ...indexer.listKatDomains(cap),
        });
      }
      if (parts[0] === 'domain' && parts.length === 2) {
        const domain = indexer.resolveKatDomain(parts[1]);
        if (!domain) {
          return send(req, res, 400, { ok: false,
            error: 'BAD_DOMAIN_NAME', ...label(),
            reason: normalizeKatDomainLookup(parts[1]).reason });
        }
        return send(req, res, 200, {
          ok: true, ...label(), indexerHeight: indexer.height,
          ...domain,
        });
      }
      // KATRUNES display alias (2026-12-29): /katrunes is the same
      // handler as canonical /runes; JSON fields stay runes/runeCount.
      if ((parts[0] === 'runes' || parts[0] === 'katrunes') && parts.length === 1) {
        const runes = indexer.listRunes();
        return send(req, res, 200, {
          ok: true, ...label(), indexerHeight: indexer.height,
          runeCount: runes.length, runes,
        });
      }
      if ((parts[0] === 'rune' || parts[0] === 'katrune') && parts.length === 2) {
        const rune = indexer.getRune(parts[1]);
        if (!rune) return fail(req, res, 404, 'RUNE_NOT_FOUND');
        return send(req, res, 200, {
          ok: true, ...label(), indexerHeight: indexer.height, rune,
        });
      }
      if (parts[0] === 'address' && parts.length === 3
          && (parts[2] === 'runes' || parts[2] === 'katrunes')) {
        const address = parts[1];
        if (!ADDRESS_RE.test(address)) {
          return fail(req, res, 400, 'BAD_ADDRESS');
        }
        return send(req, res, 200, {
          ok: true, ...label(), indexerHeight: indexer.height,
          ...indexer.addressRunes(address),
        });
      }
      if (parts[0] === 'address' && parts.length === 3
          && parts[2] === 'domains') {
        const address = parts[1];
        if (!ADDRESS_RE.test(address)) {
          return fail(req, res, 400, 'BAD_ADDRESS');
        }
        return send(req, res, 200, {
          ok: true, ...label(), indexerHeight: indexer.height,
          ...indexer.addressKatDomains(address),
        });
      }
      if (parts[0] === 'address' && parts.length === 3
          && parts[2] === 'inscriptions') {
        const address = parts[1];
        if (!ADDRESS_RE.test(address)) {
          return fail(req, res, 400, 'BAD_ADDRESS');
        }
        return send(req, res, 200, {
          ok: true, ...label(), indexerHeight: indexer.height,
          ...(indexer.addressInscriptions
            ? indexer.addressInscriptions(address)
            : { address, inscriptionCount: 0, inscriptions: [],
                inscriptionsTruncated: false }),
        });
      }
      return fail(req, res, 404, 'NOT_FOUND');
    } catch (e) {
      return fail(req, res, 502, 'UPSTREAM_UNAVAILABLE');
    }
  }

  const server = createServer((req, res) => {
    handle(req, res).catch(() => {
      try { fail(req, res, 502, 'UPSTREAM_UNAVAILABLE'); } catch { /* closed */ }
    });
  });
  server.headersTimeout = 10000;
  server.requestTimeout = 15000;

  return {
    server, indexer, rpc, markets,
    async start() {
      await indexer.syncOnce();
      timer = setInterval(() => {
        indexer.syncOnce().then(() => markets.refresh()).catch(() => {});
      }, cfg.pollMs);
      timer.unref();
      // Port auto-detect: if the chosen port is held by another
      // program (e.g. superbot.exe held 18787), try the next ports
      // instead of failing - and NEVER kill the holder. Port 0
      // (tests) keeps single-try ephemeral behaviour.
      const firstPort = cfg.port;
      const attempts = firstPort === 0 ? 1 : 10;
      let lastErr = null;
      for (let i = 0; i < attempts; i++) {
        const tryPort = firstPort === 0 ? 0 : firstPort + i;
        try {
          await new Promise((res2, rej) => {
            const onErr = (e) => { server.removeListener('listening', onOk); rej(e); };
            const onOk = () => { server.removeListener('error', onErr); res2(); };
            server.once('error', onErr);
            server.once('listening', onOk);
            server.listen(tryPort, '127.0.0.1');
          });
          cfg.port = server.address().port;
          if (cfg.port !== firstPort) {
            console.log(`gateway port ${firstPort} was busy - using ${cfg.port} instead `
              + '(holder left untouched)');
          }
          return server.address();
        } catch (e) {
          lastErr = e;
          if (e.code !== 'EADDRINUSE') throw e;
          console.log(`gateway port ${tryPort} is held by another program - trying next`);
        }
      }
      throw lastErr;
    },
    async stop() {
      if (timer) clearInterval(timer);
      await new Promise((res2) => server.close(res2));
    },
  };
}

const isMain = process.argv[1]
  && resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  const cfg = configFromEnv();
  const gw = createGateway(cfg);
  gw.start().then((addr) => {
    // No credentials, no cookie path contents: bind + label only.
    console.log(`kat testnet gateway (local read-only proof) `
      + `http://127.0.0.1:${addr.port} chain=${gw.indexer.chain || 'UNKNOWN'} `
      + `indexer=${gw.indexer.state} height=${gw.indexer.height}`);
    console.log('Public deployment still needs host/TLS/auth/persistent '
      + 'indexer/outside audit. Ctrl-C to stop.');
  }).catch((e) => {
    console.error('gateway failed to start:', e.message);
    process.exit(1);
  });
  process.on('SIGINT', () => gw.stop().then(() => process.exit(0)));
  process.on('SIGTERM', () => gw.stop().then(() => process.exit(0)));
}
