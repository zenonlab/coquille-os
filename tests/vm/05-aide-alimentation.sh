# couvre: coquille/src/launcher coquille/src/bridge/keyboard.rs hyprland.lua
# plafond: 10
# --- Route 4: help (Super+F1) and power (Super+Escape), closed by Escape WITHOUT executing anything ---
for m in aide alimentation; do
  ouvrir lanceur "$m"
  if attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-lanceur"'; then
    sleep 0.3; wtype -k Escape
    attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-lanceur"' && vert "$m: opens, Escape closes" || ko "$m: Escape does not close"
  else ko "$m: the launcher does not open"; fi
done
# The key marked 4 by its PLACE (this session is AZERTY: it types « ' »): it starts the countdown of « Shut down », which
# Escape, in the SAME command, cancels without closing. Typed as text instead, that Escape would close the launcher.
touche_4=$((13 - 8))
ouvrir lanceur alimentation
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-lanceur"' || ko "digits: the power menu does not open"
ydotool key "$touche_4:1" "$touche_4:0" 1:1 1:0 >/dev/null
cliquer_nom coquille-lanceur "Mode : Aide" && vert "digits: the key marked 4 chooses on this keyboard ($($HOPT input:kb_layout))" \
  || ko "digits: the key marked 4 is typed instead of choosing ($(hyprctl activewindow 2>&1 | extrait 'class' 2))"
wtype -k Escape
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-lanceur"' || ko "digits: the launcher stays open"
[ "$(systemctl --user is-active coquille.service)" = active ] && vert "power: nothing executed, session intact" || ko "power: the session changed"
