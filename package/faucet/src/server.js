// Faucet HTTP service — localhost only (127.0.0.1), no keys in code.
// Public portal claim reaches it ONLY via gateway proxy (approved
// 2026-12-16): origin allowlist + rate limit there, caps/cooldown here.
// Serves the claim page + a small JSON API. Same-origin only: the page is
// served by this service, so no CORS is needed and none is sent.
//   GET  /                    — the claim page (app/index.html)
//   GET  /api/faucet/status   — balance, drip, cooldown, today's usage
//   POST /api/faucet/claim    — { address } → { ok, txid, height, confirmations }
//   GET  /api/address/<a>/balance — confirmed balance/UTXOs (gateway-lite, no keys)
// Body cap 8 KB, JSON only, per-IP request rate limit (20/min, 429 after).
// Single-process: claims are serialized in faucet.js (F-1 fix,
// 2026-12-17) with a pending record appended before each send.
import { createServer } from 'node:http';
import { spawn } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadConfig, getStatus, claim, getAddressBalance } from './faucet.js';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const cfg = loadConfig();
const PAGE = readFileSync(join(ROOT, 'app', 'index.html'), 'utf8');

const RATE_WINDOW_MS = 60_000;
const RATE_MAX = 20;
const rateSeen = new Map(); // ip -> [timestamps]

function rateLimited(ip) {
  const now = Date.now();
  const hits = (rateSeen.get(ip) ?? []).filter((t) => now - t < RATE_WINDOW_MS);
  hits.push(now);
  rateSeen.set(ip, hits);
  return hits.length > RATE_MAX;
}

// CORS: portal origins only (local file/dev + the two portal hosts).
// Alpha deployment must keep this allowlist tight — never '*'.
const CORS_ORIGINS = new Set(['null', 'https://rtbnxh.github.io', 'https://8ie8ieengine.xyz', 'https://www.8ie8ieengine.xyz', 'http://8ie8ieengine.xyz', 'http://www.8ie8ieengine.xyz']);
function corsHeaders(req) {
  const origin = req.headers.origin;
  if (!origin) return {};
  const ok = CORS_ORIGINS.has(origin) ||
    /^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?$/.test(origin);
  return ok ? { 'Access-Control-Allow-Origin': origin, 'Access-Control-Allow-Methods': 'GET, POST, OPTIONS', 'Access-Control-Allow-Headers': 'Content-Type' } : {};
}
function json(req, res, code, obj) {
  res.writeHead(code, { 'Content-Type': 'application/json', ...corsHeaders(req) });
  res.end(JSON.stringify(obj));
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let body = '';
    req.on('data', (chunk) => {
      body += chunk;
      if (body.length > 8192) {
        req.destroy();
        reject(new Error('body too large'));
      }
    });
    req.on('end', () => resolve(body));
    req.on('error', reject);
  });
}

const server = createServer(async (req, res) => {
  // Behind the gateway tunnel the real client IP arrives in
  // x-kat-client-ip (set by our loopback gateway from
  // CF-Connecting-IP). Faucet binds loopback only, so only local
  // processes can set it; caps/cooldown key on it.
  const fwd = req.headers['x-kat-client-ip'];
  const ip = (typeof fwd === 'string' && /^[0-9a-fA-F.:]{3,45}$/.test(fwd))
    ? fwd : (req.socket.remoteAddress ?? 'unknown');
  if (rateLimited(ip)) return json(req, res, 429, { ok: false, reason: 'rate-limit', detail: 'too many requests — try again in a minute' });
  try {
    const url = new URL(req.url, 'http://127.0.0.1');
    if (req.method === 'OPTIONS') {
      res.writeHead(204, corsHeaders(req));
      return res.end();
    }
    if (req.method === 'GET' && req.url === '/') {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
      return res.end(PAGE);
    }
    if (req.method === 'GET' && req.url === '/api/faucet/status') {
      return json(req, res, 200, { ok: true, ...(await getStatus(cfg)) });
    }
    // Gateway-lite: GET /api/address/<addr>/balance (confirmed UTXOs only)
    const balMatch = url.pathname.match(/^\/api\/address\/([^/]+)\/balance$/);
    if (req.method === 'GET' && balMatch) {
      const result = await getAddressBalance(cfg, decodeURIComponent(balMatch[1]).trim());
      return json(req, res, result.ok ? 200 : 400, result);
    }
    if (req.method === 'POST' && req.url === '/api/faucet/claim') {
      const body = JSON.parse(await readBody(req));
      if (typeof body?.address !== 'string') {
        return json(req, res, 400, { ok: false, reason: 'bad-address', detail: 'address must be a string' });
      }
      const result = await claim(cfg, body.address.trim(), ip);
      return json(req, res, result.ok ? 200 : 403, result);
    }
    return json(req, res, 404, { ok: false, reason: 'not-found', detail: 'unknown route' });
  } catch (err) {
    // Fail closed: never leak internals, never pretend a claim went through.
    console.error('faucet error:', err.message);
    return json(req, res, 500, { ok: false, reason: 'internal', detail: 'faucet unavailable — try again shortly' });
  }
});

// Port auto-detect (same pattern as the gateway): if the chosen port
// is held by another program, try the next ports up to +9 (18781 ->
// 18790 with the shipped config) instead of failing - and NEVER kill
// the holder. Port 0 (tests) keeps single-try ephemeral behaviour.
async function listenWithFallback() {
  const firstPort = cfg.service.port;
  const attempts = firstPort === 0 ? 1 : 10;
  let lastErr = null;
  for (let i = 0; i < attempts; i++) {
    const tryPort = firstPort === 0 ? 0 : firstPort + i;
    try {
      await new Promise((resolve, reject) => {
        const onErr = (e) => { server.removeListener('listening', onOk); reject(e); };
        const onOk = () => { server.removeListener('error', onErr); resolve(); };
        server.once('error', onErr);
        server.once('listening', onOk);
        server.listen(tryPort, cfg.service.host);
      });
      const port = server.address().port;
      const url = `http://${cfg.service.host}:${port}`;
      if (port !== firstPort) {
        console.log(`faucet port ${firstPort} was busy - using ${port} instead (holder left untouched)`);
      }
      console.log('');
      console.log('==================================================');
      console.log(`  KAT faucet (${cfg.network}) - OPEN THIS PAGE:`);
      console.log(`  ${url}`);
      console.log('  localhost only - public claim via gateway tunnel proxy (caps/cooldown)');
      console.log('==================================================');
      console.log('');
      // Windows only: open the claim page in the default browser.
      // Guarded so Linux / tests never spawn a browser. The URL above
      // is printed either way - if the browser does not open, paste it.
      if (process.platform === 'win32' && process.env.KAT_FAUCET_NO_OPEN !== '1') {
        try {
          const child = spawn('cmd', ['/c', 'start', '', url], { detached: true, stdio: 'ignore', windowsHide: true });
          child.on('error', () => {});
          child.unref();
        } catch { /* URL already printed - manual open still works */ }
      }
      return;
    } catch (e) {
      lastErr = e;
      if (e.code !== 'EADDRINUSE') throw e;
      console.log(`faucet port ${tryPort} is held by another program - trying next`);
    }
  }
  throw lastErr;
}

listenWithFallback().catch((err) => {
  console.error(`faucet failed to start: ${err.message}`);
  console.error(`Ports ${cfg.service.port}-${cfg.service.port + 9} may all be in use. Close the program holding one, or tell A.I.M. this message. Nothing was killed.`);
  process.exitCode = 1;
});
