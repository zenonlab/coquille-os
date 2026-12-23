# FIRST STARTUP ON SOMEBODY ELSE'S PC (operator, 23/12/2026: « I want to hand the OS to certain people, and it must work
# on their machine »): outils/premier-demarrage.sh is PLAYED in a throwaway home, with stand-ins for the desktop door,
# the disks and the replication. A PC without the operator's environment (no Windows, or a Windows home that has
# Claude alone) ends green, replicates nothing and never comes back; the PC that holds it still replicates it.
# couvre: outils/premier-demarrage.sh
# sabotage: a missing Windows home refused again ; any home with Claude replicated ; environment never replicated
. "$(dirname "$0")/commun.sh"
joue() {   # joue <premier-demarrage.sh> <none|claude|whole>: one line « code entry replicated »
  h=$(mktemp -d); mkdir -p "$h/d/outils" "$h/bin" "$h/.config/autostart" "$h/w/Users/x"
  cp "$1" "$h/d/outils/premier-demarrage.sh"; : > "$h/.config/autostart/premier-demarrage.desktop"
  : > "$h/d/poser-bureau.sh"; echo ': > "$HOME/replicated"' > "$h/d/outils/repliquer.sh"
  [ "$2" = none ] && : > "$h/d/outils/disque-gpt.sh" || printf '%s\n' "printf '/dev/x1\\tw\\tntfs\\n'" > "$h/d/outils/disque-gpt.sh"
  [ "$2" = none ] || mkdir -p "$h/w/Users/x/.claude"
  [ "$2" = whole ] && mkdir -p "$h/w/Users/x/Desktop/ctxroute-release"
  printf '#!/bin/sh\n[ "$1" = mount ] && echo "Mounted /dev/x1 at %s/w"\nexit 0\n' "$h" > "$h/bin/udisksctl"
  printf '#!/bin/sh\nexit 0\n' > "$h/bin/sbctl"; chmod +x "$h/bin/udisksctl" "$h/bin/sbctl"
  HOME=$h XDG_STATE_HOME= PATH="$h/bin:$PATH" sh "$h/d/outils/premier-demarrage.sh" >/dev/null 2>&1; c=$?
  e=gone; [ -e "$h/.config/autostart/premier-demarrage.desktop" ] && e=kept
  r=no; [ -e "$h/replicated" ] && r=yes
  rm -rf "$h"; echo "$c $e $r"
}
f="$racine/outils/premier-demarrage.sh"
v="$(joue "$f" none) / $(joue "$f" claude) / $(joue "$f" whole)"
[ "$v" = "0 gone no / 0 gone no / 0 gone yes" ] && ok "first startup ends on a PC without the operator's environment, replicates it where it is" ||
  ko "first startup on another PC (code, startup entry, replicated; no Windows / Claude alone / whole): $v"
t=$(mktemp)
awk '/^if \[ -n "\$trouve" \]; then$/ && !d { print "[ -n \"$trouve\" ] || exit 2"; d = 1 } { print }' "$f" > "$t"; a=$(joue "$t" none)
sed 's/ && \[ -d "$(dirname "$c")\/Desktop\/ctxroute-release" \]//' "$f" > "$t"; b=$(joue "$t" claude)
sed '/repliquer\.sh" --avec-secrets/d' "$f" > "$t"; d=$(joue "$t" whole); rm -f "$t"
[ "$a" = "2 kept no" ] && [ "$b" = "0 gone yes" ] && [ "$d" = "0 gone no" ] && ok "first startup guard seen red on its three sabotages" ||
  ko "first startup guard BLIND (refused: $a; Claude alone: $b; never replicated: $d)"
exit $rouge
