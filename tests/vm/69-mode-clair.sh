# couvre: coquille/src/appearance.rs coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs coquille/src/settings/background_piece.rs coquille/src/switches.rs coquille/src/core.rs coquille/src/core_app.rs coquille/src/core_engine.rs coquille/src/main.rs coquille/theme poser-bureau.sh gtk3.sh gtk4.css qt6ct-tokyo-night-day.conf qt6ct-tokyo-night.conf coquille/src/settings/display coquille/src/settings/common.slint
# plafond: 30
# --- Light mode (OS gap 12/21, doc coquille-mode-clair.md), like a user, BY NAME. Off by default:
# dark everywhere. « Mode clair » (Settings > Wallpaper) ⇒ LIVE, coquille not restarted: Settings window repainted in
# light (pixel read by grim), GTK 4 (color-scheme), GTK 3 (theme + gtk.css), Qt (qt6ct.conf); choice KEPT: read again at
# the coquille's startup (typed exception « arret » of guard 24: one stop, one start) and applied again by
# `coquille apparence` (poser-bureau.sh). Off again ⇒ dark everywhere. Delivered state put back.
I=$HOME/.config/coquille/mode-clair.conf; G=$HOME/.config/gtk-3.0/gtk.css; Q=$HOME/.config/qt6ct/qt6ct.conf
S=org.gnome.desktop.interface
# Brightness (sum R+G+B, 0 to 765) of a pixel of the background of the Settings sidebar: dark #16161e = 74,
# light #d0d5e3 = 648; threshold in the middle.
# 🛑 Read once the window is SETTLED: two equal readings in a row (bounded at 2 s). Measured on 05/12: on opening, the
# Hyprland fade gives 255 then 636 then 648 in 200 ms; a single reading fell in the fade (208, false red).
clarte1() { set -- $(regl 30 20); grim -t ppm -g "$1,$2 1x1" - 2>/dev/null | tail -c 3 | od -An -tu1 | awk '{ print $1 + $2 + $3 }'; }
clarte() { _c_a=$(clarte1); _c_n=0; while [ $_c_n -lt 40 ]; do sleep 0.05; _c_b=$(clarte1); [ -n "$_c_b" ] && [ "$_c_b" = "$_c_a" ] && break; _c_a=$_c_b; _c_n=$((_c_n + 1)); done; echo "$_c_a"; }
sombre_partout() {
  [ "$(gsettings get $S color-scheme)" = "'prefer-dark'" ] && [ "$(gsettings get $S gtk-theme)" = "'adw-gtk3-dark'" ] \
    && grep -q 'gtk-sombre.css' "$G" && grep -q '^color_scheme_path=.*/tokyo-night.conf$' "$Q" && grep -q '^icon_theme=Papirus-Dark$' "$Q"
}
# 🛑 LEFTOVER of a stopped run (the background queue stops as soon as the tree changes): switch ON and the LIVE coquille
# light. `coquille apparence` never repaints the running coquille, so a blind `rm` erased the trace and the next run
# read 648 (flaky 07/12). Leftover ⇒ switched off by its single writer, Settings, like a user. Guard 118.
if grep -Eq '^ *actif *= *oui' "$I" 2>/dev/null; then
  pkill -USR1 hyprlock; fermer_fenetre coquille-reglages; ouvrir reglages fond
  attendre "coquille ordi liste coquille-reglages | grep -q 'Mode clair'" 50 || ko "light mode: switch missing from Settings > Wallpaper (leftover)"
  cliquer_nom coquille-reglages "Mode clair"
  attendre "! grep -Eq '^ *actif *= *oui' '$I'" 50 && echo "light mode: leftover of a stopped run switched off through Settings" \
    || ko "light mode: leftover of a stopped run not switched off ($(extrait_fichier "$I" '' 5))"
fi
rm -f "$I"; coquille apparence 2>/dev/null
sombre_partout && vert "light mode: off by default, dark everywhere (GTK 4, GTK 3, Qt)" \
  || ko "light mode: default not dark ($({ gsettings get $S color-scheme; } 2>&1 | extrait '' 3); $(extrait_fichier "$G" '' 5); $(extrait_fichier "$Q" -E '^(color_scheme_path|icon_theme)=' 5))"
