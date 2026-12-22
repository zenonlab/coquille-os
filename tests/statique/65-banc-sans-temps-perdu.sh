# BENCH WITHOUT LOST TIME (operator, 01/12/2026: « everything that made you lose time, fix it at the source, make it
# impossible », WITHOUT regression of the mechanisms that save time). Three losses measured on 01/12:
#  1. « too slow » STOPPED the bench while everything was green: since 04/12, assay (CONTRACT C13): alarm, the bench
#     continues then ends RED; slow verification step measured again at the next bench.
#  2. cause of a red lost far above the verdict: assay (C16) recalls each red message before the verdict, PROVIDED
#     the routes' launcher gives it: `assay-red: <route> <message>` (tests/banc/assay/parcours.sh).
#  3. VM busy in silence: vm_run.sh, vm_capture.sh and tests/vm/lancer.sh (17/12) say who holds it (tests/banc/vm-occupee.sh) then
#     wait as before.
# couvre: tests/banc/assay/parcours.sh tests/banc/vm-occupee.sh vm_run.sh vm_capture.sh tests/vm/lancer.sh vm_instantane.sh
# sabotage: a parcours.sh that no longer passes on the reds ; a mute flock ; a mute flock in lancer.sh ; no « vm phases » line ; copies untimed ; clone parts unsaid ; door wait not apart ; route alone given to assay ; slow resume unsaid ; door's own wait unsaid ; door's wait charged to the route
. "$(dirname "$0")/commun.sh"
defauts() {   # defauts <parcours.sh> <vm_run.sh> <vm_capture.sh> <lancer.sh> <vm_instantane.sh>
  grep -v '^[[:space:]]*#' "$1" | grep -q '/^ROUGE  / .*print "assay-red: " p' || echo "recall of the reds missing before the verdict (parcours.sh does not pass « assay-red: »)"
  for f in "$2" "$3" "$4"; do grep -v '^[[:space:]]*#' "$f" | grep -q 'flock -n 9 || sh .*vm-occupee.sh' || echo "$(basename "$f") waits for the VM without saying who holds it"; done
  appelle "$4" 'echo "vm phases: [$]_phases"' || echo "lancer.sh does not say where its time went outside the routes (vm phases)"
  # 17/12/2026, pass 1797510975: 146 s outside 15 s of routes, said nowhere: the copies (clone, judge, throw) are timed,
  # and (pass 1797511507: one copy ~24 s, the others ~2) the slowest copy is named with its clone parts.
  grep -v '^[[:space:]]*#' "$4" | grep -q '^echo "vm phases: after the routes: .*cloned .*judged .*thrown .*slowest copy' || echo "lancer.sh does not time its copies (vm phases: after the routes)"
  # Pass 1797512074: « door and state loaded 28,229 ms », the door's wait (fake PC lease off the ledger) unsaid.
  # 17/12, passes 1797517488 and 1797519043: assay planned on the route alone, the copy (~2 s each) left out: 40 s
  # for 30 at every pass. The duration given to assay is the lane time (route + copy).
  grep -v '^[[:space:]]*#' "$4" | grep -q '^  echo "assay: \$p .* \$((ms + kms + jms + tms - pms))"$' || echo "lancer.sh gives assay the route alone, not the lane time it held (the copy left out of the plan)"
  grep -v '^[[:space:]]*#' "$5" | grep -q '^  echo "clone parts: door and state loaded .* (door \$(( (_td - _t0)' || echo "vm_instantane.sh does not say where a copy's time went (clone parts, door apart)"
  # 20/12/2026: a first copy answered in ~6.7 s in two passes, 0.2 s by hand: a slow resume names the host and guest load.
  grep -v '^[[:space:]]*#' "$5" | grep -q 'ms, waited \$(porte_ms "\$c_p.porte") ms)' || echo "vm_instantane.sh does not say the door's own wait (admit's report) apart from starting it"
  grep -v '^[[:space:]]*#' "$5" | grep -q '_l="; slow resume, host: .* guest: ' || echo "vm_instantane.sh does not name what held the machine during a slow resume"
}
P="$racine/tests/banc/assay/parcours.sh"; L="$racine/tests/vm/lancer.sh"; I="$racine/vm_instantane.sh"
d=$(defauts "$P" "$racine/vm_run.sh" "$racine/vm_capture.sh" "$L" "$I")
[ -z "$d" ] && ok "bench: reds passed on for the final recall, busy VM named, copies timed by part" || ko "bench: $(echo "$d" | tr '\n' ';')"
t=$(mktemp -d)
sed 's/print "assay-red: " p/print "x " p/' "$P" > "$t/b"
sed 's/flock -n 9 || sh [^;]*;//' "$racine/vm_run.sh" > "$t/c"
sed 's/flock -n 9 || sh [^;]*;//' "$L" > "$t/l"; sed '/^echo "vm phases: /d' "$L" > "$t/p"; sed '/^echo "vm phases: after/d' "$L" > "$t/q"
sed 's/\$((ms + kms + jms + tms - pms))"$/$ms"/' "$L" > "$t/a"; sed '/^  echo "clone parts: /d' "$I" > "$t/i"; sed 's/ (door \$(( (_td - _t0) \/ 1000000 )) ms, waited [^)]*) ms)//' "$I" > "$t/j"; sed 's/_l="; slow resume, host: .*/_l=/' "$I" > "$t/r"; sed 's/, waited \$(porte_ms "\$c_p.porte") ms//' "$I" > "$t/w"
n=0
defauts "$t/b" "$racine/vm_run.sh" "$racine/vm_capture.sh" "$L" "$I" | grep -q 'recall' && n=$((n+1))
defauts "$P" "$t/c" "$racine/vm_capture.sh" "$L" "$I" | grep -q 'who holds it' && n=$((n+1))
defauts "$P" "$racine/vm_run.sh" "$racine/vm_capture.sh" "$t/l" "$I" | grep -q 'who holds it' && n=$((n+1))
defauts "$P" "$racine/vm_run.sh" "$racine/vm_capture.sh" "$t/p" "$I" | grep -q 'vm phases' && n=$((n+1))
defauts "$P" "$racine/vm_run.sh" "$racine/vm_capture.sh" "$t/q" "$I" | grep -q 'time its copies' && n=$((n+1))
defauts "$P" "$racine/vm_run.sh" "$racine/vm_capture.sh" "$L" "$t/i" | grep -q 'clone parts' && n=$((n+1))
defauts "$P" "$racine/vm_run.sh" "$racine/vm_capture.sh" "$L" "$t/j" | grep -q 'door apart' && n=$((n+1))
defauts "$P" "$racine/vm_run.sh" "$racine/vm_capture.sh" "$t/a" "$I" | grep -q 'lane time' && n=$((n+1))
defauts "$P" "$racine/vm_run.sh" "$racine/vm_capture.sh" "$L" "$t/r" | grep -q 'slow resume' && n=$((n+1))
defauts "$P" "$racine/vm_run.sh" "$racine/vm_capture.sh" "$L" "$t/w" | grep -q "door's own wait" && n=$((n+1))
[ "$n" -eq 10 ] && ok "lost time guard seen red on its ten sabotages" || ko "lost time guard BLIND ($n sabotages seen out of 10)"
# The wait of every copy of a route is taken off, EXECUTED on the line vm_instantane.sh prints (22/12/2026: the PC slept
# 5 h 35 while a copy waited, charged to 68-diaporama). Two tries = both waits; no copy = 0.
attente_dite() { l=$(grep '^attente_copies() {' "$1"); [ -n "$l" ] || { echo "attente_copies gone from lancer.sh"; return; }
  printf '%s\n' 'door and state loaded 9 ms (door 5 ms, waited 20124628 ms), resumed with SSH back 230 ms after 1 tries' 'door and state loaded 9 ms (door 5 ms, waited 7 ms), resumed with SSH back 2 ms after 1 tries' > "$t/parts"
  r="$(sh -c "$l"'; attente_copies "$1"' x "$t/parts")/$(sh -c "$l"'; attente_copies "$1"' x "$t/none")"
  [ "$r" = 20124635/0 ] || echo "the copies' wait at the door reads $r, expected 20124635/0"
  appelle "$1" 'pms=[$][(]attente_copies "[$]_d/[$]p[.]parts"[)]' || echo "the door's wait is charged to the route"; }
d=$(attente_dite "$L"); [ -z "$d" ] && ok "bench: a copy's wait at the memory door is never charged to its route" || ko "bench: $d"
sed 's/^  pms=\$(attente_copies .*/  pms=0/' "$L" > "$t/x"
attente_dite "$t/x" | grep -q 'charged to the route' && ok "door wait guard seen red on a wait charged to the route" || ko "door wait guard BLIND"
rm -rf "$t"
exit $rouge
