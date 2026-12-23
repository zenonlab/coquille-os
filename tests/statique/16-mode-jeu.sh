# The coquille's game mode puts back EXACTLY the values of hyprland.lua (otherwise leaving full screen changes the desktop).
# couvre: hyprland.lua coquille/src/bus/hypr.rs coquille/src/bus/hypr/tests.rs
# sabotage: a copy of hyprland.lua with changed gaps
. "$(dirname "$0")/commun.sh"
attendu() { lua=$(sed -n '/^hl.config({/,/^})/p' "$1")
  v() { printf '%s\n' "$lua" | grep -oE "^[[:space:]]*$1 = [0-9]+" | head -1 | grep -oE '[0-9]+$'; }
  echo "gaps_in = $(v gaps_in), gaps_out = $(v gaps_out), border_size = $(v border_size)"; }
remet() { grep -q "enabled = true }, general = { $(attendu "$1")" "$racine/coquille/src/bus/hypr/tests.rs"; }
remet "$racine/hyprland.lua" && ok "game mode: puts back $(attendu "$racine/hyprland.lua") (= hyprland.lua)" || ko "game mode: hypr::mode_game(false) does not put back $(attendu "$racine/hyprland.lua")"
t=$(mktemp); sed -E '/^hl.config\(\{/,/^\}\)/ s/(gaps_out = )[0-9]+/\199/' "$racine/hyprland.lua" > "$t"
remet "$t" && ko "game mode guard BLIND" || ok "game mode guard seen red on a sabotage"
rm -f "$t"
exit $rouge
