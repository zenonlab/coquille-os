# couvre: coquille/src/launcher coquille/src/bus/hypr.rs coquille/src/bus/hypr_front.rs coquille/src/apps.rs hyprland.lua
# plafond: 10
# --- Super+Tab: view of the open windows (`fenetres` mode of the launcher). Typed on the REAL keyboard (ydotool: wtype does not
# trigger the shortcuts with Super), the PREVIOUS window is chosen at once (like Alt+Tab) and Enter goes there,
# even on another workspace. Also proves that releasing Super (« Super alone » shortcut = launcher) does not change the mode.
arreter foot
hyprctl dispatch 'hl.dsp.exec_cmd("foot -T fenetre-a sh -c \"sleep 60\"")' >/dev/null
attendre 'hyprctl activewindow | grep -q "title: fenetre-a"'
hyprctl dispatch 'hl.dsp.window.move({ workspace = "2", follow = false })' >/dev/null
hyprctl dispatch 'hl.dsp.exec_cmd("foot -T fenetre-b sh -c \"sleep 60\"")' >/dev/null
attendre 'hyprctl activewindow | grep -q "title: fenetre-b"'
ydotool key 125:1 15:1 15:0 125:0 >/dev/null   # Super+Tab (KEY_LEFTMETA 125, KEY_TAB 15)
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-lanceur"' && vert "Super+Tab: the window view opens" || ko "Super+Tab: nothing opens"
wtype -k Return
attendre 'hyprctl activewindow | grep -q "title: fenetre-a"' \
  && vert "Super+Tab then Enter: back to the previous window" || ko "Super+Tab then Enter: active = $(hyprctl activewindow 2>&1 | extrait -E 'title:|class:' 5)"
hyprctl activeworkspace | grep -qE '^workspace (ID )?2 ' && vert "Super+Tab: workspace 2 shown to go there" || ko "Super+Tab: workspace $(hyprctl activeworkspace 2>&1 | extrait '' 1)"
! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-lanceur" && vert "Super+Tab: closed after the choice" || ko "Super+Tab: launcher still open"
# What comes forward is SEEN, and nothing is lost: Settings floats, it would hide any program; it goes behind (its page
# kept) and comes back when asked or when the program leaves. ONE rule of the core (bridge/front.rs), for a window already
# open chosen in the list as for a new one the coquille did not start itself.
reglages_devant() { ouvrir reglages son; attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-reglages"' || ko "Settings not in front before $1"; }
reglages_devant "the list"
ouvrir lanceur fenetres; attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-lanceur"' || ko "window list missing over Settings"
wtype -k Return; derriere "window chosen in the list"
reglages_devant "a new program"
hyprctl dispatch 'hl.dsp.exec_cmd("foot -T fenetre-c")' >/dev/null
derriere "new program"
arreter foot
revenue "programs gone"
# A program already there before Settings never keeps it away (29/12/2026: a terminal left open lost Settings for good).
hyprctl dispatch 'hl.dsp.exec_cmd("foot -T fenetre-d")' >/dev/null
derriere "terminal opened first"
reglages_devant "the terminal already there"
hyprctl dispatch 'hl.dsp.exec_cmd("foot -a fenetre-e")' >/dev/null
derriere "second program"
fermer_ouverte fenetre-e
revenue "second program gone, the terminal still there"
arreter foot
fermer_ouverte coquille-reglages; hyprctl dispatch 'hl.dsp.focus({ workspace = "1" })' >/dev/null
