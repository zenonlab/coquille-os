#!/bin/sh
# Starts the preview VM: QEMU/KVM on this host (root): WSL's Arch under Windows, or the native OS itself (same script,
# KVM directly; the system differs ONLY in lieux.sh: admit of Windows or of Linux, guard 133). Already started = nothing.
# Returns 0 when SSH answers.
# needs-lock: vm exclusive   (the caller holds $VERROU_VM: one player starts the VM; .assay-locks, guard 185)
# 🛑 Why QEMU in WSL and NEVER VirtualBox (29/11/2026): Hyper-V is taken by WSL, VirtualBox ran there in
# « snail » mode (NEM) and the VM froze up to 56 s, 1 to 5 routes out of 22 per pass. WSL's KVM = real
# virtualisation. Original disk kept as a fallback: D:\vm\arch-apercu\arch-apercu.vdi (VirtualBox off).
# 🛑 Memory 2 GB WITHIN WSL's 10 GB ceiling (.wslconfig, the PC's safeguard): never raise this ceiling without
# the operator's agreement. Paid on 29/11: with 4 GB, QEMU kept 4.3 GB (budget of coquille/outils/chantier.json:
# 3.3) while the VM only used 0.9 of it (the rest = its cache), and WSL held 9.1 GB of the PC between two benches.
# `free-page-reporting` balloon (QEMU 11, virtio_balloon driver of the VM's kernel): each page FREED in the VM is
# given back to WSL, never kept. 🛑 Do not remove the balloon and do not raise -m without a measurement (tests/statique/26-vm-memoire.sh).
# TWO virtual cards, one screen each (like the workstation: 9060 + 7900): the 2nd output of ONE virtio card stays
# unplugged without a display window (measured on 29/11). Packages: qemu-hw-display-virtio-vga, -virtio-gpu-pci and -virtio-gpu.
# cache=none: WSL may cut the VM without warning (1 h without a command); nothing must sleep in a host cache.
d=$(dirname "$0")
. "$d/coquille/outils/lieux.sh"   # porte_memoire, hote_linux, rendre_memoire_hote
disque=$VM_DISQUE
pid=$VM_PID
t0=$(date +%s)
p=$(cat $pid 2>/dev/null)   # read once: `kill -0 ""` returns 0 with Arch's sh (bash)
# 🛑 FROZEN VM (vm_instantane.sh, 15/12/2026): the bench froze the prepared VM and stopped it. Its state comes back in
# ~1.5 s, placements INCLUDED (never « started cold »): the state file is consumed (the VM writes its disk again,
# the frozen state would no longer match it). A hardware profile never resumes it (another machine: cold start).
if ! { [ -n "$p" ] && kill -0 "$p" 2>/dev/null; } && [ -z "${VM_PROFIL:-}" ] && sh "$d/vm_instantane.sh" valide; then
  sh "$d/vm_instantane.sh" maitre || exit 1
  p=$(cat $pid 2>/dev/null)
