#!/bin/sh
# assay's bureau step (prepare): desktop copied then installed in the VM. Fingerprint: `vm_copier_theme.sh
# empreinte` (ITS list, guard 17/89), played only when it changes.
. tests/banc/assay/commun.sh
chrono() { echo $(( ($(date +%s%N) - $1) / 1000000 )); }
# paquets.txt changed since the last desktop placed = pacman downloads: typed exception « bureau-paquets ».
pq=$(g rev-parse "$ASSAY_TREE:paquets.txt")
[ "$(cat "$ASSAY_STATE/paquets" 2>/dev/null)" = "$pq" ] || echo "assay-budget bureau-paquets"
s=$(date +%s%N)
sh vm_copier_theme.sh > /tmp/banc-copie.txt 2>&1 || { cat /tmp/banc-copie.txt; echo "copy to the VM failed"; exit 1; }
ms_copie=$(chrono "$s")   # stage by stage: a « SLOW: bureau » tells which of the two grew
# Failure NAMED by its code (30/11: « installation dans la VM » silent twice).
sh vm_run.sh "$PWD/vm_theme.sh" > /tmp/banc-theme.txt 2>&1 || { e=$?; tail -5 /tmp/banc-theme.txt
  echo "installation in the VM failed (code $e; 3 = lock, 5 = SSH password, 255 = SSH)"; exit 1; }
ms=$(chrono "$s")
# The time outside every named stage (lock, SSH, remote shell) is named too: 05/12, 1.25 s of a slow bureau
# belonged to no stage (SSH alone measured 0.17 s), so the red could not say what grew.
hors=$(( ms - ms_copie - $(awk '/^poste /{t+=$3} END{print t+0}' /tmp/banc-theme.txt) ))
echo "deployed ($ms ms: copy $ms_copie, vm_theme.sh $((ms - ms_copie)):$(sed -n 's/^poste / /p' /tmp/banc-theme.txt | tr '\n' ',') outside-stages $hors)"
echo "$pq" > "$ASSAY_STATE/paquets"
# 🛑 Placed in the bench VM ⇒ its FROZEN state no longer matches it: dropped here (16/12/2026: copies cloned from a
#    state frozen before the placement played the OLD program, bench UNKNOWN « the VM's program differs »). Guard 162.
sh vm_instantane.sh oublier
# Package REALLY (re)installed ⇒ development programme and packaging overwritten, to be placed again (guard 63).
# Otherwise (`--needed`, package up to date) they are intact.
grep -qx paquet-coquille-change /tmp/banc-theme.txt && { echo "assay-reset programme"; echo "assay-reset emballage"; }
exit 0
