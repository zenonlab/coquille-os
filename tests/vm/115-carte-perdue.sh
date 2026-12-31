# couvre: coquille/hyprland-gpu-survival.cpp coquille/hyprland-gpu-survival.sh coquille/reprise.sh coquille/hyprland-lancer.sh hyprland.lua
# plafond: 30
# --- THE GRAPHICS CARD RESTARTS (31/12/2026, real PC): Hyprland used to stop on purpose and take every window with it.
# Expected: the same Hyprland, the same picture, three times in a row, the terminal still answering the keyboard.
# The plugin's `lose` command destroys the drawing context for real: nothing on the card survives it, as after a restart.
# NOT proven here (no graphics card in this VM): windows drawn by the card, and the kernel's own warning.
_etat=$(hyprctl gpu-survival 2>&1)
case "$_etat" in recoveries*) ;; *) ko "card lost: plugin not loaded by the session ($({ echo "$_etat"; ls -l /usr/lib/coquille/hyprland-gpu-survival.so; journalctl -b -t Hyprland --no-pager -o cat; } 2>&1 | extrait '' 6))" ;; esac
_hp=$(hyprland_compositeur); _touche=/tmp/carte-touche; rm -f "$_touche"
hyprctl dispatch 'hl.dsp.exec_cmd("foot")' >/dev/null
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: foot"' || ko "card lost: no terminal opened ($(hyprctl clients 2>&1 | extrait 'class:' 3))"
wtype "seq 1 30" -k Return
# Screen 1 without the clock: below the bar (wallpaper, terminal, dock), and the left end of the bar.
printf 'timeout 3 grim -t ppm -g "0,40 1280x760" - | sha256sum; timeout 3 grim -t ppm -g "0,0 200x32" - | sha256sum\n' > "$_touche.sh"
image_vue() { sh "$_touche.sh"; }
attendre "[ \"\$(sh $_touche.sh)\" = \"\$(sh $_touche.sh)\" ]" || ko "card lost: the screen never stays still before the loss ($(hyprctl clients 2>&1 | extrait 'class:' 4))"
_avant=$(image_vue); _tours=0
for _i in 1 2 3; do
  _vues=$(hyprctl gpu-survival | cut -d' ' -f2)
  hyprctl gpu-survival lose >/dev/null
  attendre "[ \"\$(hyprctl gpu-survival | cut -d' ' -f2)\" = $((_vues + 1)) ]" || { ko "card lost: loss $_i never recovered ($(journalctl -b --no-pager -o cat 2>&1 | extrait 'gpu-survival:' 4))"; break; }
  [ "$(image_vue)" = "$_avant" ] || { ko "card lost: another picture after loss $_i ($(journalctl -b --no-pager -o cat 2>&1 | extrait 'gpu-survival:' 4))"; break; }
  _tours=$_i
done
[ "$_tours" -eq 3 ] && vert "card lost: the same picture after three losses ($(hyprctl gpu-survival 2>&1 | extrait '' 1))"
[ "$(hyprland_compositeur)" = "$_hp" ] && vert "card lost: the same Hyprland all along" || ko "card lost: Hyprland was replaced ($(extrait_fichier /tmp/hypr.log '' 3))"
wtype "touch $_touche" -k Return
attendre "[ -e $_touche ]" && vert "card lost: the terminal still answers the keyboard" || ko "card lost: the terminal no longer answers ($(hyprctl activewindow 2>&1 | extrait 'class:' 1))"
fermer_fenetre foot; rm -f "$_touche" "$_touche.sh"
