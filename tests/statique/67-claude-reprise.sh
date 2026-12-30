# RESTART WITH RESUME (01/12/2026): outils/claude-demarrage.sh starts the last conversation again (claude --continue)
# in the marker's folder, ONCE, then erases the marker; without a marker, a fresh Claude in the home.
# couvre: outils/claude-demarrage.sh outils/repliquer.sh
# sabotage: marker never erased ; resume without --continue ; folder taken by pwd instead of the launch folder ; the terminal closed on a dead Claude ; the person's mode dropped
. "$(dirname "$0")/commun.sh"
juger() {   # juger <claude-demarrage.sh>: shows each defect
  h=$(mktemp -d); mkdir -p "$h/.local/bin" "$h/projet"
  printf '#!/bin/sh\necho "$(pwd) $*" > "%s/appel"\n' "$h" > "$h/.local/bin/claude"; chmod +x "$h/.local/bin/claude"
  (cd "$h/projet" && HOME=$h XDG_STATE_HOME=$h/etat sh "$1" reprendre --sans-redemarrer >/dev/null)
  HOME=$h XDG_STATE_HOME=$h/etat sh "$1" >/dev/null 2>&1
  [ "$(cat "$h/appel" 2>/dev/null)" = "$h/projet --continue" ] || echo "resume missing ($(cat "$h/appel" 2>/dev/null))"
  HOME=$h XDG_STATE_HOME=$h/etat sh "$1" >/dev/null 2>&1
  [ "$(cat "$h/appel" 2>/dev/null)" = "$h " ] || echo "ordinary start that still resumes ($(cat "$h/appel" 2>/dev/null))"
  # Claude STARTED in lancement/, command typed from projet/ (cd): resume of the EXACT conversation in the LAUNCH
  # folder (seen on 01/12 in the VM: pwd = another project, another memory, trust question).
  mkdir -p "$h/lancement"
  (cd "$h/lancement" && { sh -c 'cd "$1" && CLAUDE_PID=$PPID CLAUDE_CODE_SESSION_ID=abc HOME=$2 XDG_STATE_HOME=$2/etat sh "$3" reprendre --sans-redemarrer >/dev/null' x "$h/projet" "$h" "$1"; :; })   # « ; : »: the subshell stays a process (never replaced by exec), cwd = lancement/
  HOME=$h XDG_STATE_HOME=$h/etat sh "$1" >/dev/null 2>&1
  [ "$(cat "$h/appel" 2>/dev/null)" = "$h/lancement --resume abc" ] || echo "exact conversation not resumed in its launch folder ($(cat "$h/appel" 2>/dev/null))"
  # The person's switch and their two words.
  mkdir -p "$h/.claude/hooks"; : > "$h/.claude/hooks/.hyperrush"; ln -s "$1" "$h/clauded"; ln -s "$1" "$h/claudedc"
  (cd "$h/projet" && HOME=$h sh "$h/clauded" x); [ "$(cat "$h/appel")" = "$h/projet --dangerously-skip-permissions x" ] || echo "the person's own mode is lost ($(cat "$h/appel"))"
  (cd "$h/projet" && HOME=$h sh "$h/claudedc"); [ "$(cat "$h/appel")" = "$h/projet --dangerously-skip-permissions --continue" ] || echo "claudedc does not continue ($(cat "$h/appel"))"
  # Claude dead at startup: its code said, and the terminal kept (a shell of the person's own, here one that signs).
  printf '#!/bin/sh\nexit 134\n' > "$h/.local/bin/claude"; printf '#!/bin/sh\necho kept-4c2\n' > "$h/shell"; chmod +x "$h/shell"
  _m=$(script -qec "env HOME=$h XDG_STATE_HOME=$h/etat SHELL=$h/shell sh $1" /dev/null < /dev/null)
  { has "$_m" 'code 134' && has "$_m" 'kept-4c2'; } || echo "Claude's failure closes its terminal ($_m)"
  rm -rf "$h"
}
s="$racine/outils/claude-demarrage.sh"; d=$(juger "$s")
grep -q 'claude-demarrage "$HOME/.local/bin/clauded"' "$racine/outils/repliquer.sh" || d="$d autostart that does not go through claude-demarrage"
[ -z "$d" ] && ok "restart with resume: last conversation resumed once, then a fresh Claude" || ko "resume: $d"
t=$(mktemp); sed 's/; rm -f "\$marqueur"//' "$s" > "$t"; a=$(juger "$t")
sed 's/ --continue//' "$s" > "$t"; b=$(juger "$t")
sed 's#readlink "/proc/${CLAUDE_PID:-0}/cwd" 2>/dev/null || pwd#pwd#' "$s" > "$t"; c=$(juger "$t")
sed 's/^ouvre() .*/ouvre() { exec "$claude" $mode "$@"; }/' "$s" > "$t"; e=$(juger "$t"); sed 's/^mode=;.*/mode=/' "$s" > "$t"; g=$(juger "$t"); rm -f "$t"
[ -n "$a" ] && [ -n "$b" ] && [ -n "$c" ] && [ -n "$e" ] && [ -n "$g" ] && ok "resume guard seen red on its five sabotages" || ko "resume guard BLIND"
exit $rouge
