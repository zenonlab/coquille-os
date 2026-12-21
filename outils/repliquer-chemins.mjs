// Rewrites a JSON of the Windows environment (Claude Code's settings.json, ctxroute-config.json) for this Linux.
// Usage: node repliquer-chemins.mjs <file.json> <Windows home, e.g. C:/Users/name> <Linux home, e.g. /home/name>
// 🛑 Walks the STRINGS of the JSON (never a sed on the text: escaped `\\`, quotes, order of the keys kept).
// Rules, and ONLY them:
//  - prefix of the Windows home (C:/… or C:\…, case ignored) ⇒ Linux home, `\` separators of the rest ⇒ `/`;
//  - EVERY `<name>.exe` ⇒ `<name>` (its Linux binary, built at the same place by repliquer.sh). 08/12: only ctxroute.exe
//    was rewritten, the hooks of ctxroute-policies, safe-growth and stack kept a .exe: guards dead under Linux in
//    silence. repliquer.sh then refuses any hook whose program is missing (repliquer-hooks.mjs), so the class is closed;
//  - `10.87.87.1` ⇒ `127.0.0.1`: network card DEDICATED to ctxroute's Windows profile, the published default is 127.0.0.1.
// ⚠️ A Windows path OUTSIDE the home (D:\…, R:\…) is REPORTED (code 3) and left as it is: never guessed.
import fs from 'node:fs';

// Other matches (Windows folder outside the home): `WIN=LINUX` arguments on top, declared by the caller.
const [fichier, winHome, linuxHome, ...autres] = process.argv.slice(2);
if (!fichier || !winHome || !linuxHome || autres.some((a) => !a.includes('='))) {
  console.error('usage: node repliquer-chemins.mjs <file.json> <Windows home> <Linux home> [WIN=LINUX…]');
  process.exit(2);
}
const echappe = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
// ⚠️ The rest of a path stops at `;` and `,`: a list `a;b` (CLAUDE_CODE_PLUGIN_DIRS) holds SEVERAL paths.
const regle = (win, linux) => [new RegExp(echappe(win).replace(/\//g, '[\\\\/]') + '((?:[\\\\/][^"\\s;,]*)?)', 'gi'), linux];
// ⚠️ The LONGEST Windows prefix wins: otherwise the home rule swallows everything below it and a more precise
//    match never acts (seen on 01/12: AppData/Local/Temp became ~/AppData/Local/Temp, never cleaned).
// Windows' Temp = Linux's temporary folder (TMPDIR, otherwise /tmp), always.
const paires = [[winHome, linuxHome], [`${winHome}/AppData/Local/Temp`, process.env.TMPDIR || '/tmp'], ...autres.map((a) => a.split('='))];
const regles = paires.sort((a, b) => b[0].length - a[0].length).map(([w, l]) => regle(w, l));
const restes = [];

function convertir(s) {
  let t = s;
  for (const [motif, linux] of regles) t = t.replace(motif, (_, reste) => linux + reste.replace(/\\/g, '/'));
  t = t.replace(/([\w.-]+)\.exe\b/gi, '$1').replace(/\b10\.87\.87\.1\b/g, '127.0.0.1');
  for (const m of t.matchAll(/\b[A-Za-z]:[\\/][^"\s]*/g)) restes.push(m[0]);
  return t;
}
function parcourir(v) {
  if (typeof v === 'string') return convertir(v);
  if (Array.isArray(v)) return v.map(parcourir);
  if (v && typeof v === 'object') return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, parcourir(x)]));
  return v;
}

const brut = fs.readFileSync(fichier, 'utf8').replace(/^\uFEFF/, '');
fs.writeFileSync(fichier, JSON.stringify(parcourir(JSON.parse(brut)), null, 2) + '\n');
if (restes.length) {
  console.error(`Windows paths outside the home left as they are (${fichier}):\n  ` + [...new Set(restes)].join('\n  '));
  process.exit(3);
}
