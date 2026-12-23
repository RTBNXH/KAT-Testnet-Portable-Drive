/* KAT Runestone codec — shared, zero-dependency, browser-safe ESM.
 *
 * Implements the Runes protocol message format as specified by the
 * ord reference implementation (docs/src/runes/specification.md in
 * the local ord tree; ord code is normative). KAT testnet only:
 * mainnet is NO-GO and nothing here signs or broadcasts.
 *
 * Amounts/premine/cap are BigInt (u128). Rune name values are
 * BigInt. Block/tx/pointer/output are Numbers (cenotaph if a chain
 * value exceeds Number.MAX_SAFE_INTEGER — unreachable on KAT).
 *
 * decipher* NEVER throws on chain data: malformed runestones come
 * back as { cenotaph: true, flaw, detail, etchingRune, mint }.
 * encode* throws on programmer error (invalid local input).
 *
 * Canonical copy: kat-five-guardians/src/runestone.js. The desktop
 * gateway carries a byte-identical copy at gateway/runestone.js;
 * tests/runestone.mjs asserts the copies match.
 */

export const OP_RETURN = 0x6a;
export const OP_PUSHNUM_13 = 0x5d; // runestone magic
export const U128_MAX = (1n << 128n) - 1n;
export const MAX_DIVISIBILITY = 38;
export const MAX_SPACERS = 0b00000111111111111111111111111111;
export const RESERVED_RUNE_VALUE = 6402364363415443603228541259936211926n;

export const TAG = Object.freeze({
  Body: 0, Divisibility: 1, Flags: 2, Spacers: 3, Rune: 4,
  Symbol: 5, Premine: 6, Cap: 8, Amount: 10, HeightStart: 12,
  HeightEnd: 14, OffsetStart: 16, OffsetEnd: 18, Mint: 20,
  Pointer: 22, Cenotaph: 126, Nop: 127,
});
export const FLAG = Object.freeze({ Etching: 0, Terms: 1, Turbo: 2, Cenotaph: 127 });

const MAX_SAFE = BigInt(Number.MAX_SAFE_INTEGER);

/* ---------------- hex / bytes helpers ---------------- */
export function hexToBytes(hex) {
  if (typeof hex !== 'string' || hex.length % 2 !== 0
      || !/^[0-9a-fA-F]*$/.test(hex)) return null;
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) {
    out[i] = parseInt(hex.substr(i * 2, 2), 16);
  }
  return out;
}
export function bytesToHex(bytes) {
  let s = '';
  for (const b of bytes) s += b.toString(16).padStart(2, '0');
  return s;
}
function toBytes(x) {
  if (x instanceof Uint8Array) return x;
  if (typeof x === 'string') return hexToBytes(x);
  if (x && typeof x === 'object') {
    if (typeof x.hex === 'string') return hexToBytes(x.hex);
    if (x.scriptPubKey && typeof x.scriptPubKey.hex === 'string') {
      return hexToBytes(x.scriptPubKey.hex);
    }
  }
  return null;
}
export function isOpReturnScript(script) {
  const b = toBytes(script);
  return !!b && b.length > 0 && b[0] === OP_RETURN;
}

/* ---------------- LEB128 varint (u128, ord rules) ----------------
 * Max 19 bytes; byte 18 (0-indexed) may only carry 2 bits, else
 * overflow; >19 bytes is overlong; running out of bytes with the
 * continuation bit set is truncated. Non-canonical zero padding
 * is accepted, matching ord. */
export function encodeVarint(value) {
  let n = typeof value === 'bigint' ? value : BigInt(value);
  if (n < 0n || n > U128_MAX) throw new Error('VARINT_OUT_OF_RANGE');
  const out = [];
  while (n >> 7n > 0n) { out.push(Number(n & 0x7fn) | 0x80); n >>= 7n; }
  out.push(Number(n));
  return Uint8Array.from(out);
}
export function decodeVarint(bytes, offset = 0) {
  let n = 0n;
  for (let i = 0; offset + i < bytes.length; i++) {
    if (i > 18) return { value: null, length: 0, error: 'overlong' };
    const byte = bytes[offset + i];
    const v = BigInt(byte & 0x7f);
    if (i === 18 && (v & 0x7cn) !== 0n) {
      return { value: null, length: 0, error: 'overflow' };
    }
    n |= v << BigInt(7 * i);
    if ((byte & 0x80) === 0) return { value: n, length: i + 1, error: null };
  }
  return { value: null, length: 0, error: 'truncated' };
}

