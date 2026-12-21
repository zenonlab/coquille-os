# couvre: coquille/src/launcher
# plafond: 10
# --- Route 3: clipboard (Super+V): the second-to-last copied text comes back by ↓ + Enter ---
copier_texte 'essai-presse-papiers-A'; attendre 'cliphist list | head -1 | grep -q essai-presse-papiers-A'
copier_texte 'essai-presse-papiers-B'; attendre 'cliphist list | head -1 | grep -q essai-presse-papiers-B'
journal_repere
ouvrir lanceur presse-papiers
# ↓ only once the list is LOADED (event of the launcher): a key before it = the 1st line chosen (05/12: « B instead of A »).
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-lanceur"' && attendre "$J | grep -q 'launcher: clipboard: [1-9][0-9]* item'" \
  && { wtype -k Down; wtype -k Return; }
attendre '[ "$(wl-paste -n)" = essai-presse-papiers-A ]' && vert "clipboard: ↓ + Enter copies the second-to-last text again" \
  || ko "clipboard: « $({ wl-paste -n; } 2>&1 | extrait '' 3) » instead of essai-presse-papiers-A (list: $(cliphist list 2>&1 | extrait '' 2) journal: $(journal_extrait 'launcher' 2))"
