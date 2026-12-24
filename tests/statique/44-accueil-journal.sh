# The login screen starts the coquille BEHIND `systemd-cat -t coquille-accueil`: without it, greetd keeps nothing of
# its output (30/11/2026, measured: no line of the greeter in the journal during a red of route 51). A login
# refusal or a failure of the greeter must leave a trace readable by `journalctl -t coquille-accueil`.
# Its first look too (23/12/2026, install key): a red line of Hyprland on the login screen, a black desktop behind the bar.
# couvre: coquille/accueil.lua hyprland.lua
# sabotage: Hyprland's English window left on ; coquille accueil started bare ; Hyprland's warning left on the login screen ; background colour without opacity
. "$(dirname "$0")/commun.sh"
juge() {   # juge <file>: true if EACH start of `coquille accueil` goes through systemd-cat -t coquille-accueil
  l=$(grep -v '^[[:space:]]*--' "$1" | grep 'coquille accueil')
  [ -n "$l" ] && ! echo "$l" | grep -v 'systemd-cat -t coquille-accueil coquille accueil' | grep -q .
}
juge "$racine/coquille/accueil.lua" && ok "greeter: the coquille writes to the journal (systemd-cat -t coquille-accueil)" || ko "greeter: coquille started without systemd-cat, its journal is lost (coquille/accueil.lua)"
t=$(mktemp -d); printf 'hl.exec_cmd("sh -c '"'"'coquille accueil; hyprctl dispatch x'"'"'")\n' > "$t/a.lua"
juge "$t/a.lua" && ko "greeter journal guard BLIND" || ok "greeter journal guard seen red on sabotage (bare start)"
# Hyprland started bare (accueil.sh judges its end) writes a red warning over the login screen unless told not to.
propre() { grep -v '^[[:space:]]*--' "$1" | grep -q 'disable_watchdog_warning = true'; }
# A bare 0x number has no opacity for Hyprland's Lua: the background was BLACK. `rgb(...)` or a name holding it.
opaque() { ! grep -hE '^[^-]*background_color *= *0x' "$@"; }
propre "$racine/coquille/accueil.lua" && ok "login screen without Hyprland's red warning" || ko "login screen: Hyprland's red warning shows (misc.disable_watchdog_warning)"
v=$(opaque "$racine/coquille/accueil.lua" "$racine/hyprland.lua") && ok "background colours written with their opacity" || ko "background colour shown BLACK, write « rgb(...) »: $v"
sed 's/disable_watchdog_warning = true/disable_x = true/' "$racine/coquille/accueil.lua" > "$t/b.lua"; propre "$t/b.lua" && ko "guard BLIND to the red warning" || ok "guard seen red on the warning left on"
printf 'background_color = 0x1a1b26,\n' > "$t/c.lua"; opaque "$t/c.lua" > "$t/o" && ko "guard BLIND to a colour without opacity" || ok "guard seen red on a colour without opacity"
# After an update Hyprland opens its own English window on the desktop, and on the login screen (seen on 24/12/2026).
muet() { [ "$(grep -v '^[[:space:]]*--' "$1" | grep -c 'no_update_news = true, no_donation_nag = true')" = 1 ]; }
for f in coquille/accueil.lua hyprland.lua; do
  muet "$racine/$f" && ok "$f: no window of Hyprland's own" || ko "$f: Hyprland opens its own English window after an update (ecosystem.no_update_news)"
done
sed 's/no_update_news = true/no_update_news = false/' "$racine/hyprland.lua" > "$t/d.lua"; muet "$t/d.lua" && ko "guard BLIND to Hyprland's own window" || ok "guard seen red on Hyprland's own window"
rm -rf "$t"
exit $rouge
