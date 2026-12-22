# ONE `systemctl stop` PER UNIT (23/12/2026, GitHub run 51194709014): systemd refuses the WHOLE call when one name is
# unknown to it (« Unit X not loaded », code 5) and leaves the other units running. The stop of a VM copy named its
# `-hote.scope`, which exists under WSL only: on native Linux no copy was ever stopped, 89 routes of 90 never started,
# and `2>/dev/null` hid the refusal. Two halves:
#  1. no script of the repository writes `systemctl stop` with more than one unit (several = arreter_unites, lieux.sh);
#  2. arreter_unites is PLAYED on a real systemd: a live unit beside an unknown one is stopped.
# Not read: tests/statique (its files quote the forbidden shape to replay it).
# couvre: *.sh
# sabotage: two units in one stop ; two units behind sudo and --user ; arreter_unites written as one call
. "$(dirname "$0")/commun.sh"
# plusieurs <file>...: file:line of each stop that names more than one unit
plusieurs() { awk '
  /^[[:space:]]*#/ { next }
  /systemctl/ && /stop/ {
    n = split($0, part, /[;|&(){}]/)
    for (p = 1; p <= n; p++) {
      m = split(part[p], w, /[[:space:]]+/); s = 0; u = 0
      for (i = 1; i <= m; i++) {
        if (w[i] ~ /systemctl$/) { s = 1; continue }
        if (s == 1 && w[i] == "stop") { s = 2; continue }
        if (s == 1 && w[i] !~ /^-/ && w[i] !~ /^\$/) { s = 0; continue }
        if (s == 2) { if (w[i] ~ /^(#|[0-9]*[<>])/) break; if (w[i] != "" && w[i] !~ /^-/) u++ }
      }
      if (u > 1) print FILENAME ":" FNR
    } }' "$@"; }
t=$(mktemp -d)
liste=$(cd "$racine" && git ls-files '*.sh' | grep -v '^tests/statique/')
[ "$(echo "$liste" | wc -l)" -ge 100 ] || ko "stop of units: only $(echo "$liste" | wc -l) scripts listed, nothing judged"
v=$(cd "$racine" && plusieurs $liste)
[ -z "$v" ] && ok "every systemctl stop names one unit" || ko "several units in one systemctl stop (one unknown name and none is stopped; use arreter_unites, lieux.sh): $v"
printf 'systemctl stop a b 2>/dev/null\n' > "$t/un"; printf 'x; sudo -n systemctl --user stop a.service "$b"; y\n' > "$t/deux"
printf 'systemctl stop a 2>/dev/null; b c\nsystemctl $_u stop "$x.service" 2>/dev/null || true   # none yet\n' > "$t/sain"
[ -n "$(plusieurs "$t/un")" ] && [ -n "$(plusieurs "$t/deux")" ] && [ -z "$(plusieurs "$t/sain")" ] \
  && ok "seen red: two units in one stop, behind sudo and --user too; one unit passes" || ko "guard 195 BLIND: two units in one stop"
# joue <file holding arreter_unites> <unit>: is a live unit, beside a name systemd does not know, stopped?
joue() { systemd-run --quiet --collect --unit="$2" tail -f /dev/null || { echo "not started"; return; }
  sh -c '. "$1"; arreter_unites "$2" "$2-absent.scope"' x "$1" "$2" > /dev/null 2>&1
  if systemctl is-active --quiet "$2"; then echo alive; systemctl stop "$2"; else echo stopped; fi; }
sed -n '/^arreter_unites() {/,/^}/p' "$racine/coquille/outils/lieux.sh" > "$t/vrai"
r=$(joue "$t/vrai" "g195-$$")
[ "$r" = stopped ] && ok "arreter_unites stops a live unit beside an unknown one" || ko "arreter_unites: the live unit is « $r »"
echo 'arreter_unites() { systemctl stop "$@" 2>/dev/null; }' > "$t/ancien"
[ "$(joue "$t/ancien" "g195-old-$$")" = alive ] && ok "seen red: one stop for all leaves the live unit running" || ko "guard 195 BLIND: one stop for all"
rm -rf "$t"
exit $rouge
