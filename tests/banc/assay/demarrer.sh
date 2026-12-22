#!/bin/sh
# assay's demarrer step (prepare): preview VM started before any placement; unreachable = code 3 (UNKNOWN).
# 🛑 VM started COLD (vm_demarrer.sh says so) ⇒ the previous VM's placements are lost (/tmp/theme, programme
# mounted in memory, packaging): their marks are removed HERE, and the same bench redoes them. Paid on 05/12/2026: VM
# off between two benches, « bureau » mark left, routes not played (UNKNOWN), a whole bench lost. Guard 101.
# 🛑 FIRST: this bench now uses its VM (vm-idle-stop.sh reads the marker: from here on, no build may stop it). The
# bench unit's InvocationID, never a date: a marker left by a previous bench never matches.
. "$(dirname "$0")/../../../coquille/outils/lieux.sh"   # VERROU_VM and the other bench facts
# A native Linux machine without the workshop's packages is told which, and the command (22/12/2026: they were written
# in the CI script alone, a fresh PC would have failed one program at a time). WSL's Arch was filled by hand. Guard 190.
[ "$ATELIER" = natif ] && _m=$(pacman -T $(grep -v '^#' outils/paquets-atelier.txt) | tr '\n' ' ') && [ -n "$_m" ] && { echo "ROUGE: workshop packages missing: sudo pacman -S --needed $_m"; exit 3; }
systemctl show -p InvocationID --value banc-vm > "$BANC_VM_DEMARRE" 2>/dev/null
# 🛑 The VM starts under ITS lock (found by `assay locks`, R3, 21/12/2026): a stop by vm-idle-stop.sh or a
#    player could cross this start. Held for the start only (a group): what follows reads the VM, never starts it.
o=$({ flock -n 9 || sh "$(dirname "$0")/../vm-occupee.sh"; flock -w "$ATTENTE_MAX_S" 9 || abandon_verrou VM; sh vm_demarrer.sh; } 9>"$VERROU_VM" 2>&1); c=$?
[ -n "$o" ] && printf '%s\n' "$o"
[ $c -eq 0 ] || exit 3
# 🛑 PLACEMENTS LOST = the VM's BOOT changed, whoever restarted it (10/12/2026: VM started outside a bench at 08:53, the
# old marks survived, the routes found the package's program, bench UNKNOWN, one whole round lost; same after every
# idle stop). The boot id is the kernel's own (`/proc/sys/kernel/random/boot_id`), kept at each bench; a different
# one, or one unreadable (fail-closed), resets the 3 placements so that THIS bench redoes them. Guard 101.
r=0
case "$o" in *"VM started cold: placements lost"*) r=1 ;; esac
f=${BANC_VM_BOOT:-$(etat_git .)/banc/vm-boot}; mkdir -p "${f%/*}"   # absent on a fresh clone
b=$(${BANC_BOOT_ID:-sh vm_ssh.sh 'cat /proc/sys/kernel/random/boot_id'} 2>/dev/null)
if [ -z "$b" ]; then r=1; elif [ "$b" != "$(cat "$f" 2>/dev/null)" ]; then r=1; echo "$b" > "$f"; fi
if [ $r = 1 ]; then printf 'assay-reset %s\n' bureau emballage programme; fi
exit 0
