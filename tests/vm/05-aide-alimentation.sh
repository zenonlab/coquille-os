# couvre: coquille/src/launcher hyprland.lua
# plafond: 10
# --- Route 4: help (Super+F1) and power (Super+Escape), closed by Escape WITHOUT executing anything ---
for m in aide alimentation; do
  ouvrir lanceur "$m"
  if attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-lanceur"'; then
    sleep 0.3; wtype -k Escape
    attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-lanceur"' && vert "$m: opens, Escape closes" || ko "$m: Escape does not close"
  else ko "$m: the launcher does not open"; fi
done
[ "$(systemctl --user is-active coquille.service)" = active ] && vert "power: nothing executed, session intact" || ko "power: the session changed"