pkill -USR1 hyprlock
fermer_fenetre coquille-reglages
ouvrir reglages fond
attendre "coquille ordi liste coquille-reglages | grep -q 'Mode clair'" 50 || ko "light mode: switch missing from Settings > Wallpaper"
c=$(clarte); [ "${c:-0}" -lt 384 ] && vert "light mode: Settings dark at the start (brightness $c)" || ko "light mode: Settings not dark at the start (brightness ${c:-unreadable}; kept choice: $(extrait_fichier "$I" '' 5); color-scheme $({ gsettings get $S color-scheme; } 2>&1 | extrait '' 3); coquille pid $({ pgrep -x coquille; } 2>&1 | extrait '' 3) up $(ps -o etimes= -p "$(pgrep -x coquille 2>&1 | extrait '' 1)" 2>/dev/null) s; window $({ regl 30 20; } 2>&1 | extrait '' 3))"
pid=$(pgrep -x coquille)
cliquer_nom coquille-reglages "Mode clair"
attendre "[ \"\$(gsettings get $S color-scheme)\" = \"'prefer-light'\" ] && [ \"\$(gsettings get $S gtk-theme)\" = \"'adw-gtk3'\" ] && grep -q gtk-clair.css '$G' && grep -q '^color_scheme_path=.*/tokyo-night-day.conf$' '$Q' && grep -q '^icon_theme=Papirus$' '$Q'" 50 \
  && vert "light mode: GTK 4, GTK 3 and Qt switched to light" \
  || ko "light mode: apps not switched to light ($({ gsettings get $S color-scheme; } 2>&1 | extrait '' 3) $({ gsettings get $S gtk-theme; } 2>&1 | extrait '' 3); $(extrait_fichier "$G" '' 5); $(extrait_fichier "$Q" -E '^(color_scheme_path|icon_theme)=' 5))"
c=$(clarte); [ "${c:-0}" -gt 384 ] && [ "$(pgrep -x coquille)" = "$pid" ] \
  && vert "light mode: Settings repainted in light LIVE, coquille not restarted (brightness $c)" \
  || ko "light mode: Settings not repainted (brightness ${c:-unreadable}, coquille $pid ⇒ $({ pgrep -x coquille; } 2>&1 | extrait '' 3))"
# Choice KEPT: the restarted coquille reads the switch again at its startup (noyau::demarrer).
systemctl --user stop coquille.service
systemctl --user start coquille.service
attendre "busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Pieces >/dev/null 2>&1" 80 || ko "light mode: coquille non revenue"
ouvrir reglages fond
attendre "coquille ordi liste coquille-reglages | grep -q 'Mode clair'" 50 || ko "light mode: Settings not reopened after restart"
c=$(clarte); [ "${c:-0}" -gt 384 ] && vert "light mode: kept on coquille restart (brightness $c)" || ko "light mode: lost on restart (brightness ${c:-unreadable})"
# Desktop placement (poser-bureau.sh puts dark back then `coquille apparence`): the kept choice comes back.
gsettings set $S color-scheme prefer-dark; coquille apparence 2>/dev/null
[ "$(gsettings get $S color-scheme)" = "'prefer-light'" ] && vert "light mode: applied again by coquille apparence" || ko "light mode: coquille apparence did not apply the choice again"
cliquer_nom coquille-reglages "Mode clair"
attendre "[ \"\$(gsettings get $S color-scheme)\" = \"'prefer-dark'\" ] && grep -q gtk-sombre.css '$G' && grep -q '^icon_theme=Papirus-Dark$' '$Q'" 50 || true
c=$(clarte); sombre_partout && [ "${c:-999}" -lt 384 ] && vert "light mode: off again, dark everywhere live (brightness $c)" \
  || ko "light mode: back to dark incomplete (brightness ${c:-unreadable}, $({ gsettings get $S color-scheme; } 2>&1 | extrait '' 3))"
rm -f "$I"; coquille apparence 2>/dev/null
fermer_ouverte coquille-reglages
exit $rouge
