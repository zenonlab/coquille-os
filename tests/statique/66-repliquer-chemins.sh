# ENVIRONMENT REPLICATION (01/12/2026): outils/repliquer-chemins.mjs rewrites settings.json and ctxroute-config.json
# from Windows for Linux. A list `a;b` MUST give two Linux paths (seen on 01/12: the 2nd stayed Windows), the
# ctxroute binary loses `.exe`, the dedicated address 10.87.87.1 becomes 127.0.0.1, an undeclared path outside the home exits with code 3.
# repliquer.sh: "$@" carries the WIN=LINUX mappings up to step 3; a `set --` overwrote them (seen on 01/12, code 2).
# .claude.json: allow-list (user-scope MCP kept; never projects nor machineID; account only with secrets).
# couvre: outils/copie-incrementale.sh outils/repliquer-chemins.mjs outils/repliquer.sh outils/repliquer-mcp.mjs outils/repliquer-claude-json.mjs outils/repliquer-navigateur.mjs outils/*.sh outils/*.mjs
# sabotage: the rest of a path that swallows `;` ; a path outside the home kept silent ; a `set --` in repliquer.sh ; projects in the allow-list ; file: dependency not followed ; rules not sorted by length ; browser choice overwritten ; copy that reads everything again (--ignore-times)
. "$(dirname "$0")/commun.sh"
command -v node >/dev/null || { ko "node missing: replication cannot be judged (paquets.txt: nodejs)"; exit $rouge; }
# KEPT VERDICT (08/12/2026): every case below is fixed files in, files out (no clock, no network), so the verdict is a
# pure function of the replication tools, node and rsync: kept in memo, replayed only when one of them changes
# (measured: 1.3 s alone, ~2.3 s inside the parallel run, ~20 node starts; the static step over its 5 s budget).
# 🛑 Any new tool this guard runs MUST enter the key below, or its change would be judged by an old verdict.
# Versions by CONTENT (memo_cle also hashes file NAMES: a temporary file would move the key at every run).
k=$(memo_cle "$racine"/outils/*.sh "$racine/outils/repliquer-chemins.mjs" "$racine/outils/repliquer.sh"   "$racine/outils/repliquer-mcp.mjs" "$racine/outils/repliquer-claude-json.mjs" "$racine/outils/repliquer-navigateur.mjs" "$racine/outils/repliquer-hooks.mjs")-$(   { node --version; rsync --version 2>/dev/null | head -n 1; } | sha256sum | cut -c1-16)
if memo_lire 66-repliquer "$k" > /dev/null; then ok "replication: kept verdict (same tools, node and rsync)"; exit $rouge; fi
juger() {   # juger <script.mjs>: shows each defect
  d=$(mktemp -d)
  printf '%s' '{"env":{"P":"C:/Users/w/a;C:\\Users\\w\\Desktop\\b"},"c":"C:/Users/w/x/ctxroute.exe hook","g":"C:/Users/w/Desktop/safe-growth/release/safe-growth.exe hook","u":"http://10.87.87.1:8787/p"}' > "$d/s.json"
  node "$1" "$d/s.json" C:/Users/w /home/l >/dev/null 2>&1 || echo "non-zero code on a file all inside the home"
  grep -q '"P": "/home/l/a;/home/l/Desktop/b"' "$d/s.json" || echo "list a;b badly rewritten"
  grep -q '"/home/l/x/ctxroute hook"' "$d/s.json" || echo "ctxroute binary not rewritten"
  grep -q '"/home/l/Desktop/safe-growth/release/safe-growth hook"' "$d/s.json" || echo "a .exe other than ctxroute kept (guard dead under Linux, 08/12)"
  grep -q '127.0.0.1:8787' "$d/s.json" || echo "address 10.87.87.1 kept"
  printf '%s' '{"d":"D:/Screenshots"}' > "$d/h.json"
  node "$1" "$d/h.json" C:/Users/w /home/l >/dev/null 2>&1; [ $? -eq 3 ] || echo "path outside the home not reported"
  printf '%s' '{"d":"D:/Screenshots"}' > "$d/h.json"
  node "$1" "$d/h.json" C:/Users/w /home/l D:/Screenshots=/home/l/Captures >/dev/null 2>&1 && grep -q '/home/l/Captures' "$d/h.json" || echo "declared mapping ignored"
  rm -rf "$d"
}
s="$racine/outils/repliquer-chemins.mjs"
d=$(juger "$s")
[ -z "$d" ] && ok "replication: paths, binary, address and lists rewritten for Linux" || ko "replication: $(echo "$d" | tr '\n' ';')"
t=$(mktemp --suffix=.mjs); sed 's/\[^"\\\\s;,\]\*/[^"\\\\s]*/' "$s" > "$t"; a=$(juger "$t")
sed 's/if (restes.length)/if (false)/' "$s" > "$t"; b=$(juger "$t")
sed 's/w\.-\]+)/w.-]+)(?<=ctxroute)/' "$s" > "$t"; e=$(juger "$t"); rm -f "$t"
[ -n "$a" ] && [ -n "$b" ] && [ -n "$e" ] && ok "replication guard seen red on its three sabotages" || ko "replication guard BLIND"
setv() {
  c=$(grep -v '^[[:space:]]*#' "$1")
  has "$c" 'set --' && echo "set -- in repliquer.sh"
  has "$c" 'command -v claude' && echo "command -v claude (under WSL: Windows' claude)"
  has "$c" 'Desktop/ctxroute-release' || echo "served folder ctxroute-release not copied"
  echo "$c" | grep -q -- '--exclude=.claude/projects' || echo "conversations copied (operator, 01/12: none)"
  echo "$c" | grep -q -- '--exclude=.claude/file-history' || echo "file history of the conversations copied (operator, 01/12: no conversation)"
  echo "$c" | grep -q 'for m in .claude/projects/\*/memory' || echo "Claude's memory not copied (it lives under projects, excluded)"
  echo "$c" | grep -q -- '--exclude=.stryker-tmp' || echo "mutation sandboxes copied (whole copies of the repositories)"
  echo "$c" | grep -q -- '--exclude=.codex/thread_history_' || echo "Codex conversations copied (operator, 01/12: none)"
  echo "$c" | grep -q -- 'cles="--exclude=.codex/auth.json' || echo "Codex token copied without --avec-secrets"
  echo "$c" | grep -q -- '--exclude=.secrets.json' || echo "repositories' key files copied without --avec-secrets"
  has "$c" 'ctxroute-release/service/install-linux' && echo "Node daemon installed (production = Rust binary)"
  echo "$c" | grep -q 'ctxroute-rs/service/install-linux.sh' || echo "Rust ctxroute daemon not installed"
  has "$c" 'repliquer-hooks.mjs" "$HOME/.claude/settings.json" || exit 4' || echo "replication can end with a hook program missing"
  has "$c" 'Desktop/safe-growth' || echo "safe-growth (commit and end guards) not copied"
}
r="$racine/outils/repliquer.sh"; d=$(setv "$r")
t=$(mktemp); { cat "$r"; echo 'set -- a'; } > "$t"; a=$(setv "$t"); rm -f "$t"
[ -z "$d" ] && [ -n "$a" ] && ok "repliquer.sh keeps its WIN=LINUX mappings (no set --, seen red on sabotage)" || ko "repliquer.sh: ${d:-blind guard}"
# repliquer-mcp.mjs venv: a Python server started by `python` MUST receive its repository's .venv (Arch refuses the system python).
venvj() {   # venvj <repliquer-mcp.mjs>: shows the defect
  w=$(mktemp -d); mkdir -p "$w/depot/.venv/bin"; : > "$w/depot/requirements.txt"; : > "$w/depot/.venv/bin/python"
  printf '{"serveurs":{"s":{"command":"python","args":["%s/depot/x.py"]}}}' "$w" > "$w/sw.json"
  node "$1" venv "$w/sw.json" >/dev/null 2>&1
  grep -q "\"command\": \"$w/depot/.venv/bin/python\"" "$w/sw.json" && grep -q "\"PATH\": \"$w/depot/.venv/bin:" "$w/sw.json" || echo "venv not set"
  rm -rf "$w"
}
m="$racine/outils/repliquer-mcp.mjs"; d=$(venvj "$m")
t=$(mktemp --suffix=.mjs); sed 's/^    s.env = .*$//' "$m" > "$t"; a=$(venvj "$t"); rm -f "$t"
[ -z "$d" ] && [ -n "$a" ] && ok "Python MCP: repository's .venv set by the config (seen red on sabotage)" || ko "Python MCP: ${d:-blind guard}"
tmpw() {   # tmpw <repliquer-chemins.mjs>: Windows' Temp (under the home) MUST become Linux's temporary folder
  d=$(mktemp -d); printf '%s' '{"t":"C:\\Users\\w\\AppData\\Local\\Temp\\x"}' > "$d/s.json"
  TMPDIR=/tmp node "$1" "$d/s.json" C:/Users/w /home/l >/dev/null 2>&1
  grep -q '"/tmp/x"' "$d/s.json" || echo "Windows' Temp copied under the home ($(cat "$d/s.json"))"; rm -rf "$d"
}
m="$racine/outils/repliquer-chemins.mjs"; d=$(tmpw "$m")
t=$(mktemp --suffix=.mjs); sed 's/^const regles = paires.sort((a, b) => b\[0\].length - a\[0\].length)/const regles = paires/' "$m" > "$t"; a=$(tmpw "$t"); rm -f "$t"
[ -z "$d" ] && [ -n "$a" ] && ok "replication: longest prefix first, Windows' Temp = /tmp (seen red on sabotage)" || ko "Temp: ${d:-blind guard}"
r="$racine/outils/repliquer.sh"; s=$(grep -v '^[[:space:]]*#' "$r")
echo "$s" | grep -q 'tar -cf - --exclude=.ssh/control --exclude=.ssh/sockets .ssh' && echo "$s" | grep -q "chmod 600" \
  && ok "SSH keys copied with secrets, mode 600, live connections excluded" || ko "repliquer.sh no longer copies ~/.ssh properly (MCP ssh and infra dead under Linux)"
nav() {   # nav <repliquer-navigateur.mjs>: Chromium designated, choice already set never overwritten
  d=$(mktemp -d); : > "$d/chromium"
  printf '%s' '{"playwrightConfig":{"browser":{"launchOptions":{"args":["--disable-gpu"]}}}}' > "$d/p.json"
  node "$1" "$d/p.json" "$d/chromium" >/dev/null 2>&1; grep -q "\"executablePath\": \"$d/chromium\"" "$d/p.json" || echo "Chromium not designated"
  grep -q disable-gpu "$d/p.json" || echo "existing arguments lost"
  printf '%s' '{"playwrightConfig":{"browser":{"launchOptions":{"executablePath":"/x"}}}}' > "$d/q.json"
  node "$1" "$d/q.json" "$d/chromium" >/dev/null 2>&1; grep -q '"/x"' "$d/q.json" || echo "explicit choice overwritten"
  node "$1" "$d/q.json" "$d/absent" >/dev/null 2>&1 && echo "missing Chromium accepted"; rm -rf "$d"
}
m="$racine/outils/repliquer-navigateur.mjs"; d=$(nav "$m")
t=$(mktemp --suffix=.mjs); sed 's/^if (!lo.executablePath) lo.executablePath = chromium;/lo.executablePath = chromium;/' "$m" > "$t"; a=$(nav "$t"); rm -f "$t"
[ -z "$d" ] && [ -n "$a" ] && ok "MCP browser: Chromium designated, explicit choice kept (seen red on sabotage)" || ko "browser: ${d:-blind guard}"
fdep() {   # fdep <repliquer-mcp.mjs>: shows the defect (`file:` dependency of a sub-package followed up to the neighbour repository)
  d=$(mktemp -d); mkdir -p "$d/h/A/sous" "$d/h/B"
  printf '%s' '{"serveurs":{"a":{"args":["C:/Users/w/A/s.js"]},"g":{"args":["C:/Users/w/gone/s.js"]}}}' > "$d/c.json"
  printf '%s' '{}' > "$d/h/A/package.json"; : > "$d/h/A/s.js"; printf '%s' '{}' > "$d/h/B/package.json"
  printf '%s' '{"dependencies":{"b":"file:../../B"}}' > "$d/h/A/sous/package.json"
  node "$1" depots "$d/c.json" "$d/h" 2>/dev/null | grep -qx B || echo "local dependency of a sub-package not copied"
  e=$(node "$1" depots "$d/c.json" "$d/h" 2>&1 >/dev/null) && has "$e" 'server folder missing on this Windows, its server will not start here: gone' || echo "a missing server folder stops the replication, or is silent"
  rm -rf "$d"
}
m="$racine/outils/repliquer-mcp.mjs"; d=$(fdep "$m")
t=$(mktemp --suffix=.mjs); sed 's/if (!couvert(rel)) { sortie.add(rel); change = true; }//' "$m" > "$t"; a=$(fdep "$t"); rm -f "$t"
t=$(mktemp --suffix=.mjs); sed 's/^      if (!fs.existsSync(path.posix.join(home, d))) {/      if (false) {/' "$m" > "$t"; b=$(fdep "$t"); rm -f "$t"; has "$b" 'missing server folder' || a=
[ -z "$d" ] && [ -n "$a" ] && ok "MCP: file: dependencies of the sub-packages copied (seen red on sabotage)" || ko "MCP file:: ${d:-blind guard}"
cjson() {   # cjson <repliquer-claude-json.mjs>: shows the defect
  d=$(mktemp -d)
  printf '%s' '{"projects":{"C:/x":{"h":[1]},"C:/Users/t":{"hasTrustDialogAccepted":true,"history":[1]}},"machineID":"m","mcpServers":{"s":{}},"oauthAccount":{"e":1},"hasCompletedOnboarding":true}' > "$d/w.json"
  HOME=/home/t node "$1" "$d/w.json" "$d/l.json" >/dev/null 2>&1 || echo "code non nul"
  grep -q '"history"\|"h"\|"C:/x"\|"machineID"' "$d/l.json" 2>/dev/null && echo "project history or machine identity copied"
  # Folder approved under Windows (home) ⇒ approved under Linux, otherwise Claude stops on « Do you trust this folder? » (01/12).
  tr -d ' \n' < "$d/l.json" | grep -q '"/home/t":{"hasTrustDialogAccepted":true}' || echo "approved folders lost (trust question at start)"
  grep -q '"mcpServers"' "$d/l.json" 2>/dev/null || echo "user-scope MCP lost"
  node "$1" --sans-compte "$d/w.json" "$d/l2.json" >/dev/null 2>&1; grep -q oauthAccount "$d/l2.json" 2>/dev/null && echo "account copied without --avec-secrets"
  rm -rf "$d"
}
m="$racine/outils/repliquer-claude-json.mjs"; d=$(cjson "$m")
t=$(mktemp --suffix=.mjs); sed "s/^const GARDEES = \[/const GARDEES = ['projects', /" "$m" > "$t"; a=$(cjson "$t"); rm -f "$t"
[ -z "$d" ] && [ -n "$a" ] && ok ".claude.json: allow-list, neither projects nor machine identity (seen red on sabotage)" || ko ".claude.json: ${d:-blind guard}"
# INCREMENTAL COPY (02/12): repliquer.sh copies through `copier` (rsync), never tar; 2nd pass = 0 file transferred;
# conversations and node_modules excluded as before.
incr() {   # incr <copie-incrementale.sh>: shows the defect
  d=$(mktemp -d); mkdir -p "$d/w/.claude/projects/p" "$d/w/.claude/skills" "$d/w/Desktop/r/node_modules" "$d/l"
  echo a > "$d/w/.claude/skills/s.md"; echo c > "$d/w/.claude/projects/p/c.jsonl"; echo n > "$d/w/Desktop/r/node_modules/n"; echo r > "$d/w/Desktop/r/x"
  ( . "$1"; copier "$d/w" "$d/l" --exclude=.claude/projects --exclude=node_modules .claude Desktop/r ) >/dev/null 2>&1 || echo "copy failed"
  [ -f "$d/l/.claude/skills/s.md" ] && [ -f "$d/l/Desktop/r/x" ] || echo "files not copied"
  [ -e "$d/l/.claude/projects" ] || [ -e "$d/l/Desktop/r/node_modules" ] && echo "exclusions lost (conversations or node_modules copied)"
  n=$( . "$1"; copier "$d/w" "$d/l" --exclude=.claude/projects --exclude=node_modules --out-format=%n .claude Desktop/r | grep -cv '/$' )
  [ "$n" = 0 ] || echo "2nd pass: $n file(s) copied again without change"
  rm -rf "$d"
}
m="$racine/outils/copie-incrementale.sh"; d=$(incr "$m")
t=$(mktemp); sed 's/synchro -aR/synchro -aR --ignore-times/' "$m" > "$t"; a=$(incr "$t"); rm -f "$t"
grep -q 'tar -cf - \$sessions\|tar -cf - \$excl' "$racine/outils/repliquer.sh" && d="$d repliquer.sh still copies through tar (everything copied again)"
[ -z "$d" ] && [ -n "$a" ] && ok "incremental replication: 2nd pass = 0 file, exclusions kept (seen red on sabotage)" || ko "incremental copy: ${d:-blind guard}"
# A file its owner's Windows removes during the copy (rsync: 24) does not stop the environment; a real failure (23) does.
parti() {   # parti <copie-incrementale.sh> <code> [<side>...]: the code of a copy whose rsync ends with <code>, its errors said by <side>
  d=$(mktemp -d); _c=$2; _f=$1; shift 2; { echo '#!/bin/sh'; for _s in "$@"; do echo "echo 'rsync: [$_s] failed' >&2"; done; echo "exit $_c"; } > "$d/rsync"; chmod +x "$d/rsync"
  ( . "$_f"; PATH="$d:$PATH"; copier "$d" "$d" x ) >/dev/null 2>&1; echo $?; rm -rf "$d"
}
m="$racine/outils/copie-incrementale.sh"; t=$(mktemp); sed 's/"$_r" = 24/"$_r" = never/' "$m" > "$t"; a=$(parti "$t" 24); rm -f "$t"
d="$(parti "$m" 24) $(parti "$m" 23) $(parti "$m" 0) $(parti "$m" 23 sender) $(parti "$m" 23 sender receiver)"   # 30/12/2026: Windows' unreadable junctions
t=$(mktemp); sed 's/"$_r" = 23/"$_r" = never/' "$m" > "$t"; j=$(parti "$t" 23 sender); rm -f "$t"
 nus=$(grep -nE '(^|[|&;({ ])rsync +-' "$racine"/outils/*.sh | grep -vE ':[0-9]+:[[:space:]]*#')
[ "$d" = "0 23 0 0 23" ] && [ "$a" = 24 ] && [ "$j" = 23 ] && [ -z "$nus" ] && ok "replication: a file gone during the copy is no failure, a real one is (seen red on sabotage)" || ko "copy of a living Windows (codes for 24, 23, 0, 23 read, 23 written): $d; sabotage: $a; rsync outside synchro: $nus"
# Every build of a script delivered in outils/ goes through forge (23/12/2026): a bare cargo escapes the memory door,
# takes every core and fills the session's small tmpfs (a tenth of the RAM) on a small PC.
nu() { grep -nE '(^|[^-[:alnum:]])cargo +(build|install|test|run)|CARGO_TARGET_DIR=' "$@" | grep -vE '^([^:]*:)?[0-9]+:[[:space:]]*#'; }
d=$(nu "$racine"/outils/*.sh); has "$(cat "$racine/outils/repliquer.sh")" 'forge build --release' || d="$d repliquer.sh builds nothing through forge"
t=$(mktemp); sed 's/forge build --release/cargo build --release/' "$racine/outils/repliquer.sh" > "$t"; a=$(nu "$t"); rm -f "$t"
[ -z "$d" ] && [ -n "$a" ] && ok "scripts of outils/: every build through forge (seen red on sabotage)" || ko "bare cargo in outils/: ${d:-blind guard}"
# `batir` PLAYED with a fake forge: installing never fails on a warning brought by a newer cargo (23/12/2026).
pose() {   # pose <repliquer.sh>: says so when a build would stop on a warning
  d=$(mktemp -d); mkdir "$d/x" "$d/bin"; printf '%s\n' '#!/bin/sh' '[ "$1" != build ] || [ "${CARGO_BUILD_WARNINGS:-}" = warn ]' > "$d/bin/forge"; chmod +x "$d/bin/forge"
  sed -n '/^batir() {/,/^}/p' "$1" > "$d/f.sh"
  HOME="$d" PATH="$d/bin:$PATH" sh -c '. "$1"; batir x y "$2"' sh "$d/f.sh" "$d/out" || echo "an installed program stops on a build warning"
  rm -rf "$d"
}
m="$racine/outils/repliquer.sh"; d=$(pose "$m"); t=$(mktemp); sed 's/CARGO_BUILD_WARNINGS=warn //' "$m" > "$t"; a=$(pose "$t"); rm -f "$t"
[ -z "$d" ] && [ -n "$a" ] && ok "replication: a build warning never stops the installation (seen red on sabotage)" || ko "batir: ${d:-blind guard}"
hk() {   # hk <repliquer-hooks.mjs>: a missing hook program is refused (4), a present one passes (0)
  d=$(mktemp -d)
  printf '%s' '{"hooks":{"PreToolUse":[{"hooks":[{"command":"/nonexistent/guard --x"}]}]}}' > "$d/m.json"
  node "$1" "$d/m.json" >/dev/null 2>&1; [ $? -eq 4 ] || echo "missing hook program not refused"
  printf '%s' '{"hooks":{"PreToolUse":[{"hooks":[{"command":"\"/bin/sh\" -c true"},{"command":"node x.js"}]}]}}' > "$d/p.json"
  node "$1" "$d/p.json" >/dev/null 2>&1 || echo "present programs refused"
  rm -rf "$d"
}
m="$racine/outils/repliquer-hooks.mjs"; d=$(hk "$m")
t=$(mktemp --suffix=.mjs); sed 's/if (manquants.size)/if (false)/' "$m" > "$t"; e=$(hk "$t"); rm -f "$t"
[ -z "$d" ] && [ -n "$e" ] && ok "replication refuses a hook whose program is missing (seen red on sabotage)" || ko "repliquer-hooks.mjs: ${d:-blind guard}"
[ "$rouge" = 0 ] && memo_garder 66-repliquer "$k" vert
exit $rouge
