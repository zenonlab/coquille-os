#!/bin/sh
# Runs in the preview VM the local script passed as argument (its text is sent as an SSH command).
# 🛑 ONE VM, ONE PLAYER: waits for the bench lock (the one of lancer.sh and of the background queue). Paid on 01/12: three
# one-off measurements of the welcome screen (2nd greetd, screen switched to VT 2) played DURING the background queue made
# 18-wifi and 21-wifi-mot-de-passe red. Bounded: VM busy more than 60 s ⇒ named refusal, never an endless wait.
d=$(dirname "$0")
. "$(dirname "$0")/coquille/outils/lieux.sh"   # VERROU_VM and the other bench facts
exec 9>"$VERROU_VM"; flock -n 9 || sh "$(dirname "$0")/tests/banc/vm-occupee.sh"; flock -w 60 9 || { echo "ERROR: VM busy (bench lock), measurement not played"; exit 3; }
# 🛑 Measurement CAPPED at 60 s (declared time: undecidable, measurement alive or frozen): without a ceiling, a killed caller
#    (timeout on the Windows side) left ssh holding the lock endlessly (04/12: 228 s, bench blocked). Guard 26.
timeout 60 sh "$d/vm_ssh.sh" "$(cat "$1")"