/* ---------------- rune names (modified base-26) ---------------- */
export function runeNameToValue(name) {
  if (typeof name !== 'string' || !/^[A-Z]+$/.test(name)) {
    throw new Error('BAD_RUNE_NAME');
  }
  let x = 0n;
  for (let i = 0; i < name.length; i++) {
    if (i > 0) x += 1n;
    x = x * 26n + BigInt(name.charCodeAt(i) - 65);
    if (x > U128_MAX) throw new Error('RUNE_NAME_OUT_OF_RANGE');
  }
  return x;
}
export function runeValueToName(value) {
  let n = typeof value === 'bigint' ? value : BigInt(value);
  if (n < 0n || n > U128_MAX) throw new Error('RUNE_VALUE_OUT_OF_RANGE');
  if (n === U128_MAX) return 'BCGDENLQRQWDSLRUGSNLBTMFIJAV';
  n += 1n;
  let s = '';
  while (n > 0n) {
    s = String.fromCharCode(65 + Number((n - 1n) % 26n)) + s;
    n = (n - 1n) / 26n;
  }
  return s;
}
export function spacedRuneName(name, spacers = 0) {
  let out = '';
  for (let i = 0; i < name.length; i++) {
    out += name[i];
    if (i < name.length - 1 && (spacers & (1 << i)) !== 0) out += '•';
  }
  return out;
}
export function parseSpacedRune(str) {
  if (typeof str !== 'string') throw new Error('BAD_RUNE_NAME');
  const name = str.replace(/•/g, '');
  let spacers = 0, idx = 0;
  for (const ch of str) {
    if (ch === '•') { if (idx > 0) spacers |= 1 << (idx - 1); }
    else idx++;
  }
  return { name, spacers, value: runeNameToValue(name) };
}
export function reservedRuneValue(block, tx) {
  return RESERVED_RUNE_VALUE + ((BigInt(block) << 32n) | BigInt(tx));
}
export function isReservedRuneValue(value) {
  return BigInt(value) >= RESERVED_RUNE_VALUE;
}
export function parseRuneId(str) {
  const m = typeof str === 'string' && /^(\d{1,19}):(\d{1,10})$/.exec(str);
  if (!m) return null;
  const block = Number(m[1]), tx = Number(m[2]);
  if (!Number.isSafeInteger(block) || tx > 0xffffffff) return null;
  if (block === 0 && tx !== 0) return null;
  return { block, tx };
}
export function formatRuneId(id) { return id.block + ':' + id.tx; }

/* ---------------- encipher ---------------- */
function big(v, what) {
  if (v === null || v === undefined) return null;
  const n = typeof v === 'bigint' ? v : BigInt(v);
  if (n < 0n || n > U128_MAX) throw new Error('OUT_OF_RANGE:' + what);
  return n;
}
function normRuneId(id) {
  if (typeof id === 'string') id = parseRuneId(id);
  if (!id || !Number.isSafeInteger(id.block) || id.block < 0
      || !Number.isInteger(id.tx) || id.tx < 0 || id.tx > 0xffffffff
      || (id.block === 0 && id.tx !== 0)) throw new Error('BAD_RUNE_ID');
  return { block: id.block, tx: id.tx };
}

/* runestone: { etching?, mint?, pointer?, edicts? }
 * etching: { rune?: name|BigInt|null (null/omitted = reserved name),
 *   divisibility?, spacers?, symbol?: char|codepoint, premine?,
 *   turbo?, terms?: { amount?, cap?, heightStart?, heightEnd?,
 *                     offsetStart?, offsetEnd? } }
 * mint: {block,tx} | "block:tx"; pointer: output index;
 * edicts: [{ id: {block,tx}|"block:tx", amount, output }]
 *   amount 0 = all remaining; output == tx output count = split
 *   across non-OP_RETURN outputs (indexer executes the rule). */
