# couvre: coquille/src/bar/mod.rs coquille/src/bar/menus.rs coquille/src/bar/ui.slint coquille/src/menu coquille/src/dock/choices.rs coquille/src/launcher/mod.rs coquille/src/notifications/mod.rs coquille/src/dashboard/mod.rs hyprland.lua
# plafond: 40
# --- THE DESKTOP WITH THE REAL MOUSE ALONE (30/12/2026): each panel is opened by its button in the bar, and a click on
# the bare desktop puts it away; an application is started by a click; the menus close by a click elsewhere.
arreter foot
hyprctl dispatch 'hl.dsp.focus({ workspace = 1 })' >/dev/null
# panneau <button of the bar> <class> [<line of its menu>]: opened by a click, put away by a click on the desktop.
panneau() {
  souris coquille-barre "$1"; [ -z "${3-}" ] || souris coquille-barre-menu "$3"
  attendre "hyprctl activewindow | grep -qi '^[[:space:]]*class: $2'" && vert "mouse desktop: « ${3:-$1} » opens $2" || ko "mouse desktop: « ${3:-$1} » does not open $2 ($(hyprctl activewindow 2>&1 | extrait class 1))"
  cliquer_bureau
  attendre "! hyprctl clients | grep -qi '^[[:space:]]*class: $2'" && vert "mouse desktop: a click on the desktop puts $2 away" || ko "mouse desktop: $2 stays after a click on the desktop"
}
panneau "Applications" coquille-lanceur
panneau "Alimentation" coquille-lanceur
panneau "Notifications" coquille-historique
panneau "Outils" coquille-tableau "Tableau de bord"
# A menu put away by a click elsewhere, without anything chosen.
souris coquille-barre "Outils"
attendre 'hyprctl layers | grep -q "namespace: coquille-barre-menu,"' || ko "mouse desktop: the tools never opened"
cliquer_bureau
attendre '! hyprctl layers | grep -q "namespace: coquille-barre-menu,"' && vert "mouse desktop: a click elsewhere closes a menu" || ko "mouse desktop: the menu stays after a click elsewhere"
# An application found, then started by a click on its line; its icon in the dock closes it.
# FOUR times in a row, at the speed of a machine: a click lost now and then is what a user feels (30/12/2026, 1 in 5 runs).
journal_repere
for _tour in 1 2 3 4; do
  arreter foot; souris coquille-barre "Applications"
  chercher_lanceur foot && souris coquille-lanceur "Foot"
  attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: foot"' || { ko "mouse desktop: foot not started by click $_tour (pointer $({ hyprctl cursorpos; } 2>&1 | extrait '' 1); active $({ hyprctl activewindow; } 2>&1 | extrait class 1); programs $({ pgrep -ax foot; } 2>&1 | extrait '' 2); shell $(sh -c "$J" 2>&1 | extrait launcher 4))"; break; }
done
[ "$rouge" -ne 0 ] || vert "mouse desktop: an application started by a click, four times out of four"
# The dock folds under a window: the pointer at the bottom edge brings it back, as the eye expects.
set -- $(hyprctl monitors | awk '/^\t[0-9]+x[0-9]+@/ {split($1, a, "[x@]"); print a[1], a[2]; exit}'); pointer $(($1 / 2)) $(($2 - 1))
souris coquille-dock "Foot" droit; souris coquille-dock-menu "Fermer"
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: foot"' && vert "mouse desktop: closed from its icon in the dock" || ko "mouse desktop: the dock does not close the window"
# The sound leads to the settings, a real window: closed by the button of the bar.
souris coquille-barre "Volume"
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-reglages"' && vert "mouse desktop: the sound settings by the volume" || ko "mouse desktop: « Volume » does not open the settings"
souris coquille-barre "Fermer"
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-reglages"' && vert "mouse desktop: the settings closed by the bar" || ko "mouse desktop: the settings stay open"
arreter foot
exit $rouge
