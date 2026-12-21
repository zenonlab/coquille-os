// MCP browser (pw-mcp-proxy) under Linux: Playwright MCP starts Google Chrome by default (/opt/google/chrome, missing:
// Chrome only exists in the AUR, forbidden here). We point it to the Chromium of the official repositories (paquets.txt: chromium).
// Usage : node repliquer-navigateur.mjs <profiles.json> <chromium>
// ⚠️ Config officielle de @playwright/mcp : `browser.browserName` + `browser.launchOptions` (= LaunchOptions de Playwright,
//    including `executablePath`). An executablePath ALREADY set is never overwritten (explicit choice of the operator).
// ⚠️ The identities (cookies, sessions) do NOT carry over: Windows Chrome encrypts them by DPAPI, unreadable under Linux.
//    Each identity logs in again once under Linux (said in the replication doc), never copied.
import fs from 'node:fs';

const [fichier, chromium] = process.argv.slice(2);
if (!fichier || !chromium) { console.error('usage: repliquer-navigateur.mjs <profiles.json> <chromium>'); process.exit(2); }
if (!fs.existsSync(chromium)) { console.error(`REFUSED: ${chromium} missing (paquets.txt: chromium)`); process.exit(3); }
const conf = JSON.parse(fs.readFileSync(fichier, 'utf8'));
const b = ((conf.playwrightConfig ??= {}).browser ??= {});
b.browserName ??= 'chromium';
const lo = (b.launchOptions ??= {});
if (!lo.executablePath) lo.executablePath = chromium;
fs.writeFileSync(fichier, `${JSON.stringify(conf, null, 2)}\n`);
console.log(`  navigateur MCP : ${lo.executablePath}`);
