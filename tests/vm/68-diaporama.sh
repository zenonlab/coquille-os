# couvre: coquille/src/settings/background.rs coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs coquille/src/settings/background_piece.rs coquille/src/switches.rs coquille/src/main.rs coquille/coquille-diaporama.timer coquille/coquille-diaporama.service fond.sh coquille/src/settings/display coquille/src/settings/common.slint
# plafond: 30
# --- Wallpaper slideshow (OS gap 11/21, doc coquille-diaporama.md), like a user, BY NAME. Off by
# default: timer inactive, 0 processes. « Diaporama » ⇒ user systemd timer ENABLED (survives restart)
# at the chosen interval; « Intervalle plus court » ⇒ drop-in file rewritten and read again by systemd. Firing of the
# timer (the service it starts) ⇒ NEXT image kept and placed by swaybg, which survives the end of the service;
# no slideshow process stays. Off again ⇒ timer stopped, service without effect. Delivered state put back.
d=$HOME/Images/fonds; retenu=$HOME/.config/hypr/fond.png; M=coquille-diaporama.timer; S=coquille-diaporama.service
X=$HOME/.config/systemd/user/$M.d/intervalle.conf; I=$HOME/.config/coquille/diaporama.conf
fond_garde
menage() {
  systemctl --user disable --now $M >/dev/null 2>&1; rm -f "$X" "$I"; systemctl --user daemon-reload
  rm -f "$d"/aaa-diapo-*.png
  # DELIVERED state (fond_rendu helper); the previous wallpaper placed again, or none: swaybg that showed the trial image stopped.
  fond_rendu; if [ -n "$_fond_avant" ]; then sh "$HOME/.config/hypr/fond.sh" >/dev/null 2>&1; else pkill -x swaybg; fi
}
menage
mkdir -p "$d"; for n in 1 2; do cp /usr/share/pixmaps/archlinux-logo.png "$d/aaa-diapo-$n.png"; done
[ "$(systemctl --user is-enabled $M 2>&1)" = disabled ] && ! systemctl --user is-active -q $M \
  && vert "slideshow: off by default (timer disabled, inactive)" || ko "slideshow: timer active by default ($({ systemctl --user is-enabled $M 2>&1; } 2>&1 | extrait '' 3))"
pkill -USR1 hyprlock
fermer_fenetre coquille-reglages
ouvrir reglages fond
cliquer_nom coquille-reglages "Diaporama"
attendre "systemctl --user is-active -q $M" 50 && [ "$(systemctl --user is-enabled $M)" = enabled ] && grep -q '^OnUnitActiveSec=30min' "$X" \
  && vert "slideshow: on, systemd timer active every 30 min (survives restart)" \
  || ko "slideshow: timer not enabled ($({ systemctl --user is-enabled $M 2>&1; } 2>&1 | extrait '' 3) $({ systemctl --user is-active $M 2>&1; } 2>&1 | extrait '' 3); $(cat "$X" 2>&1 | extrait '' 10))"
cliquer_nom coquille-reglages "Intervalle plus court"
attendre "grep -q '^OnUnitActiveSec=10min' '$X'" || ko "slideshow: 10 min not written ($(cat "$X" 2>&1 | extrait '' 10))"
cliquer_nom coquille-reglages "Intervalle plus court"
attendre "grep -q '^OnUnitActiveSec=1min' '$X' && systemctl --user show $M -p TimersMonotonic | grep -q 'OnUnitActiveUSec=1min'" 50 \
  && vert "slideshow: 1 minute interval read again by systemd" || ko "slideshow: interval not read again ($({ systemctl --user show $M -p TimersMonotonic; } 2>&1 | extrait '' 3))"
# The timer's firing = start of ITS service (systemd.timer(5)): played at once, never a minute waited.
cible=$(readlink -e "$retenu")
systemctl --user start $S
apres=$(readlink -e "$retenu")
[ -n "$apres" ] && [ "$apres" != "$cible" ] && case "$apres" in "$d"/*) true ;; *) false ;; esac \
  && attendre "pgrep -ax swaybg | grep -qF '$apres'" \
  && vert "slideshow: next image kept and placed ($(basename "$apres"))" \
  || ko "slideshow: nothing changed (before $cible, after $apres; $({ journalctl --user -u $S -o cat -n 3 --no-pager | tr '\n' ' '; } 2>&1 | extrait '' 3))"
# `start` of a oneshot gives back control at ITS END (systemctl(1)): the service is already finished here, no wait.
pgrep -ax swaybg | grep -qF "$apres" && ! pgrep -f '[c]oquille diaporama' >/dev/null && ! systemctl --user is-active -q $S \
  && vert "slideshow: swaybg survives the service, no slideshow process left" || ko "slideshow: swaybg killed or service left ($({ systemctl --user is-active $S; } 2>&1 | extrait '' 3))"
cliquer_nom coquille-reglages "Diaporama"
attendre "! systemctl --user is-active -q $M" 50 && [ "$(systemctl --user is-enabled $M)" = disabled ] \
  && vert "slideshow: off again, timer stopped and disabled" || ko "slideshow: timer still active"
avant_s=$(readlink -e "$retenu"); systemctl --user start $S
[ "$(readlink -e "$retenu")" = "$avant_s" ] && vert "slideshow: off, the service changes nothing" || ko "slideshow: image changed while off"
menage
fermer_ouverte coquille-reglages
exit $rouge
