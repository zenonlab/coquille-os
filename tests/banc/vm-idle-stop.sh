#!/bin/sh
# ONE door: stop the bench VM when nobody plays on it, so a compilation gets its 2 GB back (the bench starts the VM
# again by itself, 16 s, when it needs it). Called by forge's make-room (forge.conf, « bench short ») ONLY when the
# memory door says a build does not fit, and by paquet.sh. Since 2026-12-07 compiler.sh and the bench rust step no
# longer call it unconditionally: the door counts the running VM, so it stays on when the build fits (guard 206).
# Usage: sh tests/banc/vm-idle-stop.sh [bench] [short]
#   bench = caller IS the bench unit, which then needs no VM.
#   short = memory is short NOW (commit floor crossed after the WSL cache was dropped): the background queue yields.
# 🛑 NEVER stop it while a route or a measurement holds it (lock $VERROU_VM taken) or, outside the bench, while
# the foreground bench (banc-vm) runs. The background queue (banc-fond) keeps the VM, EXCEPT when memory is short:
# then it is stopped first (2026-12-05, measured three times: compilation killed by the floor while the queue replayed
# a program the compilation was about to replace). Nothing is lost: assay removes a route from `queued` only once
# its verdict is recorded (crates/assay/src/main.rs, background loop), the route cut midway replays first, and the
# next bench starts the queue again. QEMU is its own unit (arch-apercu): stopping banc-fond never kills it.
cd "$(dirname "$0")/../.." || exit 1
. coquille/outils/lieux.sh   # VERROU_VM, BANC_VM_DEMARRE (bench facts, guard 138)
bench=; short=
for a in "$@"; do case $a in bench) bench=1 ;; short) short=1 ;; *) echo "vm-idle-stop: unknown argument « $a »" >&2; exit 2 ;; esac; done
# 🛑 A FROZEN VM is off but its state still holds memory (24/12/2026: 1,506 MB of /dev/shm that nobody could ask back, the
# install key died of « No space left on device »): it counts as up. Off and no state = nothing to free (C33 `up`).
systemctl is-active -q arch-apercu || [ -e "$VM_ETAT" ] || exit 0
# 🛑 While the foreground bench runs (banc-vm) and HAS STARTED ITS VM (demarrer step: the marker holds this bench's
# InvocationID), the VM is NEVER stopped: the restart lost every placement (07/12/2026, $VM_ARRETS: three stops
# by make-room 40 s after each start, demarrer 34-47 s for 20, bench INCONNU). « bench »: only the queue yields, if short.
# Before its demarrer step (the rust step's build, the bench's ONLY build since 08/12, guard 78), the running VM is a
# PREVIOUS bench's, idle: a build that does not fit stops it like outside a bench (demarrer starts it again cold, its
# placements redone, guard 101), never a wait at the memory door until the step is cut (doc coquille-banc-programme-vm.md).
demarre() {   # this bench's demarrer step has run: the marker holds the running banc-vm's InvocationID (never empty)
  _i=$(systemctl show -p InvocationID --value banc-vm 2>/dev/null)
  [ -n "$_i" ] && [ "$(cat "$BANC_VM_DEMARRE" 2>/dev/null)" = "$_i" ]
}
# 🛑 The DECISION is assay's (C33 `assay make-room`, a pure function equal to this script's former policy on all 64
# cases): this script only READS the facts from systemd and DOES the acts. Never a decision written back here.
mots="${bench:+bench} ${short:+short} up"
systemctl is-active -q banc-vm && mots="$mots live"
demarre && mots="$mots started"
# 🛑 A queue that only WAITS for GitHub (assay's state `background-away`, C36) uses no VM and no memory here: stopping it
# frees nothing and throws away the verdicts of a run of 25 minutes (23/12/2026, found by reading).
systemctl is-active -q banc-fond && [ ! -e "$(etat_git .)/assay/background-away" ] && mots="$mots queue"
actes=$(assay make-room $mots) || { echo "ROUGE: assay make-room refused ($actes)" >&2; exit 2; }
case " $(echo $actes) " in *" stop-queue "*)
  systemctl stop banc-fond && echo "background queue stopped (memory short for a compilation): it resumes with the next bench" ;;
esac
case " $(echo $actes) " in *" stop-resource "*) ;; *) exit 0 ;; esac
# 🛑 HELD, never looked at: a look (`flock -n FILE true`) let go of the lock before the stop, and a player that
#    took it in between lost its VM mid-play (tests/outils/vm-modele.py). fd 9 is handed down to vm_arreter.sh.
exec 9>"$VERROU_VM"; flock -n 9 || exit 0
# 🛑 The VM's freed pages stay COMMITTED on the Windows side until WSL drops and compacts them (free page reporting
# only hands back whole free blocks). Measured 2026-12-06: VM stopped by the cut watchdog, vmmemWSL still 4,964 MB,
# build cut at 2,658 MB of commit left; drop + compact after the stop: vmmemWSL 2,591 MB, commit left 5,666 MB.
# NEVER stop the VM without this step (guard 206). ONE door: coquille/outils/rendre-cache.sh (lieux.sh knows the host).
sh vm_instantane.sh oublier; sh vm_arreter.sh && echo "bench VM stopped (no player, frozen state dropped): its memory goes to the compilation" \
  && sh coquille/outils/rendre-cache.sh