export function encodeRunestonePayload(runestone = {}) {
  const ints = [];
  const field = (tag, v) => { if (v !== null && v !== undefined) ints.push(BigInt(tag), big(v, 'tag' + tag)); };
  const e = runestone.etching || null;
  if (e) {
    let flags = 1 << FLAG.Etching;
    if (e.terms) flags |= 1 << FLAG.Terms;
    if (e.turbo) flags |= 1 << FLAG.Turbo;
    field(TAG.Flags, flags);
    if (e.rune !== null && e.rune !== undefined) {
      field(TAG.Rune, typeof e.rune === 'string'
        ? runeNameToValue(e.rune.replace(/•/g, '')) : e.rune);
    }
    if (e.divisibility != null) {
      if (!Number.isInteger(e.divisibility) || e.divisibility < 0
          || e.divisibility > MAX_DIVISIBILITY) throw new Error('BAD_DIVISIBILITY');
      field(TAG.Divisibility, e.divisibility);
    }
    if (e.spacers != null) {
      if (!Number.isInteger(e.spacers) || e.spacers < 0
          || e.spacers > MAX_SPACERS) throw new Error('BAD_SPACERS');
      field(TAG.Spacers, e.spacers);
    }
    if (e.symbol != null) {
      const cp = typeof e.symbol === 'string'
        ? e.symbol.codePointAt(0) : e.symbol;
      if (!Number.isInteger(cp) || cp < 0 || cp > 0x10ffff
          || (cp >= 0xd800 && cp <= 0xdfff)) throw new Error('BAD_SYMBOL');
      field(TAG.Symbol, cp);
    }
    field(TAG.Premine, e.premine);
    if (e.terms) {
      field(TAG.Amount, e.terms.amount);
      field(TAG.Cap, e.terms.cap);
      field(TAG.HeightStart, e.terms.heightStart);
      field(TAG.HeightEnd, e.terms.heightEnd);
      field(TAG.OffsetStart, e.terms.offsetStart);
      field(TAG.OffsetEnd, e.terms.offsetEnd);
    }
  }
  if (runestone.mint != null) {
    const m = normRuneId(runestone.mint);
    ints.push(BigInt(TAG.Mint), BigInt(m.block),
      BigInt(TAG.Mint), BigInt(m.tx));
  }
  if (runestone.pointer != null) {
    if (!Number.isInteger(runestone.pointer) || runestone.pointer < 0
        || runestone.pointer > 0xffffffff) throw new Error('BAD_POINTER');
    field(TAG.Pointer, runestone.pointer);
  }
  const edicts = (runestone.edicts || []).map((ed) => ({
    id: normRuneId(ed.id),
    amount: big(ed.amount, 'edict-amount') ?? 0n,
    output: ed.output,
  }));
  for (const ed of edicts) {
    if (!Number.isInteger(ed.output) || ed.output < 0
        || ed.output > 0xffffffff) throw new Error('BAD_EDICT_OUTPUT');
  }
  if (edicts.length) {
    edicts.sort((a, b) => a.id.block - b.id.block || a.id.tx - b.id.tx);
    ints.push(BigInt(TAG.Body));
    let prev = { block: 0, tx: 0 };
    for (const ed of edicts) {
      const blockDelta = ed.id.block - prev.block;
      const txPart = blockDelta === 0 ? ed.id.tx - prev.tx : ed.id.tx;
      ints.push(BigInt(blockDelta), BigInt(txPart), ed.amount,
        BigInt(ed.output));
      prev = ed.id;
    }
  }
  const parts = ints.map(encodeVarint);
  const total = parts.reduce((s, p) => s + p.length, 0);
  const out = new Uint8Array(total);
  let o = 0;
  for (const p of parts) { out.set(p, o); o += p.length; }
  return out;
}

function pushData(data) {
  const n = data.length;
  let head;
  if (n === 0) head = [0];
  else if (n < 76) head = [n];
  else if (n <= 255) head = [0x4c, n];
  else if (n <= 65535) head = [0x4d, n & 0xff, n >> 8];
  else head = [0x4e, n & 0xff, (n >> 8) & 0xff, (n >> 16) & 0xff, n >>> 24];
  const out = new Uint8Array(head.length + n);
  out.set(head); out.set(data, head.length);
  return out;
}

/* Full scriptPubKey bytes: OP_RETURN OP_13 <payload pushes>.
 * Payload chunked at 520 bytes per push (standardness-friendly;
 * decipher concatenates pushes of any size). */
export function encodeRunestone(runestone = {}) {
  const payload = encodeRunestonePayload(runestone);
  const parts = [Uint8Array.from([OP_RETURN, OP_PUSHNUM_13])];
  if (payload.length === 0) parts.push(pushData(payload));
  for (let i = 0; i < payload.length; i += 520) {
    parts.push(pushData(payload.subarray(i, i + 520)));
  }
  const total = parts.reduce((s, p) => s + p.length, 0);
  const out = new Uint8Array(total);
  let o = 0;
  for (const p of parts) { out.set(p, o); o += p.length; }
  return out;
}
export function encodeRunestoneHex(runestone) {
  return bytesToHex(encodeRunestone(runestone));
}

