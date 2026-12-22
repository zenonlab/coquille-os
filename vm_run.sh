#!/bin/sh
# vm_run.sh <local script> [ceiling in seconds, 60]: plays the script in the preview VM (its text is sent as an SSH command).
# 🛑 ONE VM, ONE PLAYER: waits for the bench lock (the one of lancer.sh and of the background queue). Paid on 01/12: three
# one-off measurements of the welcome screen (2nd greetd, screen switched to VT 2) played DURING the background queue made
# 18-wifi and 21-wifi-mot-de-passe red. Bounded: VM busy more than 60 s ⇒ named refusal, never an endless wait.
d=$(dirname "$0")
plafond=${2:-60}
case "$plafond" in 0*|*[!0-9]*) echo "ERROR: vm_run.sh: ceiling « $plafond » is not a number of seconds"; exit 2 ;; esac
. "$(dirname "$0")/coquille/outils/lieux.sh"   # VERROU_VM and the other bench facts
exec 9>"$VERROU_VM"; flock -n 9 || sh "$(dirname "$0")/tests/banc/vm-occupee.sh"; flock -w 60 9 || { echo "ERROR: VM busy (bench lock), measurement not played"; exit 3; }
# 🛑 Measurement CAPPED at 60 s (declared time: undecidable, measurement alive or frozen): without a ceiling, a killed caller
#    (timeout on the Windows side) left ssh holding the lock endlessly (04/12: 228 s, bench blocked). Guard 26.
#    A gesture whose length is DECLARED elsewhere (the packages of a new disk) passes its own ceiling; `timeout 0` means
#    « no ceiling », so 0 is refused like any text.
timeout "$plafond" sh "$d/vm_ssh.sh" "$(cat "$1")"
