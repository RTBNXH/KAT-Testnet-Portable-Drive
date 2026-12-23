/* KAT rune indexer — testnet only, mainnet NO-GO, no --index-sats.
 *
 * Executes runestones block-by-block following ord's rune_updater
 * semantics: input balances become unallocated; mint (incl.
 * cenotaph mint, which counts against cap and burns) and premine
 * add to unallocated; edicts allocate (amount 0 = all remaining,
 * output == output count = split across non-OP_RETURN outputs,
 * over-allocation clamps to remaining, id 0:0 = rune etched in
 * this tx); leftover goes to pointer or first non-OP_RETURN
 * output, else burns; allocation to an OP_RETURN output burns;
 * cenotaph burns all unallocated and an explicit-rune cenotaph
 * etching creates a supply-0 unmintable entry.
 *
 * KAT testnet deviations from Bitcoin ord (deliberate, alpha):
 *  - runestones active from genesis (no 840,000 activation);
 *  - no rune-name unlock schedule (any non-reserved name etchable);
 *  - no name-commitment (tapscript + 6 conf) enforcement yet —
 *    FORGE/wallet must not claim front-running protection until
 *    that lands. Reserved names (>= A*27) still cannot be etched
 *    explicitly; omitting the rune allocates a reserved name.
 *
 * Persistence is injected by the gateway (JSONL journal of
 * per-height snapshots): { load(), append(entry), truncate(h) }.
 * Restart rescan skips heights whose hash matches the journal;
 * a hash mismatch rolls back to height-1 (journal truncated)
 * and re-applies. A legacy journal (snapshots written before
 * etcher/event tracking: no state.events, or a rune entry with
 * no etcher key) is discarded and truncated so the rescan
 * re-derives etcher/events from genesis instead of serving
 * etchedRunes permanently empty for pre-upgrade etchings.
 * Canonical copy: kat-five-guardians/src/; desktop gateway
 * carries a byte-identical copy.
 *
 * Etcher/minter derivation (honest, labelled by etcherSource /
 * event addressSource — a derivation, not identity proof):
 * a runestone carries no etcher field. FORGE etch tx shape
 * (tests/forge-signing.mjs, live 240:1 tx 0df50442...): vout0
 * OP_RETURN runestone (pointer=1), vout1 330-sat destination
 * output to the etcher, vout2 FORGE fee output (25 KAT in
 * that historical tx; etch fee re-locked 2026-12-18 to
 * 0.001 KAT flat + network), vout3 change
 * to the etcher; every input was the etcher's own UTXO. So:
 *  1. 'first-input' — first input prevout address, when the
 *     gateway supplies inputAddresses (the signer/funder);
 *  2. 'pointer-output' — runestone pointer output address
 *     (the designated premine/mint recipient; FORGE pointer
 *     is the etcher's destination output);
 *  3. 'first-non-op-return-output' — default leftover
 *     recipient when no pointer is set;
 *  4. null — no address output at all (etcher unknown; the
 *     rune is etched but appears in nobody's etchedRunes).
 * Premine-0 etchings are recorded exactly like premine>0, so
 * etchedRunes includes them even with zero rune balance.
 * state.events records successful etch/mint/transfer/burn
 * rune movements per tx for gateway activity labelling;
 * failed/over-cap mints and duplicate etchings emit no event.
 */
import {
  decipherRunestone, isOpReturnScript, isReservedRuneValue,
  reservedRuneValue, runeValueToName, spacedRuneName, formatRuneId,
} from './runestone.js';

const S = (v) => (v === null || v === undefined ? null : v.toString());
const B = (v) => (v === null || v === undefined ? null : BigInt(v));

export function formatRuneAmount(amount, divisibility = 0) {
  const a = BigInt(amount);
  if (!divisibility) return a.toString();
  const s = a.toString().padStart(divisibility + 1, '0');
  return s.slice(0, -divisibility) + '.' + s.slice(-divisibility);
}

function emptyState() {
  return { runes: {}, nameToId: {}, outpoints: {}, nextNumber: 0,
    events: [] };
}

