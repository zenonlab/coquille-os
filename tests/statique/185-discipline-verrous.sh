#!/bin/sh
# EVERY SCRIPT THAT TOUCHES A SHARED RESOURCE HOLDS ITS LOCK, PROVEN BY ONE GENERIC CHECKER (21/12/2026). `assay locks`
# (assay C32) reads .assay-locks (each resource, its lock files, the lines that touch it) and every script of the
# repository: an act without its lock or in a weaker mode, a call of a `# needs-lock:` stretch without the lock, a lock
# on an undeclared file, two locks taken in opposite orders, a wait without end: RED. Hand-written models
# (tests/outils/zone-modele.py, vm-modele.py) stay as the protocol proofs; this check covers every script at once.
# Found on its first run: the bench's demarrer step started the VM without the VM lock (a stop could cross it).
# couvre: *.sh .assay-locks
# sabotage: vm stop without its lock ; build without the zone lock ; give-back in shared mode ; bench VM start unlocked ; undeclared lock ; unbounded wait
. "$(dirname "$0")/commun.sh"
command -v assay > /dev/null || { ko "assay missing from PATH (cargo install --git https://github.com/zenonlab/assay assay)"; exit $rouge; }
r=$(cd "$racine" && assay locks 2>&1); c=$?
[ "$c" -eq 0 ] && ok "lock discipline: $(echo "$r" | tail -1)" || ko "lock discipline (code $c): $(echo "$r" | tr '\n' ';' | cut -c1-900)"
# Each sabotage plays on a copy of the scripts it touches (same paths, so the cross-script calls are judged too).
t=$(mktemp -d)
copie() { for f in .assay-locks "$@"; do mkdir -p "$t/$(dirname "$f")"; cp "$racine/$f" "$t/$f"; done; }
voit() {   # voit <label> <rule> <scripts>...: the checker MUST say this rule on the sabotaged copy
  l=$1; regle=$2; shift 2
  o=$(cd "$t" && assay locks "$@" 2>&1); c=$?
  [ "$c" -eq 1 ] && has "$o" " $regle " && ok "lock checker seen red on « $l » ($regle)" || ko "lock checker BLIND on « $l » (code $c, want $regle): $(echo "$o" | tr '\n' ';' | cut -c1-300)"; }
A=vm_arreter.sh; C=coquille/outils/compiler.sh; Z=coquille/outils/chantier.sh; D=tests/banc/assay/demarrer.sh; V=vm_demarrer.sh
copie "$A" "$C" "$Z" "$D" "$V"
grep -v 'flock -w "$ATTENTE_MAX_S" 9 || abandon_verrou VM$' "$racine/$A" > "$t/$A"; voit "vm stop without its lock" R2 "$A"
cp "$racine/$A" "$t/$A"
grep -vxF 'flock -w "$ATTENTE_MAX_S" -s 8 || abandon_verrou zone' "$racine/$C" > "$t/$C"; voit "build without the zone lock" R2 "$C" "$Z"
cp "$racine/$C" "$t/$C"
sed 's/flock -n -x 8 ||/flock -n -s 8 ||/' "$racine/$Z" > "$t/$Z"; voit "give-back in shared mode" R2 "$Z"
cp "$racine/$Z" "$t/$Z"
sed 's/^o=$({ flock -n 9 .*/o=$(sh vm_demarrer.sh 2>\&1); c=$?/' "$racine/$D" > "$t/$D"; voit "bench VM start unlocked" R3 "$D" "$V"
cp "$racine/$D" "$t/$D"
printf 'exec 7>"$ailleurs/x.lock"; flock -n 7 || exit 0\n' >> "$t/$A"; voit "undeclared lock" R1 "$A"
cp "$racine/$A" "$t/$A"
sed 's/flock -w "$ATTENTE_MAX_S" 9 || abandon_verrou VM$/flock 9/' "$racine/$A" > "$t/$A"; voit "unbounded wait" R5 "$A"
rm -rf "$t"
exit $rouge
