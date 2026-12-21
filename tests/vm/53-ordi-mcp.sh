# couvre: coquille/src/computer.rs coquille/src/computer_mcp.rs
# plafond: 15
# --- Plugging in the AI (goal, after feature 16): `coquille ordi mcp` = the AT-SPI door offered as an MCP server
# (stdio, revision 2025-11-25). ONE session as an AI runs it: initialize, initialized notification, tools/list,
# ordi_liste on Thunar, ordi_activer « Ouvrir le dossier parent », an unknown tool, ordi_voir (image of Thunar). REAL effect checked (title of
# Thunar), user's mouse still, each answer on ONE line.
o=/tmp/essai-mcp.txt
thunar_images
attendre 'coquille ordi liste thunar 2>/dev/null | grep -q "Ouvrir le dossier parent"' || ko "MCP: Thunar not yet registered with the standard"
p0=$(hyprctl cursorpos)
printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"essai","version":"1"}}}' \
  '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' \
  '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"ordi_liste","arguments":{"portee":"thunar"}}}' \
  '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"ordi_activer","arguments":{"portee":"thunar","nom":"Ouvrir le dossier parent"}}}' \
  '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"ordi_effacer","arguments":{}}}'   '{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"ordi_voir","arguments":{"fenetre":"thunar"}}}' \
  | timeout 10 coquille ordi mcp > $o 2>/tmp/essai-mcp.err
[ "$(wc -l < $o)" -eq 6 ] && vert "MCP: 6 answers for 6 requests (the notification without an answer), one line each" || ko "MCP: $(wc -l < $o) answers ($({ head -c 300 /tmp/essai-mcp.err; } 2>&1 | extrait '' 3))"
grep -q '"id":1,"result":{"protocolVersion":"2025-11-25","capabilities":{"tools"' $o && vert "MCP: initialisation, version 2025-11-25, tools capability" || ko "MCP: initialisation ($({ head -1 $o | cut -c1-200; } 2>&1 | extrait '' 3))"
grep '"id":2,' $o | grep -q '"name":"ordi_liste"' && grep '"id":2,' $o | grep -q '"name":"ordi_activer"' && grep '"id":2,' $o | grep -q '"name":"ordi_taper"' && grep '"id":2,' $o | grep -q '"name":"ordi_voir"' && vert "MCP: four tools listed (list, activate, type, see)" || ko "MCP: tools/list incomplete"
grep '"id":3,' $o | grep -q 'Ouvrir le dossier parent' && grep '"id":3,' $o | grep -q '"isError":false' && vert "MCP: ordi_liste reads Thunar's names" || ko "MCP: ordi_liste ($(extrait_fichier $o '"id":3,' 5))"
grep '"id":4,' $o | grep -q '"isError":false' && attendre 'hyprctl clients | grep -q "title: arch - Thunar"' \
  && vert "MCP: ordi_activer makes Thunar go up a folder (real effect)" || ko "MCP: ordi_activer ($(extrait_fichier $o '"id":4,' 5))"
grep '"id":5,' $o | grep -q '"isError":true' && vert "MCP: unknown tool refused as isError, never executed" || ko "MCP: unknown tool ($(extrait_fichier $o '"id":5,' 5))"
grep '"id":6,' $o | grep -q '"type":"image","data":"iVBORw0KGgo' && grep '"id":6,' $o | grep -q '"isError":false'   && vert "MCP : ordi_voir rend l'image PNG de Thunar" || ko "MCP : ordi_voir ($(extrait_fichier $o '"id":6,' 5))"
[ -z "$(ls /tmp/coquille-ordi-voir-* 2>/dev/null)" ] && vert "MCP: temporary image erased" || ko "MCP: temporary image left in /tmp"
[ "$(hyprctl cursorpos)" = "$p0" ] && vert "MCP: user's mouse still" || ko "MCP: the mouse moved ($p0 ⇒ $({ hyprctl cursorpos; } 2>&1 | extrait '' 3))"
fermer_fenetre thunar; rm -f $o /tmp/essai-mcp.err
exit $rouge
