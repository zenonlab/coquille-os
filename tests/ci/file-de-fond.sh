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
#   coquille  the coquille package (apercu profile), signed into the same repository.
#   poses     the programme build, then all the PC's bench VM received over time, in this order: automatic login
#             (vm_session.sh), bureau, simulated hardware (tests/vm_materiel.sh), emballage, the desktop awaited,
#             programme, dictation model. Same scripts as the PC. Guard 193.
#   jouer     the bench line LIGNE (tests/ci/distant.sh), between the markers distant.sh reads back.
# 🛑 The throw-away key: the checkout's outils/coquille-depot.asc is REMOVED first (this copy only, the runner is
#    thrown away), `depot-paquets.sh cle` makes a new pair. No PC ever trusts it; the real key never leaves the PC.
# 🛑 Never run on a developer machine: refused unless GITHUB_ACTIONS=true (it deletes the public key of the checkout).
set -eu
cd "$(dirname "$0")/../.."
refus() { echo "REFUSED: $*" >&2; exit 2; }
# dans_vm <script> [ceiling s]: one script played in the bench VM (vm_run.sh holds the VM lock), its failure NAMED.
dans_vm() { sh vm_run.sh "$PWD/$1" ${2-} || { _c=$?; echo "ROUGE: $1 failed in the VM (code $_c; 124 = cut at ${2:-60} s, 3 = VM busy, 255 = SSH)"; exit $_c; }; }
. tests/ci/borne.sh
[ "${GITHUB_ACTIONS:-}" = true ] || refus "CI only (GITHUB_ACTIONS=true): this script removes the repository's public key"
[ "$(id -u)" = 0 ] || refus "root only"
# Packages are built by uid 1000 (makepkg refuses root): their cache (lieux.sh: PAQUETS under XDG_CACHE_HOME) MUST be
# one uid 1000 owns, never root's (run 50850211444). Set for EVERY step: each one reads lieux.sh again.
export XDG_CACHE_HOME=/var/cache/file-de-fond
mkdir -p "$XDG_CACHE_HOME/coquille/paquets" && chown -R 1000 "$XDG_CACHE_HOME"
case ${1:-} in
outils)
  # The workshop's ONE list, the same a native Linux machine is asked for (demarrer.sh). Guard 190.
  pacman -Syu --noconfirm --needed $(grep -v '^#' outils/paquets-atelier.txt) > /dev/null
  id -u 1000 > /dev/null 2>&1 || useradd -m -u 1000 constructeur
  git config --global --add safe.directory '*'
  rm -f outils/coquille-depot.asc
  sh outils/depot-paquets.sh cle
  sh coquille/outils/paquet.sh outils
  sh outils/depot-paquets.sh publier zenonlab-outils
  sh outils/depot-paquets.sh conf >> /etc/pacman.conf
  # The image ships a keyring without its local master key (run 50850999898: « no secret key available to sign with »):
  # --init creates it when missing (pacman-key(8)), then the repository key is added and locally signed.
  pacman-key --init > /dev/null
  pacman-key --add outils/coquille-depot.asc > /dev/null
  pacman-key --lsign-key "$(gpg --show-keys --with-colons outils/coquille-depot.asc | awk -F: '$1=="fpr"{print $10; exit}')" > /dev/null
  # Run 50851666004 (2026-12-21): silent for 2 h after the key was signed, this output thrown away. Never hidden
  # again: each command says it starts, pacman and poser-forge.sh print everything, the workflow bounds each step.
  echo "outils: pacman installs zenonlab-outils (its .install runs poser-forge.sh)"
  borne 600 pacman -Sy --noconfirm zenonlab-outils
  echo "outils: poser-forge.sh"
  borne 300 sh /usr/lib/zenonlab/outils/poser-forge.sh ;;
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
coquille)
  # The coquille package (`apercu` profile: the bench VM's), signed into the same throw-away repository: the bureau
  # step installs it from there, as on the PC (vm_theme.sh, SigLevel Required).
  sh coquille/outils/paquet.sh apercu
  sh outils/depot-paquets.sh publier coquille ;;
poses)
  # The bench's placing steps, the SAME scripts assay runs on the PC (assay.conf: bureau, emballage, programme),
  # after the programme build of the rust step (commun.sh's ONE build call and programme_vm).
  ASSAY_STATE=$(git rev-parse --git-dir)/assay ASSAY_TREE=$(git rev-parse 'HEAD^{tree}'); export ASSAY_STATE ASSAY_TREE
  mkdir -p "$ASSAY_STATE"
  . tests/banc/assay/commun.sh
  compiler_coquille "build $programme_vm"
  dans_vm vm_session.sh
  sh tests/banc/assay/bureau.sh
  # Ceilings of distant work no authority here can time: packages then btvirt compiled in the VM; the 400 MB model.
  dans_vm tests/vm_materiel.sh 900
  sh tests/banc/assay/emballage.sh poser
  dans_vm tests/vm_bureau.sh 100
  sh tests/banc/assay/programme.sh
  dans_vm tests/vm_dictee.sh 660 ;;
jouer)
  # The bench line sent by tests/ci/distant.sh (workflow input, passed in the environment, never pasted into a
  # shell by the workflow). Its output between the two markers and its code are what distant.sh hands to assay.
  [ -n "${LIGNE:-}" ] || refus "no bench line (LIGNE)"
  echo assay-remote-begin
  c=0; sh -c "$LIGNE" || c=$?   # set -e: a red line must still reach its exit marker
  echo "assay-remote-exit: $c"
  exit $c ;;
*) refus "step « ${1:-} » unknown (outils, coquille, image, demarrer, poses, jouer)" ;;
esac
