# A RED IS NEVER MUTE (10/12/2026: 32-fond-video red « without a message »: 10.8 s for a 10 s ceiling, said nowhere;
# the bench said a red, nobody could tell why without replaying it). Class closed at two places:
#  1. tests/vm/lancer.sh asks its verdict to assay (`assay lane verdict`, C35, which names code 255 = SSH lost, any
#     code other than 1 and 124, a judge's odd code) and prints each `cause:` it gets as a `ROUGE  ` line; too long
#     names its duration, ceiling and slowest step (`assay lane slowest`).
#  2. tests/banc/assay/parcours.sh, the last door before assay: a red verdict reaching it without any `ROUGE  ` line
#     still gets its `assay-red:` message, naming the bench bug; a shell error is named before its symptom (88 on
#     10/12); the summary table is never lent to the last route. The guard PLAYS it on a fake launcher.
# couvre: tests/vm/lancer.sh tests/banc/assay/parcours.sh
# sabotage: parcours.sh without the bare-red line ; launcher silent on too long ; launcher silent on assay's causes ; too long without its slowest step ; shell error not named ; summary lent to the last route ; assay finding not named ; verdict decided by the launcher
. "$(dirname "$0")/commun.sh"
juge() {   # juge <parcours.sh> <lancer.sh>: empty if compliant, otherwise what is wrong
  d=$(mktemp -d); mkdir -p "$d/tests/vm"
  printf '%s\n' 'echo "-- 01-muet"' 'echo "assay: 01-muet red 10801"' 'echo "-- 02-nomme"' 'echo "ROUGE  cause dite"' \
    'echo "assay: 02-nomme red 900"' 'echo "-- 04-shell"' 'echo "bash: ligne 332: \$2 : variable sans liaison"' \
    'echo "ROUGE  symptome"' 'echo "assay: 04-shell red 700"' 'echo "-- 05-reste"' 'echo "assay-finding: state 05-reste windows (none) -> Thunar,: refused"' 'echo "assay: 05-reste red 600"' 'echo "-- 03-vert"' 'echo "assay: 03-vert green 500"' \
    'echo "ROUGE  02-nomme   0.9 s / 10 s"' 'exit 1' > "$d/tests/vm/lancer.sh"
  cp "$1" "$d/p.sh"; (cd "$d" && sh p.sh 01-muet 02-nomme 04-shell 05-reste 03-vert) > "$d/o" 2>&1; c=$?
  [ $c -eq 1 ] || echo "launcher's code not passed on ($c for 1)"
  grep -q '^assay-red: 01-muet ' "$d/o" || echo "a bare red reaches assay without a message"
  [ "$(grep -c '^assay-red: 02-nomme ' "$d/o")" = 1 ] && grep -q '^assay-red: 02-nomme cause dite$' "$d/o" || echo "a named red lost its own cause or got two"
  grep -q '^assay-red: 03-vert' "$d/o" && echo "a green route got a red message"
  grep -q '^assay-red: 04-shell shell error in the route.*variable sans liaison' "$d/o" || echo "a shell error in a route is not named as the cause"
  [ "$(grep -c '^assay-red: ' "$d/o")" = 4 ] || echo "the summary table lent a line to the last route played ($(grep -c '^assay-red: ' "$d/o") red lines for 4)"
  grep -q '^assay-red: 05-reste state 05-reste windows' "$d/o" || echo "an assay finding (residue) is not named as the route's cause"
  rm -rf "$d"
  l=$(grep -v '^[[:space:]]*#' "$2")
  has "$l" 'echo "ROUGE  $p too long: ' || echo "launcher silent on a route over its ceiling"
  echo "$l" | grep -q 'too long: .*slowest step $lente' || echo "a too-long red does not name its slowest step"
  has "$l" 'sed -n "s/^cause: /ROUGE  $p: /p"' || echo "launcher silent on the causes assay names (code 255, odd codes, judge)"
  has "$l" 'v=$(assay lane verdict ' || echo "launcher decides its verdict itself (assay lane verdict not asked)"
}
P="$racine/tests/banc/assay/parcours.sh"; L="$racine/tests/vm/lancer.sh"
r=$(juge "$P" "$L")
[ -z "$r" ] && ok "no mute red: launcher names too long and odd codes, parcours.sh names any bare red" || ko "mute red possible: $(echo "$r" | tr '\n' ';')"
t=$(mktemp -d); n=0
grep -v 'red with no ROUGE line' "$P" > "$t/p"
juge "$t/p" "$L" | grep -q 'bare red' && n=$((n+1))
sed 's/echo "ROUGE  $p too long: /: "/' "$L" > "$t/l1"; juge "$P" "$t/l1" | grep -q 'over its ceiling' && n=$((n+1))
sed 's/, slowest step $lente//' "$L" > "$t/l3"; juge "$P" "$t/l3" | grep -q 'slowest step' && n=$((n+1))
sed 's#s/^cause: /ROUGE  $p: /p#s/^x//p#' "$L" > "$t/l2"; juge "$P" "$t/l2" | grep -q 'causes assay names' && n=$((n+1))
sed 's/v=$(assay lane verdict /v=$(echo red go #/' "$L" > "$t/l4"; juge "$P" "$t/l4" | grep -q 'verdict itself' && n=$((n+1))
grep -v 'shell error in the route' "$P" > "$t/p2"; juge "$t/p2" "$L" | grep -q 'shell error' && n=$((n+1))
grep -v '^       /^assay: / { p = "" }' "$P" > "$t/p3"; juge "$t/p3" "$L" | grep -q 'summary table' && n=$((n+1))
grep -v '^       /^assay-finding: /' "$P" > "$t/p4"; juge "$t/p4" "$L" | grep -q 'assay finding' && n=$((n+1))
rm -rf "$t"
[ "$n" -eq 8 ] && ok "mute red guard seen red on its 8 sabotages" || ko "mute red guard BLIND ($n sabotages seen out of 8)"
exit $rouge
