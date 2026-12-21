// Proof that each MCP of ~/.mcp.json ANSWERS under this system: initialize, tools/list, then a REAL tool call
// (the server's `*_discover` if it exists: local, free, without effect). Usage: node prouver-mcp.mjs [name…]
// 🛑 The handshake alone proves NOTHING: the standard (mcp-switchboard) serves it from its MEMORY without starting the
//    server. Only a tools/call forces the real server to start and answer.
// ⚠️ Headers: those of the entry, `${VAR}` expanded, plus those of the `headersHelper` (token read in the state file).
import fs from 'node:fs';
import os from 'node:os';
import { execSync } from 'node:child_process';

// User scope (~/.claude.json) THEN the home folder scope (~/.mcp.json), which wins for the same name (Claude Code's
// precedence): stripe only exists in the first one.
const lire = (f) => { try { return JSON.parse(fs.readFileSync(`${os.homedir()}/${f}`, 'utf8')).mcpServers || {}; } catch { return {}; } };
const conf = { ...lire('.claude.json'), ...lire('.mcp.json') };
// `name` or `name=tool:{json}`: EXPLICIT call when the server has no reading tool without an argument (ssh_connect…).
const explicites = Object.fromEntries(process.argv.slice(2).filter((a) => a.includes('=')).map((a) => {
  const [nom, reste] = [a.slice(0, a.indexOf('=')), a.slice(a.indexOf('=') + 1)];
  const i = reste.indexOf(':');
  return [nom, { outil: reste.slice(0, i), args: JSON.parse(reste.slice(i + 1)) }];
}));
const voulus = process.argv.slice(2).map((a) => a.split('=')[0]);
const dev = (s) => String(s).replace(/\$\{(\w+)(?::-([^}]*))?\}/g, (_, v, d) => process.env[v] ?? d ?? '');
let id = 0;

async function rpc(url, entetes, methode, params, session) {
  const r = await fetch(url, {
    method: 'POST', signal: AbortSignal.timeout(60000),
    headers: { 'content-type': 'application/json', accept: 'application/json, text/event-stream', ...entetes, ...(session ? { 'mcp-session-id': session } : {}) },
    body: JSON.stringify({ jsonrpc: '2.0', id: ++id, method: methode, params }),
  });
  const texte = await r.text();
  if (!r.ok) throw new Error(`${methode} HTTP ${r.status} ${texte.slice(0, 120)}`);
  const json = texte.trim().startsWith('{') ? texte : (texte.split('\n').filter((l) => l.startsWith('data:')).pop() || '').slice(5);
  const m = JSON.parse(json);
  if (m.error) throw new Error(`${methode} : ${m.error.message}`);
  return { resultat: m.result, session: r.headers.get('mcp-session-id') || session };
}

async function prouver(nom, s) {
  if (s.type !== 'http') return `not http (${s.type || 'stdio'}): not judged here`;
  let entetes = Object.fromEntries(Object.entries(s.headers || {}).map(([k, v]) => [k, dev(v)]));
  if (s.headersHelper) entetes = { ...entetes, ...JSON.parse(execSync(s.headersHelper, { encoding: 'utf8', timeout: 10000 })) };
  const url = dev(s.url);
  const { session } = await rpc(url, entetes, 'initialize', { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'prouver-mcp', version: '1' } });
  await fetch(url, { method: 'POST', headers: { 'content-type': 'application/json', accept: 'application/json, text/event-stream', ...entetes, 'mcp-session-id': session }, body: JSON.stringify({ jsonrpc: '2.0', method: 'notifications/initialized' }) });
  const { resultat: liste } = await rpc(url, entetes, 'tools/list', {}, session);
  const outils = (liste.tools || []).map((t) => t.name);
  // Tool called: `*_discover`, otherwise a READING tool without a mandatory argument (documentation, health, current state);
  // never a tool that writes or pays.
  const sansArg = new Set((liste.tools || []).filter((t) => !(t.inputSchema?.required || []).length).map((t) => t.name));
  const decouverte = explicites[nom]?.outil || outils.find((t) => /_discover$/.test(t))
    || outils.find((t) => /^(tools_documentation|\w+_health(_check)?)$/.test(t))
    || outils.find((t) => sansArg.has(t) && /(^|_)(current|status|list)(_|$)/.test(t) && !/(write|set|delete|send|create)/.test(t));
  if (!decouverte) return `${outils.length} tools listed, no reading tool without an argument: call not made`;
  const { resultat } = await rpc(url, entetes, 'tools/call', { name: decouverte, arguments: explicites[nom]?.args || {} }, session);
  if (resultat.isError) throw new Error(`${decouverte} : ${JSON.stringify(resultat.content).slice(0, 160)}`);
  return `OK: ${outils.length} tools, ${decouverte} answered`;
}

let rouges = 0;
for (const [nom, s] of Object.entries(conf)) {
  if (voulus.length && !voulus.includes(nom)) continue;
  try { console.log(`${nom.padEnd(12)} ${await prouver(nom, s)}`); }
  catch (e) { rouges++; console.log(`${nom.padEnd(12)} ROUGE : ${String(e.message || e).slice(0, 200)}`); }
}
process.exit(rouges ? 1 : 0);
