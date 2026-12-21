#!/bin/sh
# THE BENCH VM IS STOPPED ONLY UNDER ITS LOCK, PROVEN ON EVERY INTERLEAVING (20/12/2026). tests/outils/vm-modele.py
# reads vm-idle-stop.sh and vm_arreter.sh and tries every order of a player (lock, VM started, play, let go) with the
# idle stop and the clean rebuild's bare stop. Found on its first run: the idle stop LOOKED at the lock then stopped
# the VM unlocked, and tout-verifier.sh stopped it bare: a player taking the lock in between lost its VM mid-play.
# couvre: tests/banc/vm-idle-stop.sh vm_arreter.sh tests/outils/vm-modele.py
# sabotage: vm_arreter.sh without its lock ; scripts the model cannot read
. "$(dirname "$0")/commun.sh"
m=$racine/tests/outils/vm-modele.py; i=$racine/tests/banc/vm-idle-stop.sh; a=$racine/vm_arreter.sh
t=$(mktemp -d)
o=$(python3 -I "$m" "$i" "$a" 2>&1); c=$?
[ "$c" -eq 0 ] && ok "bench VM stopped only under its lock on every interleaving ($o)" || ko "bench VM stop (code $c): $(echo "$o" | tr '\n' ' ')"
voit() {   # voit <label> <idle> <arreter> <expected text>: a sabotage the model MUST see red
  o=$(python3 -I "$m" "$2" "$3" 2>&1); c=$?
  [ "$c" -ne 0 ] && has "$o" "$4" && ok "vm model seen red on « $1 »" || ko "vm model BLIND on « $1 » (code $c, want $4): $o"; }
grep -v 'flock -w "$ATTENTE_MAX_S" 9 || abandon_verrou VM$' "$a" > "$t/a1"; voit "vm_arreter.sh without its lock" "$i" "$t/a1" "VIOLATION V1"
: > "$t/vide"; voit "scripts the model cannot read" "$t/vide" "$t/vide" "cannot find the stop"
rm -rf "$t"
exit $rouge
