#!/bin/sh
# Return after a FAILED health check of the automatic update (operator, 07/12/2026: "safe and certain"): run as ROOT by
# `pkexec /usr/lib/coquille/maj-auto-retour.sh` (polkit action fr.coquille.maj-auto-retour, wheel without password:
# nobody types a password at a timer), started by `coquille maj-auto` (updates_auto.rs) when `updates::health` found
# a sickness after pacman.
# 🛑 NO argument: the target is the snapshot the automatic update took ITSELF before pacman (number written by
#    maj-auto.sh or maj-hyprland.sh in /var/lib/coquille/maj-auto-pre), never a number from the caller. The return
#    is revenir.sh (single source outils/revenir.sh): the system is that snapshot at the NEXT startup, the running
#    system is never rewritten, the broken @ is kept as @casse-<date>. 🛑 NEVER a reboot here (guard 132).
# Codes = revenir.sh's (0 set for the next startup, 2 snapshot missing, 3 layout without @: the preview VM, 4 copy
# failed, the old @ put back) + 9 no number written by the update (nothing touched). Read by updates::end_back_auto.
set -u
f=/var/lib/coquille/maj-auto-pre
pre=$(cat "$f" 2>/dev/null) || { echo "maj-auto-retour: no snapshot number in $f: nothing touched" >&2; exit 9; }
case "$pre" in ''|*[!0-9]*) echo "maj-auto-retour: unreadable snapshot number in $f: nothing touched" >&2; exit 9 ;; esac
/usr/lib/coquille/revenir.sh "$pre"
r=$?
# Set: the trial of the next boot has nothing left to judge (the next boot IS the snapshot taken before).
[ "$r" -ne 0 ] || rm -f /var/lib/coquille/essai
exit "$r"
