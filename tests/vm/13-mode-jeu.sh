# couvre: coquille/src/gamemode hyprland.lua foot.ini gtk-settings.ini
# plafond: 10
# --- Mode jeu, options, terminal escamotable, sombre ---
anim() { $HOPT animations:enabled; }
hyprctl dispatch 'hl.dsp.exec_cmd("foot")' >/dev/null; attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: foot"'
hyprctl dispatch 'hl.dsp.window.fullscreen()' >/dev/null; attendre '[ "$($HOPT animations:enabled)" = false ]'; a1=$(anim)
hyprctl dispatch 'hl.dsp.window.fullscreen()' >/dev/null; attendre '[ "$($HOPT animations:enabled)" = true ]'; a2=$(anim)
pkill -x foot
case "$a1/$a2" in false/true) vert "game mode: animations cut in full screen then restored ($a1/$a2)" ;; *) ko "game mode: animations $a1/$a2" ;; esac
dep=$(hyprctl deprecated-config 2>&1 | grep -v '^\s*$')
[ "$dep" = "all good!" ] && vert "no deprecated option" || ko "deprecated option: $dep"
hyprctl dispatch 'hl.dsp.workspace.toggle_special("terminal")' >/dev/null
attendre 'pgrep -x foot' && vert "drop-down terminal opened" || ko "Super+T opens no terminal"
hyprctl dispatch 'hl.dsp.workspace.toggle_special("terminal")' >/dev/null; pkill -x foot
[ "$(gsettings get org.gnome.desktop.interface color-scheme)" = "'prefer-dark'" ] && vert "system dark preference" || ko "GTK 4 apps in light (color-scheme)"