/* ---------------- decipher (never throws on chain data) ---------------- */
function cenotaph(flaw, detail, extra = {}) {
  return { cenotaph: true, flaw, detail,
    etchingRune: extra.etchingRune ?? null, mint: extra.mint ?? null,
    etching: null, pointer: null, edicts: [] };
}

/* Extract payload from one script. Returns:
 *  null            — not a runestone output
 *  { payload }     — OP_RETURN OP_13 <pushes...>
 *  { flaw }        — runestone output, malformed pushes */
export function runestonePayload(script) {
  const b = toBytes(script);
  if (!b || b.length < 2 || b[0] !== OP_RETURN || b[1] !== OP_PUSHNUM_13) {
    return null;
  }
  const chunks = [];
  let i = 2;
  while (i < b.length) {
    const op = b[i++];
    if (op === 0) { chunks.push(new Uint8Array(0)); continue; }
    if (op < 0x4c) {
      if (i + op > b.length) return { flaw: 'invalid-script' };
      chunks.push(b.subarray(i, i + op)); i += op; continue;
    }
    if (op <= 0x4e) {
      const lenBytes = op === 0x4c ? 1 : op === 0x4d ? 2 : 4;
      if (i + lenBytes > b.length) return { flaw: 'invalid-script' };
      let len = 0;
      for (let k = lenBytes - 1; k >= 0; k--) len = len * 256 + b[i + k];
      i += lenBytes;
      if (i + len > b.length) return { flaw: 'invalid-script' };
      chunks.push(b.subarray(i, i + len)); i += len; continue;
    }
    return { flaw: 'opcode' }; // non-push opcode (>= 79) in payload
  }
  const total = chunks.reduce((s, c) => s + c.length, 0);
  const payload = new Uint8Array(total);
  let o = 0;
  for (const c of chunks) { payload.set(c, o); o += c.length; }
  return { payload };
}

export function decodePayloadIntegers(payload) {
  const ints = [];
  let i = 0;
  while (i < payload.length) {
    const r = decodeVarint(payload, i);
    if (r.error) return { integers: null, error: r.error };
    ints.push(r.value); i += r.length;
  }
  return { integers: ints, error: null };
}

/* outputs: array of script hex | Uint8Array | {hex} |
 * {scriptPubKey:{hex}} (gateway getblock verbosity-2 vout shape).
 * outputCount defaults to outputs.length; edict output may equal
 * it (split rule), pointer must be below it.
 * Returns null (no runestone), a runestone
 *   { cenotaph:false, etching, mint, pointer, edicts }
 * or a cenotaph { cenotaph:true, flaw, detail, etchingRune, mint }.
 * etching: { rune:{value,name}|null, divisibility, spacers, symbol,
 *   premine, turbo, terms:{amount,cap,heightStart,heightEnd,
 *   offsetStart,offsetEnd}|null } — absent fields are null. */
