# FIRST STARTUP ON SOMEBODY ELSE'S PC (operator, 23/12/2026: « I want to hand the OS to certain people, and it must work
# on their machine »): outils/premier-demarrage.sh is PLAYED in a throwaway home, with stand-ins for the desktop door,
# the disks and the replication. A PC without the operator's environment (no Windows, or a Windows home that has
# Claude alone) ends green, replicates nothing and never comes back; the PC that holds it still replicates it.
# couvre: outils/premier-demarrage.sh
# sabotage: Secure Boot off sent to a key enrolment ; a missing Windows home refused again ; any home with Claude replicated ; environment never replicated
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
# Secure Boot OFF (a PC installed from the USB key): nothing to enrol, said; the steps of the blue screen never shown.
securise() {   # securise <premier-demarrage.sh> <0|1>: its line on Secure Boot
  h=$(mktemp -d); mkdir -p "$h/bin" "$h/v"; printf '\6\0\0\0'"\\$2" > "$h/v/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c"
  printf '#!/bin/sh\nexit 0\n' > "$h/bin/sbctl"; chmod +x "$h/bin/sbctl"
  { echo 'set -eu'; awk '/^efivars=/ { p = 1 } p { print } p && /^else / { exit }' "$1"; } > "$h/s"
  EFIVARS=$h/v PATH="$h/bin:$PATH" sh "$h/s" 2>&1; rm -rf "$h"
}
v="$(securise "$f" 0 | grep -c 'not enrolled') $(securise "$f" 1 | grep -c 'not enrolled')"
[ "$v" = "0 1" ] && ok "first startup: Secure Boot off = nothing to enrol, on = the steps" || ko "first startup and Secure Boot (off, on): « $v »"
t=$(mktemp); sed 's/| tr -d . .)" = 0 \]/)" = never ]/' "$f" > "$t"; sb=$(securise "$t" 0 | grep -c 'not enrolled'); rm -f "$t"
[ "$sb" = 1 ] || ko "first startup guard BLIND: Secure Boot off"
t=$(mktemp)
awk '/^if \[ -n "\$trouve" \]; then$/ && !d { print "[ -n \"$trouve\" ] || exit 2"; d = 1 } { print }' "$f" > "$t"; a=$(joue "$t" none)
sed 's/ && \[ -d "$(dirname "$c")\/Desktop\/ctxroute-release" \]//' "$f" > "$t"; b=$(joue "$t" claude)
sed '/repliquer\.sh" --avec-secrets/d' "$f" > "$t"; d=$(joue "$t" whole); rm -f "$t"
[ "$a" = "2 kept no" ] && [ "$b" = "0 gone yes" ] && [ "$d" = "0 gone no" ] && ok "first startup guard seen red on its three sabotages" ||
  ko "first startup guard BLIND (refused: $a; Claude alone: $b; never replicated: $d)"
exit $rouge
