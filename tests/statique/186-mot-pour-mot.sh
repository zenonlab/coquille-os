# A control judges BEHAVIOUR, never a line of code copied word for word. Paid on 20/12/2026: rewording ONE lock line
# turned 5 controls red at once, though nothing had changed in what the scripts do. A control that requires a whole
# line (`grep -q '^<code>$'`) breaks on every rewording and proves nothing the code does: lock discipline is judged by
# `assay locks` (guard 185), an order of calls by `avant` (commun.sh), a behaviour by running the script.
# Counted: a `grep` with -q (never -v) and a single-quoted pattern anchored `^…$` whose body holds code (`$ " ; | ( [`)
# and no wildcard (`.*`, `[0-9`, `]{`): a whole line of code, word for word. An OUTPUT line (`^local copy up to date$`)
# holds no code and is not counted.
# RATCHET 186-mot-pour-mot.cliquet: only GOES DOWN (20/12/2026: 19 found), the target is 0.
# couvre: tests/statique
# A check that defines a function under the name of a commun.sh helper hides the helper from ITSELF: on 21/12/2026
# guard 179's own `avant` shadowed the shared one and its sabotage went blind without a word. Refused here.
# sabotage: a word-for-word check added ; an output check accused ; the ratchet left above the count ; a local avant()
. "$(dirname "$0")/commun.sh"
d=$(mktemp -d)
compter() {
  LC_ALL=C awk '
    /^[[:space:]]*#/ { next }
    {
      l = $0
      while (match(l, /grep -[a-zA-Z]+ \047\^[^\047]*\$\047/)) {
        m = substr(l, RSTART, RLENGTH); l = substr(l, RSTART + RLENGTH)
        split(m, w, " "); if (w[2] !~ /q/ || w[2] ~ /v/) continue
        p = m; sub(/^grep -[a-zA-Z]+ \047\^/, "", p); sub(/\$\047$/, "", p)
        if (p ~ /[$";|(\[]/ && p !~ /\.\*|\[0-9|\]\{/) print FILENAME ":" FNR
      }
    }' "$@"
}
r=$(compter $(find "$racine/tests/statique" -name '*.sh' ! -name '186-mot-pour-mot.sh' | sort) | sed "s|$racine/||")
n=$(printf '%s' "$r" | grep -c .)
plafond=$(cat "$racine/tests/statique/186-mot-pour-mot.cliquet")
if [ "$n" -gt "$plafond" ]; then ko "word-for-word checks: $n > ratchet $plafond (judge the behaviour: assay locks, avant, or run the script): $(echo "$r" | tr '\n' ' ' | cut -c1-900)"
elif [ "$n" -lt "$plafond" ]; then ko "word-for-word checks: $n < ratchet $plafond: write $n into tests/statique/186-mot-pour-mot.cliquet"
else ok "word-for-word checks: $n, at the ratchet (only goes down)"; fi
printf '%s\n' "grep -q '^[ -n \"\$x\" ] || exit 3\$' f.sh || echo x" > "$d/s1.sh"
[ "$(compter "$d/s1.sh")" = "$d/s1.sh:1" ] && ok "seen red: a whole line of code required word for word" || ko "guard BLIND: word-for-word check not counted"
printf '%s\n' "grep -q '^local copy up to date\$' o" "grep -qv '^a; b\$' f" "grep -q '^x=.*; y\$' f" "# grep -q '^a; b\$' f" > "$d/c1.sh"
[ -z "$(compter "$d/c1.sh")" ] && ok "control: an output line, a -v, a wildcard and a comment are not counted" || ko "control: accused $(compter "$d/c1.sh")"
[ "$((n + 1))" -gt "$plafond" ] && ok "seen red: one more word-for-word check passes the ratchet" || ko "ratchet BLIND"
aides() { grep -oE '^[[:space:]]*[a-z_][a-z0-9_]*[[:space:]]*\(\)' "$1" | tr -d '() \t' | sort -u | paste -sd'|'; }
ombre() { a=$(aides "$1"); shift; grep -nE "^[[:space:]]*($a)[[:space:]]*\(\)" "$@" /dev/null | sed "s|$racine/||"; }
o=$(ombre "$racine/tests/statique/commun.sh" $(find "$racine/tests/statique" -name '[0-9]*.sh' | sort))
[ -z "$o" ] && ok "no check hides a commun.sh helper under its own function" || ko "a check hides a commun.sh helper under its own function (rename it): $o"
printf '%s\n' '  avant () { :; }' > "$d/s2.sh"
[ -n "$(ombre "$racine/tests/statique/commun.sh" "$d/s2.sh")" ] && ok "seen red: a local avant() hiding the shared one" || ko "shadow guard BLIND"
rm -rf "$d"
exit $rouge
