# couvre: coquille/src/settings/access.rs coquille/src/settings/access_piece.rs hyprland.lua coquille/src/settings/input coquille/src/settings/common.slint
# plafond: 40
# --- Settings > Accessibility (feature 13), like a user, BY NAME; magnifier by KEYBOARD (Super+= / Super+-,
# Windows gestures) without opening the window. Text ⇒ GSettings text-scaling-factor; pointer ⇒ cursor-size + block
# kept; animations ⇒ Hyprland (getoption) + block kept; contrast ⇒ high-contrast; screen reader ⇒ orca started,
# startup file placed, then quit and removed. Everything is put back as before at the end.
G=org.gnome.desktop.interface; A=$HOME/.config/autostart/coquille-lecteur-ecran.desktop; U=$HOME/.config/coquille/hyprland.lua
opt() { $HOPT "$1"; }
menage() {
  gsettings reset $G text-scaling-factor; gsettings reset $G cursor-size; gsettings reset $G enable-animations
  gsettings reset org.gnome.desktop.a11y.interface high-contrast; gsettings reset org.gnome.desktop.a11y.applications screen-reader-enabled
  pkill -x orca 2>/dev/null; rm -f "$A"
  [ -f "$U" ] && sed -i '/^-- coquille:acces-/,+1d' "$U"
  hyprctl eval 'hl.config({ animations = { enabled = true }, cursor = { zoom_factor = 1.0 } })' >/dev/null
}
menage
pkill -USR1 hyprlock
# Magnifier by keyboard (kernel codes, input-event-codes.h): 13 = KEY_EQUAL, 125 = KEY_LEFTMETA (Super). « - » depends on
# the LAYOUT: AZERTY (fr, the session's) = key 6 (code 7); QWERTY = KEY_MINUS (12). 12 in AZERTY types « ) »
# and the shortcut never fires (red of 01/12, magnifier left at 1.5).
case "$($HOPT input:kb_layout)" in fr*) moins=7 ;; *) moins=12 ;; esac
ydotool key 125:1 13:1 13:0 125:0 >/dev/null
attendre '[ "$($HOPT cursor:zoom_factor)" = 1.500000 ]' && vert "accessibility: magnifier enlarged by keyboard (Super+=)" || ko "accessibility: magnifier unchanged ($({ opt cursor:zoom_factor; } 2>&1 | extrait '' 3))"
ydotool key 125:1 $moins:1 $moins:0 125:0 >/dev/null
attendre '[ "$($HOPT cursor:zoom_factor)" = 1.000000 ]' && vert "accessibility: magnifier reduced (Super+-)" || ko "accessibility: magnifier left ($({ opt cursor:zoom_factor; } 2>&1 | extrait '' 3))"
fermer_fenetre coquille-reglages
ouvrir reglages accessibilite
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Texte plus grand »"' && vert "accessibility: page open" || ko "accessibility: page missing"
cliquer_nom coquille-reglages "Texte plus grand"
attendre '[ "$(gsettings get '$G' text-scaling-factor)" = 1.25 ]' && vert "accessibility: apps' text at 125 %" || ko "accessibility: text unchanged ($({ gsettings get $G text-scaling-factor; } 2>&1 | extrait '' 3))"
cliquer_nom coquille-reglages "Pointeur plus grand"
attendre '[ "$(gsettings get '$G' cursor-size)" = 32 ] && grep -q "XCURSOR_SIZE\", \"32\"" '"$U" \
  && vert "accessibility: pointer at 32 px, kept for the next session" || ko "accessibility: pointer unchanged ($({ gsettings get $G cursor-size; } 2>&1 | extrait '' 3))"
cliquer_nom coquille-reglages "Réduire les animations"
attendre '[ "$($HOPT animations:enabled)" = false ]' && grep -q "acces-animations" "$U" \
  && vert "accessibility: animations cut in Hyprland and kept" || ko "accessibility: animations still active"
cliquer_nom coquille-reglages "Contraste élevé"
attendre '[ "$(gsettings get org.gnome.desktop.a11y.interface high-contrast)" = true ]' && vert "accessibility: high contrast announced to the apps" || ko "accessibility: contrast unchanged"
cliquer_nom coquille-reglages "Lecteur d'écran"
attendre 'pgrep -x orca >/dev/null' 80 && [ -f "$A" ] && vert "accessibility: screen reader started, restarted at each session" || ko "accessibility: screen reader missing ($(journalctl --user -u coquille -o cat -n 20 --no-pager 2>&1 | extrait -i 'accessibilit\|orca' 2))"
cliquer_nom coquille-reglages "Lecteur d'écran"
attendre '! pgrep -x orca >/dev/null' 80 && [ ! -f "$A" ] && vert "accessibility: screen reader off" || ko "accessibility: screen reader left"
menage
fermer_ouverte coquille-reglages
exit $rouge
