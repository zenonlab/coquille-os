#!/bin/sh
# assay's programme step (prepare): the coquille programme built by the RUST step is placed in the VM (vm_coquille.sh).
# Fingerprint = the `coquille` tree; assay's mark keeps the one of the last programme placed.
. tests/banc/assay/commun.sh
# 🛑 THIS STEP NEVER COMPILES (08/12/2026, operator: « solve it at the source »). Every build of the bench happens in the
# rust step, BEFORE the VM starts (rust.sh, same `$programme_vm`, guard 78). A build here runs NEXT TO the bench VM, and
# the memory door counts the VM twice under WSL (its memory already out of « memory left » AND its whole ceiling
# again; doc vm-porte-memoire.md): the build waits at the door until the step is cut at 120 s, every route unplayed.
# Paid THREE times: 07/12 twice (unconditional build), 08/12 once (programme called stale by the dates of a whole
# folder: a test-only file, dictation/proof.rs, broken by the auto sabotage). Freshness = cargo's own input list
# (vm_coquille.sh). Stale here = the rust step did not build it: a BENCH defect, named at once, never a wait.
: > /tmp/banc-programme.txt
sh vm_coquille.sh > /tmp/banc-pose.txt 2>&1; pose=$?
[ "$pose" = 2 ] && { tail -3 /tmp/banc-pose.txt; echo "ROUGE: programme missing or stale at placement: the rust step must build it before the VM (never here, next to it)"; exit 1; }
[ "$pose" = 0 ] || { tail -5 /tmp/banc-pose.txt; echo "programme not placed in the VM"; exit 1; }
( . "$PWD/coquille/outils/lieux.sh"; rm -rf "$PROGRAMME_GARDE" )   # placed: its copy gives its memory back
echo "programme placed"
