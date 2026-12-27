#!/bin/sh
# Played by root INSIDE the virtual PC of outils/essayer-session.sh, from its second console, while the first session works.
# Tells the host where it stands (one word per line in `etat`, beside this file) and ends it: the first startup is followed
# to its end, its journal handed over, the logins that renew themselves taken off that disk (essayer-session.sh says why),
# the PC switched off.
# Usage: sh session-suite.sh <user>
set -u
ici=$(cd "$(dirname "$0")" && pwd); u=$1; h=$(getent passwd "$u" | cut -d: -f6)
suivi=$h/.local/state/premier-demarrage.log
dire() { echo "$*" >> "$ici/etat"; }
vit() { pgrep -f 'premier-demarrage[.]sh' > /dev/null; }
finir() {
  cp "$suivi" "$ici/suivi.log" 2>/dev/null
  journalctl -b --no-pager -o short-monotonic > "$ici/journal.log" 2>/dev/null
  rm -f "$h/.claude/.credentials.json" "$h/.codex/auth.json"
  sync; dire "$1"; systemctl poweroff; exit 0
}
until pgrep -f '^sudo sh .*disques-windows[.]sh' > /dev/null; do sleep 1; done
dire PASSWORD
# A failure keeps its window open (premier-demarrage.sh): its journal tells before the program ends.
while vit; do
  cp "$suivi" "$ici/suivi.log" 2>/dev/null   # live, for the host: what no longer moves is seen from there
  ps -eo pid,etimes,args --sort=start_time 2>/dev/null | grep -v ' [[(]\|ps -eo' | tail -n 15 | cut -c1-200 > "$ici/vivants"   # what a blocked wait names
  case $(tail -n 1 "$suivi" 2>/dev/null) in 'ENVIRONMENT code 0') ;; 'ENVIRONMENT code '*) finir FAILED ;; esac
  sleep 3
done
# The entry erases itself only at the end of a first startup that went through.
if [ ! -e "$h/.config/autostart/premier-demarrage.desktop" ] && [ -e "$h/.config/autostart/claude-code.desktop" ]; then finir DONE; else finir FAILED; fi
