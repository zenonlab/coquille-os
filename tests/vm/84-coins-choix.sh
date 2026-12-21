# couvre: coquille/src/corners coquille/src/hot_corners.rs coquille/src/settings/hot_corners_piece.rs coquille/src/settings/display coquille/src/settings/keys.rs coquille/src/settings/keys_piece.rs coquille/src/settings/common.slint
# plafond: 25
# --- Gesture of EACH hot corner chosen in Settings > Wallpaper (OS gap, 08/12/2026, doc coquille-coins.md). VM:
# Virtual-1 (left) and Virtual-2 (right) = 5 outer corners (route 25); the top-left corner of Virtual-1 is the ONLY
# outer top-left one, so « Rien » there leaves 4 surfaces: the corner set to Nothing has NO surface (0 cost).
# Set by NAME in the window (‹ from « Vue des fenêtres » = « Rien », the list goes around), put back by the KEY door
# (`coquille reglage hot-corner-top-left windows`), delivered file given back.
c='namespace: coquille-coin,'
f="$HOME/.config/coquille/hot-corners.conf"; sauve=/tmp/essai-coins.conf
rm -f "$sauve"; [ -f "$f" ] && cp "$f" "$sauve"
n0=$(hyprctl layers | grep -c "$c")
[ "$n0" = 5 ] || ko "corners: $n0 corner surfaces at the start instead of 5 (route 25's layout)"
journal_repere
ouvrir reglages fond
attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -q 'Coin supérieur gauche: Vue des fenêtres'" 50 \
  || ko "corners: « Coin supérieur gauche: Vue des fenêtres » not readable in Settings > Fond ($(coquille ordi liste coquille-reglages 2>&1 2>&1 | extrait -i coin 5))"
cliquer_nom coquille-reglages "Geste précédent du coin supérieur gauche" || true
attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -q 'Coin supérieur gauche: Rien'" 50 \
  || ko "corners: the top-left Choice does not show « Rien » ($(journal_extrait 'hot corner' 1))"
attendre "[ \"\$(hyprctl layers | grep -c '$c')\" = 4 ]" 50 \
  && vert "corners: top-left set to Rien by name ⇒ its surface is gone (4 left)" \
  || ko "corners: $(hyprctl layers | grep -c "$c") corner surfaces after « Rien » (journal: $(journal_extrait 'corners' 1))"
[ "$(coquille reglage lire hot-corner-top-left)" = nothing ] || ko "corners: key hot-corner-top-left reads $({ coquille reglage lire hot-corner-top-left 2>&1; } 2>&1 | extrait '' 3)"
# Back by the key door: the surface comes back, the window follows.
[ "$(coquille reglage hot-corner-top-left windows)" = windows ] || ko "corners: key hot-corner-top-left windows refused"
attendre "[ \"\$(hyprctl layers | grep -c '$c')\" = 5 ]" 50 \
  && vert "corners: top-left back to its gesture by key ⇒ 5 corner surfaces" \
  || ko "corners: $(hyprctl layers | grep -c "$c") corner surfaces after the key put windows back"
fermer_ouverte coquille-reglages
if [ -f "$sauve" ]; then mv -f "$sauve" "$f"; else rm -f "$f"; fi
ouvrir coins reread
exit $rouge
