# Valid Hyprland config (the official checker).
# couvre: hyprland.lua
# sabotage: a truncated copy of hyprland.lua (brace not closed) MUST be refused
. "$(dirname "$0")/commun.sh"
# ⚠️ Hyprland refuses to run as root: under root, the check goes through the uid 1000 user.
if command -v Hyprland >/dev/null; then
  if [ "$(id -u)" = 0 ]; then v="runuser -u $(id -nu 1000) -- Hyprland"; else v="Hyprland"; fi
  valide() { $v --verify-config -c "$1" 2>&1 | grep -q 'config ok'; }
  valide "$racine/hyprland.lua" && ok "hyprland.lua: config ok" || ko "hyprland.lua refused by --verify-config"
  t=$(mktemp --suffix=.lua); chmod 644 "$t"; { cat "$racine/hyprland.lua"; echo 'hl.config({'; } > "$t"
  valide "$t" && ko "hyprland.lua check BLIND: a broken config passes" || ok "hyprland.lua check seen red on a broken config"
  rm -f "$t"
else ko "Hyprland missing: check impossible"; fi
exit $rouge
