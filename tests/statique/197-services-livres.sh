# THE SERVICES BEHIND THE FEATURES ARE TURNED ON BY THE PACKAGE (23/12/2026): Bluetooth was enabled by vm_theme.sh alone,
# the automatic time and printing by nobody: green in the VM, absent on a real installation. One list
# (services_systeme, coquille.install), PLAYED here on a fake systemctl: first install, old version, up-to-date version.
# Each enable, disable or mask of an update says --no-reload: ONE reload of systemd per update, by the caller (pacman's
# hook, vm_emballage.sh), never one per service (23/12/2026: eight, up to 1.6 s each, the packaging step over its budget).
# couvre: coquille/coquille.install coquille/instantanes.sh vm_emballage.sh vm_theme.sh outils/installer.sh
# The services that only slow the start (services_inutiles) are turned off the same way: first install, old version, never later.
# sabotage: first install without the services ; the slow service left on ; an update that turns it off again ; an update that turns them back on ; a chroot that starts them ; a service enabled by the VM alone ; a reload per service, in the package or in instantanes.sh ; no reload after the placement
. "$(dirname "$0")/commun.sh"
t=$(mktemp -d); mkdir "$t/bin"
printf '%s\n' '#!/bin/sh' 'echo "$*" >> "$TRACE"' > "$t/bin/systemctl"
printf '%s\n' '#!/bin/sh' 'exit "$CHROOT"' > "$t/bin/systemd-detect-virt"
chmod +x "$t/bin/"*
S="bluetooth.service systemd-timesyncd.service cups.socket avahi-daemon.service"
L="systemd-nsresourced.socket"
# joue <coquille.install> <0 = in a chroot> <function and its arguments>: what systemctl was asked.
joue() { _i=$1; _c=$2; shift 2; : > "$t/trace"; sed 's#sh /usr/lib/coquille/#: #' "$_i" > "$t/i.sh"
  TRACE="$t/trace" CHROOT="$_c" PATH="$t/bin:$PATH" sh -c '. "$0"; "$@"' "$t/i.sh" "$@" > /dev/null 2>&1; cat "$t/trace"; }
fautes() {   # fautes <coquille.install>
  a=$(joue "$1" 1 post_install 0.1.0.r950-1); b=$(joue "$1" 1 post_upgrade 0.1.0.r950-1 0.1.0.r900-1)
  n=$(joue "$1" 1 post_upgrade 0.1.0.r951-1 0.1.0.r950-1); r=$(joue "$1" 0 post_install 0.1.0.r950-1)
  for s in $S; do
    has "$a" "enable $s" || echo "first install: $s not enabled"
    has "$b" "enable $s" || echo "update from a version without the list: $s not enabled"
    has "$n" "enable $s" && echo "update: $s turned back on (the user's choice overwritten)"
    has "$r" "enable $s" || echo "installer (chroot): $s not enabled"
    has "$r" "start $s" && echo "installer (chroot): $s started on the host"
  done
  for s in $L; do
    has "$a" "disable $s" || echo "first install: $s left on (slow start)"
    has "$b" "disable $s" || echo "update from an old version: $s left on (slow start)"
    has "$n" "disable $s" && echo "update: $s turned off again (the user's choice overwritten)"
    has "$r" "disable $s" || echo "installer (chroot): $s left on (slow start)"
  done; true; }
i="$racine/coquille/coquille.install"; f=$(fautes "$i")
[ -z "$f" ] && ok "Bluetooth, automatic time, printing: enabled by the package itself, once" || ko "delivered services: $(echo "$f" | tr '\n' ';')"
grep -v '^  services_systeme$' "$i" > "$t/s1"; sed 's/^  if \[ "$(vercmp.*then services_systeme; fi$/  services_systeme/' "$i" > "$t/s2"
sed 's/systemd-detect-virt -q --chroot || systemctl -q --no-block/systemctl -q --no-block/' "$i" > "$t/s3"
grep -v '^  services_inutiles$' "$i" > "$t/s4"; sed 's/^  if \[ "$(vercmp.*then services_inutiles; fi$/  services_inutiles/' "$i" > "$t/s5"
fautes "$t/s4" | grep -q '^first install.*left on' && fautes "$t/s5" | grep -q 'turned off again' \
  && ok "slow services guard seen red on its 2 sabotages" || ko "guard 197 BLIND: a service that slows the start"
fautes "$t/s1" | grep -q '^first install' && fautes "$t/s2" | grep -q 'turned back on' && fautes "$t/s3" | grep -q 'started on the host' \
  && ok "delivered services guard seen red on its 3 sabotages" || ko "guard 197 BLIND (install, update or chroot)"
# A system service enabled by the VM's script alone = green in the VM, missing on the real system. VM-only units: named here.
vm_seule() { grep -v '^[[:space:]]*#' "$1" | grep -oE 'systemctl enable( --now)? [a-z.-]+' | awk '{ print $NF }' | grep -vxE 'banc-programme\.service|vm-pret\.service|var-log-journal\.mount'; }
v=$(vm_seule "$racine/vm_theme.sh")
[ -z "$v" ] && ok "no service enabled in the VM alone" || ko "enabled by vm_theme.sh alone, missing on a real installation: $v (list: services_systeme)"
echo 'echo arch | sudo -S systemctl enable --now bluetooth >/dev/null' > "$t/v"; [ -n "$(vm_seule "$t/v")" ] || ko "guard 197 BLIND: a service enabled by the VM alone"
# recharge <coquille.install> <instantanes.sh> <vm_emballage.sh>: what reloads systemd once per service, or never.
recharge() { { joue "$1" 1 post_install 0.1.0.r950-1; joue "$1" 1 post_upgrade 0.1.0.r950-1 0.1.0.r900-1
    grep -E '^[^#]*systemctl .*(enable|disable|mask) ' "$2" | sed 's/^[^#]*systemctl //'; } \
  | grep -E '(^| )(enable|disable|mask) ' | grep -v -e '--no-reload' | sort -u | sed 's/^/reloads systemd by itself: systemctl /'
  avant "$3" 'post_upgrade' 'systemctl daemon-reload' || echo "vm_emballage.sh: no reload of systemd after the script"; }
N="$racine/coquille/instantanes.sh"; V="$racine/vm_emballage.sh"; f=$(recharge "$i" "$N" "$V")
[ -z "$f" ] && ok "one reload of systemd per update, never one per service" || ko "$(echo "$f" | tr '\n' ';')"
sed 's/ --no-reload enable "$s"/ enable "$s"/' "$i" > "$t/r1"; sed 's/ --no-reload//' "$N" > "$t/r2"; grep -v 'systemctl daemon-reload' "$V" > "$t/r3"
[ -n "$(recharge "$t/r1" "$N" "$V")" ] && [ -n "$(recharge "$i" "$t/r2" "$V")" ] && [ -n "$(recharge "$i" "$N" "$t/r3")" ] \
  && ok "one reload guard seen red on its 3 sabotages" || ko "guard 197 BLIND: a reload per service"
rm -rf "$t"
exit $rouge