export class RuneIndexer {
  constructor({ persist = null } = {}) {
    this.persist = persist;
    this.persistenceError = null;
    this.snapshots = []; // height -> {height, hash, state}
    this.height = -1;
    this.hash = null;
    this.state = emptyState();
    if (persist) this._loadJournal();
  }
  _loadJournal() {
    try {
      const entries = this.persist.load() || [];
      this.snapshots = [];
      for (const e of entries) {
        if (!e || e.height !== this.snapshots.length || !e.state) break;
        this.snapshots.push(e);
      }
      // Legacy journal (pre-etcher/events): discard + truncate so
      // the gateway rescan re-applies from genesis and re-derives
      // etcher/events. Without this, journal-skipped heights would
      // keep etcher missing forever for pre-upgrade etchings.
      const legacy = this.snapshots.some((e) =>
        !Array.isArray(e.state.events)
        || Object.values(e.state.runes || {}).some(
          (r) => !Object.hasOwn(r, 'etcher')));
      if (legacy) {
        this.snapshots = [];
        this.journalResetLegacy = true;
        try { this.persist.truncate(-1); }
        catch { this.persistenceError = 'JOURNAL_TRUNCATE_FAILED'; }
      }
      const tip = this.snapshots[this.snapshots.length - 1];
      this.height = tip ? tip.height : -1;
      this.hash = tip ? tip.hash : null;
      this.state = tip ? structuredClone(tip.state) : emptyState();
    } catch {
      this.persistenceError = 'JOURNAL_LOAD_FAILED';
      this.snapshots = []; this.height = -1; this.hash = null;
      this.state = emptyState();
    }
  }
  /* Gateway full-rebuild reset: reload journal (rescan verifies
   * hashes and truncates on mismatch) or clear when in-memory. */
  reset() {
    if (this.persist) this._loadJournal();
    else {
      this.snapshots = []; this.height = -1; this.hash = null;
      this.state = emptyState();
    }
  }
  rollbackTo(height) {
    if (height >= this.height) return;
    this.snapshots.length = Math.max(0, height + 1);
    const tip = this.snapshots[this.snapshots.length - 1];
    this.height = tip ? tip.height : -1;
    this.hash = tip ? tip.hash : null;
    this.state = tip ? structuredClone(tip.state) : emptyState();
    if (this.persist) {
      try { this.persist.truncate(height); }
      catch { this.persistenceError = 'JOURNAL_TRUNCATE_FAILED'; }
    }
  }
  get runeCount() { return Object.keys(this.state.runes).length; }

  /* opts.inputAddresses: optional { txid: [address|null per vin] }
   * from the gateway's prevout index, used only to derive the
   * etcher/minter actor (see header). Standalone use falls back
   * to pointer / first-non-OP_RETURN output derivation. */
  applyBlock(block, opts = {}) {
    const h = block.height;
    if (h <= this.height) {
      const snap = this.snapshots[h];
      if (snap && snap.hash === block.hash) return 'skipped-journal';
      this.rollbackTo(h - 1);
    }
    if (h !== this.height + 1) throw new Error('RUNE_HEIGHT_MISMATCH');
    const inputAddresses = opts.inputAddresses || {};
    block.tx.forEach((tx, txIndex) =>
      this._applyTx(tx, txIndex, block, inputAddresses[tx.txid]));
    this.height = h;
    this.hash = block.hash;
    const entry = { height: h, hash: block.hash,
      state: structuredClone(this.state) };
    this.snapshots[h] = entry;
    if (this.persist) {
      try { this.persist.append(entry); }
      catch { this.persistenceError = 'JOURNAL_APPEND_FAILED'; }
    }
    return 'applied';
  }

