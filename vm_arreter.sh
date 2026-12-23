#!/bin/sh
# Cleanly shuts down the preview VM (QEMU in WSL's Arch, root): gives its 4 GB back to a compilation. Off = nothing.
# 🛑 Process number read ONCE: QEMU erases its own file when exiting (`kill -0 ""` returns 0 with Arch's sh, bash:
# reading the file again made the loop run to the end, measured on 29/11).
. "$(dirname "$0")/coquille/outils/lieux.sh"   # VM_PID, VERROU_VM and the other bench facts
# 🛑 THE VM IS STOPPED UNDER ITS LOCK, ALWAYS (20/12/2026, found by tests/outils/vm-modele.py): vm-idle-stop.sh
#    and tout-verifier.sh stopped it bare, so a route or a capture that took the lock between their look and this
#    stop lost its VM mid-play. A caller that ALREADY holds it (lancer.sh, profil.sh, vm-idle-stop.sh) hands it
#    down on fd 9: same open file, flock returns at once (vm_coquille.sh pattern). Guard 184.
[ "$(readlink /proc/$$/fd/9 2>/dev/null)" = "$VERROU_VM" ] || exec 9>"$VERROU_VM"; flock -w "$ATTENTE_MAX_S" 9 || abandon_verrou VM
# 🛑 Its COPIES first, even when the VM itself is off (frozen): a copy left alive holds its memory at the door
# (17/12, 983 MB, fake PC install blocked). Guard 162 rule 10.
sh "$(dirname "$0")/vm_instantane.sh" jeter-toutes
# A frozen VM (vm_instantane.sh) is already stopped: nothing to do, its state is kept (vm-idle-stop.sh drops it).
p=$(cat "$VM_PID" 2>/dev/null)
[ -n "$p" ] && kill -0 "$p" 2>/dev/null || exit 0
# 🛑 TRACE of each stop: date + command line of the caller, 200 lines kept (/tmp, RAM). Paid on 30/11:
# QEMU disparu deux fois pendant un banc, appelant introuvable. Garde : tests/statique/56-file-reprise.sh.
{ echo "$(date '+%F %T') stop requested by: $(tr '\0' ' ' < /proc/$PPID/cmdline 2>/dev/null | cut -c1-200)"; tail -n 199 "$VM_ARRETS" 2>/dev/null; } > "$VM_ARRETS.new"; mv "$VM_ARRETS.new" "$VM_ARRETS"
# `--jetable` (18/12/2026, profile step over its budget): a VM started with `-snapshot` (a hardware profile) writes
# NOTHING to its disk, so a clean poweroff only costs seconds: QEMU is ended at once (SIGTERM, QEMU quits cleanly).
# 🛑 NEVER for the bench VM itself (its disk is written: an unclean end corrupts it); profil.sh passes it only for the
# profile VM, after `part start`. Guard 153.
if [ "${1:-}" = --jetable ]; then kill "$p"
else sh "$(dirname "$0")/vm_ssh.sh" 'sudo -n systemctl poweroff' 2>/dev/null; fi
# 🛑 The end of QEMU is TOLD by the kernel (waitpid(1), util-linux), never looked at once per second (23/12/2026: about 1 s
# lost at every profile, 1,097 ms for a PC ended by SIGTERM). 3 = still there after 30 s = cut off. Any other failure is
# NOT a silent VM: it is said and nothing is killed (a clean stop cut short corrupts the bench disk). Guard 153 plays it.
waitpid -e -t 30 "$p" 2>/dev/null; case $? in
  0) ;;
  3) kill "$p"; echo "preview VM cut off (clean stop silent for 30 s)" ;;
  *) ! kill -0 "$p" 2>/dev/null || { echo "ROUGE: the end of the VM (pid $p) cannot be waited for (waitpid, util-linux)"; exit 1; } ;;
esac
rm -f "$VM_PID"
