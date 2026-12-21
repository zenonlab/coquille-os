# UPOWER IS READ THROUGH `attendre`, NEVER ONCE (02/12/2026). UPower learns a device (test_power battery) through
# the udev event, AFTER the modprobe: read only once right after, 39-alimentation was RED at random in the background
# queue (« UPower does not see the simulated battery », 0.46 s). Every `upower` command of a route MUST be in
# `attendre '…'`. No exception.
# couvre: tests/vm
# sabotage: a bare upower reading
. "$(dirname "$0")/commun.sh"
defauts() {   # defauts <routes folder>: upower readings outside attendre, one line each
  grep -n 'upower ' "$1"/*.sh | grep -vE '^[^:]*:[0-9]+:[[:space:]]*#' | grep -v "attendre '" || true
}
d=$(defauts "$racine/tests/vm")
[ -z "$d" ] && ok "routes: UPower always read through attendre (udev event awaited)" \
  || ko "UPower read only once (red at random): $(echo "$d" | cut -c1-160 | tr '\n' ';')"
t=$(mktemp -d)
printf 'upower -i /org/freedesktop/UPower/devices/DisplayDevice | grep -q yes\n' > "$t/99-x.sh"
[ -n "$(defauts "$t")" ] && ok "UPower guard seen red on a bare reading" || ko "UPower guard BLIND"
rm -rf "$t"
exit $rouge
