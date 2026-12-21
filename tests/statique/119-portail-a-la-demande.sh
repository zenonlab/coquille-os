# THE SCREEN PORTAL STARTS ON DEMAND, NEVER WITH THE SESSION (07/12/2026). xdg-desktop-portal-hyprland is D-Bus
# ACTIVATED by its package (upstream unit contrib/systemd/xdg-desktop-portal-hyprland.service.in, read on 07/12/2026:
# Type=dbus, BusName=org.freedesktop.impl.portal.desktop.hyprland, NO [Install] section; started by the bus when an
# app asks for screen sharing or a capture). A start written by us (hyprland.lua `exec_cmd`, `systemctl enable/start`,
# its binary under /usr/lib) would keep it in memory at rest for nothing. Whether the portal FRONT END activates it
# at its own start is a VM measurement (tests/banc/a-faire.txt), not this check.
# couvre: hyprland.lua *.sh coquille/PKGBUILD coquille/coquille.install
# sabotage: an exec_cmd of the portal in hyprland.lua ; a systemctl enable of the portal in a script
. "$(dirname "$0")/commun.sh"
# demarre <root>: the lines (outside comments) that start the Hyprland portal at session start or install, else empty.
demarre() {
  { ls "$1"/hyprland.lua "$1"/*.sh "$1"/coquille/PKGBUILD "$1"/coquille/coquille.install "$1"/coquille/*.sh "$1"/outils/*.sh 2>/dev/null; } \
    | xargs grep -HnE 'xdg-desktop-portal-hyprland' 2>/dev/null \
    | grep -vE '^[^:]+:[0-9]+:[[:space:]]*(#|--)' \
    | grep -E 'exec_cmd|exec-once|systemctl[^|;&]*(enable|start)|/usr/lib/xdg-desktop-portal-hyprland'
}
d=$(demarre "$racine")
[ -z "$d" ] && ok "screen portal: D-Bus activated only, never started with the session" || ko "screen portal started by us: $(echo "$d" | tr '\n' ';')"
t=$(mktemp -d)
printf 'hl.exec_cmd("/usr/lib/xdg-desktop-portal-hyprland")\n' > "$t/hyprland.lua"
mkdir -p "$t/outils"; printf 'systemctl --user enable --now xdg-desktop-portal-hyprland.service\n' > "$t/outils/poser.sh"
sa=$(demarre "$t" | grep -c .)
printf -- '-- hl.exec_cmd("/usr/lib/xdg-desktop-portal-hyprland")\n' > "$t/hyprland.lua"; rm -f "$t/outils/poser.sh"
sb=$(demarre "$t" | grep -c .)
[ "$sa" = 2 ] && [ "$sb" = 0 ] && ok "screen portal guard seen red on its two sabotages, a comment ignored" || ko "screen portal guard BLIND (sabotages seen: $sa of 2; comment: $sb)"
rm -rf "$t"
exit $rouge
