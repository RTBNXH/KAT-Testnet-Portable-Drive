/* KAT testnet markets (gateway) — listings / trades, TESTNET ONLY.
 *
 * Model (ordinals-marketplace standard, adapted for the 1.5%
 * buyer-side fee locked 2026-12-01; reconciled 2026-12-18 with
 * the KATORDINALS wallet signMarketPsbt packet v4 — see
 * katordinals-wallet/provider/PROVIDER-API.md):
 *  - Seller signs the asset input with SIGHASH_SINGLE|
 *    ANYONECANPAY (0x83, taproot key-path). Canonical submitted
 *    PSBT (BIP174 v0) is the wallet dummy-template: inputs
 *    [0] dummy placeholder (txid 00..0, vout 4294967295, empty
 *    PSBT input map — the buyer replaces it with a real dummy
 *    UTXO), [1] seller asset UTXO (witnessUtxo + sighashType
 *    0x83 + tapKeySig); outputs [0] asset postage back to
 *    seller (amount = asset UTXO value; template only — the
 *    buyer rewrites it to dummy+postage to themselves, which
 *    0x83 does not commit), [1] priceSat -> seller (the output
 *    SINGLE commits, at the asset input's index), [2] feeSat
 *    (exactly ceil(1.5% of price)) -> MARKETS_FEE_RECIPIENT.
 *    The 64-byte seller signature is stored as sellerSigHex on
 *    the listing so a buyer can complete the sale through the
 *    wallet buy packet without re-parsing the PSBT.
 *  - Backward compat: the pre-reconciliation 1-input form
 *    (input [0] asset; outputs [0] price, [1] fee) is still
 *    accepted and validated the same way, and its sellerSigHex
 *    is stored too — but it is NOT completable through the
 *    wallet buy packet (seller sig commits output 0, not 1);
 *    such listings should be cancelled and re-listed.
 *  - Buyer construction (portal/wallet, not this gateway):
 *    replace the dummy placeholder with a buyer dummy input,
 *    keep asset input/output indices 1/1, append payment
 *    inputs, runestone (rune only) + change outputs.
 *  - Honest limit: SINGLE commits only the seller-payment
 *    output, so the fee output in the listing PSBT is a
 *    validated template, not consensus-enforced against a
 *    buyer who hand-builds a tx without it. Sale detection
 *    therefore verifies the fee output in the ACTUAL sale tx
 *    and records feeVerified true/false on the trade; it
 *    never claims a fee was paid when it was not.
 *  - Nothing here signs, holds keys, or broadcasts. Listing
 *    is free; cancel is a seller BIP340 signature proof over
 *    a canonical message (no tx, no fee).
 *  - BEARER-SIGNATURE LIMIT (honest): the 0x83 seller sig is
 *    a bearer instrument. It commits only the price output,
 *    so ANYONE holding it can fill the listing at the listed
 *    price while the asset UTXO is unspent — cancel/expiry
 *    are gateway policy, NOT consensus revocation, and no
 *    Bitcoin tx field gives the sig an expiry (locktime is
 *    earliest-valid, nSequence is a relative delay). The
 *    only true revocation is the seller spending/moving the
 *    asset UTXO. Mitigation here is exposure control, not
 *    binding: psbtBase64/sellerSigHex are NEVER in a listing
 *    view (active, sold, cancelled, expired, all, list and
 *    cancel responses alike — only sellerSigPresent), the
 *    stored sig is purged on seller-cancel and on expiry,
 *    and the sig is revealed only via POST /markets/reveal
 *    at buy time (below). A buyer who was revealed the sig
 *    while active can still hold/share/reuse it after a
 *    later cancel until the UTXO moves; reveal cannot
 *    cryptographically bind it to that buyer (wallet
 *    signMessage is locked by design, so reveal takes a
 *    buyerAddress claim, not a proof of control — it is
 *    scrape-friction + a closed post-cancel window, not an
 *    authorization boundary against a determined scraper
 *    of an ACTIVE listing).
 *  - Asset ownership is checked against the gateway indexer
 *    (inscription location/owner, rune outpoint balance,
 *    UTXO set). Confirmed chain only: a mempool spend of the
 *    listing UTXO is invisible until it confirms.
 *
 * Routes (wired by tools/testnet-gateway.mjs):
 *  GET  /markets/listings  ?status=active|sold|cancelled|
 *       expired|all &seller= &assetType=inscription|rune
 *       &limit= (cap 100). Active is the default. Listing
 *       views NEVER carry psbtBase64/sellerSigHex (bearer
 *       sig, see above); sellerSigPresent says whether the
 *       gateway still holds a revealable sig.
 *  POST /markets/reveal    {listingId, buyerAddress}
 *       exact-Origin + write rate limit. Reveals
 *       {sellerSigHex, psbtBase64} ONLY while the listing
 *       is active, unexpired, chain=test, indexer synced
 *       and the asset UTXO still unspent; buyer != seller.
 *       Cancelled/expired/sold/unknown all refuse the same
 *       way and reveal nothing.
 *  POST /markets/list      {sellerAddress, assetType,
 *       assetId, runeAmount?, priceSat, expiresAt,
 *       psbtBase64, sellerSigHex?} exact-Origin + write rate
 *       limit, chain=test + indexer synced required.
 *       sellerSigHex, if sent, must equal the PSBT tapKeySig;
 *       the stored listing always carries sellerSigHex +
 *       psbtModel ('wallet-dummy-template' | 'legacy-1input').
 *  POST /markets/cancel    seller BIP340 proof, two forms:
 *       wallet: {listingId, sellerAddress, signatureHex,
 *       message, nonce, expiresAt} where message is the
 *       wallet canonical "KATORDINALS MARKET CANCEL v1" text
 *       (rebuilt here from the listing + nonce + expiresAt
 *       and required to match byte-for-byte; sha256(message)
 *       is the signed msg32; expiresAt is ms, <=10 min out);
 *       legacy: {listingId, sellerAddress, issuedAt,
 *       signatureHex} over "KAT-MARKETS-CANCEL:v1:<listingId>:
 *       <seller>:<issuedAt>" (sha256 is the signed msg32).
 *  GET  /markets/trades    newest first, cap 100.
 *
 * Env (read by the gateway, passed in as options):
 *  KAT_MARKETS_PUBLIC=0    kill switch (routes 404)
 *  KAT_MARKETS_FEE_RECIPIENT  tkat1p override; default is the
 *       operator fee address below. Invalid = markets off.
 *  KAT_MARKETS_STORE_PATH  JSON store file (atomic rewrite);
 *       'off' = in-memory only (tests / local proof).
 *  KAT_MARKETS_WRITE_RATE  list+cancel per min per IP (10).
 */
import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync, renameSync, existsSync }
  from 'node:fs';

