#!/bin/sh
# assay's emballage step (prepare): sh tests/banc/assay/emballage.sh empreinte|poser
#   empreinte ⇒ fingerprint of the packaging files (polkit rule, script, service) read in the PKGBUILD by
#               tests/banc/emballage.sh, in the bench's tree; poser ⇒ those files placed in the VM (vm_emballage.sh),
#               NEVER makepkg (145 s thrown away, 30/11).
. tests/banc/assay/commun.sh
case "$1" in
# 🛑 A PKGBUILD path may leave its folder (`../outils/revenir.sh`): git knows no `coquille/../` and echoes the name back,
#    tree id included: the fingerprint moved at EVERY commit, packaging placed again for nothing (23/12/2026, two commits
#    without a packaging change measured). A file missing from the tree = REFUSED. Guard 29.
empreinte) l=$(sh tests/banc/emballage.sh "$PWD/coquille/PKGBUILD" | sed -e 's|^|coquille/|' -e 's|^coquille/\.\./||')
  r=$(for f in $l vm_emballage.sh tests/banc/emballage.sh; do echo "$ASSAY_TREE:$f"; done | xargs git -c safe.directory='*' rev-parse) \
    || { echo "REFUSED: a packaging file is missing from the tree $ASSAY_TREE" >&2; exit 1; }
  echo "$r" | md5sum | cut -c1-32 ;;
poser) sh vm_emballage.sh > /tmp/banc-emballage.txt 2>&1 || { tail -5 /tmp/banc-emballage.txt; echo "packaging not placed in the VM"; exit 1; }
  tail -1 /tmp/banc-emballage.txt ;;
*) echo "usage: sh tests/banc/assay/emballage.sh empreinte|poser"; exit 2 ;;
esac
