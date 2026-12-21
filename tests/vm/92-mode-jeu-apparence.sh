# couvre: coquille/src/gamemode coquille/src/bus/hypr.rs coquille/src/settings_hypr.rs coquille/src/settings/window_look.rs
# plafond: 25
# --- Game mode end puts back the KEPT look (code of 07/12, doc coquille-apparence-fenetres.md): gaps and border chosen
# through Settings' key door (`window-gaps`, `screen-edge-gaps`, `window-border`, kept line `apparence`), a window
# put in full screen (game mode: gaps 0) then back ⇒ getoption gives the CHOSEN values back, never the fixed 6/14/1
# of hyprland.lua (the bug: the end of game mode erased the user's choice). Delivered values (6, 14, 1) put back.
# CSS gaps come out of $HOPT without their spaces (« 7 7 7 7 » ⇒ 7777).
lus() { for o in general:gaps_in general:gaps_out general:border_size animations:enabled; do printf '%s=%s ' "$o" "$($HOPT "$o")"; done; }
regler_cle window-gaps 3; regler_cle screen-edge-gaps 20; regler_cle window-border 2
attendre '[ "$($HOPT general:gaps_in)" = 3333 ] && [ "$($HOPT general:gaps_out)" = 20202020 ] && [ "$($HOPT general:border_size)" = 2 ]' \
  || ko "game mode look: chosen values not applied ($({ lus; } 2>&1 | extrait '' 3))"
hyprctl dispatch 'hl.dsp.exec_cmd("foot")' >/dev/null
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: foot"' || ko "game mode look: no foot window"
hyprctl dispatch 'hl.dsp.window.fullscreen()' >/dev/null
attendre '[ "$($HOPT animations:enabled)" = false ] && [ "$($HOPT general:border_size)" = 0 ]' \
  && vert "game mode look: full screen ⇒ game mode on (border 0, animations off)" || ko "game mode look: game mode not on ($({ lus; } 2>&1 | extrait '' 3))"
hyprctl dispatch 'hl.dsp.window.fullscreen()' >/dev/null
attendre '[ "$($HOPT animations:enabled)" = true ] && [ "$($HOPT general:gaps_in)" = 3333 ] && [ "$($HOPT general:gaps_out)" = 20202020 ] && [ "$($HOPT general:border_size)" = 2 ]' \
  && vert "game mode look: full screen left ⇒ the CHOSEN gaps 3/20 and border 2 back" || ko "game mode look: kept look not put back ($({ lus; } 2>&1 | extrait '' 3))"
fermer_fenetre foot
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: foot"' || ko "game mode look: foot window not closed"
# Delivered values (hyprland.lua), by the same door.
regler_cle window-gaps 6; regler_cle screen-edge-gaps 14; regler_cle window-border 1
attendre '[ "$($HOPT general:gaps_in)" = 6666 ] && [ "$($HOPT general:gaps_out)" = 14141414 ] && [ "$($HOPT general:border_size)" = 1 ]' \
  && vert "game mode look: delivered values 6/14/1 put back" || ko "game mode look: delivered values not back ($({ lus; } 2>&1 | extrait '' 3))"
exit $rouge
