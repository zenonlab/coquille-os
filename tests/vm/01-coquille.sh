# couvre: tout coquille/src/bar coquille/src/dock coquille/src/notifications
# plafond: 10
# --- Coquille: service, package, D-Bus, surfaces, and it REPLACES the whole old desktop ---
[ "$(systemctl --user is-active coquille.service)" = active ] && pgrep -x coquille >/dev/null && vert "coquille tourne (service actif)" || ko "coquille.service inactif"
pacman -Q coquille >/dev/null 2>&1 && vert "coquille installed by pacman ($(pacman -Q coquille))" || ko "coquille package missing"
pieces=$(busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Pieces 2>&1)
case "$pieces" in 'as 14 "barre" "dock" "lanceur" "notifications" "osd" "reglages" "mode-jeu" "disques" "capture" "tableau" "dictee" "coins" "apercu" "motdepasse"') vert "D-Bus service: $pieces" ;; *) ko "coquille's D-Bus: $pieces" ;; esac
# ⚠️ ANCHORED patterns (-x, or ^): this script arrives by SSH as the text of a `bash -c`, a free pattern would find ITSELF.
anciens=""
for p in waybar wofi mako swayosd-server nm-applet pavucontrol blueman-applet blueman-manager udiskie; do
  pgrep -x "$p" >/dev/null && anciens="$anciens $p"; done
pgrep -f '^[^ ]*sh [^ ]*/[m]ode-jeu[.]sh' >/dev/null && anciens="$anciens mode-jeu.sh"
pgrep -f "^[n]wg-dock-hyprland" >/dev/null && anciens="$anciens nwg-dock-hyprland"   # name > 15 characters: -x does not see it
[ -z "$anciens" ] && vert "no replaced programme running" || ko "replaced by the coquille but alive:$anciens"
proprio=$(busctl --user call org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications GetServerInformation 2>&1)
case "$proprio" in 'ssss "coquille"'*) vert "notification server = coquille" ;; *) ko "notification server: $proprio" ;; esac
couche coquille-barre && couche coquille-dock && vert "coquille-barre and coquille-dock surfaces placed" || ko "bar or dock missing from hyprctl layers"
grep -q /dev/dri /proc/$(pgrep -x coquille)/maps 2>/dev/null || ls -l /proc/$(pgrep -x coquille)/fd 2>/dev/null | grep -q /dev/dri \
  && ko "the coquille opens /dev/dri (graphics memory)" || vert "coquille: no /dev/dri access"
