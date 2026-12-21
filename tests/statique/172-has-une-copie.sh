# A FIXED STRING IS SEARCHED BY `has`, NO PROCESS, ONE COPY (18/12/2026: guard 92 forked ~450 `echo "$x" | grep -q
# 'fixed'`, 2.9 s of CPU cold, one of the three heaviest checks; a commit of commun.sh replays every check cold and
# went over 9 s). `has <text> <string>` = a shell `case` in commun.sh. Judged: no guard redefines `has` (a second copy
# would drift); no check (all of them since 19/12) keeps a `echo "$x" | grep -q '<fixed string>'`; `has` EXECUTED
# (found, absent, a `*` in the string taken literally).
# couvre: tests/statique
# sabotage: has redefined in a guard ; a fixed-string echo|grep back in guard 92 ; has reading its string as a pattern
. "$(dirname "$0")/commun.sh"
copies() { grep -l '^[[:space:]]*has()' "$1"/[0-9]*.sh 2>/dev/null; }
# 🛑 EVERY check, never a list of names (19/12/2026: 92 and 71 only; 60 more forks were found in 24 other checks, and
# a commit of commun.sh replays them all cold). This guard itself holds the sabotage's text: it is the one left out.
fourches() { for f in "$1"/[0-9]*.sh; do case $f in */172-*) ;; *) echo "$f" ;; esac; done |
  xargs grep -nE "echo \"\\\$[A-Za-z_]+\" \| grep -qF?( --)? '[^'.*^\\[]*'" 2>/dev/null | grep -v "\\$'"; }
juge() {   # juge <folder>: empty = compliant
  c=$(copies "$1"); [ -n "$c" ] && echo "has redefined in: $c"
  f=$(fourches "$1"); [ -n "$f" ] && echo "fixed-string echo|grep back: $(echo "$f" | head -2 | tr '\n' ' ')"
  ( . "$1/commun.sh"; has "a*b c" "a*b" && ! has "axb" "a*b" && ! has "abc" "zz" ) || echo "has reads its string as a pattern or misses it"
}
d=$(juge "$racine/tests/statique")
[ -z "$d" ] && ok "fixed strings searched by has (no process), one copy in commun.sh" || ko "$(echo "$d" | tr '\n' ';')"
t=$(mktemp -d); cp "$racine"/tests/statique/commun.sh "$racine"/tests/statique/92-*.sh "$racine"/tests/statique/71-*.sh "$t/"
printf 'has() { return 0; }\n' > "$t/99-copie.sh"; a=$(juge "$t"); rm -f "$t/99-copie.sh"
printf 'x=$(echo "$d" | grep -q '"'"'ForwardToConsole=yes'"'"')\n' >> "$t/92-faux-pc-lisible.sh"; b=$(juge "$t")
cp "$racine"/tests/statique/92-*.sh "$t/"
sed -i 's/\*"\$2"\*/*$2*/' "$t/commun.sh"; c=$(juge "$t")
case "$a|$b|$c" in *"redefined"*"|"*"echo|grep back"*"|"*"as a pattern"*) ok "has guard seen red on its three sabotages" ;;
  *) ko "has guard BLIND: « $a » « $b » « $c »" ;; esac
rm -rf "$t"
exit $rouge
