# couvre: coquille/src/notifications coquille/src/bridge/slots.rs hyprland.lua
# plafond: 10
# --- Route 6 bis: notification centre (Super+N): floating NORMAL WINDOW, full height on the right (size
# and place by the rule of hyprland.lua), Escape closes it ---
ouvrir notifications historique
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-historique"'
info=$(fenetre coquille-historique); haut=$(hyprctl monitors | awk '/^\t[0-9]+x[0-9]+@/ {split($1, a, "[x@]"); print a[2]; exit}')
printf '%s' "$info" | grep -q 'floating: 1' && printf '%s' "$info" | grep -q "size: 400,$((haut - 52))" && ! couche coquille-historique \
  && vert "notification centre: floating window 400×$((haut - 52))" || ko "notification centre: $(printf '%s' "$info" 2>&1 | extrait -E 'floating|size|at:' 5) (screen $haut)"
# A card that arrives while the centre is open stands beside it, never over its list (seen on 23/12).
bord=$(printf '%s' "$info" | awk '/^[[:space:]]*at: / {split($2, a, ","); print a[1]; exit}')
id=$(notify-send -p 'Trial' 'Beside the centre' 2>/dev/null)
attendre "hyprctl layers | awk -v x=${bord:-0} '/namespace: coquille-notif-1,/ {for (i = 1; i < NF; i++) if (\$i == \"xywh:\" && \$(i + 1) + \$(i + 3) <= x) beside = 1} END {exit !beside}'" \
  && vert "notification centre: a new card stands beside it" || ko "notification centre: the card covers it (centre at x ${bord:-?}; $(hyprctl layers 2>&1 | extrait coquille-notif 3))"
busctl --user call org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications CloseNotification u "${id:-0}" >/dev/null 2>&1
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-historique"' && wtype -k Escape || ko "notification centre: never got the keyboard ($(hyprctl activewindow 2>&1 | extrait class: 5))"
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-historique"' && vert "notification centre: Escape closes" || ko "notification centre: Escape does not close"
# A panel opened OVER the centre: the centre leaves (keyboard gone), the shell lives (23/12: it died, slot miscounted).
pidc=$(pgrep -x coquille); ouvrir notifications historique
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-historique"' || ko "notification centre: not back ($(hyprctl activewindow 2>&1 | extrait class: 5))"
ouvrir tableau ''
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-tableau"' && [ "$(pgrep -x coquille)" = "$pidc" ] \
  && vert "dashboard opened over the notification centre: same shell" || ko "dashboard over the notification centre: shell $pidc became $({ pgrep -x coquille; } 2>&1 | extrait '' 3) ($(journal_extrait panicked 3))"
fermer_ouverte coquille-tableau
