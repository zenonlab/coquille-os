// Every program a hook of Claude Code's settings.json starts EXISTS on this Linux (08/12/2026).
// Usage: node repliquer-hooks.mjs <settings.json>   ⇒ 0 all present, 4 a program missing (named), 2 usage/unreadable.
// 🛑 Why: a hook whose program is missing is a NON-blocking error for Claude Code: the guard it carries is dead and
// nothing says so. Seen on 08/12: ctxroute-policies.exe, safe-growth.exe and stack.exe kept under Linux. Replication
// ends on this check, never on « REPLICATED » with a dead guard.
// Program = first word of the command (quotes understood); absolute path ⇒ executable file; bare name ⇒ found in PATH.
import fs from 'node:fs';
import path from 'node:path';

const [fichier] = process.argv.slice(2);
if (!fichier) { console.error('usage: node repliquer-hooks.mjs <settings.json>'); process.exit(2); }
let s;
try { s = JSON.parse(fs.readFileSync(fichier, 'utf8').replace(/^﻿/, '')); } catch (e) { console.error(`unreadable ${fichier}: ${e.message}`); process.exit(2); }

const commandes = [];
for (const groupes of Object.values(s.hooks || {})) for (const g of groupes || []) for (const h of g.hooks || []) if (h.command) commandes.push(h.command);
if (s.statusLine?.command) commandes.push(s.statusLine.command);

export function programme(c) {
  const m = c.trim().match(/^"([^"]+)"|^'([^']+)'|^(\S+)/);
  return m ? (m[1] ?? m[2] ?? m[3]) : '';
}
const executable = (p) => { try { fs.accessSync(p, fs.constants.X_OK); return fs.statSync(p).isFile(); } catch { return false; } };
const dansPath = (n) => (process.env.PATH || '').split(':').some((d) => d && executable(path.join(d, n)));

const manquants = new Set();
for (const c of commandes) {
  const p = programme(c);
  if (!p || /^[A-Z_]+=/.test(p)) continue;
  if (p.startsWith('/') ? !executable(p) : !dansPath(p)) manquants.add(p);
}
if (manquants.size) {
  console.error(`REFUSED: ${manquants.size} hook program(s) missing on this Linux (their guards would be dead in silence):\n  ` + [...manquants].join('\n  '));
  process.exit(4);
}
console.log(`hooks: ${commandes.length} command(s), every program present`);
