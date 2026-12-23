# THE VM SAYS WHEN IT IS READY, nobody guesses (08/12/2026). Paid: « boot until SSH 20 s (3 SSH tries) » for a VM
# booted in 7.6 s (systemd-analyze): each blind SSH try hung up to ConnectTimeout 5 s then slept 3 s, the
# « demarrer » step went over its budget. vm_theme.sh enables vm-pret.service in the VM, which writes on the virtio
# port once sshd is READY; vm_demarrer.sh gives QEMU that port and reads its FIFO BEFORE any SSH try.
# couvre: vm_demarrer.sh vm_theme.sh coquille/outils/lieux.sh
# sabotage: port name changed on one side only; the FIFO read removed from vm_demarrer.sh; ready said before logins; a boot that waits for nothing
. "$(dirname "$0")/commun.sh"
# juge <vm_demarrer> <vm_theme>: empty = sound, else the defect.
# The port is given to QEMU by vm_qemu (lieux.sh, 15/12/2026: the VM and its frozen copies): read there ($3, default
# the real lieux.sh), the FIFO read order in vm_demarrer.sh ($1).
juge() {
  q=$(grep -o 'virtserialport,chardev=pret,name=[a-z.]*' "${3:-$racine/coquille/outils/lieux.sh}" | sed 's/.*name=//' | head -1)
  v=$(grep -o '/dev/virtio-ports/[a-z.]*' "$2" | sed 's,.*/,,' | head -1)
  [ -n "$q" ] || { echo "vm_demarrer.sh gives QEMU no virtio port fr.coquille.pret"; return; }
  [ "$q" = "$v" ] || { echo "port of QEMU ($q) and of vm-pret.service (${v:-none}) differ: the line never arrives"; return; }
  grep -q 'systemctl enable vm-pret.service' "$2" || { echo "vm_theme.sh does not enable vm-pret.service"; return; }
  # 20/12/2026: ready said before logins are allowed (/run/nologin) = a cold boot's copy refused in silence.
  grep -q "'After=sshd.service[^']*systemd-user-sessions.service" "$2" || { echo "vm-pret.service says ready before systemd-user-sessions.service (logins still refused)"; return; }
  # 23/12/2026: nothing a -snapshot boot waits for and nobody needs (address check of a private network, library cache).
  grep -v '^[[:space:]]*#' "$2" | grep -q 'install .*/etc/sysctl[.]d/90-banc-vm[.]conf' && grep -q "accept_dad = 0' >" "$2" || { echo "vm_theme.sh no longer skips the IPv6 address check: 1 s more at each boot"; return; }
  grep -v '^[[:space:]]*#' "$2" | awk '/pacman .*-S / { p = NR } /systemd-update-done/ { u = NR } END { exit !(p && u > p) }' || { echo "vm_theme.sh does not mark the update done after its last package: library cache rebuilt at every profile boot"; return; }
  grep -v '^[[:space:]]*#' "$2" | grep -q "^_g=.GRUB_EARLY_INITRD_LINUX_STOCK='none'" || { echo "vm_theme.sh lets GRUB load the microcode: 17 MB more read at each boot"; return; }
  # The read of the FIFO comes BEFORE the first SSH try.
  awk '/read -r -t [0-9]+ _l <&3/ && !s { r = NR } /until sh "\$d\/vm_ssh.sh"/ && !s { s = NR } END { exit !(r && s && r < s) }' "$1" \
    || echo "vm_demarrer.sh tries SSH before reading the VM's ready line"
}
r=$(juge "$racine/vm_demarrer.sh" "$racine/vm_theme.sh")
[ -z "$r" ] && ok "VM start: ready said by the VM (virtio port, vm-pret.service), read before any SSH try" || ko "VM start: $r"
d=$(mktemp -d)
sed 's/name=fr.coquille.pret/name=fr.coquille.autre/' "$racine/coquille/outils/lieux.sh" > "$d/a"
grep -v 'read -r -t [0-9]* _l <&3' "$racine/vm_demarrer.sh" > "$d/b"
sed 's/systemctl enable vm-pret.service/true/' "$racine/vm_theme.sh" > "$d/c"
sed 's/ systemd-user-sessions.service//' "$racine/vm_theme.sh" > "$d/e"
[ -n "$(juge "$racine/vm_demarrer.sh" "$d/e")" ] && ok "VM ready guard seen red on ready said before logins" || ko "VM ready guard BLIND to ready said before logins"
s1=$(juge "$racine/vm_demarrer.sh" "$racine/vm_theme.sh" "$d/a"); s2=$(juge "$d/b" "$racine/vm_theme.sh"); s3=$(juge "$racine/vm_demarrer.sh" "$d/c")
[ -n "$s1" ] && [ -n "$s2" ] && [ -n "$s3" ] && ok "VM ready guard seen red on its 3 sabotages (port, read, unit)" \
  || ko "VM ready guard BLIND (port: ${s1:-green}; read: ${s2:-green}; unit: ${s3:-green})"
grep -v 'accept_dad = 0. >' "$racine/vm_theme.sh" > "$d/f"; grep -v '/systemd-update-done 2' "$racine/vm_theme.sh" > "$d/g"
s4=$(juge "$racine/vm_demarrer.sh" "$d/f"); s5=$(juge "$racine/vm_demarrer.sh" "$d/g")
has "$s4" 'IPv6 address check' && has "$s5" 'mark the update done' && ok "VM ready guard seen red on a boot that waits for nothing (address check, library cache)" \
  || ko "VM ready guard BLIND (address check: ${s4:-green}; library cache: ${s5:-green})"
grep -v '^_g=.GRUB_EARLY' "$racine/vm_theme.sh" > "$d/h"
has "$(juge "$racine/vm_demarrer.sh" "$d/h")" 'load the microcode' && ok "VM ready guard seen red on the microcode loaded" || ko "VM ready guard BLIND to the microcode loaded"
rm -rf "$d"
exit $rouge
