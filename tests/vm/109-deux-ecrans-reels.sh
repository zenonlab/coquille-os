# couvre: coquille/pc.lua hyprland.lua coquille/src/bar coquille/src/launcher coquille/src/notifications
# plafond: 30
# --- TWO SCREENS PLACED LIKE ON THE REAL PC (30/12/2026): the main one, 2560x1440, at 0x0, a smaller one on its LEFT, hence
# at NEGATIVE coordinates, both said by /etc/coquille/ecrans. The bench only ever had the second screen on the right: on the
# real PC the mouse left by the wrong side. Both virtual screens carry the SAME identity, like two screens of one model.
poses='hyprctl monitors | grep -oE "[0-9]+x[0-9]+@[0-9.]+ at -?[0-9]+x-?[0-9]+" | sed "s/@[0-9.]*//" | LC_ALL=C sort | tr "\n" ";"'
for e in /sys/class/drm/card*-*/edid; do id=$(od -An -tx1 -j8 -N8 "$e" | tr -d ' \n'); [ -n "$id" ] && break; done
printf '%s 2560x1440@74 0x0\n%s 1920x1080@74 -1920x0\n' "$id" "$id" | sudo -n tee /etc/coquille/ecrans >/dev/null
hyprctl reload >/dev/null
attendre "[ \"\$($poses)\" = '1920x1080 at -1920x0;2560x1440 at 0x0;' ]" && vert "two screens of one model: each has its own place, the small one on the left" \
  || ko "screens: $(sh -c "$poses" 2>&1 | extrait '' 1)"
barres='hyprctl layers | grep "namespace: coquille-barre," | grep -oE "xywh: -?[0-9]+ 0 [0-9]+" | LC_ALL=C sort | tr "\n" ";"'
attendre "[ \"\$($barres)\" = 'xywh: -1920 0 1920;xywh: 0 0 2560;' ]" && vert "each screen has its bar, over its whole width" || ko "bars: $(sh -c "$barres" 2>&1 | extrait '' 1)"

# pousser <x step>: the real pointer pushed 12 times the same way.
pousser() { for _k in 1 2 3 4 5 6 7 8 9 10 11 12; do ydotool mousemove -x "$1" -y 0 >/dev/null; done; }
pointer 1200 500; pousser 900
attendre '[ "$(hyprctl cursorpos)" = "2559, 500" ]' && vert "mouse: stopped by the right edge, no screen there" || ko "mouse pushed right: $(hyprctl cursorpos 2>&1 | extrait '' 1)"
pousser -900
attendre '[ "$(hyprctl cursorpos)" = "-1920, 500" ]' && vert "mouse: goes out by the left, onto the left screen" || ko "mouse pushed left: $(hyprctl cursorpos 2>&1 | extrait '' 1)"

# sur <class> <first x> <last x>: the command that says the window stands WHOLE between the two.
sur() { printf '%s' "hyprctl clients | awk -v RS= -v g=$2 -v d=$3 '/class: $1\n/ { for (i = 1; i < NF; i++) { if (\$i == \"at:\") split(\$(i+1), a, \",\"); if (\$i == \"size:\") split(\$(i+1), s, \",\") } if (a[1] >= g && a[1] + s[1] <= d) v = 1 } END { exit !v }'"; }
pointer -900 500
for p in "lanceur applications coquille-lanceur" "lanceur alimentation coquille-lanceur" "notifications historique coquille-historique" "reglages ecrans coquille-reglages"; do
  # shellcheck disable=SC2086
  set -- $p; la=$(sur "$3" -1920 0); ouvrir "$1" "$2"
  attendre "$la" && vert "$1 $2: opens whole on the left screen, where the mouse is" || ko "$1 $2: not on the left screen ($(fenetre "$3" 2>&1 | extrait -E 'at:|size:|monitor:' 3))"
  if [ "$1" = reglages ]; then fermer_ouverte "$3"; continue; fi
  attendre "hyprctl activewindow | grep -qi '^[[:space:]]*class: $3'" && echap_si "$3" || ko "$1 $2: never got the keyboard"
  attendre "! hyprctl clients | grep -qi '^[[:space:]]*class: $3'" || ko "$1 $2: still open after Escape"
done

# A window sent from one screen to the other by the keyboard: Super + Shift + arrow, by the side of the arrow.
gauche=$(sur foot -1920 0); droite=$(sur foot 0 2560)
arreter foot; hyprctl dispatch 'hl.dsp.exec_cmd("foot")' >/dev/null
attendre "$gauche" && attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: foot"' || ko "terminal: not opened on the left screen"
ydotool key 125:1 42:1 106:1 106:0 42:0 125:0
attendre "$droite" && vert "Super+Shift+right: the window goes to the right screen" || ko "Super+Shift+right: $(fenetre foot 2>&1 | extrait -E 'at:|size:' 2)"
ydotool key 125:1 42:1 105:1 105:0 42:0 125:0
attendre "$gauche" && vert "Super+Shift+left: the window goes to the left screen" || ko "Super+Shift+left: $(fenetre foot 2>&1 | extrait -E 'at:|size:' 2)"
arreter foot
sudo -n rm -f /etc/coquille/ecrans; hyprctl reload >/dev/null
attendre "[ \"\$($poses)\" = '1280x800 at 0x0;1920x1080 at 1280x0;' ]" || ko "screens not given back: $(sh -c "$poses" 2>&1 | extrait '' 1)"
exit $rouge
