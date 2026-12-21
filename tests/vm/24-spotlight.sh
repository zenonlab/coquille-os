# couvre: coquille/src/launcher coquille/src/programs.rs paquets.txt
# plafond: 15
# --- Spotlight-like launcher: « 12*3 » + Enter copies 36; a RECENT file (GTK recently-used.xbel registry)
# is found by its name and opens in the default app of its type (`gio open`: image ⇒ Loupe).
xbel=$HOME/.local/share/recently-used.xbel; mkdir -p "$HOME/.local/share" "$HOME/Images"
[ -f "$xbel" ] && cp "$xbel" /tmp/xbel-avant
img="$HOME/Images/devis-ete-essai.png"; grim -g "0,0 16x16" "$img"
cat > "$xbel" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<xbel version="1.0"><bookmark href="file://$img" added="2026-11-29T10:00:00Z" modified="2026-11-29T10:00:00Z"></bookmark></xbel>
EOF
pkill -x loupe; copier_texte empty
ouvrir lanceur applications
chercher_lanceur '12*3' && wtype -k Return
attendre '[ "$(wl-paste)" = 36 ]' && vert "Spotlight: « 12*3 » + Enter copies 36" || ko "Spotlight: clipboard = « $({ wl-paste; } 2>&1 | extrait '' 3) » instead of 36"
ouvrir lanceur applications
chercher_lanceur 'devis ete' && wtype -k Return
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: org.gnome.Loupe"' 50 && vert "Spotlight: recent file found by its name and opened in Loupe" || ko "Spotlight: the recent file does not open"
pkill -x loupe; rm -f "$img"
if [ -f /tmp/xbel-avant ]; then mv /tmp/xbel-avant "$xbel"; else rm -f "$xbel"; fi
