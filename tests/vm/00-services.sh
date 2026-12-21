# couvre: tout hyprland.lua paquets.txt coquille/src/bar coquille/src/dock
# plafond: 10
# --- Desktop services ---
for p in hypridle hyprsunset; do
  pgrep -f "$p" >/dev/null && vert "$p running" || ko "$p not running"
done
pgrep -f 'wl-paste --watch cliphist' >/dev/null && vert "clipboard watched" || ko "cliphist not watching"
wpctl status >/dev/null 2>&1   # a client wakes PipeWire through its socket; WirePlumber MUST follow
for p in pipewire wireplumber; do pgrep -x "$p" >/dev/null && vert "$p running" || ko "$p not running"; done
# 🛑 NOTHING AT REST (01/12): any XDG autostart of a package becomes an `app-*@autostart.service` unit started at EACH
# session (kdeconnectd 41 MiB alive without a phone enabled). Each generated unit MUST be blocked by a drop-in of
# the packaging (`ConditionPathExists=/etc/coquille/...`, model coquille/kdeconnect-autostart.conf).
_libres=""
# ⚠️ `list-unit-files`, NEVER `list-units --all`: a generated unit not loaded is not in it (measured: blind guard).
# Seen red on 01/12 by removing KDE Connect's drop-in.
# 🛑 Only the autostarts of PACKAGES (SourcePath under /etc/xdg/autostart): an entry of ~/.config/autostart is a
#    CHOICE of the user (Claude Code placed by repliquer.sh, Settings > Startup), never an imposed daemon. Measured
#    on 02/12: claude-code.desktop wrongly counted (red). Guard 75 (filter removed = red).
for _u in $(systemctl --user list-unit-files --no-legend 'app-*@autostart.service' | awk '{print $1}'); do
  case $(systemctl --user show -P SourcePath "$_u") in /etc/xdg/autostart/*) ;; *) continue ;; esac
  systemctl --user cat "$_u" 2>/dev/null | grep -q '^ConditionPathExists=/etc/coquille/' || _libres="$_libres $_u"
done
[ -z "$_libres" ] && vert "XDG autostarts: no daemon started at session opening besides the coquille" \
  || ko "XDG autostart not blocked (daemon at rest at each session):$_libres"
