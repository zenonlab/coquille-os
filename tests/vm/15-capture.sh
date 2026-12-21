# couvre: coquille/src/capture
# plafond: 20
# --- Route 12: capture (capture piece, Windows gestures). PrtSc = whole screen directly; Super+Shift+S = FROZEN screen,
# area drawn with the mouse (ydotool: real pointer, drag); Super+Alt+PrtSc = active window. Each capture MUST
# be a readable PNG of the RIGHT size in ~/Images/Captures, COPIED (image/png), with its notification ---
cap=$HOME/Images/Captures; mkdir -p "$cap"
derniere() { ls -t "$cap"/*.png 2>/dev/null | head -1; }
taille() { identify -format '%wx%h' "$1" 2>/dev/null; }
ouvrir notifications fermer-tout; copier_texte 'avant-capture'
ecran=$(hyprctl monitors | awk '/^\t[0-9]+x[0-9]+@/ {split($1, a, "@"); print a[1]; exit}')
a0=$(derniere); ouvrir capture ecran
attendre "f=\$(ls -t $cap/*.png 2>/dev/null | head -1); [ \"\$f\" != '$a0' ] && identify \"\$f\"" && f=$(derniere)
[ "$(taille "$f")" = "$ecran" ] && vert "PrtSc capture: whole screen $ecran ($(basename "$f"))" || ko "PrtSc capture: « $({ taille "$f"; } 2>&1 | extrait '' 3) » instead of $ecran"
attendre 'wl-paste -l | grep -qx image/png' && vert "PrtSc capture: image copied (image/png)" || ko "PrtSc capture: clipboard without an image"
attendre 'hyprctl layers | grep -q "namespace: coquille-notif-1,"' && vert "PrtSc capture: notification placed" || ko "PrtSc capture: no notification"
journalctl --user -u coquille.service --since -10s 2>/dev/null | grep -q 'notifications: .*png' && ko "capture: unreadable thumbnail ($(journalctl --user -u coquille.service --since -10s 2>&1 | extrait 'notifications :' 1))" || vert "capture: PNG thumbnail read by the notification"
ouvrir notifications fermer-tout
# Area: drag from (200,200) to (520,380) = 320×180 on the frozen screen.
a0=$(derniere); ouvrir capture zone
if attendre 'hyprctl layers | grep -q "namespace: coquille-capture,"'; then
  # Expected size = gap between the REAL pointer positions at press and at release (`hyprctl cursorpos`): the
  # small relative back-and-forth of ydotool (waking the pointer) can leave 1 px of gap, measured on 28/11 (321×180).
  # The frozen screen DRAWN = its toolbar collected by AT-SPI (`collect_targets!` only for a VISIBLE surface).
  attendre "coquille ordi liste coquille-capture 2>/dev/null | grep -q '« Zone »'" || ko "area capture: layer listed but frozen screen never shown (no « Zone » under coquille-capture)"
  pointer 200 200; sleep 0.1; p1=$(hyprctl cursorpos); ydotool click 0x40 >/dev/null; sleep 0.1; pointer 360 290; sleep 0.1   # DECLARED time: ydotool's moves and press reach Hyprland through uinput (ydotoold), the warps through hyprctl IPC: no event says the uinput queue is drained
  pointer 520 380; sleep 0.1; p2=$(hyprctl cursorpos); ydotool click 0x80 >/dev/null   # DECLARED time: same uinput/IPC ordering, no drained-queue event
  attendu=$(printf '%s %s' "$p1" "$p2" | tr -d ',' | awk '{l = $3 - $1; h = $4 - $2; print (l < 0 ? -l : l) "x" (h < 0 ? -h : h)}')
  attendre "f=\$(ls -t $cap/*.png 2>/dev/null | head -1); [ \"\$f\" != '$a0' ] && identify \"\$f\"" && f=$(derniere)
  [ "$(taille "$f")" = "$attendu" ] && [ "${attendu%x*}" -ge 300 ] && vert "area capture: drag of $attendu (real pointer) gives a $attendu image" || ko "area capture: « $({ taille "$f"; } 2>&1 | extrait '' 3) » instead of $attendu"
  attendre '! hyprctl layers | grep -q "namespace: coquille-capture,"' && vert "area capture: frozen screen removed after the capture" || ko "area capture: surface stayed"
else ko "area capture: the frozen screen does not open"; fi
ouvrir capture zone; attendre 'hyprctl layers | grep -q "namespace: coquille-capture,"'
attendre "coquille ordi liste coquille-capture 2>/dev/null | grep -q '« Zone »'" && wtype -k Escape || ko "area capture: frozen screen never shown before Escape (no « Zone » under coquille-capture)"
attendre '! hyprctl layers | grep -q "namespace: coquille-capture,"' && vert "area capture: Escape cancels" || ko "area capture: Escape does not cancel"
ouvrir notifications fermer-tout
# Active window: a terminal, its exact size (`hyprctl activewindow`).
hyprctl dispatch 'hl.dsp.exec_cmd("foot")' >/dev/null; attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: foot"'
tf=$(hyprctl activewindow | awk '/size:/ {sub(",", "x", $2); print $2}')
a0=$(derniere); ouvrir capture fenetre-active
attendre "f=\$(ls -t $cap/*.png 2>/dev/null | head -1); [ \"\$f\" != '$a0' ] && identify \"\$f\"" && f=$(derniere)
[ "$(taille "$f")" = "$tf" ] && vert "active window capture: $tf (the terminal)" || ko "active window capture: « $({ taille "$f"; } 2>&1 | extrait '' 3) » instead of $tf"
pkill -x foot; ouvrir notifications fermer-tout
