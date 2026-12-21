# SIMULATED BATTERY NEVER REMOVED BY A ROUTE (04/12/2026, measured: `rmmod test_power` = 10,345 ms, the module sleeps
# 10 s in its test_power_exit; 31, 39 and 60 paid 30 s per suite, 31 at 14.2 s for a ceiling of 15). The module
# is loaded ONCE in tests/vm/preparer.sh; a route that changes mains or charge (`regler_batterie`) MUST end with
# `rendre_batterie` (helpers of tests/vm/commun.sh). No exception.
# couvre: tests/vm
# sabotage: a removal of the module in a route ; a load outside preparer.sh ; battery changed without return to the shipped state
. "$(dirname "$0")/commun.sh"
juge() {   # juge <routes folder>: empty if compliant
  grep -HnE 'rmmod +test_power|modprobe +-r +test_power' "$1"/*.sh | grep -vE '^[^:]*:[0-9]+:[[:space:]]*#' | sed 's/^/removal: /'
  grep -HnE 'modprobe +test_power' "$1"/*.sh | grep -v '/preparer\.sh:' | grep -vE '^[^:]*:[0-9]+:[[:space:]]*#' | sed 's/^/loading outside preparer.sh : /'
  for f in $(grep -lE '^[[:space:]]*regler_batterie (on|off) ' "$1"/[0-9][0-9]-*.sh 2>/dev/null); do
    grep -qE '^[[:space:]]*rendre_batterie' "$f" || echo "battery changed without rendre_batterie: $f"; done
}
d=$(juge "$racine/tests/vm")
[ -z "$d" ] && ok "routes: simulated battery loaded once, never removed, given back to the shipped state" || ko "simulated battery: $(echo "$d" | tr '\n' ';')"
t=$(mktemp -d); a=""
cp "$racine/tests/vm/preparer.sh" "$t/"
printf 'sudo -n rmmod test_power\n' > "$t/01-a.sh"; [ -n "$(juge "$t")" ] || a="$a [retrait]"; rm -f "$t/01-a.sh"
printf 'sudo -n modprobe test_power\n' > "$t/01-a.sh"; [ -n "$(juge "$t")" ] || a="$a [chargement]"; rm -f "$t/01-a.sh"
printf 'regler_batterie off discharging\n' > "$t/01-a.sh"; [ -n "$(juge "$t")" ] || a="$a [without return]"; rm -f "$t/01-a.sh"
[ -z "$(juge "$t")" ] || a="$a [preparer.sh accused]"
rm -rf "$t"
[ -z "$a" ] && ok "simulated battery guard seen red on its sabotages" || ko "simulated battery guard BLIND:$a"
exit $rouge
