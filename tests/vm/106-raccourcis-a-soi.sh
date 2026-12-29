# couvre: coquille/src/bus/hypr_shortcuts.rs coquille/src/settings/shortcuts_piece.rs coquille/src/launcher/app_shortcut.rs coquille/src/bridge/keyboard.rs hyprland.lua coquille/src/settings/input coquille/src/settings/common.slint
# plafond: 30
# --- Every shortcut works on every keyboard and can be the user's own (doc coquille-raccourcis.md).
# Digits: bound by the PLACE of the key, so Super+2 changes desktop on this AZERTY session too (dead until 27/12/2026).
# The user's own: application found by its name in Settings, its keys typed, the real key opens it, « Retirer » forgets
# it. Backspace while typing = no shortcut at all; « Par défaut » gives the original key back.
# DELIVERED state = switch off, no table: given back at the end.
conf=$HOME/.config/coquille/raccourcis.conf
table=$HOME/.config/coquille/raccourcis.lua
rm -f "$conf" "$table"
# hyprland.lua binds « code:N »; the kernel's code is N - 8, whatever the key types.
touche_1=$((10 - 8)); touche_2=$((11 - 8))
sur_bureau() { attendre "hyprctl activeworkspace | grep -q '^workspace $1 '"; }
sur_bureau 1 || ko "digits: not on desktop 1 at the start ($(hyprctl activeworkspace 2>&1 | extrait '' 3))"
ydotool key 125:1 "$touche_2:1" "$touche_2:0" 125:0 >/dev/null
sur_bureau 2 && vert "digits: Super+2 goes to desktop 2 on this keyboard ($($HOPT input:kb_layout))" \
  || ko "digits: Super+2 does nothing ($(hyprctl activeworkspace 2>&1 | extrait '^workspace' 1))"
ydotool key 125:1 "$touche_1:1" "$touche_1:0" 125:0 >/dev/null
sur_bureau 1 || ko "digits: Super+1 does not come back ($(hyprctl activeworkspace 2>&1 | extrait '^workspace' 1))"

ouvrir reglages souris-clavier
cliquer_nom coquille-reglages "Raccourcis personnalisés"
attendre "grep -qx 'actif = oui' $conf" || ko "own shortcut: the switch is not kept ($(extrait_fichier "$conf" '' 3))"
journal_repere
cliquer_nom coquille-reglages "Ajouter un raccourci qui ouvre une application"; wtype "foot"
cliquer_nom coquille-reglages "Foot"
attendre "$J | grep -q 'capturing the shortcut « app:foot.desktop »'" \
  && vert "own shortcut: application found by its name, its keys asked at once" \
  || ko "own shortcut: no capture ($(journal_extrait settings 3))"
ydotool key 125:1 64:1 64:0 125:0 >/dev/null   # Super+F6: free
attendre "grep -q '\"app:foot.desktop\"\\] = \"SUPER + F6\"' $table" \
  && attendre 'hyprctl submap | grep -qx default' && vert "own shortcut: Super+F6 kept" \
  || ko "own shortcut: not kept ($(journal_extrait shortcut 2); table: $(extrait_fichier "$table" '' 3))"
ydotool key 125:1 64:1 64:0 125:0 >/dev/null
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: foot"' && vert "own shortcut: the real Super+F6 key opens the application" \
  || ko "own shortcut: Super+F6 opens nothing ($(journal_extrait launcher 2))"
fermer_fenetre foot; revenue "application closed"
hyprctl reload >/dev/null
attendre 'hyprctl binds | awk -v RS= "/modmask: 64\n/ && /\tkey: F6\n/" | grep -q .' && config_hypr_ok \
  && vert "own shortcut: kept on Hyprland reload, config ok" || ko "own shortcut: lost on reload (or config refused)"

journal_repere
cliquer_nom coquille-reglages "Modifier : Ouvrir les fichiers"
attendre 'hyprctl submap | grep -qx coquille-saisie' || ko "no shortcut: capture not open ($(journal_extrait shortcut 2))"
ydotool key 14:1 14:0 >/dev/null   # Backspace alone
attendre "$J | grep -q 'shortcut « SUPER + E »: SUPER + E ⇒ none'" \
  && attendre '! hyprctl binds | awk -v RS= "/modmask: 64\n/ && /\tkey: E\n/" | grep -q .' \
  && vert "no shortcut: Backspace takes Super+E away" || ko "no shortcut: Super+E still bound ($(journal_extrait shortcut 2))"
cliquer_nom coquille-reglages "Par défaut : Ouvrir les fichiers"
attendre 'hyprctl binds | awk -v RS= "/modmask: 64\n/ && /\tkey: E\n/" | grep -q .' \
  && vert "no shortcut: « Default » gives Super+E back" || ko "no shortcut: Super+E not given back ($(journal_extrait shortcut 2))"

cliquer_nom coquille-reglages "Retirer : Ouvrir Foot"
attendre "! grep -q 'app:foot' $table" && attendre '! hyprctl binds | awk -v RS= "/modmask: 64\n/ && /\tkey: F6\n/" | grep -q .' \
  && vert "own shortcut: removed, its key freed" || ko "own shortcut: still there ($(extrait_fichier "$table" '' 3))"
cliquer_nom coquille-reglages "Raccourcis personnalisés"
attendre "grep -qx 'actif = non' $conf" || ko "own shortcut: the switch stays on ($(extrait_fichier "$conf" '' 3))"
fermer_ouverte coquille-reglages
rm -f "$conf" "$table"
exit $rouge
