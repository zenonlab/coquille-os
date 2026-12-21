# couvre: coquille/src/gamemode
# plafond: 10
# --- Route 10: Thunar AND tumblerd leave memory on closing (coquille's game mode, ~31 MB) ---
mkdir -p ~/Images && cp /usr/share/pixmaps/archlinux-logo.png ~/Images/ 2>/dev/null
pgrep -x tumblerd >/dev/null || { thunar_images; attendre 'pgrep -x tumblerd'; }
pgrep -x tumblerd >/dev/null || ko "tumblerd never started: the test would prove nothing"
fermer_fenetre thunar
attendre '! pgrep -x thunar && ! pgrep -x tumblerd' && vert "Thunar and tumblerd leave memory on closing" || ko "Thunar or tumblerd stay in memory"
