#!/bin/sh
# assay's statique step: sh tests/banc/assay/statique.sh [check...] (nothing = all).
# Checks read on the in-memory MIRROR (tests/banc/miroir.sh: 2.7 s instead of 5.2 s on /mnt/c), copy included.
# The copy's own time is TOLD (17/12/2026, pass 1797463030: step 7228 ms, verifier.sh 4.2 s of it: the rest was this
# copy, full after a restart of WSL had emptied /dev/shm, and nothing said so). « full » = no mirror was there.
d=$(date +%s%N); [ -d /dev/shm/arch-config-miroir/.git ] && genre=incremental || genre=full
sh tests/banc/miroir.sh "$PWD" "$ASSAY_TREE" /dev/shm/arch-config-miroir || exit 1
echo "statique: mirror $(( ($(date +%s%N) - d) / 1000000 )) ms ($genre copy)"
sh /dev/shm/arch-config-miroir/tests/verifier.sh "$@" > /tmp/banc-verifier.txt 2>&1; c=$?
# 🛑 The `statique: ` line (computing time, kept count, longest checks) MUST reach the journal: `detacher.sh etat` shows
# it, the only way to read WHICH check made the step slow (15/12/2026: « statique 4898 ms for 4500 » with no detail). Guard 46.
grep -E '^(ROUGE|statique: )' /tmp/banc-verifier.txt; tail -1 /tmp/banc-verifier.txt
exit $c