export const MARKETS_FEE_RECIPIENT_DEFAULT =
  'tkat1p7tcc4f0hgaxnta4c2lhmp44azwjerzcu9cnmzyxu0cmedwgcv7qqsmnajj';
export const MARKETS_FEE_BPS = 150; // 1.5%
export const MARKETS_SIGHASH = 0x83; // SINGLE | ANYONECANPAY
export const MARKETS_MIN_PRICE_SAT = 22000; // fee output >= 330 dust
export const MARKETS_MAX_PRICE_SAT = 2100000000000000; // 21M KAT
export const MARKETS_MAX_EXPIRY_SEC = 30 * 24 * 3600;
export const MARKETS_MIN_EXPIRY_SEC = 600;
export const MARKETS_MAX_ACTIVE_PER_SELLER = 100;
export const MARKETS_DUMMY_PLACEHOLDER_TXID = '00'.repeat(32);
export const MARKETS_DUMMY_PLACEHOLDER_VOUT = 4294967295;
const DUST_SAT = 330;
const COINBASE_MATURITY = 100;

/* ---------- bytes / hashes ---------- */
const sha256 = (b) => createHash('sha256').update(b).digest();
function taggedHash(tag, data) {
  const th = sha256(Buffer.from(tag, 'utf8'));
  return sha256(Buffer.concat([th, th, data]));
}
const hex = (b) => Buffer.from(b).toString('hex');
const u32le = (n) => { const b = Buffer.alloc(4); b.writeUInt32LE(n >>> 0); return b; };
const u64le = (n) => { const b = Buffer.alloc(8); b.writeBigUInt64LE(BigInt(n)); return b; };
function varBytes(b) {
  const len = b.length;
  const head = len < 0xfd ? Buffer.from([len])
    : len <= 0xffff ? Buffer.concat([Buffer.from([0xfd]), u32le(len).subarray(0, 2)])
    : Buffer.concat([Buffer.from([0xfe]), u32le(len)]);
  return Buffer.concat([head, b]);
}
export function marketsFeeSat(priceSat) {
  // ceil(price * 1.5%) in exact integer math.
  return Number((BigInt(priceSat) * BigInt(MARKETS_FEE_BPS) + 9999n) / 10000n);
}

/* ---------- bech32m tkat1p (taproot) decode ---------- */
const BECH32 = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l';
function bech32Polymod(values) {
  const gen = [0x3b6a57b2, 0x26508e6d, 0x1ea119fa, 0x3d4233dd, 0x2a1462b3];
  let chk = 1;
  for (const v of values) {
    const top = chk >> 25;
    chk = ((chk & 0x1ffffff) << 5) ^ v;
    for (let i = 0; i < 5; i++) if ((top >> i) & 1) chk ^= gen[i];
  }
  return chk;
}
export function decodeTkatTaproot(address) {
  if (typeof address !== 'string' || address.length !== 64
      || !address.startsWith('tkat1p')) return null;
  const data = [];
  for (const c of address.slice(5)) {
    const v = BECH32.indexOf(c);
    if (v < 0) return null;
    data.push(v);
  }
  if (data[0] !== 1) return null;
  const hrp = [];
  for (const c of 'tkat') hrp.push(c.charCodeAt(0) >> 5);
  hrp.push(0);
  for (const c of 'tkat') hrp.push(c.charCodeAt(0) & 31);
  if (bech32Polymod([...hrp, ...data]) !== 0x2bc830a3) return null;
  const payload = data.slice(1, -6);
  let acc = 0, bits = 0; const program = [];
  for (const v of payload) {
    acc = (acc << 5) | v; bits += 5;
    while (bits >= 8) { bits -= 8; program.push((acc >> bits) & 0xff); }
  }
  if (bits >= 5 || ((acc << (8 - bits)) & 0xff) !== 0) return null;
  return program.length === 32 ? Buffer.from(program) : null;
}
const taprootScript = (program) =>
  Buffer.concat([Buffer.from([0x51, 0x20]), program]);

/* ---------- BIP340 schnorr verify (sync, BigInt EC) ---------- */
const P = (1n << 256n) - (1n << 32n) - 977n;
const N = 0xfffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141n;
const G = { x: 0x79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798n,
  y: 0x483ada7726a3c4655da4fbfc0e1108a8fd17b448a68554199c47d08ffb10d4b8n };
const mod = (a, m = P) => ((a % m) + m) % m;
function modInv(a, m = P) {
  let [or, r] = [mod(a, m), m], [os, s] = [1n, 0n];
  while (r) { const q = or / r; [or, r] = [r, or - q * r]; [os, s] = [s, os - q * s]; }
  return mod(os, m);
}
function pointAdd(a, b) {
  if (!a) return b; if (!b) return a;
  if (a.x === b.x && mod(a.y + b.y) === 0n) return null;
  const lam = a.x === b.x && a.y === b.y
    ? mod(3n * a.x * a.x * modInv(2n * a.y))
    : mod((b.y - a.y) * modInv(b.x - a.x));
  const x = mod(lam * lam - a.x - b.x);
  return { x, y: mod(lam * (a.x - x) - a.y) };
}
function pointMul(k, point = G) {
  let r = null, a = point; k = mod(k, N);
  while (k) { if (k & 1n) r = pointAdd(r, a); a = pointAdd(a, a); k >>= 1n; }
  return r;
}
const bytesToBig = (b) => BigInt('0x' + (hex(b) || '0'));
function liftX(x) {
  if (x >= P) return null;
  const y2 = mod(x * x * x + 7n);
  let y = 1n, base = y2, exp = (P + 1n) / 4n;
  while (exp) { if (exp & 1n) y = mod(y * base); base = mod(base * base); exp >>= 1n; }
  if (mod(y * y) !== y2) return null;
  return { x, y: (y & 1n) ? P - y : y };
}
export function verifySchnorr(xonly, msg32, sig) {
  try {
    if (!xonly || xonly.length !== 32 || !msg32 || msg32.length !== 32
        || !sig || sig.length !== 64) return false;
    const pt = liftX(bytesToBig(xonly)); if (!pt) return false;
    const r = bytesToBig(sig.subarray(0, 32)), s = bytesToBig(sig.subarray(32));
    if (r >= P || s >= N) return false;
    const e = mod(bytesToBig(taggedHash('BIP0340/challenge',
      Buffer.concat([sig.subarray(0, 32), xonly, msg32]))), N);
    const R = pointAdd(pointMul(s), pointMul(mod(N - e, N), pt));
    return !!R && (R.y & 1n) === 0n && R.x === r;
  } catch { return false; }
}

