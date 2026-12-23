# The probe read after EVERY VM route names the route that leaves something behind: failed units, open windows, the
# default output and input volume. A key removed = the next residue makes a LATER route red, on a false cause, and
# whole passes are spent finding the culprit. Paid on 15/12/2026: 94 and 54 left units failed, a Thunar window stayed
# open; 98, 23 and 45 were red behind them. The probe already said it: the culprit is read, never replayed.
# couvre: tests/vm assay.conf coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs
# sabotage: the probe without its windows key ; sound repair silent on its cause ; volume read failure read as empty ; route stops bluetooth itself ; bt_fin without the defaults back ; route starts its own default agent ; device agent before the coquille's ; device agent killed before bluetoothd
. "$(dirname "$0")/commun.sh"
CLES="hyprland failed windows sound mic"
manque() { s=$(grep -m1 "^_sonde=" "$1"); for k in $CLES; do case $s in *" $k="*|*"probe $k="*) ;; *) printf '%s ' "$k" ;; esac; done; }
m=$(manque "$racine/tests/vm/lancer.sh")
[ -z "$m" ] && ok "probe after each route reads: $CLES" || ko "probe after each route misses: $m(tests/vm/lancer.sh _sonde)"
t=$(mktemp -d); grep -m1 '^_sonde=' "$racine/tests/vm/lancer.sh" | sed 's/ windows=/ fenetres=/' > "$t/l.sh"
[ "$(manque "$t/l.sh")" = "windows " ] && ok "probe guard seen red on sabotage (windows key removed)" || ko "probe guard BLIND"
# Every residue key is ALSO put back (assay.conf repairs-red): named red alone would leave the next routes on it.
nonrep() { for k in failed windows sound mic; do grep -Eq "^repairs-red(.* | )$k 'sh tests/vm/residu-reparer.sh'" "$1" || printf '%s ' "$k"; done; }
n=$(nonrep "$racine/assay.conf")
[ -z "$n" ] && ok "every residue key is red by name AND put back (repairs-red)" || ko "residue keys never put back: $n(assay.conf repairs-red)"
sed 's/ mic .sh tests.vm.residu-reparer.sh.//' "$racine/assay.conf" > "$t/a.conf"
[ "$(nonrep "$t/a.conf")" = "mic " ] && ok "repair guard seen red on sabotage (mic repair removed)" || ko "repair guard BLIND"
# CLASS « a probe reads noise »: a value must be the STATE alone. `2>&1` mixes a program's chatter (timestamped
# warnings) into it, the value changes at every read and every route goes red (paid 15/12: PipeWire's RTKit warnings
# in sound=/mic=, 5 false reds). Any `2>&1` in the probe = RED.
bavard() { grep -m1 '^_sonde=' "$1" | grep -c '2>&1'; }
[ "$(bavard "$racine/tests/vm/lancer.sh")" = 0 ] && ok "probe values carry no stderr (no 2>&1)" || ko "probe merges stderr into a value (2>&1 in tests/vm/lancer.sh _sonde): its value will change at every read"
grep -m1 '^_sonde=' "$racine/tests/vm/lancer.sh" | sed 's|_SINK@ 2>/dev/null|_SINK@ 2>\&1|' > "$t/b.sh"
[ "$(bavard "$t/b.sh")" != 0 ] && ok "noise guard seen red on sabotage (2>&1 put back)" || ko "noise guard BLIND"
# CLASS « dirty before the first route »: the series starts on the DELIVERED state, no failed unit (user AND system),
# each one named by preparer.sh. Paid 15/12: 98 red on units the deploy had left failed.
propre() { grep -c 'systemctl --user --failed --plain --no-legend\|^for _f in $(systemctl --failed --plain --no-legend\|reset-failed "$_f"' "$1"; }
[ "$(propre "$racine/tests/vm/preparer.sh")" -ge 4 ] && ok "preparation resets and names every failed unit before the series" || ko "preparation leaves failed units for the first route (tests/vm/preparer.sh)"
grep -v 'systemctl --user reset-failed "$_f"' "$racine/tests/vm/preparer.sh" > "$t/p.sh"
[ "$(propre "$t/p.sh")" -lt 4 ] && ok "clean-start guard seen red on sabotage (user reset removed)" || ko "clean-start guard BLIND"
# The sound/mic repair NAMES why the default was gone before it puts it back (16/12: 19 left « (none) », unreproduced).
cause() { awk '/^ *cause="residue cause/ { c = NR } /wpctl set-default/ && !d { d = NR } /^ *echo "\$cause" ;;/ { e = NR } END { print (c && c < d && e > d) ? 1 : 0 }' "$1"; }
[ "$(cause "$racine/tests/vm/residu-reparer.sh")" = 1 ] && ok "sound repair names the cause before it repairs" || ko "sound repair hides why the default was gone (tests/vm/residu-reparer.sh: cause read before wpctl set-default, printed last)"
grep -v 'echo "$cause" ;;' "$racine/tests/vm/residu-reparer.sh" > "$t/r.sh"
[ "$(cause "$t/r.sh")" = 0 ] && ok "cause guard seen red on sabotage (cause line removed)" || ko "cause guard BLIND"
# A failed volume read is NAMED (read-failed-<code>), never an empty value judged as a residue (16/12: 19, 16).
lu() { grep -m1 "^_sonde=" "$1" | grep -o 'get-volume @DEFAULT_AUDIO_[A-Z]*@ 2>/dev/null) || v="read-failed-' | wc -l; }
[ "$(lu "$racine/tests/vm/lancer.sh")" = 2 ] && ok "a failed volume read is named, never empty" || ko "a failed volume read gives an empty value (tests/vm/lancer.sh _sonde: read-failed-<code>)"
sed 's/ || v="read-failed-\$?"//g' "$racine/tests/vm/lancer.sh" > "$t/v.sh"
[ "$(lu "$t/v.sh")" = 0 ] && ok "read guard seen red on sabotage (read-failed removed)" || ko "read guard BLIND"
# Bluetooth ends through bt_fin ONLY, which waits for both sound defaults back (16/12: 19 and 91 left « (none) »).
bt() { grep -n '^[^#]*systemctl stop bluetooth' "$@" | grep -v 'commun.sh:[0-9]*:bt_fin() {' | cut -d: -f1,2 | tr '\n' ' '
  grep -q '^bt_fin() {.*systemctl stop bluetooth' "$1" && grep -A1 '^bt_fin() {' "$1" | grep -q 'DEFAULT_AUDIO_SINK@.*DEFAULT_AUDIO_SOURCE@' \
    || echo "bt_fin does not stop bluetooth and wait for the sound defaults"; }
