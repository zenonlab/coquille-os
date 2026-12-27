# A SABOTAGE PROVES SOMETHING ONLY IF THE UNTOUCHED COPY IS COMPLIANT (23/12/2026). Guard 86 judged its sabotaged copies in
# /tmp, where a file the script loads is missing: every copy died on its first line, 20 sabotages « seen red » proved
# nothing for weeks. Every check of the form « sed … SRC > "$t"; [ -n "$(judge)" ] || a="$a [label]" » is found by its
# TEXT (never a list), replayed with each sabotage made NEUTRAL (the copy left untouched): each label must then be
# reported blind. A label that is not = its judge calls an untouched copy wrong.
# couvre: tout
# sabotage: a check whose judged copy misses the file it loads ; a kept verdict whose key forgets a file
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
# A check whose own inputs did not move keeps its neutral verdict (24/12/2026: 2,647 of the 14,754 processes of a pass were
# this check replaying eight others, one of them touched). Key = every file its `# couvre:` names, read by the ONE reader
# (couvre-cle.awk, proven by guard 163), its own text, this check, commun.sh, the packages, HEAD's tree
# if git said it reads the history (`@history`, kept by verifier.sh beside its green; never recorded = it does).
# 🛑 Only a verdict « proves something » is kept; no key = replayed.
# 🛑 The runner's own answer, never the word HEAD in the text (27/12/2026: a second copy of that guess, forgotten here,
# replayed the neutral copies of every check that quotes it, at each commit: 2,463 ms).
lit_histoire() { _q=$MEMO/verifier/${1%.sh}.tools; [ ! -f "$_q" ] || grep -qx '@history' "$_q"; }
empreintes() {   # empreintes <folder> <check>...: one key per check, in <folder>/<check>
  o=$1; shift; mkdir -p "$o"; : > "$d/couvre"; : > "$d/extra"
  outils="$(sha256sum < "$0") $(sha256sum < "$racine/tests/statique/commun.sh") $(stat -c %Y /var/lib/pacman/local 2>&1)"
  for c; do n=${c##*/}; echo "$n $(sed -n 's/^# couvre: //p' "$c")" >> "$d/couvre"; lit_histoire "$n" && h=$(git -C "$racine" rev-parse 'HEAD^{tree}' 2>&1) || h=""
    echo "$n $(sha256sum < "$c") $outils $h" >> "$d/extra"; done
  ( cd "$racine" && git ls-files -co --exclude-standard | tr '\n' '\0' | xargs -0 sha256sum 2>&1 ) | awk -v C="$d/couvre" -v F="$d/extra" -v O="$o" -f "$racine/tests/banc/couvre-cle.awk"
}
cle_neutre() { [ ! -s "$d/k/$1" ] || sha256sum < "$d/k/$1" | cut -c1-16; }   # nothing when no key was made
vus=0; mal=""; joues=""; set --
for c in $(grep -lE "$forme" "$racine"/tests/statique/[0-9]*.sh); do [ "${c##*/}" = "${0##*/}" ] || set -- "$@" "$c"; done
empreintes "$d/k" "$@"
for c; do
  n=${c##*/}; vus=$((vus + 1)); km=$(cle_neutre "$n")
  [ -n "$km" ] && [ "$(memo_lire "neutre-$n" "$km")" = sound ] && continue
  # Side by side (27/12/2026, all of them cold beside 11 other checks: 11.7 s for a ceiling of 10, one after the other):
  # each writes under its own name, so they share nothing. « done » is said by the replay: a dead one is not a sound one.
  ( r=$(neutre "$c"); [ -n "$r" ] || [ -z "$km" ] || memo_garder "neutre-$n" "$km" sound; echo "$r" | tr '\n' ' ' > "$d/dit-$n"; echo done >> "$d/dit-$n" ) &
  joues="$joues $n"
done
wait
for n in $joues; do r=$(cat "$d/dit-$n" 2>&1); case $r in ' done') ;; *) mal="$mal $n: $r;" ;; esac; done
# The key EXECUTED: it holds the file the check judges and the check itself (a key that forgets one keeps an old verdict).
manque() { for c in $(sed -n 's/^\([^ ]*\) .*/\1/p' "$d/couvre"); do
  f=$(sed -n 's/^# couvre: \([^ *?]*\).*/\1/p' "$racine/tests/statique/$c"); grep -q " $f" "$1/$c" 2>/dev/null || echo "$c without $f"
  grep -q "^$(sha256sum < "$racine/tests/statique/$c" | cut -c1-64)" "$1/$c" 2>/dev/null || echo "$c without its own text"; done; }
m=$(manque "$d/k"); [ -z "$m" ] && ok "neutral verdicts: each kept under the files its check reads" || ko "neutral verdicts kept under a key that forgets a file: $(echo "$m" | tr '\n' ';')"
mkdir -p "$d/m/verifier"; echo assay > "$d/m/verifier/01-cite.tools"; printf '@history\n' > "$d/m/verifier/02-lit.tools"
h=$(MEMO=$d/m; for x in 01-cite.sh 02-lit.sh 03-neuf.sh; do ! lit_histoire $x || echo "$x"; done | tr '\n' ' ')
[ "$h" = "02-lit.sh 03-neuf.sh " ] && ok "neutral key: HEAD moves it for a check git saw reading the history, or never recorded" || ko "neutral key: HEAD taken in for « $h »"
mkdir "$d/k2"; for c; do sed 1d "$d/k/${c##*/}" > "$d/k2/${c##*/}"; done
[ -n "$(manque "$d/k2")" ] && ok "neutral key guard seen red on a key that forgets a file" || ko "neutral key guard BLIND"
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