export function decipherRunestone(outputs) {
  if (!Array.isArray(outputs)) return null;
  const outputCount = outputs.length;
  let found = null;
  for (const out of outputs) {
    const r = runestonePayload(out);
    if (r) { found = r; break; } // first match only, even if flawed
  }
  if (!found) return null;
  if (found.flaw) {
    return cenotaph(found.flaw, found.flaw === 'opcode'
      ? 'non-pushdata opcode in OP_RETURN' : 'invalid script in OP_RETURN');
  }
  const { integers, error } = decodePayloadIntegers(found.payload);
  if (error) return cenotaph('varint', 'invalid varint: ' + error);

  // Message parse: tag/value fields until Body, then 4-int edicts.
  const fields = new Map(); // BigInt tag -> BigInt[] queue
  const edicts = [];
  let flaw = null;
  for (let i = 0; i < integers.length; i += 2) {
    const tag = integers[i];
    if (tag === BigInt(TAG.Body)) {
      let id = { block: 0, tx: 0 };
      for (let j = i + 1; j < integers.length; j += 4) {
        const chunk = integers.slice(j, j + 4);
        if (chunk.length !== 4) { flaw ??= 'trailing-integers'; break; }
        const [blockDelta, txPart, amount, output] = chunk;
        let next;
        if (blockDelta === 0n) {
          const tx = BigInt(id.tx) + txPart;
          if (tx > 0xffffffffn) { flaw ??= 'edict-rune-id'; break; }
          next = { block: id.block, tx: Number(tx) };
        } else {
          const block = BigInt(id.block) + blockDelta;
          if (block > MAX_SAFE || txPart > 0xffffffffn) {
            flaw ??= 'edict-rune-id'; break;
          }
          next = { block: Number(block), tx: Number(txPart) };
        }
        if (next.block === 0 && next.tx !== 0) {
          flaw ??= 'edict-rune-id'; break;
        }
        if (output > BigInt(outputCount)) {
          flaw ??= 'edict-output'; break;
        }
        id = next;
        edicts.push({ id, amount, output: Number(output) });
      }
      break;
    }
    if (i + 1 >= integers.length) { flaw ??= 'truncated-field'; break; }
    if (!fields.has(tag)) fields.set(tag, []);
    fields.get(tag).push(integers[i + 1]);
  }

  // Tag::take semantics: consume N values only if conversion
  // succeeds; on failure values stay, and a leftover even tag is
  // a cenotaph while a leftover odd tag is ignored.
  const take = (tag, n, convert) => {
    const q = fields.get(BigInt(tag));
    if (!q || q.length < n) return null;
    const v = convert(q.slice(0, n));
    if (v === null || v === undefined) return null;
    q.splice(0, n);
    if (q.length === 0) fields.delete(BigInt(tag));
    return v;
  };
  const takeBig = (tag) => take(tag, 1, ([v]) => v);
  const takeU64 = (tag) => take(tag, 1, ([v]) => (v <= MAX_SAFE ? v : null));

  let flags = takeBig(TAG.Flags) ?? 0n;
  const takeFlag = (f) => {
    const bit = 1n << BigInt(f);
    if ((flags & bit) === 0n) return false;
    flags &= ~bit; return true;
  };

  let etching = null;
  if (takeFlag(FLAG.Etching)) {
    const runeValue = takeBig(TAG.Rune);
    etching = {
      rune: runeValue === null ? null
        : { value: runeValue, name: runeValueToName(runeValue) },
      divisibility: take(TAG.Divisibility, 1,
        ([v]) => (v <= BigInt(MAX_DIVISIBILITY) ? Number(v) : null)),
      spacers: take(TAG.Spacers, 1,
        ([v]) => (v <= BigInt(MAX_SPACERS) ? Number(v) : null)),
      symbol: take(TAG.Symbol, 1, ([v]) => {
        if (v > 0x10ffffn || (v >= 0xd800n && v <= 0xdfffn)) return null;
        try { return String.fromCodePoint(Number(v)); } catch { return null; }
      }),
      premine: takeBig(TAG.Premine),
      turbo: false, terms: null,
    };
    if (takeFlag(FLAG.Terms)) {
      etching.terms = {
        amount: takeBig(TAG.Amount), cap: takeBig(TAG.Cap),
        heightStart: takeU64(TAG.HeightStart),
        heightEnd: takeU64(TAG.HeightEnd),
        offsetStart: takeU64(TAG.OffsetStart),
        offsetEnd: takeU64(TAG.OffsetEnd),
      };
    }
    etching.turbo = takeFlag(FLAG.Turbo);
  } else {
    // Turbo/Terms flags without Etching stay set -> unrecognized.
    // (ord only takes them inside the etching branch.)
  }

  const mint = take(TAG.Mint, 2, ([block, tx]) => {
    if (block > MAX_SAFE || tx > 0xffffffffn) return null;
    if (block === 0n && tx !== 0n) return null;
    return { block: Number(block), tx: Number(tx) };
  });
  const pointer = take(TAG.Pointer, 1, ([v]) =>
    (v < BigInt(outputCount) ? Number(v) : null));

  if (etching) {
    const premine = etching.premine ?? 0n;
    const cap = etching.terms?.cap ?? 0n;
    const amount = etching.terms?.amount ?? 0n;
    if (premine + cap * amount > U128_MAX) flaw ??= 'supply-overflow';
  }
  if (flags !== 0n) flaw ??= 'unrecognized-flag';
  for (const tag of fields.keys()) {
    if (tag % 2n === 0n) { flaw ??= 'unrecognized-even-tag'; break; }
  }
  if (flaw) {
    return cenotaph(flaw, flaw, {
      etchingRune: etching?.rune ?? null, mint,
    });
  }
  return { cenotaph: false, flaw: null, etching, mint, pointer, edicts };
}