  _mintable(entry, height) {
    if (!entry || !entry.terms) return null;
    const t = entry.terms;
    const starts = [];
    if (t.heightStart !== null) starts.push(BigInt(t.heightStart));
    if (t.offsetStart !== null) {
      starts.push(BigInt(entry.height) + BigInt(t.offsetStart));
    }
    const ends = [];
    if (t.heightEnd !== null) ends.push(BigInt(t.heightEnd));
    if (t.offsetEnd !== null) {
      ends.push(BigInt(entry.height) + BigInt(t.offsetEnd));
    }
    const start = starts.length ? starts.reduce((a, b) => (a > b ? a : b)) : null;
    const end = ends.length ? ends.reduce((a, b) => (a < b ? a : b)) : null;
    if (start !== null && BigInt(height) < start) return null;
    if (end !== null && BigInt(height) >= end) return null;
    const cap = B(t.cap) ?? 0n;
    if (BigInt(entry.mints) >= cap) return null;
    return B(t.amount) ?? 0n;
  }
  mintWindow(entry) {
    if (!entry.terms) return { mintStart: null, mintEnd: null };
    const t = entry.terms;
    const starts = [], ends = [];
    if (t.heightStart !== null) starts.push(Number(t.heightStart));
    if (t.offsetStart !== null) starts.push(entry.height + Number(t.offsetStart));
    if (t.heightEnd !== null) ends.push(Number(t.heightEnd));
    if (t.offsetEnd !== null) ends.push(entry.height + Number(t.offsetEnd));
    return {
      mintStart: starts.length ? Math.max(...starts) : null,
      mintEnd: ends.length ? Math.min(...ends) : null,
    };
  }

