# couvre: coquille/src/dock coquille/src/apps.rs
# plafond: 10
# --- Route 9: dock by keyboard, ADAPTIVE click: 1st Enter on Thunar opens it, 2nd shows it (no 2nd window) ---
pkill -x thunar; systemctl --user stop tumblerd.service
for essai in 1 2; do
  ouvrir dock ''; sleep 0.3; wtype -k Home; wtype -k Return
  attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: thunar"'
done
nt=$(hyprctl clients | grep -ci '^[[:space:]]*class: thunar')
[ "$nt" = 1 ] && vert "dock: Thunar opened then shown (1 window)" || ko "dock: $nt Thunar windows (expected 1)"
fermer_fenetre thunar