v=$(bt "$racine/tests/vm/commun.sh" "$racine"/tests/vm/[0-9]*.sh)
# 20/12/2026: the device's agent killed BEFORE bluetoothd = the coquille default agent again, Settings reopened (19 red).
agent() { grep -n '^[^#]*pkill -x bluetoothctl' "$@" | grep -v 'commun.sh:[0-9]*:bt_fin() {' | grep -v 'commun.sh:[0-9]*:  pkill -x bluetoothctl; : > "\$1"' | cut -d: -f1,2 | tr '\n' ' '
  grep -q '^bt_fin() {.*systemctl stop bluetooth[^;]*;[[:space:]]*pkill -x bluetoothctl' "$1" || echo "bt_fin does not kill the device's agent right after bluetoothd"; }
va=$(agent "$racine/tests/vm/commun.sh" "$racine"/tests/vm/[0-9]*.sh)
[ -z "$va" ] && ok "the device's Bluetooth agent dies after bluetoothd, in bt_fin only" || ko "the device's Bluetooth agent killed outside bt_fin or before bluetoothd: $va"
sed 's/^bt_fin$/pkill -x bluetoothctl; bt_fin/' "$racine/tests/vm/19-bluetooth.sh" > "$t/19a.sh"
[ -n "$(agent "$racine/tests/vm/commun.sh" "$t/19a.sh")" ] && ok "agent killed before bluetoothd: seen red" || ko "guard BLIND to the agent killed before bluetoothd"
[ -z "$v" ] && ok "Bluetooth ends through bt_fin, which waits for the sound defaults" || ko "Bluetooth ended by hand or bt_fin blind: $v"
sed 's/^bt_fin$/sudo -n systemctl stop bluetooth/' "$racine/tests/vm/19-bluetooth.sh" > "$t/19.sh"
[ -n "$(bt "$racine/tests/vm/commun.sh" "$t/19.sh")" ] && ok "Bluetooth guard seen red on sabotage (route stops bluetooth)" || ko "Bluetooth guard BLIND (route)"
grep -v 'attendre .wpctl inspect @DEFAULT_AUDIO_SINK@' "$racine/tests/vm/commun.sh" > "$t/c.sh"
[ -n "$(bt "$t/c.sh")" ] && ok "Bluetooth guard seen red on sabotage (bt_fin without the wait)" || ko "Bluetooth guard BLIND (wait)"
# The device-side default agent starts through agent_appareil ONLY, once the coquille SAID its own default agent is set
# (20/12/2026: 19 red three times, an order « after Rechercher » assumed; bluez keeps the LAST default agent).
ag() { grep -n '^[^#]*default-agent' "$@" | grep -v '^[^:]*commun.sh:' | cut -d: -f1,2 | tr '\n' ' '
  awk '/^agent_appareil\(\) \{/ { a = 1 } a && /bluetooth default agent set/ { w = 1 } a && /setsid/ { s = w; exit } END { exit !s }' "$1" \
    || echo "agent_appareil does not wait for the coquille's default agent before starting bluetoothctl"
  grep -q '^[^/]*eprintln!("coquille: settings: bluetooth default agent set")' "$racine/coquille/src/settings/replies.rs" \
    || echo "the coquille never journals its default agent set"; }
v=$(ag "$racine/tests/vm/commun.sh" "$racine"/tests/vm/[0-9]*.sh)
[ -z "$v" ] && ok "the device's default agent starts after the coquille's, through agent_appareil" || ko "Bluetooth default agent by order or by hand: $v"
sed 's|^  agent_appareil /tmp/bt-appareil.log|  setsid sh -c "{ echo default-agent; } \| bluetoothctl" \&|' "$racine/tests/vm/19-bluetooth.sh" > "$t/19b.sh"
[ -n "$(ag "$racine/tests/vm/commun.sh" "$t/19b.sh")" ] && ok "agent guard seen red on sabotage (route starts its own agent)" || ko "agent guard BLIND (route)"
grep -v "grep -q 'bluetooth default agent set'" "$racine/tests/vm/commun.sh" > "$t/c2.sh"
[ -n "$(ag "$t/c2.sh")" ] && ok "agent guard seen red on sabotage (no wait for the coquille)" || ko "agent guard BLIND (wait)"
rm -rf "$t"
exit $rouge
