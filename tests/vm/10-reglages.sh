# couvre: coquille/src/settings hyprland.lua
# plafond: 10
# --- Route 8: Settings (Super+I): floating normal window, centred, each section opens without error ---
for s in son bluetooth wifi ecrans fond; do ouvrir reglages "$s"; done
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-reglages"'
# One paragraph per window in hyprctl clients; « floating » is BEFORE « class » there (grep -A missed, 28/11).
info=$(hyprctl clients | awk -v RS= '/class: coquille-reglages/')
printf '%s' "$info" | grep -q 'floating: 1' && vert "settings: floating window (class coquille-reglages)" || ko "settings: window missing or not floating"
# The status line belongs to its section (23/12/2026: « Ethernet unavailable » stayed under every one). NetworkManager is
# stopped in this VM: Wi-Fi says it, Sound no longer does (read in a list that answered, never an empty one).
ouvrir reglages wifi
attendre "coquille ordi liste coquille-reglages | grep -q 'Ethernet indisponible'" && vert "settings: Wi-Fi says why Ethernet is missing" \
  || ko "settings: no reason shown ($(coquille ordi liste coquille-reglages 2>&1 | extrait -i 'ethernet' 3))"
ouvrir reglages son
attendre "coquille ordi liste coquille-reglages > /tmp/r10 && [ -s /tmp/r10 ] && ! grep -q 'Ethernet indisponible' /tmp/r10" \
  && vert "settings: the message leaves with its section" || ko "settings: the message stayed ($(extrait_fichier /tmp/r10 -i 'ethernet' 3))"
rm -f /tmp/r10
fermer_ouverte coquille-reglages
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-reglages"' && [ "$(systemctl --user is-active coquille.service)" = active ] \
  && vert "settings: closed by the compositor, the coquille lives" || ko "settings: closing failed"
