# Applications' environment: GTK_THEME never forced (GTK 4 in light, measured on 28/11); GTK 4 drawn by the processor
# (zero graphics memory); each hl.env passed to the coquille by import-environment (Thunar in English seen on 28/11
# without LANG); startup applications started AFTER import-environment; reset-failed before the coquille's restart (a
# burst of end-of-session failures made the next restart REFUSED: desktop without a bar, seen on 28/11).
# couvre: hyprland.lua coquille/PKGBUILD coquille/session-autostart.conf
# sabotage: a copy of hyprland.lua with GTK_THEME forced, GSK_RENDERER removed, an hl.env not passed, without reset-failed, hypridle by start, startup target started by hand
. "$(dirname "$0")/commun.sh"
defauts() { h=$1
  grep -q '^[[:space:]]*hl\.env("GTK_THEME"' "$h" && echo "GTK_THEME forced: GTK 4 applications will turn light"
  grep -q '^[[:space:]]*hl\.env("GSK_RENDERER", "cairo")' "$h" || echo "GSK_RENDERER=cairo missing: GTK 4 applications take graphics memory"
  import=$(grep -o 'import-environment [A-Z_ ]*' "$h" | head -1)
  for v in $(grep -oE '^[[:space:]]*hl\.env\("[A-Z_]+"' "$h" | grep -oE '[A-Z_]+'); do
    case " $import " in *" $v "*) ;; *) echo "hl.env $v not passed to the coquille (import-environment)" ;; esac; done
  # Startup applications: the target REFUSES a manual start (RefuseManualStart=yes, seen on 01/12: nothing started);
  # it is pulled by Wants= of hyprland-session.target (systemd.special(7)), placed by the coquille's package.
  grep -q '^[[:space:]]*hl\.exec_cmd(".*start xdg-desktop-autostart\.target' "$h" && echo "xdg-desktop-autostart.target started by hand (refused by systemd: no startup application)"
  grep -qx 'Wants=xdg-desktop-autostart.target' "$racine/coquille/session-autostart.conf" 2>/dev/null \
    && grep -q 'session-autostart.conf "$pkgdir/usr/lib/systemd/user/hyprland-session.target.d/' "$racine/coquille/PKGBUILD" \
    || echo "xdg-desktop-autostart.target not pulled by hyprland-session.target (no startup application)"
  grep -q '^[[:space:]]*hl\.exec_cmd(".*systemctl --user reset-failed coquille\.service[^;"]*; systemctl --user restart coquille\.service[ ;"]' "$h" \
    || echo "coquille restarted without reset-failed: a new session can stay without a bar"
  # hypridle RESTARTED by the session (30/11): `start` does nothing if the old one still runs, then it dies with
  # the old compositor ⇒ session without automatic locking.
  grep -q '^[[:space:]]*hl\.exec_cmd(".*systemctl --user restart [^;"]*hypridle\.service' "$h" \
    || echo "hypridle started by start (not restart): a restarted session can stay without locking"
}
d=$(defauts "$racine/hyprland.lua")
[ -z "$d" ] && ok "environment: GTK without forced theme, GTK 4 on the processor, each hl.env passed, safe startup and restart" || ko "environment: $(echo "$d" | tr '\n' ';')"
t=$(mktemp); sed 's/hl\.env("GSK_RENDERER", "cairo")/hl.env("GTK_THEME", "x")\nhl.env("SABOTAGE_X", "1")/; s/reset-failed coquille/x/; s/restart coquille\.service hypridle\.service/restart coquille.service; systemctl --user start hypridle.service/; s/systemctl --user import-environment /systemctl --user start xdg-desktop-autostart.target; systemctl --user import-environment /' "$racine/hyprland.lua" > "$t"
[ "$(defauts "$t" | wc -l)" -ge 5 ] && ok "environment guard seen red on five sabotages" || ko "environment guard BLIND"
rm -f "$t"
exit $rouge
