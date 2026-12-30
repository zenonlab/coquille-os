# couvre: coquille/src/settings coquille/src/settings_hypr.rs hyprland.lua coquille/theme/components.slint
# plafond: 15
# --- Settings > Mouse and keyboard. A switch flipped BY ITS NAME (AT-SPI, like an AI) MUST change Hyprland
# AT ONCE (getoption) AND be kept in ~/.config/coquille/hyprland.lua (reglages_hypr door), which hyprland.lua
# reads again at startup: `Hyprland --verify-config` with the written file = « config ok ». Then put back as before.
f="$HOME/.config/coquille/hyprland.lua"
lit() { $HOPT "$1"; }
sed -i '/^-- coquille:saisie$/,+1d' "$f" 2>/dev/null   # a PC where nothing was ever chosen on this page
avant=$(lit input:touchpad:natural_scroll)
ouvrir reglages souris-clavier
cliquer_nom coquille "Défilement naturel du pavé tactile" || true
attendre "[ \"\$(\$HOPT input:touchpad:natural_scroll)\" != \"$avant\" ]" \
  && vert "mouse and keyboard: switch flipped by its name, Hyprland changed at once ($avant ⇒ $(lit input:touchpad:natural_scroll))" \
  || ko "mouse and keyboard: Hyprland unchanged ($({ lit input:touchpad:natural_scroll; } 2>&1 | extrait '' 3))"
[ "$(lit input:touchpad:natural_scroll)" = true ] && voulu=true || voulu=false
grep -q "^-- coquille:saisie$" "$f" 2>/dev/null && grep -q "touchpad = { natural_scroll = $voulu" "$f" \
  && vert "mouse and keyboard: setting kept in $f" || ko "mouse and keyboard: nothing kept ($(cat "$f" 2>&1 | extrait '' 1))"
# ONLY what was flipped is kept (30/12: the page's other values, kept with it, hid a corrected default of hyprland.lua).
ligne=$(grep -A1 '^-- coquille:saisie$' "$f" 2>/dev/null | tail -1)
case "$ligne" in
  *follow_mouse*|*sensitivity*|*repeat_rate*|'') ko "mouse and keyboard: more than the flipped switch is kept ($ligne)" ;;
  *) vert "mouse and keyboard: only the flipped switch is kept" ;;
esac
config_hypr_ok \
  && vert "mouse and keyboard: the desktop config reads the kept file again without error" \
  || ko "mouse and keyboard: desktop config in error with the kept file ($({ Hyprland --verify-config -c "$HOME/.config/hypr/hyprland.lua" 2>&1 | tail -2 | tr '\n' ' ' | cut -c1-200; } 2>&1 | extrait '' 3))"
cliquer_nom coquille "Défilement naturel du pavé tactile" || true
attendre "[ \"\$(\$HOPT input:touchpad:natural_scroll)\" = \"$avant\" ]" \
  && vert "mouse and keyboard: put back as before ($avant)" || ko "mouse and keyboard: not put back ($({ lit input:touchpad:natural_scroll; } 2>&1 | extrait '' 3))"
fermer_ouverte coquille-reglages
