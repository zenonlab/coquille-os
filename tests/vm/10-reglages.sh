# couvre: coquille/src/settings hyprland.lua
# plafond: 10
# --- Route 8: Settings (Super+I): floating normal window, centred, each section opens without error ---
for s in son bluetooth wifi ecrans fond; do ouvrir reglages "$s"; done
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-reglages"'
# One paragraph per window in hyprctl clients; « floating » is BEFORE « class » there (grep -A missed, 28/11).
info=$(hyprctl clients | awk -v RS= '/class: coquille-reglages/')
printf '%s' "$info" | grep -q 'floating: 1' && vert "settings: floating window (class coquille-reglages)" || ko "settings: window missing or not floating"
fermer_fenetre coquille-reglages
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-reglages"' && [ "$(systemctl --user is-active coquille.service)" = active ] \
  && vert "settings: closed by the compositor, the coquille lives" || ko "settings: closing failed"
