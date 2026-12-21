# Bench map (tests/banc/carte.sh): a route that KILLS the coquille on purpose loses its counters; without a piece
# `/tmp/couverture/<route>+<name>.profraw` written BEFORE the kill, it never has a map and is replayed at EVERY
# change of the socle (17-dictee until 30/11). Rule: such a route writes its piece before the kill, or covers
# `tout` (20-relance, replayed anyway). carte.sh MUST merge the pieces.
# couvre: tests/vm tests/banc/carte.sh
# sabotage: a route that kills the coquille without writing its piece (carte.sh's merge: read, real proof at the bench)
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <folder>: kill of the coquille without a piece written BEFORE, nor « couvre: tout »
  for f in "$1"/*.sh; do
    grep -q '^# couvre: tout' "$f" && continue
    awk -v f="$(basename "$f")" '/^[[:space:]]*#/ {next} /Couverture s \/tmp\/couverture\/[0-9a-z-]+\+[a-z]+\.profraw/ {m = 1}
      /kill[^|]*pgrep -x coquille/ && !m {print f ":" NR}' "$f"
  done
}
f=$(fautes "$racine/tests/vm")
[ -z "$f" ] && ok "map: each route that kills the coquille writes its coverage piece before" || ko "coquille killed without a coverage piece (route without a map, replayed at each change): $f"
grep -q '"\$t/\$1+"\*\.profraw' "$racine/tests/banc/carte.sh" && ok "carte.sh merges the pieces <route>+<name>.profraw" || ko "carte.sh ignores the coverage pieces"
t=$(mktemp -d)
printf '# couvre: coquille/src/dictee\nkill -9 "$(pgrep -x coquille)"\n' > "$t/01-a.sh"
[ -n "$(fautes "$t")" ] && ok "killed-coquille guard seen red on sabotage" || ko "killed-coquille guard BLIND"
printf '# couvre: coquille/src/dictee\nbusctl --user call $b Couverture s /tmp/couverture/01-a+avant.profraw\nkill -9 "$(pgrep -x coquille)"\n' > "$t/01-a.sh"
[ -z "$(fautes "$t")" ] && ok "killed-coquille guard: a piece written before passes" || ko "killed-coquille guard refuses a piece written before"
rm -rf "$t"
exit $rouge