fi
if ! { [ -n "$p" ] && kill -0 "$p" 2>/dev/null; }; then
  # A cold start writes the disk the frozen state was taken on: the state is dropped FIRST (a profile runs on a
  # -snapshot and writes nothing: its state stays).
  [ -n "${VM_PROFIL:-}" ] || sh "$d/vm_instantane.sh" oublier
  # 🛑 A copy still alive is an orphan under $VERROU_VM: thrown away before QEMU opens the disk (guard 162 rule 12).
  sh "$d/vm_instantane.sh" jeter-toutes
  [ -w /dev/kvm ] || { echo "ROUGE: /dev/kvm missing or closed: preview VM not started"; exit 1; }
  [ -f $disque ] || { echo "ROUGE: disk $disque missing: preview VM not started"; exit 1; }
  # 🛑 MEMORY DOOR (07/12/2026, operator: one door for every heavy job): QEMU starts ONLY through admit, the PC's
  # ONE memory door (the same ledger as every build: no build can start into the VM's room, nor the VM into a
  # build's). Its place = VM_PLACE_MB (2 GB of guest + QEMU's own, measured 29/11: 4.3 GB held for -m 4G) is held
  # while QEMU lives and given back at its end, whoever ends it (measured 07/12 from a unit: place held while it
  # runs, gone at its stop, the WSL child killed with it). Rank 0 (background work), never asked to yield (a VM
  # restarted would lose the bench's state). Refused = named in the unit's journal, the start fails at once below.
  # Replaces the hand-made 5,120 MB commit check of 04/12 (a second door nobody else counted).
  # 🛑 Before asking, WSL's disk cache goes back to Windows (measured 05/12: 5,014 ⇒ 6,471 MB of commit in a few
  # seconds; clean cache only, nothing lost). Never `.wslconfig` (forbidden) nor a lowered floor.
  # The door, its unit, the cache handed back and the missing-door refusal: lancer_par_porte (lieux.sh), the ONE copy.
  # VM_PLACE_MB and VM_COEURS (lieux.sh): ONE number each, QEMU's -m/-smp AND what the door counts.
  # SSH through a UNIX SOCKET, never a TCP port (lieux.sh, VM_SSH_SOCKET: why). QEMU is not running here, so a socket
  # left by a killed QEMU is stale: removed before the bind. nc missing = named (package of the host: WSL's Arch or the OS).
  command -v nc >/dev/null || { echo "ROUGE: nc missing on this host (pacman -S openbsd-netcat): preview VM not started"; exit 1; }
  # The display devices load a third module no package depends on: missing, QEMU dies of a segmentation fault without a
  # word (22/12/2026, GitHub run 50953783411, replayed here with the module hidden: code 139). Named before the start.
  gpu=${QEMU_MODULES:-/usr/lib/qemu}/hw-display-virtio-gpu.so
  [ -f "$gpu" ] || { echo "ROUGE: $gpu missing (pacman -S qemu-hw-display-virtio-gpu): QEMU would crash without a word, preview VM not started"; exit 1; }
  rm -f "$VM_SSH_SOCKET"; vm_ssh_conf
  # 🛑 READY = AN EVENT FROM THE VM, never blind SSH tries (08/12/2026: « boot until SSH 20 s (3 SSH tries) » for a VM
  # whose systemd-analyze said 7.6 s: each try hung up to ConnectTimeout 5 s, then slept 3 s). The VM's vm-pret.service
  # (vm_theme.sh, VM only) writes one line on the virtio port fr.coquille.pret once sshd is READY (sshd.service is
  # Type=notify-reload: active = listening); QEMU passes it to the FIFO $VM_PRET.out. Two FIFOs (.in, .out), never one:
  # QEMU would read back its own output. Guard 127.
  rm -f "$VM_PRET.in" "$VM_PRET.out"; mkfifo "$VM_PRET.in" "$VM_PRET.out"
  # QEMU is not running here: a pid file left by a dead QEMU would read as « started » while the door still waits.
  rm -f $pid
  # FRESH VM slower (measured on 29/11: routes 132-134 s the first 10 minutes, 89-92 s warm, cause NOT
  # measured): `-mem-prealloc` (131.8 s) and `cache=writeback` (134.3 s) tried, NO gain, removed. The bench does not judge
  # the total budget of a cold VM (tests/vm/lancer.sh); do not try these two options again.
  # 🛑 QEMU = ITS OWN systemd unit (`systemd-run --unit=arch-apercu`), NEVER a child of the caller, even daemonised.
  # Paid on 30/11: started by a background queue route, it lived in banc-fond.service's control group;
  # at the end of the queue, systemd killed the WHOLE group, VM included, under the foreground bench (« QEMU DEAD », measured
  # through /proc/<pid>/cgroup and the journal). Bonus: systemd starts QEMU without any inherited descriptor (29/11: QEMU had
  # kept the VM LOCK, fd 9, bench frozen). Exit and death of QEMU: `journalctl -u arch-apercu`.
  # Garde : tests/statique/26-file-banc.sh.
  # VM_PARTAGE=<folder> (replication proof, goal of 01/12 step 6): this folder is seen by the VM READ-ONLY
  # (9p tag « windows »), like the real Arch sees the Windows partition. Missing = bench start unchanged.
  # VM_PROGRAMME=<folder> (profil.sh, 23/12/2026): the bench program, seen READ-ONLY too (9p tag « programme ») and mounted
  # by the VM's banc-programme.service (vm_theme.sh) BEFORE its session: the PC starts with it, like a user's.
  # HARDWARE PROFILE (matrix, 14/12/2026, doc coquille-matrice-materielle.md): VM_PROFIL=<name> of tests/vm/profils.txt
  # replaces the screens, adds a network option and extra devices for ONE boot of the SAME disk, on a -snapshot (nothing
  # written back: the bench VM is untouched). Started only by tests/banc/assay/profil.sh, which stopped the bench VM
  # first (one QEMU on the disk: image locking). Unknown name = refused by name, never the bench's devices instead.
  extra=''
  if [ -n "${VM_PROFIL:-}" ]; then
    l=$(grep "^$VM_PROFIL|" "$d/tests/vm/profils.txt") || { echo "ROUGE: hardware profile « $VM_PROFIL » not in tests/vm/profils.txt"; exit 1; }
    e=$(echo "$l" | cut -d'|' -f2); VM_NIC=$(echo "$l" | cut -d'|' -f3); extra="-snapshot $(echo "$l" | cut -d'|' -f4)"
    [ -z "$e" ] || VM_ECRANS=$e
    machine_profil "$(echo "$l" | cut -d'|' -f7)" "$(echo "$l" | cut -d'|' -f8)"
  fi
  # THE QEMU command: vm_qemu (lieux.sh), the same for the frozen VM's copies (vm_instantane.sh).
  # shellcheck disable=SC2086 # $extra is a QEMU word list on purpose
  vm_qemu arch-apercu "$VM_SSH_SOCKET" "$VM_MONITEUR" "$VM_PRET" "file=$disque,if=virtio,cache=none,discard=unmap" $extra \
    ${VM_PARTAGE:+-virtfs local,path=$VM_PARTAGE,mount_tag=windows,security_model=none,readonly=on} \
    ${VM_PROGRAMME:+-virtfs local,path=$VM_PROGRAMME,mount_tag=programme,security_model=none,readonly=on} \
    -pidfile $pid || { echo "ROUGE: QEMU did not start the preview VM (unit arch-apercu refused)"; exit 1; }
  # 🛑 Sentence read by assay's demarrer step (tests/banc/assay/demarrer.sh): a FRESH VM lost its placements (/tmp,
  # /run), the bench MUST redo them in the same pass (05/12: a whole bench INCONNU). Guard 101. Do not reword it.
  t1=$(date +%s)
  echo "VM started cold: placements lost"
  froid=$t0
  # The VM's ready line (see above). Opened read-write: never blocks, even before QEMU opens its end. Each 3 s without
  # it, the unit is checked (refused by the door, QEMU dead: said at once by the loop below). After 15 s without a line
  # (a disk vm_theme.sh never prepared has no vm-pret.service), the SSH tries below take over.
  # 🛑 Unit alive and no QEMU pid = the memory door WAITS for the room (13/12/2026: never `--no-wait`, guard 98):
  # said once, never counted as a boot try (the SSH tries below would call it « QEMU DEAD »). QEMU starts the
  # moment admit admits it; t1 then marks the end of the door's wait.
  exec 3<>"$VM_PRET.out"
  j=0; porte=; until read -r -t 3 _l <&3; do
    systemctl is-active --quiet arch-apercu || break
    if [ ! -s $pid ]; then
      [ -n "$porte" ] || { echo "VM waits at the memory door: the room is held, it starts when the room is back (admit status)"; porte=1; }
      continue
    fi
    [ -z "$porte" ] || { t1=$(date +%s); porte=; }
    j=$((j + 1)); if [ $j -ge 5 ]; then
      # Named while it lasts (23/12: 105 s once for a VM that boots in 9, 69 MB held and one processor at 100 % for 70 s,
      # unmeasurable after the fact): under ~100 MB the VM is still in its BIOS or GRUB, above it Linux runs.
      q=$(cat $pid); echo "assay-note VM slow boot: after 15 s QEMU used $(ps -o time= -p "$q" | tr -d ' ') of processor and holds $(($(ps -o rss= -p "$q") / 1024)) MB, host load $(cut -d' ' -f1 /proc/loadavg)"
      break
    fi
  done
  exec 3<&-