/* ---------- BIP341 key-path sighash, SINGLE|ANYONECANPAY ---------- */
export function tapSighashSingleAnyoneCanPay({ version, locktime,
    outpointTxid, vout, amountSat, scriptPubKey, sequence, output }) {
  const singleOutput = sha256(Buffer.concat([
    u64le(output.amountSat), varBytes(output.scriptPubKey)]));
  const msg = Buffer.concat([
    Buffer.from([0x00, MARKETS_SIGHASH]), // epoch, hash_type
    u32le(version), u32le(locktime),
    // ANYONECANPAY: no sha_prevouts/amounts/scripts/sequences.
    // SINGLE: no sha_outputs; sha_single_output at the end.
    Buffer.from([0x00]), // spend_type: key-path, no annex
    Buffer.from(outpointTxid, 'hex').reverse(), u32le(vout),
    u64le(amountSat), varBytes(scriptPubKey), u32le(sequence),
    singleOutput,
  ]);
  return taggedHash('TapSighash', msg);
}

/* ---------- PSBT (BIP174 v0) strict parse ---------- */
class Reader {
  constructor(buf) { this.buf = buf; this.off = 0; }
  take(n) {
    if (this.off + n > this.buf.length) throw new Error('PSBT_TRUNCATED');
    const out = this.buf.subarray(this.off, this.off + n);
    this.off += n; return out;
  }
  varint() {
    const first = this.take(1)[0];
    if (first < 0xfd) return first;
    if (first === 0xfd) return this.take(2).readUInt16LE(0);
    if (first === 0xfe) return this.take(4).readUInt32LE(0);
    const v = this.take(8).readBigUInt64LE(0);
    if (v > 1000000n) throw new Error('PSBT_VARINT_TOO_LARGE');
    return Number(v);
  }
  varBytes() { return this.take(this.varint()); }
  get done() { return this.off === this.buf.length; }
}
function parsePsbtMap(r) {
  const map = new Map();
  for (;;) {
    const keyLen = r.varint();
    if (keyLen === 0) return map; // separator
    const key = r.take(keyLen);
    const value = r.varBytes();
    const id = hex(key);
    if (map.has(id)) throw new Error('PSBT_DUPLICATE_KEY');
    map.set(id, { key, value });
  }
}
export function parseListingPsbt(buf) {
  if (!Buffer.isBuffer(buf) || buf.length < 10 || buf.length > 65536) {
    throw new Error('PSBT_BAD_SIZE');
  }
  if (hex(buf.subarray(0, 5)) !== '70736274ff') throw new Error('PSBT_BAD_MAGIC');
  const r = new Reader(buf.subarray(5));
  const global = parsePsbtMap(r);
  for (const id of global.keys()) {
    if (id !== '00' && id !== 'fb') throw new Error('PSBT_GLOBAL_KEY_NOT_ALLOWED');
  }
  if (global.has('fb') && global.get('fb').value.readUInt32LE(0) !== 0) {
    throw new Error('PSBT_VERSION_NOT_V0');
  }
  const unsigned = global.get('00');
  if (!unsigned) throw new Error('PSBT_NO_UNSIGNED_TX');
  const tx = parseUnsignedTx(unsigned.value);
  // Two accepted shapes (see header): wallet dummy-template
  // (2 inputs / 3 outputs, asset at index 1) and legacy
  // 1-input (1 input / 2 outputs, asset at index 0). Anything
  // else fails closed.
  let model, assetInputIndex, sellerOutputIndex, feeOutputIndex;
  if (tx.inputs.length === 2 && tx.outputs.length === 3) {
    model = 'wallet-dummy-template';
    assetInputIndex = 1; sellerOutputIndex = 1; feeOutputIndex = 2;
    const dummy = tx.inputs[0];
    if (dummy.txid !== MARKETS_DUMMY_PLACEHOLDER_TXID
        || dummy.vout !== MARKETS_DUMMY_PLACEHOLDER_VOUT) {
      throw new Error('PSBT_DUMMY_PLACEHOLDER_MISMATCH');
    }
  } else if (tx.inputs.length === 1 && tx.outputs.length === 2) {
    model = 'legacy-1input';
    assetInputIndex = 0; sellerOutputIndex = 0; feeOutputIndex = 1;
  } else {
    throw new Error('PSBT_BAD_LISTING_SHAPE');
  }
  const inputMaps = tx.inputs.map(() => parsePsbtMap(r));
  const outputMaps = tx.outputs.map(() => parsePsbtMap(r));
  if (!r.done) throw new Error('PSBT_TRAILING_BYTES');
  if (model === 'wallet-dummy-template' && inputMaps[0].size !== 0) {
    // The placeholder carries no witness UTXO / signature: the
    // buyer replaces it wholesale. A signed dummy is not the
    // wallet template.
    throw new Error('PSBT_DUMMY_PLACEHOLDER_NOT_EMPTY');
  }
  const inputMap = inputMaps[assetInputIndex];
  for (const id of inputMap.keys()) {
    // witnessUtxo, sighashType, tapKeySig, tapInternalKey only.
    if (!['01', '03', '13', '17'].includes(id)) {
      throw new Error('PSBT_INPUT_KEY_NOT_ALLOWED');
    }
  }
  for (const m of outputMaps) {
    if (m.size !== 0) throw new Error('PSBT_OUTPUT_MAP_NOT_EMPTY');
  }
  const witnessUtxo = inputMap.get('01');
  if (!witnessUtxo) throw new Error('PSBT_NO_WITNESS_UTXO');
  const wr = new Reader(witnessUtxo.value);
  const witnessAmount = Number(wr.take(8).readBigUInt64LE(0));
  const witnessScript = wr.varBytes();
  if (!wr.done) throw new Error('PSBT_BAD_WITNESS_UTXO');
  const sighashEntry = inputMap.get('03');
  if (sighashEntry
      && sighashEntry.value.readUInt32LE(0) !== MARKETS_SIGHASH) {
    throw new Error('PSBT_SIGHASH_MUST_BE_SINGLE_ANYONECANPAY');
  }
  const tapInternalKey = inputMap.get('17');
  if (tapInternalKey && tapInternalKey.value.length !== 32) {
    throw new Error('PSBT_BAD_TAP_INTERNAL_KEY');
  }
  const tapKeySig = inputMap.get('13');
  if (!tapKeySig) throw new Error('PSBT_NOT_SIGNED');
  if (tapKeySig.value.length !== 65
      || tapKeySig.value[64] !== MARKETS_SIGHASH) {
    throw new Error('PSBT_SIGHASH_MUST_BE_SINGLE_ANYONECANPAY');
  }
  const signature = tapKeySig.value.subarray(0, 64);
  return { tx, witnessAmount, witnessScript, signature,
    sellerSigHex: hex(signature), model, assetInputIndex,
    sellerOutputIndex, feeOutputIndex };
}
function parseUnsignedTx(buf) {
  const r = new Reader(buf);
  const version = r.take(4).readUInt32LE(0);
  const inputCount = r.varint(); // 0x00 here = witness marker: refused below
  if (inputCount === 0 || inputCount > 100) throw new Error('PSBT_BAD_TX_INPUTS');
  const inputs = [];
  for (let i = 0; i < inputCount; i++) {
    const prevTxid = hex(Buffer.from(r.take(32)).reverse());
    const vout = r.take(4).readUInt32LE(0);
    const scriptSig = r.varBytes();
    if (scriptSig.length !== 0) throw new Error('PSBT_SCRIPTSIG_NOT_EMPTY');
    const sequence = r.take(4).readUInt32LE(0);
    inputs.push({ txid: prevTxid, vout, sequence });
  }
  const outputCount = r.varint();
  if (outputCount === 0 || outputCount > 100) throw new Error('PSBT_BAD_TX_OUTPUTS');
  const outputs = [];
  for (let i = 0; i < outputCount; i++) {
    const amountSat = Number(r.take(8).readBigUInt64LE(0));
    const scriptPubKey = Buffer.from(r.varBytes());
    outputs.push({ amountSat, scriptPubKey });
  }
  const locktime = r.take(4).readUInt32LE(0);
  if (!r.done) throw new Error('PSBT_BAD_UNSIGNED_TX');
  return { version, locktime, inputs, outputs };
}