  _applyTx(tx, txIndex, block, inputAddrs = null) {
    const height = block.height;
    const st = this.state;
    const unallocated = new Map(); // id -> BigInt
    const add = (map, id, amt) => {
      if (amt > 0n) map.set(id, (map.get(id) ?? 0n) + amt);
    };
    const inputBalances = new Map(); // rune id -> BigInt from inputs
    const runeInputAddr = new Map(); // rune id -> first carrier address
    (tx.vin || []).forEach((vin, vinIdx) => {
      if (!vin.txid) return; // coinbase
      const key = vin.txid + ':' + vin.vout;
      const held = st.outpoints[key];
      if (!held) return;
      delete st.outpoints[key];
      for (const [id, amt] of Object.entries(held.balances)) {
        add(unallocated, id, BigInt(amt));
        add(inputBalances, id, BigInt(amt));
        const carrier = (inputAddrs && inputAddrs[vinIdx])
          || held.address || null;
        if (carrier && !runeInputAddr.has(id)) {
          runeInputAddr.set(id, carrier);
        }
      }
    });
    const vout = tx.vout || [];
    const isOpRet = vout.map((o) => {
      const spk = o.scriptPubKey || {};
      return spk.hex ? isOpReturnScript(spk.hex) : spk.type === 'nulldata';
    });
    const outAddr = (i) => {
      const spk = (vout[i] && vout[i].scriptPubKey) || {};
      return spk.address || (spk.addresses && spk.addresses[0]) || null;
    };
    // Actor derivation (header): first-input > pointer-output >
    // first-non-OP_RETURN-output > null. Source always labelled.
    const deriveActor = (pointer) => {
      if (Array.isArray(inputAddrs)) {
        const first = inputAddrs.find((a) => a);
        if (first) return { address: first, source: 'first-input' };
      }
      if (Number.isInteger(pointer) && pointer >= 0
          && pointer < vout.length && !isOpRet[pointer]
          && outAddr(pointer)) {
        return { address: outAddr(pointer), source: 'pointer-output' };
      }
      const idx = isOpRet.findIndex((r, i) => !r && outAddr(i));
      if (idx !== -1) {
        return { address: outAddr(idx),
          source: 'first-non-op-return-output' };
      }
      return { address: null, source: null };
    };
    const artifact = decipherRunestone(vout);
    const allocated = vout.map(() => new Map());
    const burnedDelta = new Map();
    const mintedById = new Map(); // id -> BigInt minted this tx

    let etchedEntry = null;
    if (artifact) {
      // Mint first (ord order); cenotaph mint counts + burns below.
      if (artifact.mint) {
        const id = formatRuneId(artifact.mint);
        const entry = st.runes[id];
        const amount = this._mintable(entry, height);
        if (amount !== null) {
          entry.mints = (BigInt(entry.mints) + 1n).toString();
          add(unallocated, id, amount);
          add(mintedById, id, amount);
          // Successful mint only (over-cap/closed-window mints
          // emit no event and are not labelled mint downstream).
          const actor = deriveActor(
            artifact.cenotaph ? null : artifact.pointer);
          st.events.push({ txid: tx.txid, height, txIndex,
            type: 'mint', runeId: id,
            runeName: entry ? entry.name : null,
            spacedName: entry
              ? spacedRuneName(entry.name, entry.spacers) : null,
            amount: amount.toString(),
            address: actor.address, addressSource: actor.source,
            cenotaph: !!artifact.cenotaph });
        }
      }
      // Etching validity: explicit name must be non-reserved and
      // unused; omitted name (runestone only) allocates reserved.
      const explicit = artifact.cenotaph
        ? artifact.etchingRune : artifact.etching?.rune;
      const hasEtching = artifact.cenotaph
        ? explicit !== null && explicit !== undefined
        : !!artifact.etching;
      if (hasEtching) {
        let runeValue = explicit ? explicit.value : null;
        let valid = true;
        if (runeValue === null) {
          runeValue = reservedRuneValue(height, txIndex);
        } else if (isReservedRuneValue(runeValue)
            || st.nameToId[runeValueToName(runeValue)]) {
          valid = false;
        }
        if (valid) {
          const name = runeValueToName(runeValue);
          const e = artifact.cenotaph ? null : artifact.etching;
          const actor = deriveActor(
            artifact.cenotaph ? null : artifact.pointer);
          etchedEntry = {
            id: height + ':' + txIndex, block: height, txIndex,
            number: st.nextNumber, name, runeValue: runeValue.toString(),
            spacers: e?.spacers ?? 0, divisibility: e?.divisibility ?? 0,
            symbol: e?.symbol ?? null,
            premine: S(e?.premine) ?? '0', turbo: !!e?.turbo,
            terms: e?.terms ? {
              amount: S(e.terms.amount), cap: S(e.terms.cap),
              heightStart: S(e.terms.heightStart),
              heightEnd: S(e.terms.heightEnd),
              offsetStart: S(e.terms.offsetStart),
              offsetEnd: S(e.terms.offsetEnd),
            } : null,
            mints: '0', burned: '0', cenotaph: !!artifact.cenotaph,
            etchingTxid: tx.txid, height,
            timestamp: block.time ?? null,
            etcher: actor.address, etcherSource: actor.source,
          };
          if (!artifact.cenotaph && e.premine) {
            add(unallocated, etchedEntry.id, e.premine);
          }
        }
      }
      if (!artifact.cenotaph) {
        for (const edict of artifact.edicts) {
          let id = formatRuneId(edict.id);
          if (id === '0:0') {
            if (!etchedEntry) continue;
            id = etchedEntry.id;
          }
          let balance = unallocated.get(id) ?? 0n;
          if (balance === 0n) continue;
          const alloc = (amt, output) => {
            if (amt > 0n) {
              balance -= amt;
              add(allocated[output], id, amt);
            }
          };
          if (edict.output === vout.length) {
            const dests = vout.map((_, i) => i).filter((i) => !isOpRet[i]);
            if (dests.length) {
              if (edict.amount === 0n) {
                const each = balance / BigInt(dests.length);
                const rem = Number(balance % BigInt(dests.length));
                dests.forEach((output, i) =>
                  alloc(each + (i < rem ? 1n : 0n), output));
              } else {
                for (const output of dests) {
                  alloc(edict.amount < balance ? edict.amount : balance,
                    output);
                }
              }
            }
          } else {
            alloc(edict.amount === 0n ? balance
              : (edict.amount < balance ? edict.amount : balance),
            edict.output);
          }
          if (balance > 0n) unallocated.set(id, balance);
          else unallocated.delete(id);
        }
      }
      if (etchedEntry) {
        st.runes[etchedEntry.id] = etchedEntry;
        st.nameToId[etchedEntry.name] = etchedEntry.id;
        st.nextNumber++;
        st.events.push({ txid: tx.txid, height, txIndex,
          type: 'etch', runeId: etchedEntry.id,
          runeName: etchedEntry.name,
          spacedName: spacedRuneName(etchedEntry.name,
            etchedEntry.spacers),
          amount: etchedEntry.premine,
          address: etchedEntry.etcher,
          addressSource: etchedEntry.etcherSource,
          cenotaph: etchedEntry.cenotaph });
      }
    }

    if (artifact?.cenotaph) {
      for (const [id, amt] of unallocated) add(burnedDelta, id, amt);
    } else {
      let dest = artifact && !artifact.cenotaph ? artifact.pointer : null;
      if (dest === null || dest === undefined) {
        dest = isOpRet.findIndex((r) => !r);
        if (dest === -1) dest = null;
      }
      for (const [id, amt] of unallocated) {
        if (dest === null) add(burnedDelta, id, amt);
        else add(allocated[dest], id, amt);
      }
    }
    allocated.forEach((balances, voutIdx) => {
      if (balances.size === 0) return;
      if (isOpRet[voutIdx]) {
        for (const [id, amt] of balances) add(burnedDelta, id, amt);
        return;
      }
      const spk = vout[voutIdx].scriptPubKey || {};
      const address = spk.address
        || (spk.addresses && spk.addresses[0]) || null;
      const rec = { address, balances: {} };
      for (const [id, amt] of balances) rec.balances[id] = amt.toString();
      st.outpoints[tx.txid + ':' + voutIdx] = rec;
    });
    // Transfer/burn events for rune balances carried in by inputs
    // (plain spends with no runestone move runes to the first
    // non-OP_RETURN output — that is a transfer too). Minted and
    // premine amounts are excluded: they have their own events.
    for (const [id, inputAmt] of inputBalances) {
      if (etchedEntry && id === etchedEntry.id) continue;
      let allocatedOut = 0n;
      allocated.forEach((balances, voutIdx) => {
        if (!isOpRet[voutIdx] && balances.has(id)) {
          allocatedOut += balances.get(id);
        }
      });
      const fresh = mintedById.get(id) ?? 0n;
      let moved = allocatedOut > fresh ? allocatedOut - fresh : 0n;
      if (moved > inputAmt) moved = inputAmt;
      const entry = st.runes[id];
      const base = { txid: tx.txid, height, txIndex, runeId: id,
        runeName: entry ? entry.name : null,
        spacedName: entry
          ? spacedRuneName(entry.name, entry.spacers) : null,
        address: runeInputAddr.get(id) || null,
        addressSource: runeInputAddr.has(id)
          ? 'rune-input' : null };
      if (moved > 0n) {
        st.events.push({ ...base, type: 'transfer',
          amount: moved.toString() });
      }
      const burnedAmt = burnedDelta.get(id) ?? 0n;
      const burnedFromInput = burnedAmt > fresh
        ? (burnedAmt - fresh > inputAmt - moved
          ? inputAmt - moved : burnedAmt - fresh) : 0n;
      if (burnedFromInput > 0n) {
        st.events.push({ ...base, type: 'burn',
          amount: burnedFromInput.toString(),
          cenotaph: !!artifact?.cenotaph });
      }
    }
    for (const [id, amt] of burnedDelta) {
      const entry = st.runes[id];
      if (entry) entry.burned = (BigInt(entry.burned) + amt).toString();
    }
  }

