#!/bin/sh
# THE BUILD ZONE'S PROTOCOL IS PROVEN ON EVERY INTERLEAVING, read from the real scripts (20/12/2026). A build
# (compiler.sh) and a give-back (chantier.sh rendre, run by the memory door) share the zone and never talk: their bugs
# are ORDER bugs that one run never shows. Paid: a lock added on 18/12 left a window where a give-back made cargo
# rebuild 82 crates, unseen for two days (pass 1797799739); the same model then found an unlocked restore that wrote a
# half zone over the D: copy. tests/outils/zone-modele.py tries every interleaving of a build with up to 3 give-backs
# (invariants I1-I6 in its header), in milliseconds; exit 2 (it cannot read the scripts) is red too, never skipped.
# couvre: coquille/outils/compiler.sh coquille/outils/chantier.sh tests/outils/zone-modele.py
# sabotage: the restore asked again under the lock removed (20/12 race) ; the hot copy marker kept across cargo ; the restore without the zone lock ; the build's shared lock removed ; the marker put back after a real rebuild ; the marker put back though it was not there
. "$(dirname "$0")/commun.sh"
c="$racine/coquille/outils/compiler.sh"; z="$racine/coquille/outils/chantier.sh"; m="$racine/tests/outils/zone-modele.py"
juge() { python3 -I "$m" "$1" "$2"; }
r=$(juge "$c" "$z"); code=$?
[ "$code" -eq 0 ] && ok "$r" || ko "build zone protocol broken (code $code): $r"
t=$(mktemp -d)
voit() {   # voit <name> <compiler> <chantier> <expected invariant>: the sabotage must be seen, by the RIGHT invariant
  v=$(juge "$2" "$3"); cv=$?
  [ "$cv" -eq 1 ] && has "$v" "$4" && ok "zone model seen red on its sabotage: $1" || ko "zone model BLIND on « $1 » (code $cv, want $4): $v"
}
sed '/^if \[ "$tour" -lt 3 \]/,/^fi$/d' "$c" > "$t/c1"; voit "re-ask removed" "$t/c1" "$z" "VIOLATION I1"
grep -v '^rm -f "$zone/.copie-a-jour"$' "$c" > "$t/c2"; voit "marker kept across cargo" "$t/c2" "$z" "VIOLATION I4"
sed 's/exec 9> "$Z\/.verrou"; flock -w "$ATTENTE_MAX_S" -x 9 || abandon_verrou zone/: /' "$z" > "$t/z3"; voit "restore without lock" "$c" "$t/z3" "VIOLATION I"
grep -vxF 'flock -w "$ATTENTE_MAX_S" -s 8 || abandon_verrou zone' "$c" > "$t/c4"; voit "build lock removed" "$t/c4" "$z" "VIOLATION I"
sed 's/ && \[ "$unites" = 0 \]//' "$c" > "$t/c5"; voit "marker back after a real rebuild" "$t/c5" "$z" "VIOLATION I4"
sed 's/^if \[ -n "$copie" \] && /if /' "$c" > "$t/c6"; voit "marker put back though it was not there" "$t/c6" "$z" "VIOLATION I4"
rm -rf "$t"
exit $rouge