/* ---------- persistent store (atomic JSON rewrite) ---------- */
export function marketsStore(storePath) {
  const empty = () => ({ version: 1, listings: [], trades: [],
    cancelSigs: [] });
  let data = empty();
  let loadError = null;
  if (storePath && storePath !== 'off' && existsSync(storePath)) {
    try {
      const parsed = JSON.parse(readFileSync(storePath, 'utf8'));
      if (!parsed || parsed.version !== 1
          || !Array.isArray(parsed.listings)
          || !Array.isArray(parsed.trades)) {
        throw new Error('BAD_STORE_SHAPE');
      }
      data = { cancelSigs: [], ...parsed };
    } catch {
      // Fail closed: never silently drop listings/trades.
      loadError = 'MARKETS_STORE_UNAVAILABLE';
      data = empty();
    }
  }
  return {
    get data() { return data; },
    get loadError() { return loadError; },
    save() {
      if (!storePath || storePath === 'off' || loadError) return;
      const tmp = storePath + '.tmp';
      writeFileSync(tmp, JSON.stringify(data, null, 1) + '\n');
      renameSync(tmp, storePath); // atomic on same filesystem
    },
  };
}

/* Wallet canonical cancel message (KATORDINALS signMarketPsbt
 * cancel, packet v4): the ONLY message the wallet signs.
 * sha256(utf8(message)) is the BIP340 msg32 under the seller
 * tkat1p output key. Field order/format must match
 * katordinals-wallet/extension/src/market-psbt.js
 * marketCancelMessage byte-for-byte. */
export function walletCancelMessage(listing, nonce, expiresAt) {
  return [
    'KATORDINALS MARKET CANCEL v1',
    'chain:kat-testnet',
    'seller:' + listing.sellerAddress,
    'asset:' + listing.assetType + ':' + listing.assetId,
    'outpoint:' + listing.outpoint.txid + ':' + listing.outpoint.vout,
    'priceSat:' + listing.priceSat,
    'marketFeeSat:' + listing.feeSat,
    'listingId:' + listing.id,
    'nonce:' + nonce,
    'expiresAt:' + expiresAt,
  ].join('\n');
}

const INSCRIPTION_ID_RE = /^[0-9a-f]{64}i\d{1,6}$/;
const RUNE_ID_RE = /^\d{1,10}:\d{1,6}$/;

