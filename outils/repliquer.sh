#!/bin/sh
# REPLICATION of Claude Code's environment from Windows to this Linux (operator, 01/12/2026: « replicate everything »).
# Usage (user, never root): sh outils/repliquer.sh [--avec-secrets] <mounted Windows home> [written Windows home] [WIN=LINUX…]
#   ex. sh outils/repliquer.sh /mnt/windows/Users/<you> C:/Users/<you> D:/Screenshots=$HOME/Captures
# Copies: ~/.claude (rules, memory, skills, hooks, docs), ~/.mcp.json, ~/.codex, Desktop/ctxroute{,-release,-policies,-rs};
# rewrites the paths (outils/repliquer-chemins.mjs); compiles ctxroute; installs Claude Code; starts it at session
# startup (XDG entry, can be turned off in Settings > Startup). REPLAYABLE: running again = updating.
# 🛑 NO CONVERSATION copied (operator, 01/12: « they are useless, ctxroute has everything »): ~/.claude/projects excluded.
# 🛑 SECRETS copied only with --avec-secrets (operator's yes on 01/12 for their machine): ~/.claude/.credentials.json
#    (Claude login) and ~/.claude/secrets, permissions 600/700, machine to machine, never through an outside service.
# ⚠️ node_modules and target are NOT copied (Windows binaries): `npm ci` / cargo rebuild them under Linux.
set -eu
secrets=""; [ "${1:-}" = "--avec-secrets" ] && { secrets=1; shift; }
src=${1:?"mounted Windows home (e.g. /mnt/windows/Users/name)"}; shift
[ "$(id -u)" -ne 0 ] || { echo "REFUSED: to be run as the user, not root (the copied home would be root's)"; exit 2; }
[ -d "$src/.claude" ] || { echo "REFUSED: $src/.claude not found (Windows partition mounted?)"; exit 2; }
win=${1:-}; [ $# -gt 0 ] && shift
if [ -z "$win" ]; then
  case $src in /mnt/[a-z]/*) l=$(echo "$src" | cut -c6 | tr a-z A-Z); win="$l:${src#/mnt/?}";; *) echo "REFUSED: written Windows home to give (e.g. C:/Users/name)"; exit 2;; esac
fi
ici=$(cd "$(dirname "$0")" && pwd)
. "$ici/copie-incrementale.sh"   # copier: rsync, replaying = only copying what changed
command -v node >/dev/null || { echo "REFUSED: node missing (paquets.txt: nodejs)"; exit 2; }

echo "1/6 copy (without conversations, secrets, node_modules, target)"
# specs/tla/states = states of the TLC checker (6,450 generated files, ignored by git, seen on 01/12).
# .stryker-tmp = sandboxes of the mutation tests (whole copies of the repository, seen on 01/12), throwaway like target.
# Key files IN the repositories (.secrets.json, .env, tokens): copied only with --avec-secrets.
cles="--exclude=.codex/auth.json --exclude=.codex/.sandbox-secrets --exclude=.secrets.json --exclude=.env --exclude=*.env --exclude=token*.json --exclude=credentials*.json"
[ -n "$secrets" ] && cles=""
excl="--exclude=node_modules --exclude=target --exclude=.stryker-tmp --exclude=*.exe --exclude=.venv $cles"
cd "$src"
# ⚠️ NEVER `set --` here: "$@" carries the WIN=LINUX matches of step 2 (seen on 01/12: overwritten, code 2).
# Desktop/ctxroute-release = SERVED folder (src/hooks, wiring.json read by the binary; seen on 01/12: doctor broken without it).
presents=""; for p in .claude .mcp.json .codex Desktop/ctxroute Desktop/ctxroute-release Desktop/ctxroute-policies Desktop/ctxroute-rs Desktop/safe-growth; do [ -e "$p" ] && presents="$presents $p"; done
# 🛑 Everything kept PER SESSION = conversation ⇒ never copied (operator, 01/12). Claude: projects, file-history
# (copies of the files touched by each conversation, 200 MB, the copy spent minutes there), history.jsonl (your
# messages), sessions, todos, worktrees (throwaway copies of the subagents). Codex: thread_history (150 MB), sessions,
# history. .codex/auth.json = SECRET (was copied without --avec-secrets until 01/12: see $cles). Guard 66.
sessions="--exclude=.claude/projects --exclude=.claude/file-history --exclude=.claude/shell-snapshots
  --exclude=.claude/todos --exclude=.claude/session-env --exclude=.claude/paste-cache --exclude=.claude/history.jsonl
  --exclude=.claude/sessions --exclude=.claude/worktrees --exclude=.claude/debug --exclude=.codex/sessions
  --exclude=.codex/history.jsonl --exclude=.codex/session_index.jsonl --exclude=.codex/thread_history_*.sqlite*
  --exclude=.codex/logs_*.sqlite* --exclude=.codex/log --exclude=.codex/.tmp --exclude=.codex/tmp --exclude=.codex/cache
  --exclude=.codex/.sandbox --exclude=.codex/.sandbox-bin --exclude=Desktop/ctxroute/specs/tla/states"
# shellcheck disable=SC2086
copier "$src" "$HOME" $sessions --exclude=.claude/secrets --exclude=.credentials.json $excl $presents
# 🛑 MEMORY (Claude Code's auto-memory): it lives in ~/.claude/projects/<encoded folder>/memory, UNDER the folder excluded
# above (conversations). Seen on 01/12 in the VM: no memory replicated. Only memory/ goes, never the .jsonl; the
# encoded folder (C:/Users/x → C--Users-x, every non-alphanumeric becomes « - », measured: /home/arch/essai-reprise →
# -home-arch-essai-reprise) is renamed to that of the Linux home. Guard 66.
wk=$(printf %s "$win" | sed 's/[^A-Za-z0-9]/-/g'); lk=$(printf %s "$HOME" | sed 's/[^A-Za-z0-9]/-/g'); nm=0
for m in .claude/projects/*/memory; do
  [ -d "$m" ] || continue
  p=$(basename "$(dirname "$m")")
  # Windows' temporary folders (throwaway trials, e.g. wrap-up-cc-*): never copied (seen on 01/12: 7 out of 9).
  case $p in "$wk"-AppData-Local-Temp-*) continue;; "$wk"*) l="$lk${p#"$wk"}";; *) echo "  memory outside the home, not copied: $p"; continue;; esac
  mkdir -p "$HOME/.claude/projects/$l" && cp -a "$m" "$HOME/.claude/projects/$l/" && nm=$((nm + 1))
