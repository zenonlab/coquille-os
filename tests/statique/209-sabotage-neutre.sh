# A SABOTAGE PROVES SOMETHING ONLY IF THE UNTOUCHED COPY IS COMPLIANT (23/12/2026). Guard 86 judged its sabotaged copies in
# /tmp, where a file the script loads is missing: every copy died on its first line, 20 sabotages « seen red » proved
# nothing for weeks. Every check of the form « sed … SRC > "$t"; [ -n "$(judge)" ] || a="$a [label]" » is found by its
# TEXT (never a list), replayed with each sabotage made NEUTRAL (the copy left untouched): each label must then be
# reported blind. A label that is not = its judge calls an untouched copy wrong.
# couvre: tests/statique tests/banc tests/vm coquille/outils outils vm_*.sh
# sabotage: a check whose judged copy misses the file it loads
. "$(dirname "$0")/commun.sh"
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
# A root of links: the neutral checks are written beside links to the real ones, never in the repository.
mkdir -p "$d/r/tests/statique" "$d/memo"
for x in "$racine"/* "$racine"/.[a-z]*; do [ -e "$x" ] && [ "${x##*/}" != tests ] && ln -s "$x" "$d/r/"; done
for x in "$racine"/tests/*; do [ "${x##*/}" = statique ] || ln -s "$x" "$d/r/tests/"; done
ln -s "$racine"/tests/statique/* "$d/r/tests/statique/"
forme='^ *sed .* > "\$t"; .*\|\| a="\$a \['
neutre() {   # neutre <check>: the labels of this check that prove nothing, one per line
  n=$d/r/tests/statique/neutre-${1##*/}
  FORME=$forme awk 'BEGIN { F = ENVIRON["FORME"] } $0 ~ F { i = index($0, " > \"$t\"; "); k = split(substr($0, 1, i - 1), m, " "); s = substr($0, i)
      gsub(/grep -q[^;&]*"\$t" && /, "", s); print "cat " m[k] s; l = $0; sub(/.*\|\| a="\$a /, "", l); sub(/".*/, "", l); print l > O; next }
    { print }' O="$n.labels" "$1" > "$n"
  env -i PATH="$PATH" LANG=C.UTF-8 MEMO="$d/memo" timeout 9 sh "$n" > "$n.out" 2>&1
  [ -s "$n.labels" ] || echo "[no sabotage read]"   # a reader that finds nothing says so, never « all fine »
  while read -r l; do has "$(cat "$n.out")" "$l" || echo "$l"; done < "$n.labels"
}
vus=0; mal=""
for c in $(grep -lE "$forme" "$racine"/tests/statique/[0-9]*.sh); do
  [ "${c##*/}" = "${0##*/}" ] && continue
  vus=$((vus + 1)); r=$(neutre "$c"); [ -z "$r" ] || mal="$mal ${c##*/}: $(echo "$r" | tr '\n' ' ');"
done
[ $vus -gt 0 ] && [ -z "$mal" ] && ok "sabotages prove something: untouched copies judged compliant in $vus checks" \
  || ko "sabotages that prove nothing (an UNTOUCHED copy is judged wrong: give the copy the files it loads), $vus checks read:$mal"
# Sabotage: a check whose judge runs a copy that loads its neighbour, absent beside the copy.
printf 'V=ok\n' > "$d/voisin.sh"; printf '. "$(dirname "$0")/voisin.sh"\necho "$V"\n' > "$d/script.sh"
cat > "$d/90-aveugle.sh" <<E
juge() { [ "\$(sh "\$1" 2>&1)" = ok ] || echo wrong; }
t=\$(mktemp); a=""
sed 's/echo/:/' "$d/script.sh" > "\$t"; [ -n "\$(juge "\$t")" ] || a="\$a [muted]"
rm -f "\$t"; echo "BLIND:\$a"
E
sed "s|t=.*mktemp)|t=$d/copie.sh|" "$d/90-aveugle.sh" > "$d/91-sain.sh"
[ "$(neutre "$d/90-aveugle.sh")" = '[muted]' ] && [ -z "$(neutre "$d/91-sain.sh")" ] \
  && ok "neutral sabotage guard seen red on a copy judged without its neighbour, green beside it" || ko "neutral sabotage guard BLIND"
exit $rouge
