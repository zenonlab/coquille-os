# THE BENCH VM DOES NOT WRITE TO THE SSD (03/12/2026, measured: 477 MB written in 9 min of bench on the VM's disk, a
# file on D:): system journal in memory (vm_theme.sh, /var/log/journal as tmpfs, NEVER Storage=volatile which
# makes `journalctl --user` blind: 16 routes red on 03/12; journald 154 MB in 9 min, 970 MB kept)
# and development programme placed in a tmpfs then mounted on /usr/bin/coquille (vm_coquille.sh; `install` to
# /usr/bin rewrote 170 MB at each change), with the pacman hook that unmounts it before the package.
# couvre: vm_coquille.sh vm_theme.sh
# sabotage: programme reinstalled on the VM's disk ; unmount without -l ; journal put back on the disk ; pacman hook removed, or without -l ; Storage=volatile put back
. "$(dirname "$0")/commun.sh"
ecrit_ssd() {   # ecrit_ssd <vm_coquille.sh> <vm_theme.sh>: empty = compliant
  c=$(grep -v '^[[:space:]]*#' "$1"); th=$(grep -v '^[[:space:]]*#' "$2")
  echo "$c" | grep -qE 'install [^|;&]*/usr/bin/coquille' && echo "vm_coquille.sh writes the programme on the VM's disk"
  echo "$c" | grep -q 'mount -t tmpfs[^"]*size=[0-9]*M[^"]*/run/coquille-dev' && has "$c" 'mount --bind /run/coquille-dev/coquille /usr/bin/coquille' \
    || echo "vm_coquille.sh no longer places the programme in memory (capped tmpfs + mount on /usr/bin/coquille)"
  has "$th" 'Where=/var/log/journal' && has "$th" 'Type=tmpfs' && has "$th" 'SystemMaxUse=' || echo "vm_theme.sh no longer puts the journal in memory (capped)"
  has "$th" 'Storage=volatile' && echo "vm_theme.sh sets Storage=volatile: per-user journal lost, journalctl --user blind"
  echo "$c" | grep -q "umount -l /usr/bin/coquille" && ! echo "$c" | grep -q "/usr/bin/coquille\" 2>/dev/null" || echo "vm_coquille.sh unmounts without -l or throws away the placement error (target is busy mute, 04/12)"
  echo "$th" | grep -q "Target = coquille" && has "$th" 'umount -l /usr/bin/coquille' || echo "vm_theme.sh without a pacman hook that unmounts the development programme, running or not (without -l: target is busy, pacman could not replace the file, 24/12)"
}
d=$(ecrit_ssd "$racine/vm_coquille.sh" "$racine/vm_theme.sh")
[ -z "$d" ] && ok "bench VM: programme and journal in memory, pacman hook placed" || ko "$(echo "$d" | tr '\n' ';')"
t=$(mktemp -d)
sed 's|mount --bind /run/coquille-dev/coquille /usr/bin/coquille|install -m 755 /tmp/coquille.neuve /usr/bin/coquille|' "$racine/vm_coquille.sh" > "$t/c"
sed 's|Where=/var/log/journal|Where=/var/log/ailleurs|' "$racine/vm_theme.sh" > "$t/j"
grep -v "'Target = coquille'" "$racine/vm_theme.sh" > "$t/h"
sed 's/Storage=persistent/Storage=volatile/' "$racine/vm_theme.sh" > "$t/v"
sed "s|umount -l /usr/bin/coquille|umount /usr/bin/coquille|" "$racine/vm_coquille.sh" > "$t/u"
sed "s|umount -l /usr/bin/coquille|umount /usr/bin/coquille|" "$racine/vm_theme.sh" > "$t/b"; b2=$(ecrit_ssd "$racine/vm_coquille.sh" "$t/b")
a=$(ecrit_ssd "$t/c" "$racine/vm_theme.sh"); b=$(ecrit_ssd "$racine/vm_coquille.sh" "$t/j"); h=$(ecrit_ssd "$racine/vm_coquille.sh" "$t/h"); v=$(ecrit_ssd "$racine/vm_coquille.sh" "$t/v"); u=$(ecrit_ssd "$t/u" "$racine/vm_theme.sh")
case "$a|$b|$h|$v" in *"on the VM's disk"*"|"*"journal in memory"*"|"*"pacman hook"*"|"*"journalctl --user blind"*) case "$u|$b2" in *"without -l"*"|"*"target is busy"*) ok "VM SSD guard seen red on its six sabotages" ;; *) ko "placement guard BLIND: « $u » « $b2 »" ;; esac ;;
  *) ko "VM SSD guard BLIND: « $a » « $b » « $h » « $v »" ;; esac
rm -rf "$t"
exit $rouge