done
echo "  memory: $nm folder(s) copied (conversations excluded)"
if [ -n "$secrets" ]; then
  echo "1b/6 SECRETS copied from machine to machine (operator's yes)"
  [ -f .claude/.credentials.json ] && install -m 600 .claude/.credentials.json "$HOME/.claude/.credentials.json"
  # ~/.ssh: keys of the servers (ssh MCP, infra). Without them these two MCPs are dead under Linux (seen on 01/12). control/ and
  # sockets/ = live connections of Windows, never copied. OpenSSH REFUSES a key readable by others: 700/600.
  if [ -d .ssh ]; then
    mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
    tar -cf - --exclude=.ssh/control --exclude=.ssh/sockets .ssh | tar -C "$HOME" -xf -
    find "$HOME/.ssh" -type f -exec chmod 600 {} + && find "$HOME/.ssh" -name '*.pub' -exec chmod 644 {} +
  fi
  if [ -d .claude/secrets ]; then mkdir -p "$HOME/.claude/secrets" && chmod 700 "$HOME/.claude/secrets" && cp -r .claude/secrets/. "$HOME/.claude/secrets/" && chmod -R go-rwx "$HOME/.claude/secrets"; fi
fi
cd "$HOME"

echo "2/6 Windows paths rewritten"
conf="${XDG_CONFIG_HOME:-$HOME/.config}/ctxroute"; mkdir -p "$conf"
[ -f "$src/AppData/Roaming/ctxroute/ctxroute-config.json" ] && cp "$src/AppData/Roaming/ctxroute/ctxroute-config.json" "$conf/"
# ~/.claude.json: white list (user-scope MCPs, welcome done); never the history of the projects.
compte=""; [ -n "$secrets" ] || compte=--sans-compte
# shellcheck disable=SC2086
[ -f "$src/.claude.json" ] && node "$ici/repliquer-claude-json.mjs" $compte "$src/.claude.json" "$HOME/.claude.json"
for f in "$HOME/.claude/settings.json" "$HOME/.mcp.json" "$conf/ctxroute-config.json" "$HOME/.claude.json"; do
  [ -f "$f" ] && node "$ici/repliquer-chemins.mjs" "$f" "$win" "$HOME" "$@"