  /* ---------------- views (JSON-safe; u128 as strings) ---------------- */
  /* Latest recorded rune activity (etch/mint/transfer/burn
   * event) for this rune; etch height when no event exists
   * (e.g. a journal entry predating event tracking). Events
   * append in chain order, so scan from the end. */
  lastActivityHeight(entry) {
    const events = this.state.events || [];
    for (let i = events.length - 1; i >= 0; i--) {
      if (events[i].runeId === entry.id) return events[i].height;
    }
    return entry.height;
  }
  runeView(entry) {
    const premine = BigInt(entry.premine);
    const mints = BigInt(entry.mints);
    const amount = B(entry.terms?.amount) ?? 0n;
    const cap = B(entry.terms?.cap) ?? 0n;
    const { mintStart, mintEnd } = this.mintWindow(entry);
    return {
      id: entry.id, name: entry.name,
      spacedName: spacedRuneName(entry.name, entry.spacers),
      number: entry.number, divisibility: entry.divisibility,
      symbol: entry.symbol, spacers: entry.spacers,
      premine: entry.premine, mints: entry.mints, burned: entry.burned,
      supply: (premine + mints * amount).toString(),
      maxSupply: (premine + cap * amount).toString(),
      turbo: entry.turbo, cenotaph: entry.cenotaph,
      terms: entry.terms ? {
        amount: entry.terms.amount, cap: entry.terms.cap,
        heightStart: entry.terms.heightStart,
        heightEnd: entry.terms.heightEnd,
        offsetStart: entry.terms.offsetStart,
        offsetEnd: entry.terms.offsetEnd,
        mintStart, mintEnd,
        mintable: this._mintable(entry, Math.max(this.height, 0)) !== null,
      } : null,
      etchingTxid: entry.etchingTxid, height: entry.height,
      lastActivityHeight: this.lastActivityHeight(entry),
      timestamp: entry.timestamp,
      etcher: entry.etcher ?? null,
      etcherSource: entry.etcherSource ?? null,
    };
  }
  /* Runes etched by this address (derived etcher, see header),
   * including premine-0 etchings with zero balance. Full
   * runeView shape, oldest first. */
  etchedRunes(address) {
    return Object.values(this.state.runes)
      .filter((e) => e.etcher && e.etcher === address)
      .sort((a, b) => a.number - b.number)
      .map((e) => this.runeView(e));
  }
  /* Successful etch/mint/transfer/burn events, oldest first. */
  events() { return [...(this.state.events || [])]; }
  /* All etched runes, latest first: etch height desc, then
   * rune number desc (same-block etchings newest tx first).
   * runeView keeps the sequential `number` field. */
  listRunes() {
    return Object.values(this.state.runes)
      .sort((a, b) => b.height - a.height || b.number - a.number)
      .map((e) => this.runeView(e));
  }
  getRune(idOrName) {
    if (typeof idOrName !== 'string') return null;
    let entry = this.state.runes[idOrName];
    if (!entry) {
      const name = idOrName.replace(/•/g, '').toUpperCase();
      const id = this.state.nameToId[name];
      if (id) entry = this.state.runes[id];
    }
    return entry ? this.runeView(entry) : null;
  }
  addressRunes(address) {
    const totals = new Map();
    const outpoints = [];
    for (const [key, rec] of Object.entries(this.state.outpoints)) {
      if (rec.address !== address) continue;
      const [txid, vout] = key.split(':');
      const balances = Object.entries(rec.balances).map(([id, amt]) => {
        totals.set(id, (totals.get(id) ?? 0n) + BigInt(amt));
        return { id, amount: amt };
      });
      outpoints.push({ txid, vout: Number(vout), balances });
    }
    const runeBalances = [...totals.entries()]
      .sort((a, b) => (this.state.runes[a[0]]?.number ?? 0)
        - (this.state.runes[b[0]]?.number ?? 0))
      .map(([id, amt]) => {
        const e = this.state.runes[id];
        return {
          id, name: e ? e.name : null,
          spacedName: e ? spacedRuneName(e.name, e.spacers) : null,
          symbol: e ? e.symbol : null,
          divisibility: e ? e.divisibility : 0,
          amount: amt.toString(),
          displayAmount: formatRuneAmount(amt, e ? e.divisibility : 0),
        };
      });
    return { address, runeBalances, runeOutpoints: outpoints,
      etchedRunes: this.etchedRunes(address) };
  }
}
