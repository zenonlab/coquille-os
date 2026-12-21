# couvre: coquille/src/settings/access.rs coquille/src/settings/access_piece.rs coquille/src/settings/input coquille/src/settings/common.slint coquille/src/programs.rs hyprland.lua paquets.txt
# plafond: 40
# --- ON-SCREEN KEYBOARD (OS gap 19/21, doc coquille-clavier-ecran.md): squeekboard runs ONLY while open. Opened BY NAME
# in Settings > Accessibility (« Clavier visuel ») ⇒ the process lives and its layer `osk` (src/panel.c upstream) is
# on screen; closed by name ⇒ process gone, layer gone. Then the Windows gesture Ctrl+Win+O typed on the keyboard
# (ydotool: 125 = KEY_LEFTMETA, 29 = KEY_LEFTCTRL, 24 = KEY_O, same key in AZERTY) opens and closes it the same way.
couche_osk='hyprctl layers | grep -q "namespace: osk,"'
pkill -x squeekboard 2>/dev/null
attendre '! pgrep -x squeekboard >/dev/null' || ko "keyboard: a squeekboard left running before the route"
journal_repere
fermer_fenetre coquille-reglages
ouvrir reglages accessibilite
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Clavier visuel »"' || ko "keyboard: switch « Clavier visuel » missing in Settings > Accessibility"
cliquer_nom coquille-reglages "Clavier visuel"
attendre 'pgrep -x squeekboard >/dev/null' 50 && attendre "$couche_osk" 50 \
  && vert "keyboard: opened by name, squeekboard running and its layer on screen" \
  || ko "keyboard: not shown after the click (process: $({ pgrep -x squeekboard || echo none; } 2>&1 | extrait '' 3); journal: $(journal_extrait -i 'keyboard' 2))"
cliquer_nom coquille-reglages "Clavier visuel"
attendre '! pgrep -x squeekboard >/dev/null' 50 && attendre "! $couche_osk" \
  && vert "keyboard: closed by name, no process left (0 at rest)" \
  || ko "keyboard: still running after closing (process: $({ pgrep -x squeekboard || echo none; } 2>&1 | extrait '' 3))"
fermer_ouverte coquille-reglages
ydotool key 125:1 29:1 24:1 24:0 29:0 125:0 >/dev/null
attendre 'pgrep -x squeekboard >/dev/null' 50 && attendre "$couche_osk" 50 \
  && vert "keyboard: Ctrl+Super+O opens it" || ko "keyboard: Ctrl+Super+O did not open it ($(journal_extrait -i 'keyboard' 2))"
ydotool key 125:1 29:1 24:1 24:0 29:0 125:0 >/dev/null
attendre '! pgrep -x squeekboard >/dev/null' 50 && vert "keyboard: Ctrl+Super+O closes it" || ko "keyboard: Ctrl+Super+O did not close it"
# Delivered state: no keyboard running.
pkill -x squeekboard 2>/dev/null
exit $rouge
