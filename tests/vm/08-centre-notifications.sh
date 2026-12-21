# couvre: coquille/src/notifications hyprland.lua
# plafond: 10
# --- Route 6 bis: notification centre (Super+N): floating NORMAL WINDOW, full height on the right (size
# and place by the rule of hyprland.lua), Escape closes it ---
ouvrir notifications historique
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-historique"'
info=$(fenetre coquille-historique); haut=$(hyprctl monitors | awk '/^\t[0-9]+x[0-9]+@/ {split($1, a, "[x@]"); print a[2]; exit}')
printf '%s' "$info" | grep -q 'floating: 1' && printf '%s' "$info" | grep -q "size: 400,$((haut - 52))" && ! couche coquille-historique \
  && vert "notification centre: floating window 400×$((haut - 52))" || ko "notification centre: $(printf '%s' "$info" 2>&1 | extrait -E 'floating|size|at:' 5) (screen $haut)"
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-historique"' && wtype -k Escape || ko "notification centre: never got the keyboard ($(hyprctl activewindow 2>&1 | extrait class: 5))"
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-historique"' && vert "notification centre: Escape closes" || ko "notification centre: Escape does not close"
