# couvre: fond.sh coquille/src/gamemode coquille/src/settings/background.rs coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs coquille/src/settings/background_piece.rs hyprland.lua
# plafond: 30
# --- ANIMATED wallpaper (opt-in): a GIF chosen in Settings > Wallpaper = awww (daemon started at that moment ONLY, swaybg
# stopped), kept for startup (fond.sh without argument places it again); back to a still image = swaybg and daemon
# stopped (its memory given back). NEUTRAL trial GIF (tests/donnees/fond-anime.gif, 2 frames 64x36).
d=$HOME/Images/fonds; retenu=$HOME/.config/hypr/fond.png
fond_garde
mkdir -p "$d"; cp /tmp/theme/fond-anime.gif "$d/aaa-anime.gif"
ouvrir reglages fond
cliquer_nom coquille-reglages "$d/aaa-anime.gif"
attendre 'awww query 2>/dev/null | grep aaa-anime.gif >/dev/null' && vert "animated wallpaper: GIF placed by awww from Settings" \
  || ko "animated wallpaper: awww does not show the GIF ($(awww query 2>&1 | extrait '' 1); $({ journalctl --user -u coquille -n 3 --no-pager -o cat | tr '\n' ' '; } 2>&1 | extrait '' 3))"
# fond.sh stops swaybg AFTER `awww img` returns, which awww query can precede (full bench of 29/11): we wait for
# the event (swaybg gone), never an immediate check.
attendre '! pgrep -x swaybg >/dev/null' && vert "animated wallpaper: swaybg stopped" || ko "animated wallpaper: swaybg still there"
[ "$(readlink -f "$retenu")" = "$d/aaa-anime.gif" ] && vert "animated wallpaper: kept for startup" || ko "animated wallpaper: fond.png -> $({ readlink "$retenu"; } 2>&1 | extrait '' 3)"
pss=$(awww_pss)
# The keyboard may have gone elsewhere while the wallpaper was placed: Settings taken back by a click on its header, then Escape.
fermer_ouverte coquille-reglages
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-reglages"' || ko "animated wallpaper: Settings does not close"
# Pause when the wallpaper is HIDDEN: a single screen (Virtual-2 off during the test), a window covers it.
journal_repere
hyprctl eval 'hl.monitor({ output = "Virtual-2", mode = "preferred", position = "auto", disabled = true })' >/dev/null
pkill -x foot; foot >/dev/null 2>&1 &
attendre "$J | grep -q 'animated wallpaper paused (hidden)'" && vert "animated wallpaper: paused under a window" || ko "animated wallpaper: no pause under a window ($(journal_extrait 'animated wallpaper' 1))"
pkill -x foot
attendre "$J | grep -q 'animated wallpaper resumed'" && vert "animated wallpaper: resumed when the desktop empties" \
  || ko "animated wallpaper: not resumed ($(journal_extrait 'animated wallpaper' 1); windows: $(hyprctl clients 2>&1 | extrait -E 'class:|workspace:' 5))"
hyprctl eval 'hl.monitor({ output = "Virtual-2", mode = "preferred", position = "auto", scale = 1, disabled = false })' >/dev/null
awww_arret
sh "$HOME/.config/hypr/fond.sh" && awww query 2>/dev/null | grep aaa-anime.gif >/dev/null && vert "animated wallpaper: placed again at startup by fond.sh ($pss KiB PSS for the daemon)" \
  || ko "animated wallpaper: fond.sh without argument does not place the GIF again"
# The VM has no still image of its own (images never copied): back to a neutral SYSTEM image.
fixe=/usr/share/pixmaps/archlinux-logo.png
sortie=$(sh "$HOME/.config/hypr/fond.sh" "$fixe" 2>&1; echo "code $?")
attendre '! pgrep -x awww-daemon >/dev/null' && attendre 'pgrep -x swaybg >/dev/null' && vert "animated wallpaper: still image = swaybg, awww daemon stopped" \
  || ko "animated wallpaper: back to the still image (awww $({ pgrep -x awww-daemon; } 2>&1 | extrait '' 3), swaybg $({ pgrep -x swaybg; } 2>&1 | extrait '' 3), fond.sh: $({ echo "$sortie" | tr '\n' ' '; } 2>&1 | extrait '' 3))"
fond_rendu; rm -f "$d/aaa-anime.gif"