done

echo "3/6 MCP standard and its servers (repositories DEDUCED from switchboard.json)"
sw="$src/AppData/Roaming/mcp-switchboard/switchboard.json"
if [ -f "$sw" ]; then
  depots=$(node "$ici/repliquer-mcp.mjs" depots "$sw" "$src")
  # shellcheck disable=SC2086
  copier "$src" "$HOME" $excl Desktop/mcp-switchboard $depots
  swc="${XDG_CONFIG_HOME:-$HOME/.config}/mcp-switchboard"; mkdir -p "$swc"; cp "$sw" "$swc/switchboard.json"
  node "$ici/repliquer-chemins.mjs" "$swc/switchboard.json" "$win" "$HOME" "$@"
  for d in Desktop/mcp-switchboard $depots; do
    # ⚠️ --ignore-scripts: the repository's `prepare` (husky, DEVELOPMENT tool) runs even with --omit=dev and crashes
    #    (seen on 01/12 on odoo-mcp, code 127); `npm rebuild` then rebuilds the native modules of the dependencies.
    # ⚠️ EACH package-lock.json of the repository, not only the root: infra-mcp carries subpackages (espace, capacite,
    #    design-contract) that resolve `@zenon/socle` through THEIR node_modules (seen on 01/12: infra dead, ERR_MODULE_NOT_FOUND).
    for l in $(find "$HOME/$d" -name package-lock.json -not -path '*/node_modules/*' 2>/dev/null); do
      (cd "$(dirname "$l")" && npm ci --omit=dev --ignore-scripts --no-audit --no-fund --loglevel=error && npm rebuild --loglevel=error)
    done
    # 🛑 The system's Python refused by Arch (PEP 668): one Linux .venv per repository, named afterwards by the config.
    # 🛑 FREE version (`>=`, without version) refused: pip would take the latest, not the one running under Windows (seen on
    #    01/12: mcp 2.3.0 instead of 1.26.0, seo-agency dead). Pin at the source with `==`, never install at random.
    if [ -f "$HOME/$d/requirements.txt" ] && grep -vE '^\s*(#|$)' "$HOME/$d/requirements.txt" | grep -qv '=='; then
      echo "  REFUSED: $d/requirements.txt has free versions (pin with == Windows' versions): .venv not placed"
    elif [ -f "$HOME/$d/requirements.txt" ]; then (cd "$HOME/$d" && python -m venv .venv && .venv/bin/pip install -q -r requirements.txt); fi
  done
  node "$ici/repliquer-mcp.mjs" venv "$swc/switchboard.json"
  pw="$HOME/Desktop/pw-mcp-proxy/profiles.json"
  if [ -f "$pw" ]; then node "$ici/repliquer-chemins.mjs" "$pw" "$win" "$HOME" "$@" && node "$ici/repliquer-navigateur.mjs" "$pw" /usr/bin/chromium; fi
  # USER systemd service: requires a session (user bus). Without it (trial under WSL), says NOT MEASURED, never
  # a mute failure nor a false green (seen on 01/12: « Failed to connect to user scope bus », replication stopped).
  if systemctl --user show-environment >/dev/null 2>&1; then (cd "$HOME/Desktop/mcp-switchboard" && node bin/mcp-switchboard.js installer)
  else echo "  MCP standard: service NOT MEASURED here (no user systemd session); start by hand: node ~/Desktop/mcp-switchboard/src/main.js"; fi
else echo "  no MCP standard on this Windows: step skipped"; fi

