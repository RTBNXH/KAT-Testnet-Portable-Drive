// Minimal JSON-RPC client for the KAT node. No dependencies (Node fetch).
// Auth: rpcuser/rpcpassword are read from the node's own bitcoin.conf at
// call time — never stored in code, never logged, never written elsewhere.
// The client takes host/port/datadir/wallet as parameters so the same code
// points at the public testnet when it launches (see config.json).
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

function readRpcAuth(datadir) {
  datadir = datadir.replace('%USERPROFILE%', process.env.USERPROFILE || process.env.HOME || '');
  // Desktop seed: cookie auth from testnet3/.cookie — chain=test puts
  // node data in the testnet3 subdir (chainparamsbase.cpp), NOT
  // testnet/ (v2 bug, caught 2026-12-16 audit).
  try {
    const cookie = readFileSync(join(datadir, 'testnet3', '.cookie'), 'utf8').trim();
    const i = cookie.indexOf(':');
    if (i > 0) return { user: cookie.slice(0, i), pass: cookie.slice(i + 1) };
  } catch {}
  const conf = readFileSync(join(datadir, 'bitcoin.conf'), 'utf8');
  const user = conf.match(/^rpcuser=(.+)$/m)?.[1]?.trim();
  const pass = conf.match(/^rpcpassword=(.+)$/m)?.[1]?.trim();
  if (!user || !pass) throw new Error('rpc credentials not found in bitcoin.conf');
  return { user, pass };
}

export async function rpcCall({ host, rpcPort, datadir, wallet, method, params = [] }) {
  const { user, pass } = readRpcAuth(datadir);
  const base = `http://${host}:${rpcPort}`;
  const url = wallet ? `${base}/wallet/${encodeURIComponent(wallet)}` : base;
  const res = await fetch(url, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: 'Basic ' + Buffer.from(`${user}:${pass}`).toString('base64'),
    },
    body: JSON.stringify({ jsonrpc: '1.0', id: 'kat-faucet', method, params }),
  });
  const data = await res.json();
  if (data.error) throw new Error(`node RPC ${method} failed: ${data.error.message}`);
  return data.result;
}
