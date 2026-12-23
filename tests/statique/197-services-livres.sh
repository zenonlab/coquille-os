# THE SERVICES BEHIND THE FEATURES ARE TURNED ON BY THE PACKAGE (23/12/2026): Bluetooth was enabled by vm_theme.sh alone,
# the automatic time and printing by nobody: green in the VM, absent on a real installation. One list
# (services_systeme, coquille.install), PLAYED here on a fake systemctl: first install, old version, up-to-date version.
# couvre: coquille/coquille.install vm_theme.sh outils/installer.sh
# sabotage: first install without the services ; an update that turns them back on ; a chroot that starts them ; a service enabled by the VM alone
. "$(dirname "$0")/commun.sh"
t=$(mktemp -d); mkdir "$t/bin"
printf '%s\n' '#!/bin/sh' 'echo "$*" >> "$TRACE"' > "$t/bin/systemctl"
printf '%s\n' '#!/bin/sh' 'exit "$CHROOT"' > "$t/bin/systemd-detect-virt"
chmod +x "$t/bin/"*
S="bluetooth.service systemd-timesyncd.service cups.socket avahi-daemon.service"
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
  done; true; }
i="$racine/coquille/coquille.install"; f=$(fautes "$i")
[ -z "$f" ] && ok "Bluetooth, automatic time, printing: enabled by the package itself, once" || ko "delivered services: $(echo "$f" | tr '\n' ';')"
grep -v '^  services_systeme$' "$i" > "$t/s1"; sed 's/^  if \[ "$(vercmp.*then services_systeme; fi$/  services_systeme/' "$i" > "$t/s2"
sed 's/systemd-detect-virt -q --chroot || systemctl -q --no-block/systemctl -q --no-block/' "$i" > "$t/s3"
fautes "$t/s1" | grep -q '^first install' && fautes "$t/s2" | grep -q 'turned back on' && fautes "$t/s3" | grep -q 'started on the host' \
  && ok "delivered services guard seen red on its 3 sabotages" || ko "guard 197 BLIND (install, update or chroot)"
# A system service enabled by the VM's script alone = green in the VM, missing on the real system. VM-only units: named here.
vm_seule() { grep -v '^[[:space:]]*#' "$1" | grep -oE 'systemctl enable( --now)? [a-z.-]+' | awk '{ print $NF }' | grep -vxE 'vm-pret\.service|var-log-journal\.mount'; }
v=$(vm_seule "$racine/vm_theme.sh")
[ -z "$v" ] && ok "no service enabled in the VM alone" || ko "enabled by vm_theme.sh alone, missing on a real installation: $v (list: services_systeme)"
echo 'echo arch | sudo -S systemctl enable --now bluetooth >/dev/null' > "$t/v"; [ -n "$(vm_seule "$t/v")" ] || ko "guard 197 BLIND: a service enabled by the VM alone"
rm -rf "$t"
exit $rouge