fi
# Last check (and the whole wait on a disk without vm-pret.service): SSH tries bounded to 90 s.
i=0; until sh "$d/vm_ssh.sh" true 2>/dev/null; do
  # The unit gone = refused by the memory door or QEMU dead: said at once with its journal, never 90 s later.
  systemctl is-active --quiet arch-apercu || { echo "ROUGE: preview VM not started: $(journalctl -u arch-apercu -n 3 --no-pager -o cat 2>/dev/null | tr '\n' ' ')"; exit 1; }
  # NAMED failure: QEMU dead or VM frozen (30/11: « silent SSH », QEMU gone, cause not measured for lack of this diagnosis).
  i=$((i + 1)); [ $i -ge 30 ] && { q=$(cat $pid 2>/dev/null); if [ -n "$q" ] && kill -0 "$q" 2>/dev/null; then e="QEMU alive ($q): VM system frozen at startup"; else e="QEMU DEAD (pid ${q:-missing}): $(journalctl -u arch-apercu -n 2 --no-pager -o cat 2>/dev/null | tr '\n' ' ')"; fi
    echo "ROUGE: preview VM started but SSH silent after 90 s; $e"; exit 1; }; sleep 3; done
# Cold start split in its phases (07/12: a `demarrer` of 47 s for a VM that boots in 8.6 s, cause unmeasurable after
# the fact): the memory door + QEMU, then the boot until SSH. Read by `detacher.sh etat` (line « VM start »).
# ⚠️ An `if`, NEVER `[ … ] && echo` as the last line: on a warm VM the test is false and the SCRIPT returns 1
# (07/12: every placement on a running VM refused, « preview VM not started »; guard 117).
if [ -n "${froid:-}" ]; then echo "assay-note VM start: door + QEMU $(( t1 - froid )) s, boot until SSH $(( $(date +%s) - t1 )) s ($i SSH tries)"; fi
