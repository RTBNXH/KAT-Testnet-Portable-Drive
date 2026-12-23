// Bech32 / Bech32m address validation (BIP173 / BIP350), written from the
// spec — no dependencies. Used to reject garbage addresses before any RPC
// call; the node itself is the final authority at broadcast time.
// Returns { hrp, version, program } on success, null on any failure.
const CHARSET = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l';

function polymod(values) {
  const GEN = [0x3b6a57b2, 0x26508e6d, 0x1ea119fa, 0x3d4233dd, 0x2a1462b3];
  let chk = 1;
  for (const v of values) {
    const b = chk >> 25;
    chk = ((chk & 0x1ffffff) << 5) ^ v;
    for (let i = 0; i < 5; i++) {
      if ((b >> i) & 1) chk ^= GEN[i];
    }
  }
  return chk;
}

function hrpExpand(hrp) {
  const out = [];
  for (const c of hrp) out.push(c.charCodeAt(0) >> 5);
  out.push(0);
  for (const c of hrp) out.push(c.charCodeAt(0) & 31);
  return out;
}

function verifyChecksum(hrp, data) {
  const check = polymod([...hrpExpand(hrp), ...data]);
  if (check === 1) return 'bech32';
  if (check === 0x2bc830a3) return 'bech32m';
  return null;
}

function convertBits(data, from, to, pad) {
  let acc = 0;
  let bits = 0;
  const out = [];
  const maxv = (1 << to) - 1;
  for (const v of data) {
    acc = (acc << from) | v;
    bits += from;
    while (bits >= to) {
      bits -= to;
      out.push((acc >> bits) & maxv);
    }
  }
  if (pad) {
    if (bits > 0) out.push((acc << (to - bits)) & maxv);
  } else if (bits >= from || ((acc << (to - bits)) & maxv) !== 0) {
    return null;
  }
  return out;
}

// Validate a segwit address against expected HRP(s) (e.g. "bcrt" regtest,
// "tkat" testnet, "kat" mainnet; array accepts any listed). Witness v0 =
// bech32, v1+ = bech32m.
export function decodeAddress(address, expectedHrp) {
  if (typeof address !== 'string') return null;
  if (address.length < 14 || address.length > 90) return null;
  if (address !== address.toLowerCase()) return null; // bech32 is lowercase only
  const sep = address.lastIndexOf('1');
  if (sep < 1) return null;
  const hrp = address.slice(0, sep);
  const allowed = Array.isArray(expectedHrp) ? expectedHrp : [expectedHrp];
  if (!allowed.includes(hrp)) return null;
  const dataPart = address.slice(sep + 1);
  if (dataPart.length < 6) return null;
  const data = [];
  for (const c of dataPart) {
    const i = CHARSET.indexOf(c);
    if (i === -1) return null;
    data.push(i);
  }
  const enc = verifyChecksum(hrp, data);
  if (!enc) return null;
  const payload = data.slice(0, -6);
  if (payload.length < 1) return null;
  const version = payload[0];
  if (version > 16) return null;
  if (version === 0 && enc !== 'bech32') return null;
  if (version !== 0 && enc !== 'bech32m') return null;
  const program = convertBits(payload.slice(1), 5, 8, false);
  if (!program) return null;
  if (program.length < 2 || program.length > 40) return null;
  if (version === 0 && program.length !== 20 && program.length !== 32) return null;
  return { hrp, version, program };
}

// scriptPubKey hex for a decoded segwit address (OP_0/OP_n + program push).
// Lets balance lookups use scantxoutset raw() with no watch-only import and
// no HRP dependence (same program = same script on bcrt/tkat).
export function scriptPubKeyHex(decoded) {
  const op = decoded.version === 0 ? 0x00 : 0x50 + decoded.version;
  const prog = decoded.program.map((b) => b.toString(16).padStart(2, '0')).join('');
  return op.toString(16).padStart(2, '0') +
    decoded.program.length.toString(16).padStart(2, '0') + prog;
}
