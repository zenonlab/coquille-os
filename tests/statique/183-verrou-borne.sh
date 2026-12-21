#!/bin/sh
# EVERY LOCK WAIT OF A SCRIPT ENDS (TRINITY rule 3, operator 20/12/2026: « never a wait without end »). A bare
# `flock N` waits for ever behind a stuck holder: vm_coquille.sh, vm_emballage.sh and tests/vm/lancer.sh did, and so
# did the zone locks of compiler.sh (bounded only by forge's budget, never said). Rule, for EVERY tracked script, no
# exception: a flock call is `-n` (never waits), `-u` (unlocks) or `-w <bound>` (`"$ATTENTE_MAX_S"` of lieux.sh, then
# `|| abandon_verrou <what>`: named give-up, code 3 = UNKNOWN). Text inside single quotes is a pattern, never a call.
# couvre: *.sh
# sabotage: vm_emballage.sh back to a bare flock ; abandon_verrou exiting 0
. "$(dirname "$0")/commun.sh"
juge() {   # juge <file>...: « file:line » of each lock call that may wait without end
  grep -n 'flock' "$@" /dev/null 2>/dev/null | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' | sed "s/'[^']*'//g" \
    | grep -E '(^|[^A-Za-z_./-])flock([[:space:]]|$)' | grep -vE 'flock[[:space:]]+(-[a-z]*[nwu]|--(nonblock|timeout|unlock))' | cut -d: -f1,2; }
t=$(mktemp -d)
trouve=$(cd "$racine" && juge $(git ls-files '*.sh'))
[ -z "$trouve" ] && ok "every lock wait of a script is bounded (flock -n, -u or -w)" || ko "lock wait without end (flock without -n/-w): $trouve"
sed 's/flock -w "$ATTENTE_MAX_S" 9 || abandon_verrou VM/flock 9/' "$racine/vm_emballage.sh" > "$t/e.sh"
[ -n "$(juge "$t/e.sh")" ] && ok "bounded-lock guard seen red on vm_emballage.sh back to a bare flock" || ko "bounded-lock guard BLIND"
# The give-up itself is EXECUTED: it names the lock and ends the script with code 3 (UNKNOWN), never 0.
o=$(ATTENTE_MAX_S=7 sh -c '. "$1"; abandon_verrou VM; echo continued' x "$racine/coquille/outils/lieux.sh" 2>&1); c=$?
[ "$c" -eq 3 ] && has "$o" 'UNKNOWN: VM lock held 7 s' && ! has "$o" continued && ok "abandon_verrou ends the script UNKNOWN (code 3), lock named" \
  || ko "abandon_verrou does not end the script UNKNOWN (code $c: $o)"
sed 's/gave up (code 3)"; exit 3; }/gave up (code 3)"; }/' "$racine/coquille/outils/lieux.sh" > "$t/lieux.sh"
o=$(sh -c '. "$1"; abandon_verrou VM; echo continued' x "$t/lieux.sh" 2>&1); c=$?
[ "$c" -ne 3 ] && ok "give-up check seen red on abandon_verrou that lets the script go on" || ko "give-up check BLIND"
rm -rf "$t"
exit $rouge
