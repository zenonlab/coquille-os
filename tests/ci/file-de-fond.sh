#!/bin/sh
# THE BACKGROUND QUEUE ON A MACHINE THAT STARTS EMPTY (21/12/2026, operator: « put it on GitHub, free »). Played by
# .github/workflows/file-de-fond.yml inside an Arch container whose PID 1 is systemd (lancer_par_porte needs
# systemd-run), privileged (loop devices, /dev/kvm). Each step is ONE word, called by its own workflow step so a red
# names its step. Nothing here is a second copy of the OS: every step calls the script the real installation calls.
#   outils    packages this run needs, builder account, zenonlab-outils built from the PUBLISHED repositories
#             (coquille/outils/paquet.sh outils), signed into the repository with a THROW-AWAY key, installed by pacman
#             and set up by outils/poser-forge.sh (the memory door admit comes from there, never from a cargo here).
#   image     the bench VM's disk from nothing (outils/image-banc.sh): the PC's disk carries the operator's
#             replicated AI environment and NEVER leaves it.
#   demarrer  the bench's demarrer step, then one SSH command in the VM: prints `assay: demarrer green|red <ms>`.
# 🛑 The throw-away key: the checkout's outils/coquille-depot.asc is REMOVED first (this copy only, the runner is
#    thrown away), `depot-paquets.sh cle` makes a new pair. No PC ever trusts it; the real key never leaves the PC.
# 🛑 Never run on a developer machine: refused unless GITHUB_ACTIONS=true (it deletes the public key of the checkout).
set -eu
cd "$(dirname "$0")/../.."
refus() { echo "REFUSED: $*" >&2; exit 2; }
[ "${GITHUB_ACTIONS:-}" = true ] || refus "CI only (GITHUB_ACTIONS=true): this script removes the repository's public key"
[ "$(id -u)" = 0 ] || refus "root only"
case ${1:-} in
outils)
  pacman -Syu --noconfirm --needed base-devel git rust arch-install-scripts qemu-base qemu-hw-display-virtio-vga \
    qemu-hw-display-virtio-gpu-pci openbsd-netcat sshpass e2fsprogs gnupg > /dev/null
  id -u 1000 > /dev/null 2>&1 || useradd -m -u 1000 constructeur
  git config --global --add safe.directory '*'
  rm -f outils/coquille-depot.asc
  sh outils/depot-paquets.sh cle
  sh coquille/outils/paquet.sh outils
  sh outils/depot-paquets.sh publier zenonlab-outils
  sh outils/depot-paquets.sh conf >> /etc/pacman.conf
  pacman-key --add outils/coquille-depot.asc > /dev/null
  pacman-key --lsign-key "$(gpg --show-keys --with-colons outils/coquille-depot.asc | awk -F: '$1=="fpr"{print $10; exit}')" > /dev/null
  pacman -Sy --noconfirm zenonlab-outils > /dev/null
  sh /usr/lib/zenonlab/outils/poser-forge.sh ;;
image)
  . coquille/outils/lieux.sh
  mkdir -p "$(dirname "$VM_DISQUE")"
  sh outils/image-banc.sh "$VM_DISQUE" ;;
demarrer)
  t0=$(date +%s%3N)
  # The bench's OWN demarrer step (it holds the VM lock, .assay-locks R3), never vm_demarrer.sh called bare.
  if sh tests/banc/assay/demarrer.sh && sh vm_ssh.sh true; then v=green; else v=red; fi
  echo "assay: demarrer $v $(( $(date +%s%3N) - t0 ))"
  [ $v = green ] ;;
*) refus "step « ${1:-} » unknown (outils, image, demarrer)" ;;
esac
