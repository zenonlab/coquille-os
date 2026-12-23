#!/bin/sh
# WHAT A GITHUB RUN KEEPS FOR THE NEXT ONE, AND UNDER WHICH NAME (22/12/2026: 18 min of preparation for a 10 s route).
# Prints « <name>=<key> » lines for .github/workflows/file-de-fond.yml ($GITHUB_OUTPUT, actions/cache). A key is made
# of everything that DECIDES the content, read in the commit played: same key = same thing, nothing to redo.
#   outils    the tools package: published forge and assay, its packaging
#   paquet    the coquille package. 🛑 Its CODE is not in the key, on purpose: the bench places the programme and the
#             packaging FROM THE TREE over it (vm_coquille.sh, vm_emballage.sh), as on the PC, where the package is the
#             last one published. Dependencies and packaging are.
#   base      the bare VM disk (image-banc.sh, the frozen archive's date): another base is never reused
#   disque    that disk once filled: packages, simulated hardware, dictation model, test packages. An older filling of the same base
#             is a good start (the placing scripts bring it up to date, as on the PC's long-lived VM).
# 🛑 A published repository that does not answer = REFUSED, never a key without it (an old tools package would be kept
#    for a new tool). Guard 194.
set -eu
cd "$(dirname "$0")/../.."
refus() { echo "REFUSED: $*" >&2; exit 2; }
# condense <path in the commit>...: 16 characters of the content of these files; a missing one is refused by name.
condense() {
  _l=; for _f; do _o=$(git rev-parse -q --verify "HEAD:$_f") || refus "$_f is not in this commit: a key would ignore it"; _l="$_l $_o"; done
  printf '%s' "$_l" | sha256sum | cut -c1-16
}
publies=; for d in forge assay; do
  h=$(${GIT_LS_REMOTE:-git ls-remote} "https://github.com/zenonlab/$d" HEAD | cut -c1-40)
  [ "${#h}" = 40 ] || refus "github.com/zenonlab/$d does not answer: the tools it publishes are unknown"
  publies="$publies-$(printf '%s' "$h" | cut -c1-10)"; done
outils=$(condense outils/zenonlab-outils coquille/outils/paquet.sh)
paquet=$(condense coquille/PKGBUILD coquille/coquille.install coquille/Cargo.lock coquille/outils/paquet.sh)
date=$(git show HEAD:vm_theme.sh | sed -n 's/^ARCHIVE=//p' | tr -d /)
[ -n "$date" ] || refus "ARCHIVE unreadable in vm_theme.sh"
base=$(condense outils/image-banc.sh)
plein=$(condense paquets.txt vm_session.sh tests/vm_materiel.sh tests/vm_dictee.sh coquille/src/dictation/model.rs tests/donnees/paquets-essai.txt)
echo "outils=outils$publies-$outils"
echo "paquet=paquet-$paquet"
echo "base=disque-$date-$base-"
echo "disque=disque-$date-$base-$plein"
