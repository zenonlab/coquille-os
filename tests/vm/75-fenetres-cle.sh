# couvre: coquille/src/settings/input.rs coquille/src/settings/window_look.rs coquille/src/settings/keys.rs coquille/src/bus/hypr.rs coquille/src/settings_hypr.rs
# plafond: 30
# --- Focus under the mouse, scroll speed, window corners, gaps and border BY THEIR KEY (code of 07/12, doc
# coquille-apparence-fenetres.md): each one set by `coquille reglage`, then read back by getoption AFTER
# `hyprctl reload` (the kept line survives a reload: doc coquille-reglages-persistants.md). Delivered values
# (hyprland.lua: focus by click, 1.0, 8, 6, 14, 1) put back by the same door and read back the same way.
# CSS gaps come out of $HOPT without their spaces (« 7 7 7 7 » ⇒ 7777).
lus() { for o in input:follow_mouse input:scroll_factor decoration:rounding general:gaps_in general:gaps_out general:border_size; do
  printf '%s=%s ' "$o" "$($HOPT "$o")"; done; }
regler_cle focus-follows-mouse on; regler_cle scroll-speed 1.5; regler_cle window-corners 3; regler_cle window-gaps 7; regler_cle screen-edge-gaps 9; regler_cle window-border 2
hyprctl reload > /dev/null
attendre '[ "$($HOPT input:follow_mouse)" = 1 ] && [ "$($HOPT input:scroll_factor)" = 1.500000 ] && [ "$($HOPT decoration:rounding)" = 3 ] && [ "$($HOPT general:gaps_in)" = 7777 ] && [ "$($HOPT general:gaps_out)" = 9999 ] && [ "$($HOPT general:border_size)" = 2 ]' \
  && vert "keys: focus follows the mouse, scroll 1.5, corners 3, gaps 7/9, border 2 kept through hyprctl reload" || ko "keys: values after reload ($({ lus; } 2>&1 | extrait '' 3))"
regler_cle focus-follows-mouse off; regler_cle scroll-speed 1.0; regler_cle window-corners 8; regler_cle window-gaps 6; regler_cle screen-edge-gaps 14; regler_cle window-border 1
hyprctl reload > /dev/null
attendre '[ "$($HOPT input:follow_mouse)" = 2 ] && [ "$($HOPT input:scroll_factor)" = 1.000000 ] && [ "$($HOPT decoration:rounding)" = 8 ] && [ "$($HOPT general:gaps_in)" = 6666 ] && [ "$($HOPT general:gaps_out)" = 14141414 ] && [ "$($HOPT general:border_size)" = 1 ]' \
  && vert "keys: delivered values put back by the same door (kept through reload)" || ko "keys: delivered values not back ($({ lus; } 2>&1 | extrait '' 3))"
