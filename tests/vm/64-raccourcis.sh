# couvre: coquille/src/bus/hypr_shortcuts.rs coquille/src/settings/shortcuts_piece.rs coquille/src/switches.rs coquille/src/bridge/keyboard.rs coquille/src/launcher hyprland.lua coquille/src/settings/input coquille/src/settings/common.slint
# plafond: 40
# --- Custom shortcuts from Settings > Mouse and keyboard (OS gap 6/21, doc coquille-raccourcis.md).
# OFF by default: no « Modifier » button. On: « Modifier » opens the capture (Hyprland's coquille-saisie submap:
# no shortcut fires); a combination already taken is REFUSED by naming the action; a free one is
# applied at once (real key: the window opens), kept in raccourcis.lua (read again on reload),
# followed by the help (Super+F1). « Default » of the changed line (out of view, reached by name) gives its original
# key back. Off again: original keys given back.
# Keys chosen identical in AZERTY and QWERTY (evdev codes: H 35, F5 63, Super 125: safe list of guard 34).
# DELIVERED state = off, no table: given back at the end.
conf=$HOME/.config/coquille/raccourcis.conf
table=$HOME/.config/coquille/raccourcis.lua
rm -f "$conf" "$table"
super_f5_lie() { hyprctl binds | awk -v RS= '/modmask: 64\n/ && /\tkey: F5\n/' | grep -q .; }
ouvrir reglages souris-clavier
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Raccourcis personnalisés »"' \
  && ! coquille ordi liste coquille-reglages | grep -q "« Modifier : " && vert "shortcuts: off by default, no Modifier button" \
  || ko "shortcuts: off, a Modifier button is shown"
cliquer_nom coquille-reglages "Raccourcis personnalisés"
attendre "grep -qx 'actif = oui' $conf" && attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Modifier : Ouvrir les fichiers »"' \
  && vert "shortcuts: on, Modifier buttons shown" || ko "shortcuts: the switch shows no Modifier button"
journal_repere
cliquer_nom coquille-reglages "Modifier : Ouvrir les fichiers"
attendre "$J | grep -q 'capturing the shortcut « SUPER + E »'" && attendre 'hyprctl submap | grep -qx coquille-saisie' \
  && vert "shortcuts: capture open, desktop shortcuts suspended" || ko "shortcuts: capture not open (submap $({ hyprctl submap; } 2>&1 | extrait '' 3))"
ydotool key 125:1 35:1 35:0 125:0 >/dev/null   # Super+H: already taken (dictation)
attendre "$J | grep -q 'shortcut SUPER + H refused, already taken by « '" \
  && vert "shortcuts: Super+H refused by naming the action ($(sh -c "$J" | grep -o 'already taken by « [^»]*»' | head -1))" \
  || ko "shortcuts: conflict not refused ($(journal_extrait shortcut 1))"
ydotool key 125:1 63:1 63:0 125:0 >/dev/null   # Super+F5 : libre
attendre "$J | grep -q 'shortcut « SUPER + E »: SUPER + E ⇒ SUPER + F5'" && attendre 'hyprctl binds | awk -v RS= "/modmask: 64\n/ && /\tkey: F5\n/" | grep -q .' \
  && attendre 'hyprctl submap | grep -qx default' && grep -q '\["SUPER + E"\] = "SUPER + F5",' "$table" \
  && vert "shortcuts: Super+F5 applied at once, kept, capture closed" \
  || ko "shortcuts: Super+F5 not applied ($(journal_extrait shortcut 1); submap $({ hyprctl submap; } 2>&1 | extrait '' 3))"
hyprctl binds | awk -v RS= '/modmask: 64\n/ && /\tkey: E\n/' | grep -q . && ko "shortcuts: Super+E stays bound" || vert "shortcuts: Super+E freed"
fermer_fenetre thunar
ydotool key 125:1 63:1 63:0 125:0 >/dev/null
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: thunar"' && vert "shortcuts: the real Super+F5 key opens the files" || ko "shortcuts: Super+F5 opens nothing"
fermer_fenetre thunar; revenue "files closed"
ouvrir lanceur aide
attendre 'coquille ordi liste coquille-lanceur 2>/dev/null | grep -q "« Recherche »"' && coquille ordi taper coquille-lanceur Recherche "fichiers" >/dev/null
attendre 'coquille ordi liste coquille-lanceur 2>/dev/null | grep -q "« Super + F5 »"' && vert "shortcuts: the help (Super+F1) shows Super + F5" \
  || ko "shortcuts: the help does not follow ($(coquille ordi liste coquille-lanceur 2>&1 | extrait -o '« Super[^»]*»' 3))"
echap_si coquille-lanceur
hyprctl reload >/dev/null
attendre 'hyprctl binds | awk -v RS= "/modmask: 64\n/ && /\tkey: F5\n/" | grep -q .' && config_hypr_ok \
  && vert "shortcuts: kept on Hyprland reload, config ok" || ko "shortcuts: lost on reload (or config refused)"
# « Default » of the changed line (task of 04/12: the line sits out of view at the bottom of the page). Read BY NAME
# first (a changed line carries it, whatever the scrolling), then activated by name: `coquille ordi activer` scrolls
# the page to bring it into view (core.rs bring_en_view), never a click at coordinates.
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Par défaut : Ouvrir les fichiers »"' \
  && vert "shortcuts: « Default » of the changed line readable by name" \
  || ko "shortcuts: « Par défaut : Ouvrir les fichiers » missing from the AT-SPI reading (seen: $(coquille ordi liste coquille-reglages 2>&1 2>&1 | extrait -o '« \(Par défaut\|Modifier\) : [^»]*»' 5))"
journal_repere
cliquer_nom coquille-reglages "Par défaut : Ouvrir les fichiers"
attendre "$J | grep -q 'shortcut « SUPER + E »: SUPER + F5 ⇒ SUPER + E'" && attendre 'hyprctl binds | awk -v RS= "/modmask: 64\n/ && /\tkey: E\n/" | grep -q .' \
  && ! super_f5_lie && ! grep -q '\["SUPER + E"\]' "$table" \
  && vert "shortcuts: « Default » gave Super+E back, Super+F5 removed, choice forgotten" \
  || ko "shortcuts: « Default » did not give the original key back ($(journal_extrait shortcut 1); table: $(extrait_fichier "$table" '' 3))"
attendre '! coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Par défaut : Ouvrir les fichiers »"' \
  || ko "shortcuts: « Par défaut : Ouvrir les fichiers » still shown after the original key came back"
cliquer_nom coquille-reglages "Raccourcis personnalisés"
attendre "grep -qx 'actif = non' $conf" && attendre 'hyprctl binds | awk -v RS= "/modmask: 64\n/ && /\tkey: E\n/" | grep -q .' \
  && ! super_f5_lie && vert "shortcuts: off, Super+E given back, Super+F5 removed" || ko "shortcuts: off, original keys not given back"
fermer_ouverte coquille-reglages
rm -f "$conf" "$table"
