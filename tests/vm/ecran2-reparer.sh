#!/bin/sh
# REPAIR of the probe key `hyprland` (assay.conf `repairs`, contract C28 of assay). Run by `assay between` (never by
# a route) when a route left a NEW Hyprland: 54-session-relancee restarts the session, and a Hyprland that has just
# started loops on the image copy to Virtual-2 (10/12/2026: 9 routes ×2 after 54). The remedy is ecran2.sh, its
# ONE copy, played in the VM. 🛑 The launcher HOLDS the VM lock while it runs: this goes straight through vm_ssh.sh,
# never vm_run.sh (it would wait 60 s for the lock its own caller holds). Exit 1 = the loop survived, named.
# Guard: tests/statique/60-vm-ecran2.sh.
ici=$(cd "$(dirname "$0")" && pwd)
sh "$ici/../../vm_ssh.sh" "$(printf 'export XDG_RUNTIME_DIR=/run/user/1000\n'; cat "$ici/ecran2.sh"; printf '\necran2_rode || { echo "ROUGE  the new Hyprland still loops on the copy to Virtual-2 after turning it off and on"; exit 1; }\n')"
