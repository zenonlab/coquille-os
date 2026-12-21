// Windows' ~/.claude.json to Linux: WHITE LIST of keys, merged into the Linux file (created by the installer).
// Usage : node repliquer-claude-json.mjs <.claude.json Windows> <.claude.json Linux>
// Without it (seen on 01/12): Linux Claude starts without the user-scope MCPs (stripe…) and replays the welcome.
// 🛑 NEVER `projects` (history of the requests per folder = conversation, operator 01/12: none), nor the MACHINE
//    identifiers (machineID, remoteControlMachineId: two machines do not share an identity), nor the caches.
// ⚠️ The Windows paths of `mcpServers` are rewritten AFTERWARDS by repliquer-chemins.mjs (single door of the paths).
import fs from 'node:fs';

const GARDEES = ['hasCompletedOnboarding', 'lastOnboardingVersion', 'oauthAccount', 'userID', 'mcpServers',
  'trainingConsentSettledAt', 'groveChoiceSeenAt', 'isQualifiedForDataSharing', 'hasSeenAutoModeEntryWarning'];
// --sans-compte (replication without secrets): the account (oauthAccount, email) does not go.
const args = process.argv.slice(2);
if (args[0] === '--sans-compte') { args.shift(); GARDEES.splice(GARDEES.indexOf('oauthAccount'), 1); }
const [src, dst] = args;
if (!src || !dst) { console.error('usage: repliquer-claude-json.mjs <windows> <linux>'); process.exit(2); }
const win = JSON.parse(fs.readFileSync(src, 'utf8'));
let lin = {};
try { lin = JSON.parse(fs.readFileSync(dst, 'utf8')); } catch { /* missing: created here */ }
for (const k of GARDEES) if (k in win) lin[k] = win[k];
// APPROVED folders (« Do you trust this folder? »): ONLY `hasTrustDialogAccepted` goes, never the rest of `projects`
// (history = conversation). Without it (seen on 01/12 in the VM): Claude reopened at startup stops on the trust
// question, in English, before resuming the conversation. Only the folders of the Windows home (C:/Users/<name>[/…])
// go, rewritten under the Linux home; a system folder (C:/Windows/System32) has no equivalent and stays.
const home = process.env.HOME;
let approuves = 0;
for (const [cle, v] of Object.entries(win.projects || {})) {
  const m = cle.replace(/\\/g, '/').match(/^[A-Za-z]:\/Users\/[^/]+(\/.*)?$/i);
  if (!v?.hasTrustDialogAccepted || !m || !home) continue;
  const linux = home + (m[1] || '');
  lin.projects ??= {};
  lin.projects[linux] = { ...lin.projects[linux], hasTrustDialogAccepted: true };
  approuves++;
}
fs.writeFileSync(dst, `${JSON.stringify(lin, null, 2)}\n`, { mode: 0o600 });
console.log(`  .claude.json: ${GARDEES.filter((k) => k in win).length} keys taken over, ${approuves} approved folder(s); neither history nor machine identity`);
