// Anti-drain limit logic — pure functions over a claim list, no I/O, so the
// rules are unit-testable without a node. A claim record is:
//   { ts, address, ip, amountKat, txid, status?, claimId? }
// Since the F-1 fix a claim writes a 'pending' record BEFORE sending
// and a 'paid'/'failed' record (same claimId) after. effectiveClaims()
// collapses records by claimId (last status wins): pending and paid
// count once toward every cap, failed does not count, and legacy
// records with no claimId/status count as paid.
// All limits are PROPOSED (DeWayn decides before the faucet goes public);
// the values live in config.json, never hardcoded here.
export function dayKey(ts) {
  return new Date(ts).toISOString().slice(0, 10); // UTC day
}

export function effectiveClaims(claims) {
  const byId = new Map();
  const out = [];
  for (const c of claims) {
    if (c && c.claimId) {
      if (byId.has(c.claimId)) out[byId.get(c.claimId)] = c;
      else { byId.set(c.claimId, out.length); out.push(c); }
    } else out.push(c);
  }
  return out.filter((c) => c && c.status !== 'failed');
}

export function checkClaim({ claims: rawClaims, now, address, ip, dripKat, cooldownMs, maxPerIpPerDay, dailyCapKat, faucetBalanceKat }) {
  const claims = effectiveClaims(rawClaims);
  const since = now - cooldownMs;
  for (const c of claims) {
    if (c.address === address && c.ts > since) {
      return { ok: false, reason: 'cooldown', detail: `address claimed within the last ${cooldownMs / 3600000}h` };
    }
  }
  const today = dayKey(now);
  let ipToday = 0;
  let paidToday = 0;
  for (const c of claims) {
    if (dayKey(c.ts) !== today) continue;
    if (c.ip === ip) ipToday++;
    paidToday += c.amountKat;
  }
  if (ipToday >= maxPerIpPerDay) {
    return { ok: false, reason: 'ip-cap', detail: `IP already claimed ${ipToday} times today (max ${maxPerIpPerDay})` };
  }
  if (paidToday + dripKat > dailyCapKat) {
    return { ok: false, reason: 'daily-cap', detail: `daily pool cap ${dailyCapKat} KAT would be exceeded (${paidToday} KAT paid today)` };
  }
  if (faucetBalanceKat < dripKat) {
    return { ok: false, reason: 'empty', detail: `faucet balance ${faucetBalanceKat} KAT is below the ${dripKat} KAT drip` };
  }
  return { ok: true };
}

export function summarizeToday(rawClaims, now, dailyCapKat) {
  const claims = effectiveClaims(rawClaims);
  const today = dayKey(now);
  let count = 0;
  let paid = 0;
  for (const c of claims) {
    if (dayKey(c.ts) !== today) continue;
    count++;
    paid += c.amountKat;
  }
  return { claimsToday: count, paidTodayKat: paid, dailyCapRemainingKat: Math.max(0, dailyCapKat - paid) };
}
