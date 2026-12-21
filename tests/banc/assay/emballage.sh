#!/bin/sh
# assay's emballage step (prepare): sh tests/banc/assay/emballage.sh empreinte|poser
#   empreinte ⇒ fingerprint of the packaging files (polkit rule, script, service) read in the PKGBUILD by
#               tests/banc/emballage.sh, in the bench's tree; poser ⇒ those files placed in the VM (vm_emballage.sh),
#               NEVER makepkg (145 s thrown away, 30/11).
. tests/banc/assay/commun.sh
case "$1" in
empreinte) { for f in $(sh tests/banc/emballage.sh "$PWD/coquille/PKGBUILD"); do g rev-parse "$ASSAY_TREE:coquille/$f"; done; g rev-parse "$ASSAY_TREE:vm_emballage.sh" "$ASSAY_TREE:tests/banc/emballage.sh"; } | md5sum | cut -c1-32 ;;
poser) sh vm_emballage.sh > /tmp/banc-emballage.txt 2>&1 || { tail -5 /tmp/banc-emballage.txt; echo "packaging not placed in the VM"; exit 1; }
  tail -1 /tmp/banc-emballage.txt ;;
*) echo "usage: sh tests/banc/assay/emballage.sh empreinte|poser"; exit 2 ;;
esac
