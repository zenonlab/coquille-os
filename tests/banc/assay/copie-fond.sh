#!/bin/sh
# assay `background-copy` (C11, 17/12/2026, operator: « editing a file must not stop the queue »): the background
# queue plays a FROZEN copy of the bench's tree, never the working folder. One copy per tree (/dev/shm, in memory,
# never an SSD), `.git` a link to the real state (tests/banc/miroir.sh). Last line = the copy's folder, read by assay.
# Bounded: the 2 newest copies kept, older ones removed (an older queue yields to every new bench, guard 26).
set -u
[ -n "${ASSAY_TREE:-}" ] || { echo "REFUSED: ASSAY_TREE missing (assay sets it)"; exit 2; }
d=/dev/shm/arch-config-fond-$(printf %s "$ASSAY_TREE" | cut -c1-12)
sh tests/banc/miroir.sh "$PWD" "$ASSAY_TREE" "$d" > /dev/null || { echo "REFUSED: frozen copy of $ASSAY_TREE failed"; exit 1; }
ls -dt /dev/shm/arch-config-fond-* 2>/dev/null | tail -n +3 | while read -r v; do [ "$v" = "$d" ] || rm -rf "$v"; done
echo "$d"
