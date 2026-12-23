// Replication of the MCP standard (mcp-switchboard): what the config STARTS decides what is copied, never a written list.
// Usage :
//   node repliquer-mcp.mjs depots <switchboard.json> <home>  ⇒ one repository folder per line, relative to the home (to copy)
//   node repliquer-mcp.mjs venv   <switchboard.json>          ⇒ entry whose repository has .venv/bin/python: this python at the head
//                                                               of the entry's PATH, and as the command if it starts `python`
// 🛑 A Python server started by the system's `python` crashes under Arch (library installation refused, PEP 668):
//    each Python repository has ITS Linux .venv, and it is the CONFIG that names it (no line of the production MCPs modified).
// ⚠️ Repository = closest folder of the started script that holds package.json, requirements.txt or pyproject.toml; a script
//    in node_modules names the repository that contains this node_modules (npm ci rebuilds it).
import fs from 'node:fs';
import path from 'node:path';

const [mode, fichier, home] = process.argv.slice(2);
if (!['depots', 'venv'].includes(mode) || !fichier || (mode === 'depots' && !home)) {
  console.error('usage: node repliquer-mcp.mjs depots <switchboard.json> <home> | venv <switchboard.json>');
  process.exit(2);
}
const brut = fs.readFileSync(fichier, 'utf8').replace(/^\uFEFF/, '');
const conf = JSON.parse(brut);
const cle = ['serveurs', 'servers', 'mcpServers'].find((k) => conf[k]);
if (!cle) { console.error(`no server list in ${fichier}`); process.exit(2); }
const MARQUES = ['package.json', 'requirements.txt', 'pyproject.toml'];

function depotDe(s, existe) {
  const script = (s.args || []).find((a) => /\.(m?js|cjs|py)$/.test(a));
  if (!script) return null;
  const n = script.replace(/\\/g, '/');
  const i = n.indexOf('/node_modules/');
  if (i >= 0) return n.slice(0, i);
  let d = path.posix.dirname(n);
  while (d !== path.posix.dirname(d) && !MARQUES.some((m) => existe(path.posix.join(d, m)))) d = path.posix.dirname(d);
  return d === path.posix.dirname(d) ? path.posix.dirname(n) : d;
}

if (mode === 'depots') {
  // Paths of the Windows config (C:/Users/x/…): existence is judged where they are, on the mounted disk (home).
  const winHome = (Object.values(conf[cle]).flatMap((s) => s.args || []).find((a) => /^[A-Za-z]:[\\/]/.test(a)) || '')
    .replace(/\\/g, '/').match(/^[A-Za-z]:\/Users\/[^/]+/i)?.[0];
  if (!winHome) { console.error('Windows home not found in the config arguments'); process.exit(2); }
  const versMonte = (p) => path.posix.join(home, p.slice(winHome.length));
  const sortie = new Set();
  for (const s of Object.values(conf[cle])) {
    const d = depotDe({ args: (s.args || []).map((a) => a.replace(/\\/g, '/')) }, (p) => fs.existsSync(versMonte(p)));
    if (d && d.toLowerCase().startsWith(winHome.toLowerCase() + '/')) sortie.add(d.slice(winHome.length + 1));
    else if (d) console.error(`repository outside the home, not copied: ${d}`);
  }
  // 🛑 LOCAL dependencies (`"x": "file:../y"`) of each package.json of the repository, subpackages included, followed up to the
  //    fixed point: without them `npm ci` places a DEAD link (seen on 01/12: infra-mcp → sites/webzenon/packages/image-conventions,
  //    ERR_MODULE_NOT_FOUND at the first call). A folder already covered by a copied repository is not added.
  const lots = (dir) => {
    const r = [];
    for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
      // Same throwaway folders as repliquer.sh's copy (never copied, so never read): on the mounted disk, walking
      // them cost minutes (seen on 01/12 in the VM, 9p).
      if (['node_modules', '.git', 'target', '.stryker-tmp', '.venv', '__pycache__'].includes(e.name)) continue;
      const p = path.posix.join(dir, e.name);
      if (e.isDirectory()) r.push(...lots(p)); else if (e.name === 'package.json') r.push(p);
    }
    return r;
  };
  const couvert = (rel) => [...sortie].some((d) => rel === d || rel.startsWith(`${d}/`));
  const vus = new Set();
  for (let change = true; change;) {
    change = false;
    for (const d of [...sortie]) {
      if (vus.has(d)) continue;
      vus.add(d);
      // A server of the config whose folder is gone from this Windows is NAMED and left out: it stopped the whole
      // replication on a bare ENOENT (23/12/2026).
      if (!fs.existsSync(path.posix.join(home, d))) {
        console.error(`  server folder missing on this Windows, its server will not start here: ${d}`);
        sortie.delete(d);
        continue;
      }
      for (const pj of lots(path.posix.join(home, d))) {
        const j = JSON.parse(fs.readFileSync(pj, 'utf8'));
        for (const spec of Object.values({ ...j.dependencies, ...j.optionalDependencies })) {
          if (typeof spec !== 'string' || !spec.startsWith('file:')) continue;
          const rel = path.posix.relative(home, path.posix.resolve(path.posix.dirname(pj), spec.slice(5)));
          if (rel.startsWith('..')) { console.error(`local dependency outside the home, not copied: ${spec} (${pj})`); continue; }
          if (!couvert(rel)) { sortie.add(rel); change = true; }
        }
      }
    }
  }
  console.log([...sortie].sort().join('\n'));
} else {
  let poses = 0;
  for (const s of Object.values(conf[cle])) {
    const d = depotDe(s, (p) => fs.existsSync(p));
    const py = d && path.posix.join(d, '.venv/bin/python');
    if (!py || !fs.existsSync(py)) continue;
    s.env = { ...(s.env || {}), PATH: `${path.posix.dirname(py)}:\${PATH}` };
    if (/^python3?$/.test(s.command || '')) s.command = py;
    poses++;
  }
  fs.writeFileSync(fichier, JSON.stringify(conf, null, 2) + '\n');
  console.log(`venvs placed: ${poses}`);
}
