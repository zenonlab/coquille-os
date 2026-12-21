# couvre: coquille/src/settings/keys.rs coquille/src/settings/keys_piece.rs coquille/src/computer.rs coquille/src/computer_mcp.rs coquille/src/settings/access_piece.rs coquille/src/dnd_schedule.rs
# plafond: 45
# --- Every setting driven by a COMMAND (08/12/2026, doc coquille-reglages-par-cle.md): Settings window CLOSED the whole
# time. `coquille reglage <key> <value>` plays the click's own action and the SYSTEM follows (Hyprland's magnifier read
# by getoption, GSettings text scale, the do-not-disturb hours file); `coquille reglage` without argument lists every
# key WITH its value; `coquille reglage <key>` and the MCP tool `ordi_reglage` read it back and set it. Delivered state
# put back: magnifier 1, text scale reset, hours file as it was.
G=org.gnome.desktop.interface; f="$HOME/.config/coquille/ne-pas-deranger-heures.conf"; sauve=/tmp/essai-reglage-heures.conf
fermer_fenetre coquille-reglages
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-reglages"' || ko "command: Settings window still open at the start"
rm -f "$sauve"; [ -f "$f" ] && mv -f "$f" "$sauve"
# --- Magnifier (Hyprland cursor:zoom_factor, the screen itself): 2 by the command, read back by the command.
[ "$(coquille reglage magnifier 2)" = 2 ] && attendre '[ "$($HOPT cursor:zoom_factor)" = 2.000000 ]' \
  && vert "command: magnifier 2 by coquille reglage (Hyprland zooms)" || ko "command: magnifier ($({ $HOPT cursor:zoom_factor; } 2>&1 | extrait '' 3))"
[ "$(coquille reglage magnifier)" = 2 ] && vert "command: coquille reglage <key> reads the magnifier back" || ko "command: read magnifier ($({ coquille reglage magnifier 2>&1; } 2>&1 | extrait '' 3))"
sans_fenetre magnifier
# --- Text scale (GSettings) and do-not-disturb start (hours file, default 22:00 with no file): stepped settings by key.
[ "$(coquille reglage text-size 1.25)" = 1.25 ] && attendre "[ \"\$(gsettings get $G text-scaling-factor)\" = 1.25 ]" \
  && vert "command: text-size 1.25 by coquille reglage (GSettings follows)" || ko "command: text-size ($({ gsettings get $G text-scaling-factor; } 2>&1 | extrait '' 3))"
[ "$(coquille reglage do-not-disturb-start 21:00)" = 21:00 ] && grep -qx 'debut = 21:00' "$f" \
  && vert "command: do-not-disturb-start 21:00 written in the hours file" || ko "command: do-not-disturb-start ($(extrait_fichier "$f" '' 5))"
coquille reglage do-not-disturb-start 21:15 2>/tmp/essai-reglage.err; c=$?
[ "$c" = 1 ] && grep -q 'moves by 30 minutes' /tmp/essai-reglage.err && vert "command: an hour off the 30-minute steps refused by name" || ko "command: off-step hour code $c ($(extrait_fichier /tmp/essai-reglage.err '' 3))"
sans_fenetre steps
# --- No argument: every key WITH its value (each section entered once, the window never shown).
l=$(coquille reglage)
echo "$l" | grep -q '^magnifier 2 ' && echo "$l" | grep -q '^text-size 1.25 ' && echo "$l" | grep -q '^do-not-disturb-start 21:00 ' \
  && echo "$l" | grep -q '^tor o[nf]' && vert "command: coquille reglage lists every key with its value" || ko "command: list ($(echo "$l" 2>&1 | extrait -E '^(magnifier|text-size|do-not-disturb-start|tor) ' 5))"
sans_fenetre list
# --- MCP ordi_reglage: list, read, set (the magnifier put back to 1 through it).
mcp_un ordi_reglage '{}' | grep -q 'text-size 1.25 ' && vert "MCP: ordi_reglage without key lists the values" || ko "MCP: ordi_reglage list ($({ mcp_un ordi_reglage '{}' | cut -c1-160; } 2>&1 | extrait '' 3))"
mcp_un ordi_reglage '{"cle":"magnifier"}' | grep -q '"text":"2' && vert "MCP: ordi_reglage reads the magnifier" || ko "MCP: ordi_reglage read"
mcp_un ordi_reglage '{"cle":"magnifier","valeur":"1"}' | grep -q '"isError":false' && attendre '[ "$($HOPT cursor:zoom_factor)" = 1.000000 ]' \
  && vert "MCP: ordi_reglage sets the magnifier back to 1 (Hyprland follows)" || ko "MCP: ordi_reglage set ($({ $HOPT cursor:zoom_factor; } 2>&1 | extrait '' 3))"
mcp_un ordi_reglage '{"valeur":"on"}' | grep -q '"isError":true' && vert "MCP: a value without key refused as isError" || ko "MCP: value without key"
sans_fenetre mcp
# Delivered state: text scale reset, hours file as it was (none = default hours), magnifier 1 (above).
[ "$(coquille reglage text-size 1)" = 1 ] || ko "command: text-size 1 not put back"
gsettings reset $G text-scaling-factor
if [ -f "$sauve" ]; then mv -f "$sauve" "$f"; else rm -f "$f"; fi
rm -f /tmp/essai-reglage.err
exit $rouge