export function createMarkets({ indexer, feeRecipient, storePath,
    enabled = true, now = () => Date.now() } = {}) {
  const feeProgram = decodeTkatTaproot(feeRecipient || '');
  const store = marketsStore(storePath);
  const available = enabled && !!feeProgram && !store.loadError;

  /* Public view: NEVER the bearer sig or the signed PSBT,
   * whatever the status (active included — bulk reads must
   * not hand a fillable instrument to passive scrapers;
   * buyers get it from POST /markets/reveal at buy time).
   * sellerSigPresent is the only sig-derived field. */
  const listingView = (l) => {
    const { psbtBase64, sellerSigHex, ...view } = l;
    return { ...view,
      sellerSigPresent: typeof sellerSigHex === 'string'
        && /^[0-9a-f]{128}$/.test(sellerSigHex) };
  };
  /* Drop the stored bearer sig/PSBT for good. Safe only on
   * transitions that never reactivate: seller-cancel and
   * expiry. Sold / utxo-spent-cancelled keep theirs in the
   * store (never exposed) because a reorg can reactivate
   * them; purging there would strand a live listing. */
  const purgeSig = (l) => {
    if (l.psbtBase64 === undefined && l.sellerSigHex === undefined) {
      return false;
    }
    delete l.psbtBase64; delete l.sellerSigHex;
    l.sigPurgedAt = new Date(now()).toISOString();
    return true;
  };
  function counts() {
    const d = store.data;
    return { enabled: available,
      activeListings: d.listings.filter((l) => l.status === 'active').length,
      trades: d.trades.filter((t) => !t.voided).length,
      feeRecipient: feeProgram ? feeRecipient : null,
      feeBps: MARKETS_FEE_BPS };
  }

  /* Sale / expiry detection. Runs on every markets request and
   * after each indexer poll (gateway timer). Only confirmed
   * chain state transitions a listing; expiry is by wall clock. */
  function refresh() {
    if (!available) return;
    const nowSec = Math.floor(now() / 1000);
    let changed = false;
    const synced = indexer && indexer.state === 'synced';
    for (const l of store.data.listings) {
      const outpointKey = l.outpoint.txid + ':' + l.outpoint.vout;
      if (l.status === 'active' && nowSec >= l.expiresAt) {
        // Expired never reactivates: purge the bearer sig so
        // neither the API nor a store leak can fill it later.
        l.status = 'expired'; purgeSig(l); changed = true; continue;
      }
      if (l.status === 'expired' && purgeSig(l)) changed = true;
      if (l.status === 'cancelled'
          && l.cancelReason === 'seller-cancel' && purgeSig(l)) {
        // Pre-fix store rows: seller-cancelled listings may
        // still hold a sig on disk. Purge on sight.
        changed = true;
      }
      if (!synced) continue;
      const unspent = indexer.utxos.has(outpointKey);
      if (l.status === 'active' && !unspent) {
        const spend = findSpend(l.outpoint);
        if (!spend) continue; // spent but tx not indexed yet: wait
        const paidSeller = sumTo(spend.tx, l.sellerAddress);
        if (paidSeller >= l.priceSat) {
          const paidFee = sumTo(spend.tx, feeRecipient);
          l.status = 'sold'; l.soldTxid = spend.tx.txid;
          l.soldHeight = spend.height; changed = true;
          store.data.trades.push({
            id: l.id + ':' + spend.tx.txid, listingId: l.id,
            assetType: l.assetType, assetId: l.assetId,
            runeAmount: l.runeAmount, sellerAddress: l.sellerAddress,
            buyerAddress: buyerOf(l, spend.tx),
            priceSat: l.priceSat, feeSat: l.feeSat,
            feeRecipient, feePaidSat: paidFee,
            feeVerified: paidFee >= l.feeSat,
            sellerPaidSat: paidSeller, sellerPaidVerified: true,
            txid: spend.tx.txid, height: spend.height,
            detectedAt: new Date(now()).toISOString(), voided: false,
          });
        } else {
          // UTXO moved without paying the listing price: the
          // seller spent it elsewhere. Not a sale, no trade.
          l.status = 'cancelled'; l.cancelReason = 'utxo-spent-not-sale';
          l.cancelledAt = new Date(now()).toISOString(); changed = true;
        }
      } else if ((l.status === 'sold'
          || (l.status === 'cancelled'
            && l.cancelReason === 'utxo-spent-not-sale')) && unspent) {
        // Reorg rolled the spend back: listing is live again
        // (unless expired) and any trade from it is voided.
        for (const t of store.data.trades) {
          if (t.listingId === l.id && !t.voided
              && !indexer.txs.has(t.txid)) t.voided = true;
        }
        l.status = nowSec >= l.expiresAt ? 'expired' : 'active';
        delete l.soldTxid; delete l.soldHeight;
        delete l.cancelReason; delete l.cancelledAt;
        changed = true;
      }
    }
    if (changed) store.save();
  }
  function findSpend(outpoint) {
    for (const entry of indexer.txs.values()) {
      for (const vin of entry.tx.vin || []) {
        if (vin.txid === outpoint.txid && vin.vout === outpoint.vout) {
          return entry;
        }
      }
    }
    return null;
  }
  function sumTo(tx, address) {
    let sum = 0;
    for (const o of tx.vout || []) {
      const spk = o.scriptPubKey || {};
      const a = spk.address || (spk.addresses && spk.addresses[0]);
      if (a === address) sum += Math.round(o.value * 1e8);
    }
    return sum;
  }
  function buyerOf(listing, tx) {
    if (listing.assetType === 'inscription' && indexer.inscriptions) {
      const insc = indexer.inscriptions.get(listing.assetId);
      if (insc && insc.owner && insc.owner !== listing.sellerAddress) {
        return insc.owner;
      }
    }
    // Standard construction puts the asset output at index 0.
    const first = (tx.vout || [])[0];
    const spk = first && first.scriptPubKey || {};
    const a = spk.address || (spk.addresses && spk.addresses[0]);
    return a && a !== listing.sellerAddress ? a : null;
  }

  function assetCheck(body, sellerAddress, outpoint) {
    // Returns {runeAmount} or throws an error code string.
    const utxo = indexer.utxos.get(outpoint.txid + ':' + outpoint.vout);
    if (!utxo) throw 'ASSET_UTXO_NOT_FOUND';
    if (utxo.address !== sellerAddress) throw 'ASSET_NOT_OWNED_BY_SELLER';
    if (utxo.coinbase
        && (indexer.height - utxo.height) < COINBASE_MATURITY) {
      throw 'ASSET_UTXO_IMMATURE_COINBASE';
    }
    if (body.assetType === 'inscription') {
      if (!INSCRIPTION_ID_RE.test(body.assetId || '')) throw 'BAD_ASSET_ID';
      const insc = indexer.inscriptions
        ? indexer.inscriptions.get(body.assetId) : null;
      if (!insc) throw 'INSCRIPTION_NOT_FOUND';
      if (insc.owner !== sellerAddress || insc.burned || insc.lostToFee
          || !insc.location
          || insc.location.txid !== outpoint.txid
          || insc.location.vout !== outpoint.vout) {
        throw 'INSCRIPTION_NOT_AT_LISTING_OUTPOINT';
      }
      // No other inscription may ride the same UTXO: selling it
      // would hand the buyer an unlisted asset too.
      const sitting = indexer.inscriptionLocations
        ? indexer.inscriptionLocations.get(
            outpoint.txid + ':' + outpoint.vout) : null;
      if (sitting && sitting.size !== 1) throw 'UTXO_CARRIES_OTHER_ASSETS';
      return { utxo, runeAmount: null };
    }
    if (body.assetType === 'rune') {
      if (!RUNE_ID_RE.test(body.assetId || '')) throw 'BAD_ASSET_ID';
      let amount;
      try { amount = BigInt(body.runeAmount); } catch { throw 'BAD_RUNE_AMOUNT'; }
      if (amount <= 0n) throw 'BAD_RUNE_AMOUNT';
      const rec = indexer.runeIndexer
        && indexer.runeIndexer.state.outpoints[
          outpoint.txid + ':' + outpoint.vout];
      if (!rec || rec.address !== sellerAddress) {
        throw 'RUNE_NOT_AT_LISTING_OUTPOINT';
      }
      const held = rec.balances[body.assetId];
      if (held === undefined || BigInt(held) !== amount) {
        // Whole-outpoint listings only: a partial amount would
        // need a buyer-built edict split this API cannot verify.
        throw 'RUNE_AMOUNT_MUST_EQUAL_OUTPOINT_BALANCE';
      }
      if (Object.keys(rec.balances).length !== 1) {
        throw 'UTXO_CARRIES_OTHER_ASSETS';
      }
      const sitting = indexer.inscriptionLocations
        ? indexer.inscriptionLocations.get(
            outpoint.txid + ':' + outpoint.vout) : null;
      if (sitting && sitting.size !== 0) throw 'UTXO_CARRIES_OTHER_ASSETS';
      return { utxo, runeAmount: amount.toString() };
    }
    throw 'BAD_ASSET_TYPE';
  }

  async function readJsonBody(req, cap) {
    let raw = '';
    for await (const chunk of req) {
      raw += chunk;
      if (raw.length > cap) throw 'BODY_TOO_LARGE';
    }
    try {
      const body = JSON.parse(raw);
      if (!body || typeof body !== 'object' || Array.isArray(body)) {
        throw 'BAD_JSON';
      }
      return body;
    } catch (e) { throw e === 'BODY_TOO_LARGE' ? e : 'BAD_JSON'; }
  }
  const exactKeys = (body, allowed, required) =>
    Object.keys(body).every((k) => allowed.includes(k))
    && required.every((k) => body[k] !== undefined);

  async function list(req, res, ctx) {
    const { send, fail, label } = ctx;
    let body;
    try { body = await readJsonBody(req, 65536); }
    catch (e) { return fail(req, res, e === 'BODY_TOO_LARGE' ? 413 : 400, e); }
    if (!exactKeys(body,
      ['sellerAddress', 'assetType', 'assetId', 'runeAmount',
       'priceSat', 'expiresAt', 'psbtBase64', 'sellerSigHex'],
      ['sellerAddress', 'assetType', 'assetId', 'priceSat',
       'expiresAt', 'psbtBase64'])) {
      return fail(req, res, 400, 'BAD_LISTING_FIELDS');
    }
    if (body.sellerSigHex !== undefined
        && (typeof body.sellerSigHex !== 'string'
          || !/^[0-9a-f]{128}$/.test(body.sellerSigHex))) {
      return fail(req, res, 400, 'BAD_SELLER_SIG');
    }
    const sellerProgram = decodeTkatTaproot(body.sellerAddress);
    if (!sellerProgram) return fail(req, res, 400, 'BAD_SELLER_ADDRESS');
    if (!Number.isSafeInteger(body.priceSat)
        || body.priceSat < MARKETS_MIN_PRICE_SAT
        || body.priceSat > MARKETS_MAX_PRICE_SAT) {
      return fail(req, res, 400, 'BAD_PRICE');
    }
    const nowSec = Math.floor(now() / 1000);
    if (!Number.isSafeInteger(body.expiresAt)
        || body.expiresAt < nowSec + MARKETS_MIN_EXPIRY_SEC
        || body.expiresAt > nowSec + MARKETS_MAX_EXPIRY_SEC) {
      return fail(req, res, 400, 'BAD_EXPIRY');
    }
    if (typeof body.psbtBase64 !== 'string'
        || body.psbtBase64.length > 90000
        || !/^[A-Za-z0-9+/]+={0,2}$/.test(body.psbtBase64)) {
      return fail(req, res, 400, 'BAD_PSBT');
    }
    if (!indexer || indexer.state !== 'synced') {
      return fail(req, res, 502, 'INDEXER_NOT_SYNCED');
    }
    if (indexer.chain !== 'test') {
      return send(req, res, 403, { ok: false,
        error: 'CHAIN_NOT_TESTNET', ...label(),
        detail: 'markets listing refused: node chain is '
          + (indexer.chain || 'UNKNOWN') + ', not test' });
    }
    let parsed;
    try {
      parsed = parseListingPsbt(Buffer.from(body.psbtBase64, 'base64'));
    } catch (e) { return fail(req, res, 400, e.message || 'BAD_PSBT'); }
    const { tx } = parsed;
    if (tx.version !== 2 || tx.locktime !== 0) {
      return fail(req, res, 400, 'PSBT_BAD_VERSION_OR_LOCKTIME');
    }
    const input = tx.inputs[parsed.assetInputIndex];
    if (input.sequence !== 0xfffffffd && input.sequence !== 0xffffffff) {
      return fail(req, res, 400, 'PSBT_BAD_SEQUENCE');
    }
    if (body.sellerSigHex !== undefined
        && body.sellerSigHex !== parsed.sellerSigHex) {
      return fail(req, res, 400, 'PSBT_SELLER_SIG_MISMATCH');
    }
    const feeSat = marketsFeeSat(body.priceSat);
    const sellerScript = taprootScript(sellerProgram);
    const feeScript = taprootScript(feeProgram);
    const sellerOutput = tx.outputs[parsed.sellerOutputIndex];
    if (sellerOutput.amountSat !== body.priceSat
        || !sellerOutput.scriptPubKey.equals(sellerScript)) {
      return fail(req, res, 400, 'PSBT_SELLER_OUTPUT_MISMATCH');
    }
    const feeOutput = tx.outputs[parsed.feeOutputIndex];
    if (feeOutput.amountSat !== feeSat
        || !feeOutput.scriptPubKey.equals(feeScript)) {
      return send(req, res, 400, { ok: false,
        error: 'PSBT_FEE_OUTPUT_MISMATCH', ...label(),
        detail: 'output ' + parsed.feeOutputIndex + ' must be ' + feeSat
          + ' Katoshi (ceil 1.5% of price) to ' + feeRecipient });
    }
    if (feeSat < DUST_SAT) return fail(req, res, 400, 'FEE_BELOW_DUST');
    let asset;
    try {
      asset = assetCheck(body, body.sellerAddress, input);
    } catch (code) { return fail(req, res, 400, code); }
    if (parsed.model === 'wallet-dummy-template') {
      // Output 0 is the asset postage returning to the seller in
      // the template (buyer rewrites it to dummy+postage to
      // themselves; 0x83 does not commit it). Exact amount =
      // asset UTXO value, exact seller script — no shrinkage,
      // no third-party asset output in the signed template.
      const assetOutput = tx.outputs[0];
      if (assetOutput.amountSat !== asset.utxo.valueSat
          || !assetOutput.scriptPubKey.equals(sellerScript)) {
        return fail(req, res, 400, 'PSBT_ASSET_OUTPUT_MISMATCH');
      }
    }
    if (parsed.witnessAmount !== asset.utxo.valueSat
        || !parsed.witnessScript.equals(sellerScript)) {
      return fail(req, res, 400, 'PSBT_WITNESS_UTXO_MISMATCH');
    }
    // SINGLE commits the output at the asset input's index:
    // output 1 (price) for the wallet template, output 0 for
    // the legacy form. Verify the seller signature over
    // exactly that pair.
    const sighash = tapSighashSingleAnyoneCanPay({
      version: tx.version, locktime: tx.locktime,
      outpointTxid: input.txid, vout: input.vout,
      amountSat: asset.utxo.valueSat, scriptPubKey: sellerScript,
      sequence: input.sequence, output: sellerOutput });
    if (!verifySchnorr(sellerProgram, sighash, parsed.signature)) {
      return fail(req, res, 400, 'PSBT_SELLER_SIGNATURE_INVALID');
    }
    refresh();
    const outpointKey = input.txid + ':' + input.vout;
    const existing = store.data.listings.find((l) =>
      l.status === 'active'
      && l.outpoint.txid + ':' + l.outpoint.vout === outpointKey);
    if (existing) {
      // Idempotent re-submit of the same listing; a different
      // price/expiry for a live outpoint must cancel first.
      if (existing.sellerAddress === body.sellerAddress
          && existing.priceSat === body.priceSat
          && existing.expiresAt === body.expiresAt
          && existing.assetId === body.assetId) {
        return send(req, res, 200, { ok: true, ...label(),
          listing: listingView(existing), duplicate: true });
      }
      return fail(req, res, 409, 'OUTPOINT_ALREADY_LISTED');
    }
    const activeMine = store.data.listings.filter((l) =>
      l.status === 'active' && l.sellerAddress === body.sellerAddress).length;
    if (activeMine >= MARKETS_MAX_ACTIVE_PER_SELLER) {
      return fail(req, res, 429, 'SELLER_LISTING_CAP');
    }
    const id = hex(sha256(Buffer.from([
      body.sellerAddress, outpointKey, body.assetType, body.assetId,
      asset.runeAmount || '', body.priceSat, body.expiresAt,
      hex(sha256(Buffer.from(body.psbtBase64, 'base64'))),
    ].join(':')))).slice(0, 32);
    const listing = {
      id, status: 'active', assetType: body.assetType,
      assetId: body.assetId, runeAmount: asset.runeAmount,
      sellerAddress: body.sellerAddress,
      outpoint: { txid: input.txid, vout: input.vout },
      assetValueSat: asset.utxo.valueSat,
      priceSat: body.priceSat, feeSat, feeRecipient,
      feeBps: MARKETS_FEE_BPS, sighashType: MARKETS_SIGHASH,
      psbtBase64: body.psbtBase64,
      sellerSigHex: parsed.sellerSigHex, psbtModel: parsed.model,
      createdAt: new Date(now()).toISOString(),
      expiresAt: body.expiresAt,
    };
    store.data.listings.push(listing);
    store.save();
    return send(req, res, 201, { ok: true, ...label(),
      listing: listingView(listing) });
  }

  async function cancel(req, res, ctx) {
    const { send, fail, label } = ctx;
    let body;
    try { body = await readJsonBody(req, 4096); }
    catch (e) { return fail(req, res, e === 'BODY_TOO_LARGE' ? 413 : 400, e); }
    // Two proof forms, never mixed: wallet canonical message
    // (nonce + expiresAt ms + message) or legacy issuedAt.
    const walletForm = body.nonce !== undefined
      || body.expiresAt !== undefined || body.message !== undefined;
    if (!exactKeys(body,
      ['listingId', 'sellerAddress', 'issuedAt', 'signatureHex',
       'message', 'nonce', 'expiresAt'],
      ['listingId', 'sellerAddress', 'signatureHex'])
        || (walletForm && (body.issuedAt !== undefined
          || body.nonce === undefined || body.expiresAt === undefined
          || body.message === undefined))
        || (!walletForm && body.issuedAt === undefined)) {
      return fail(req, res, 400, 'BAD_CANCEL_FIELDS');
    }
    refresh();
    const listing = store.data.listings.find((l) => l.id === body.listingId);
    if (!listing) return fail(req, res, 404, 'LISTING_NOT_FOUND');
    if (listing.status !== 'active') {
      return fail(req, res, 409, 'LISTING_NOT_ACTIVE');
    }
    if (body.sellerAddress !== listing.sellerAddress) {
      return fail(req, res, 403, 'NOT_LISTING_SELLER');
    }
    let msg32;
    if (walletForm) {
      // Wallet packet expiry: ms epoch, fresh, <=10 min out
      // (provider defaults to +5 min). Nonce shape mirrors the
      // wallet packet barrier.
      if (typeof body.nonce !== 'string'
          || !/^[A-Za-z0-9_-]{16,128}$/.test(body.nonce)
          || !Number.isSafeInteger(body.expiresAt)
          || body.expiresAt <= now()
          || body.expiresAt > now() + 10 * 60 * 1000) {
        return fail(req, res, 400, 'CANCEL_PROOF_STALE');
      }
      // Rebuild the canonical message from the STORED listing:
      // a portal-supplied message naming a different asset,
      // outpoint, price, fee or listing can never verify.
      const expected = walletCancelMessage(listing,
        body.nonce, body.expiresAt);
      if (body.message !== expected) {
        return fail(req, res, 400, 'CANCEL_MESSAGE_MISMATCH');
      }
      msg32 = sha256(Buffer.from(expected, 'utf8'));
    } else {
      const nowSec = Math.floor(now() / 1000);
      if (!Number.isSafeInteger(body.issuedAt)
          || Math.abs(nowSec - body.issuedAt) > 300) {
        return fail(req, res, 400, 'CANCEL_PROOF_STALE');
      }
      msg32 = sha256(Buffer.from(
        'KAT-MARKETS-CANCEL:v1:' + listing.id + ':'
        + listing.sellerAddress + ':' + body.issuedAt, 'utf8'));
    }
    if (typeof body.signatureHex !== 'string'
        || !/^[0-9a-f]{128}$/.test(body.signatureHex.toLowerCase())) {
      return fail(req, res, 400, 'BAD_CANCEL_SIGNATURE');
    }
    const sigHash = hex(sha256(Buffer.from(body.signatureHex.toLowerCase())));
    if (store.data.cancelSigs.includes(sigHash)) {
      return fail(req, res, 409, 'CANCEL_PROOF_REPLAYED');
    }
    const sellerProgram = decodeTkatTaproot(listing.sellerAddress);
    if (!sellerProgram || !verifySchnorr(sellerProgram, msg32,
        Buffer.from(body.signatureHex, 'hex'))) {
      return fail(req, res, 403, 'CANCEL_SIGNATURE_INVALID');
    }
    listing.status = 'cancelled'; listing.cancelReason = 'seller-cancel';
    listing.cancelledAt = new Date(now()).toISOString();
    // Seller-cancel never reactivates: purge the stored
    // bearer sig/PSBT so the gateway can never reveal it
    // again. This does NOT revoke copies already revealed
    // or scraped while active — only moving the UTXO does.
    purgeSig(listing);
    store.data.cancelSigs.push(sigHash);
    if (store.data.cancelSigs.length > 1000) {
      store.data.cancelSigs = store.data.cancelSigs.slice(-1000);
    }
    store.save();
    return send(req, res, 200, { ok: true, ...label(),
      listing: listingView(listing),
      revocation: 'off-chain-delist-only',
      warning: 'Delisted and gateway signature purged, but '
        + 'cancel is off-chain only: anyone who already '
        + 'obtained the seller signature can still fill at '
        + 'the listed price while the asset UTXO is unspent. '
        + 'To truly revoke, move the asset UTXO (send it to '
        + 'yourself) and wait for confirmation.' });
  }

  /* Buyer-time reveal of the bearer sig. Gated like a write
   * (exact Origin + write rate bucket in handle()) and
   * fail-closed on every doubt: listing must be active AND
   * unexpired AND chain=test AND indexer synced AND asset
   * UTXO still unspent at reveal time. Non-active states
   * (sold/cancelled/expired) and unknown ids refuse
   * identically, revealing nothing — the post-cancel /
   * post-expiry API window is closed. buyerAddress is a
   * claim, not proof of control (wallet signMessage is
   * locked); the sig remains bearer once revealed. */
  async function reveal(req, res, ctx) {
    const { send, fail, label } = ctx;
    let body;
    try { body = await readJsonBody(req, 4096); }
    catch (e) { return fail(req, res, e === 'BODY_TOO_LARGE' ? 413 : 400, e); }
    if (!exactKeys(body, ['listingId', 'buyerAddress'],
        ['listingId', 'buyerAddress'])
        || typeof body.listingId !== 'string'
        || !/^[0-9a-f]{32}$/.test(body.listingId)) {
      return fail(req, res, 400, 'BAD_REVEAL_FIELDS');
    }
    if (!decodeTkatTaproot(body.buyerAddress)) {
      return fail(req, res, 400, 'BAD_BUYER_ADDRESS');
    }
    if (!indexer || indexer.state !== 'synced') {
      return fail(req, res, 502, 'INDEXER_NOT_SYNCED');
    }
    if (indexer.chain !== 'test') {
      return send(req, res, 403, { ok: false,
        error: 'CHAIN_NOT_TESTNET', ...label(),
        detail: 'markets reveal refused: node chain is '
          + (indexer.chain || 'UNKNOWN') + ', not test' });
    }
    refresh(); // expiry / sale / spend transitions first
    const listing = store.data.listings.find((l) => l.id === body.listingId);
    if (!listing || listing.status !== 'active'
        || Math.floor(now() / 1000) >= listing.expiresAt) {
      return fail(req, res, 409, 'LISTING_NOT_ACTIVE');
    }
    if (body.buyerAddress === listing.sellerAddress) {
      return fail(req, res, 403, 'BUYER_IS_SELLER');
    }
    if (!indexer.utxos.has(
        listing.outpoint.txid + ':' + listing.outpoint.vout)) {
      // Spent (sale or seller move) but refresh has not
      // transitioned it yet: never reveal into a dead UTXO.
      return fail(req, res, 409, 'LISTING_NOT_ACTIVE');
    }
    if (typeof listing.sellerSigHex !== 'string'
        || !/^[0-9a-f]{128}$/.test(listing.sellerSigHex)) {
      return fail(req, res, 409, 'SELLER_SIG_UNAVAILABLE');
    }
    return send(req, res, 200, { ok: true, ...label(),
      listingId: listing.id, buyerAddress: body.buyerAddress,
      sellerAddress: listing.sellerAddress,
      priceSat: listing.priceSat, feeSat: listing.feeSat,
      expiresAt: listing.expiresAt,
      sellerSigHex: listing.sellerSigHex,
      psbtBase64: listing.psbtBase64 || null,
      psbtModel: listing.psbtModel || null,
      warning: 'Bearer signature: valid at the listed price '
        + 'while the asset UTXO is unspent, even if the '
        + 'listing is later delisted or expires. Complete '
        + 'the purchase promptly; do not share it.' });
  }

  /* ctx from the gateway: {send, fail, label, clientIp,
   * readOriginOk, writeOriginOk, rateOk, writeRateOk, query} */
  async function handle(req, res, path, ctx) {
    const { send, fail, label } = ctx;
    if (!available) return fail(req, res, 404, 'NOT_FOUND');
    const isWrite = path === '/markets/list' || path === '/markets/cancel'
      || path === '/markets/reveal';
    const isRead = path === '/markets/listings' || path === '/markets/trades';
    if (!isWrite && !isRead) return fail(req, res, 404, 'NOT_FOUND');
    if (req.method === 'OPTIONS') {
      const ok = isWrite ? ctx.writeOriginOk(req.headers.origin)
        : !!req.headers.origin && ctx.readOriginOk(req.headers.origin);
      if (!ok) return fail(req, res, 403, 'ORIGIN_NOT_ALLOWED');
      return send(req, res, 204, {});
    }
    if (isWrite) {
      if (req.method !== 'POST') return fail(req, res, 405, 'METHOD_NOT_ALLOWED');
      if (!ctx.writeOriginOk(req.headers.origin)) {
        return fail(req, res, 403, 'ORIGIN_NOT_ALLOWED');
      }
      const readGate = ctx.rateCheck ? ctx.rateCheck(ctx.clientIp)
        : { ok: ctx.rateOk(ctx.clientIp) };
      if (!readGate.ok) {
        return ctx.rateLimited ? ctx.rateLimited(req, res, readGate)
          : fail(req, res, 429, 'RATE_LIMITED');
      }
      const writeGate = ctx.writeRateCheck
        ? ctx.writeRateCheck(ctx.clientIp)
        : { ok: ctx.writeRateOk(ctx.clientIp) };
      if (!writeGate.ok) {
        return ctx.rateLimited ? ctx.rateLimited(req, res, writeGate)
          : fail(req, res, 429, 'RATE_LIMITED');
      }
      if (!/^application\/json\b/.test(req.headers['content-type'] || '')) {
        return fail(req, res, 415, 'JSON_ONLY');
      }
      return path === '/markets/list' ? list(req, res, ctx)
        : path === '/markets/reveal' ? reveal(req, res, ctx)
        : cancel(req, res, ctx);
    }
    if (req.method !== 'GET') return fail(req, res, 405, 'METHOD_NOT_ALLOWED');
    if (!ctx.readOriginOk(req.headers.origin)) {
      return fail(req, res, 403, 'ORIGIN_NOT_ALLOWED');
    }
    const readGate2 = ctx.rateCheck ? ctx.rateCheck(ctx.clientIp)
      : { ok: ctx.rateOk(ctx.clientIp) };
    if (!readGate2.ok) {
      return ctx.rateLimited ? ctx.rateLimited(req, res, readGate2)
        : fail(req, res, 429, 'RATE_LIMITED');
    }
    refresh();
    const q = ctx.query || new URLSearchParams();
    const limit = Math.min(100, Math.max(1,
      Number(q.get('limit')) || 100));
    if (path === '/markets/trades') {
      const trades = store.data.trades.filter((t) => !t.voided)
        .slice(-limit).reverse();
      return send(req, res, 200, { ok: true, ...label(),
        indexerHeight: indexer ? indexer.height : null,
        tradeCount: trades.length, trades });
    }
    const status = q.get('status') || 'active';
    if (!['active', 'sold', 'cancelled', 'expired', 'all'].includes(status)) {
      return fail(req, res, 400, 'BAD_STATUS_FILTER');
    }
    let listings = store.data.listings.filter((l) =>
      status === 'all' || l.status === status);
    if (q.get('seller')) {
      listings = listings.filter((l) => l.sellerAddress === q.get('seller'));
    }
    if (q.get('assetType')) {
      listings = listings.filter((l) => l.assetType === q.get('assetType'));
    }
    listings = listings.slice(-limit).reverse().map(listingView);
    return send(req, res, 200, { ok: true, ...label(),
      indexerHeight: indexer ? indexer.height : null,
      markets: counts(), listingCount: listings.length, listings });
  }

  return { handle, refresh, counts, available, _store: store };
}
