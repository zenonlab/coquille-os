# CLASS « FACT WRITTEN TWICE » (operator, 02/12/2026: « eliminate the whole class at once »): a bench
# fingerprint that COPIES the list of what a script places drifts silently (desktop placed again for nothing, 5.3 s; copied files
# never placed again). Only sources allowed in tests/banc.sh: the list of the script that does the gesture
# (`vm_copier_theme.sh empreinte`, `emballage.sh`), the whole `coquille` folder, `paquets.txt` (read as is by
# vm_theme.sh). Any other reading of the tree (`rev-parse "$arbre:<path>"`, `ls-tree`) = RED.
# couvre: tests/banc.sh
# sabotage: folder copied into a fingerprint ; root listed by the bench
. "$(dirname "$0")/commun.sh"
juge() {   # juge <banc.sh>: each tree reading outside the allowed sources
  grep -v '^[[:space:]]*#' "$1" | grep -oE 'rev-parse "\$arbre:[^"]*"|ls-tree "\$arbre"' \
    | grep -vxE 'rev-parse "\$arbre:(coquille|paquets\.txt|coquille/\$f)"'
}
r=$(juge "$racine/tests/banc.sh")
[ -z "$r" ] && ok "bench: each fingerprint comes from the list of the script that does the gesture" || ko "bench: fingerprint copied (list written twice): $(echo "$r" | tr '\n' ';')"
t=$(mktemp); a=""
{ cat "$racine/tests/banc.sh"; echo 'x=$(git rev-parse "$arbre:tests/donnees")'; } > "$t"; [ -n "$(juge "$t")" ] || a="$a [folder copied]"
{ cat "$racine/tests/banc.sh"; echo 'y=$(git ls-tree "$arbre" | md5sum)'; } > "$t"; [ -n "$(juge "$t")" ] || a="$a [root listed]"
rm -f "$t"
[ -z "$a" ] && ok "unique fingerprints guard seen red on its sabotages" || ko "unique fingerprints guard BLIND:$a"
exit $rouge
