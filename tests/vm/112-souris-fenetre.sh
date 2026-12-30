# couvre: coquille/src/bar/window.rs coquille/src/bar/menus.rs coquille/src/bar/ui.slint coquille/src/menu coquille/src/bus/hypr_window.rs coquille/src/dock/choices.rs coquille/src/dock/mod.rs coquille/src/computer.rs hyprland.lua
# plafond: 40
# --- A WINDOW WITH THE REAL MOUSE ALONE (30/12/2026: most people use a mouse): every step is a click where the eye sees
# the button (`souris`), never a key nor a command: maximise, restore, minimise, bring back from the dock, move by its
# name, resize by its edge, send to another desktop, close.
arreter foot
hyprctl dispatch 'hl.dsp.focus({ workspace = 1 })' >/dev/null
hyprctl dispatch 'hl.dsp.exec_cmd("foot")' >/dev/null
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: foot"' || ko "mouse window: foot never opened"
souris coquille-barre "Agrandir"
attendre 'hyprctl activewindow | grep -q "fullscreen: 1"' && vert "mouse window: maximised by its button" || ko "mouse window: « Agrandir » does nothing ($(fenetre foot 2>&1 | extrait fullscreen 2))"
souris coquille-barre "Restaurer"
attendre 'hyprctl activewindow | grep -q "fullscreen: 0"' && vert "mouse window: restored by the same button" || ko "mouse window: « Restaurer » does nothing ($(fenetre foot 2>&1 | extrait fullscreen 2))"
souris coquille-barre "Réduire"
attendre 'hyprctl clients | grep -q "workspace: .*special:coquille-reduites"' && vert "mouse window: minimised by its button" || ko "mouse window: « Réduire » does nothing ($(fenetre foot 2>&1 | extrait workspace 2))"
souris coquille-dock "Foot"
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: foot"' && attendre '! hyprctl clients | grep -q "workspace: .*special:coquille-reduites"' \
  && sur_bureau 1 && vert "mouse window: back where it was, by its icon in the dock" || ko "mouse window: the dock does not bring it back ($(fenetre foot 2>&1 | extrait workspace 2))"
# Its menu: floating, then dragged by its name in the bar, then resized by its edge.
menu_fenetre() { souris coquille-barre "Menu de la fenêtre : Foot" droit && souris coquille-barre-menu "$1"; }
menu_fenetre "Fenêtre flottante"
attendre 'hyprctl activewindow | grep -q "floating: 1"' && vert "mouse window: floating, chosen in its menu" || ko "mouse window: « Fenêtre flottante » does nothing ($(fenetre foot 2>&1 | extrait floating 2))"
cat > /tmp/place-foot <<'P'
hyprctl clients | awk -v RS= '/class: foot\n/' | awk -F'[ ,]+' '/^\tat:/ {x=$2; y=$3} /^\tsize:/ {print x, y, $2, $3; exit}'
P
avant=$(sh /tmp/place-foot)
set -- $(souris_point coquille-barre "Menu de la fenêtre : Foot"); tirer "$1" "$2" $(($1 + 200)) $(($2 + 200))
attendre "[ \"\$(sh /tmp/place-foot)\" != '$avant' ]" && vert "mouse window: moved by its name ($avant ⇒ $(sh /tmp/place-foot))" || ko "mouse window: dragging its name moves nothing ($avant)"
avant=$(sh /tmp/place-foot); set -- $avant
tirer $(($1 + $3 + 2)) $(($2 + $4 / 2)) $(($1 + $3 - 90)) $(($2 + $4 / 2))
attendre "[ \"\$(sh /tmp/place-foot | cut -d' ' -f3)\" -lt $3 ]" && vert "mouse window: resized by its edge ($avant ⇒ $(sh /tmp/place-foot))" || ko "mouse window: its edge does not resize it ($avant ⇒ $({ sh /tmp/place-foot; } 2>&1 | extrait '' 1))"
menu_fenetre "Envoyer sur un bureau"; souris coquille-barre-menu "Bureau 2"
attendre 'hyprctl clients | awk -v RS= "/class: foot\n/" | grep -q "workspace: 2 "' && vert "mouse window: sent to another desktop by its menu" || ko "mouse window: not on desktop 2 ($(fenetre foot 2>&1 | extrait workspace 2))"
# The keyboard is already where the window went (desktop 2 is on the other screen): back first, so that the dot really changes something.
souris coquille-barre "Bureau 1"; sur_bureau 1 || ko "mouse window: the dot does not come back to desktop 1"
souris coquille-barre "Bureau 2"
sur_bureau 2 && attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: foot"' && vert "mouse window: desktop 2 by its dot" || ko "mouse window: the dot does not go to desktop 2 ($({ hyprctl activeworkspace; } 2>&1 | extrait workspace 2))"
souris coquille-barre "Fermer"
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: foot"' && vert "mouse window: closed by its button" || ko "mouse window: « Fermer » does nothing (pointer $({ hyprctl cursorpos; } 2>&1 | extrait '' 1); $({ hyprctl activeworkspace; } 2>&1 | extrait '^workspace' 1); $(fenetre foot 2>&1 | extrait 'at:\|size:\|workspace:' 3))"
souris coquille-barre "Bureau 1"
sur_bureau 1 || ko "mouse window: the dot does not come back to desktop 1"
rm -f /tmp/place-foot
arreter foot
exit $rouge