echo "4/6 ctxroute compiled for Linux"
command -v cargo >/dev/null || { echo "REFUSED: cargo missing (paquets.txt: rust)"; exit 2; }
CARGO_TARGET_DIR="${XDG_RUNTIME_DIR:-/tmp}/ctxroute-cible" cargo build --release --manifest-path "$HOME/Desktop/ctxroute-rs/Cargo.toml"
mkdir -p "$HOME/Desktop/ctxroute-release/bin"
install -m 755 "${XDG_RUNTIME_DIR:-/tmp}/ctxroute-cible/release/ctxroute" "$HOME/Desktop/ctxroute-release/bin/ctxroute"
# Daemon: USER systemd units of the RUST binary, through ctxroute-rs's installer (only written procedure; never
# that of ctxroute-release/service, which starts the old Node daemon). 78 = « measurement impossible here » (no user bus).
rc=0; CTXROUTE_BIN="$HOME/Desktop/ctxroute-release/bin/ctxroute" sh "$HOME/Desktop/ctxroute-rs/service/install-linux.sh" install || rc=$?
case $rc in 0) echo "  ctxroute daemon: user systemd socket placed";; 78) echo "  ctxroute daemon: NOT MEASURED here (no user systemd session)";; *) echo "  ctxroute daemon: installation failed (code $rc)"; exit "$rc";; esac

# The other hook programs, built from their sources like ctxroute (08/12/2026: their .exe became bare names in step 2,
# and a hook without its program is a guard dead in silence). Each binary goes to <repository>/release/: it reads its
# data files from there. stack is shipped by zenonlab-outils (/usr/bin/stack): ~/.cargo/bin/stack points to it.
# 12/12/2026: mcp-switchboard (copied above when the config starts it) carries a hook binary of its own; the odoo and
# browser hooks live in ctxroute-policies (a public repository never carries them: they name private tools).
for d in ctxroute-policies/rs:ctxroute-policies:ctxroute-policies safe-growth:safe-growth:safe-growth \
  mcp-switchboard/rs:mcp-switchboard:switchboard; do
  m=${d%%:*}; b=${d##*:}; r=${d#*:}; r=${r%%:*}
  [ -f "$HOME/Desktop/$m/Cargo.toml" ] || { echo "  $b: source missing (Desktop/$m), not built"; continue; }
  CARGO_TARGET_DIR="${XDG_RUNTIME_DIR:-/tmp}/$b-cible" cargo build --release -q -p "$b" --manifest-path "$HOME/Desktop/$m/Cargo.toml"
  mkdir -p "$HOME/Desktop/$r/release" && install -m 755 "${XDG_RUNTIME_DIR:-/tmp}/$b-cible/release/$b" "$HOME/Desktop/$r/release/$b"
done
[ -x /usr/bin/stack ] && mkdir -p "$HOME/.cargo/bin" && ln -sf /usr/bin/stack "$HOME/.cargo/bin/stack"

echo "5/6 Claude Code (installateur officiel)"
# ⚠️ Never `command -v claude`: under WSL the PATH holds Windows' claude (seen on 01/12: installation skipped).
[ -x "$HOME/.local/bin/claude" ] || curl -fsSL https://claude.ai/install.sh | bash

echo "6/6 Claude Code started at session startup"
mkdir -p "$HOME/.config/autostart" "$HOME/.local/bin"
# claude-demarrage.sh: resumes the last conversation if a restart asked for it (marker), otherwise a new Claude.
install -m 755 "$ici/claude-demarrage.sh" "$HOME/.local/bin/claude-demarrage"
printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Claude Code' 'Comment=Terminal with Claude Code, opened at startup' 'Comment[fr]=Terminal avec Claude Code, ouvert au démarrage' \
  "Exec=foot --working-directory=$HOME $HOME/.local/bin/claude-demarrage" 'Terminal=false' > "$HOME/.config/autostart/claude-code.desktop"
node "$ici/repliquer-hooks.mjs" "$HOME/.claude/settings.json" || exit 4
echo "REPLICATED: ctxroute $("$HOME/Desktop/ctxroute-release/bin/ctxroute" doctor --quiet --settings "$HOME/.claude/settings.json" >/dev/null 2>&1 && echo healthy || echo 'to diagnose (ctxroute doctor --settings)')"
