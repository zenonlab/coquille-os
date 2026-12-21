# The login screen starts the coquille BEHIND `systemd-cat -t coquille-accueil`: without it, greetd keeps nothing of
# its output (30/11/2026, measured: no line of the greeter in the journal during a red of route 51). A login
# refusal or a failure of the greeter must leave a trace readable by `journalctl -t coquille-accueil`.
# couvre: coquille/accueil.lua
# sabotage: coquille accueil started bare
. "$(dirname "$0")/commun.sh"
juge() {   # juge <file>: true if EACH start of `coquille accueil` goes through systemd-cat -t coquille-accueil
  l=$(grep -v '^[[:space:]]*--' "$1" | grep 'coquille accueil')
  [ -n "$l" ] && ! echo "$l" | grep -v 'systemd-cat -t coquille-accueil coquille accueil' | grep -q .
}
juge "$racine/coquille/accueil.lua" && ok "greeter: the coquille writes to the journal (systemd-cat -t coquille-accueil)" || ko "greeter: coquille started without systemd-cat, its journal is lost (coquille/accueil.lua)"
t=$(mktemp -d); printf 'hl.exec_cmd("sh -c '"'"'coquille accueil; hyprctl dispatch x'"'"'")\n' > "$t/a.lua"
juge "$t/a.lua" && ko "greeter journal guard BLIND" || ok "greeter journal guard seen red on sabotage (bare start)"
rm -rf "$t"
exit $rouge
