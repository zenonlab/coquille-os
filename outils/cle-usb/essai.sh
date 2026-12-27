#!/bin/sh
# TRIAL OF THE INSTALL KEY: a virtual PC, brand-new disk, no network at all, started on the key (goal of 23/12/2026).
# Usage (root, WSL's Arch): sh outils/cle-usb/essai.sh [--sans-secure-boot] [--sans-chiffrement] [--avec-windows] [<iso>] [<folder of the pictures>]
#   last line: KEY-OS FIN <code>. The PC is one as sold: Microsoft's keys, Secure Boot ON (option: a PC where it is off),
#   and its owner encrypts the disk (option: not encrypted): the phrase opens it before the start AND from another Linux.
#   --avec-windows: its disk already carries Windows (disque-windows.sh): afterwards not one byte of Windows changed, and
#   Windows is still in the PC's start list. The bench plays it (assay.conf, steps `cle`, `cle-sortie`): no key gets its name without them.
# The key is a REAL USB disk for that PC (usb-storage), the target an NVMe disk; nothing but keys goes in and pictures
# come out (essai.py: the desktop tried from the key first, not one byte on the target, then the installation). Then the installed disk is read back: account, session, desktop, no package from elsewhere.
# 🛑 Never a `bootindex`: OVMF then puts that disk before the order the PC keeps, and the restart would prove nothing.
# 🛑 The target lives in memory (never on the SSD) and is erased at the end; the image itself is only read.
# 🛑 Through the memory door, for the VM AND the disk it fills (lancer_par_porte): never beside a bench.
# remade-when: by tests/banc/assay/cle.sh
set -eu
ici=$(cd "$(dirname "$0")" && pwd)
. "$ici/../../coquille/outils/lieux.sh"; . "$ici/../mok-ecrans.sh"
sb=mok; luks=luks; win=; heure=utc
while :; do
  case ${1:-} in --sans-secure-boot) sb= ;; --sans-chiffrement) luks= ;; --avec-windows) win=windows ;; -*) echo "REFUSED: unknown option $1"; exit 2 ;; *) break ;; esac
  shift
done
iso=${1:-/var/lib/coquille-cle/coquille.iso}; photos=${2:-/dev/shm/essai-cle-photos}
d=/dev/shm/essai-cle; m=/mnt/essai-cle
[ "$(id -u)" -eq 0 ] || { echo "REFUSED: to be run as root"; exit 2; }
[ -s "$iso" ] || { echo "REFUSED: no key image ($iso): sh outils/cle-usb.sh"; exit 2; }
# 🛑 Its screens are pictured whole: only the image cle-usb.sh made (public tree, none of the operator's pictures). Guard 30.
(cd "$(dirname "$iso")" && sha256sum --status -c coquille.iso.sha256) || { echo "REFUSED: $iso is not the image outils/cle-usb.sh made"; exit 2; }
[ -z "$win" ] || for p in mkntfs ntfscp mcopy sfdisk; do command -v "$p" >/dev/null || { echo "REFUSED: $p missing on this PC (pacman -S ntfsprogs mtools)"; exit 2; }; done
place=$(findmnt -no SIZE -b /dev/shm)
fermer() {
  arreter_unites essai-cle; umount -R "$m" 2>/dev/null; [ ! -e /dev/mapper/essai-cle ] || cryptsetup close essai-cle
  for l in $(losetup -j "$d/disque.img" -O NAME -n 2>/dev/null); do losetup -d "$l"; done
  rm -rf "$d"; mount -o "remount,size=$place" /dev/shm
}
# A red trial leaves what its PC wrote beside its pictures: without it, a PC that stops before our system says nothing.
trap 's=$?; set +e; [ "$s" = 0 ] || cp "$d/serie.log" "$photos/serial.log"; fermer; echo "KEY-OS FIN $s"; exit $s' EXIT
rm -rf "$d" "$photos"; mkdir -p "$d" "$photos" "$m"
# The installed system weighs about 5 GB: the memory folder is opened wide enough for it, then set back.
mount -o remount,size=9g /dev/shm
truncate -s 120G "$d/disque.img"
if [ -n "$sb" ]; then mok_variables "$d/vars.fd"; else cp /usr/share/edk2/x64/OVMF_VARS.4m.fd "$d/vars.fd"; fi
if [ -n "$win" ]; then
  sh "$ici/disque-windows.sh" creer "$d/disque.img"; sh "$ici/disque-windows.sh" entree "$d/vars.fd"
  sh "$ici/disque-windows.sh" etat "$d/disque.img" > "$d/windows.avant"
  heure=localtime   # Windows keeps the clock of its PC in local time
fi
: > "$d/serie.log"; echo 0 > "$d/lu"
lancer_par_porte essai-cle "install key trial" 8600 4 \
  qemu-system-x86_64 -enable-kvm -machine q35,smm=on -global driver=cfi.pflash01,property=secure,value=on -cpu host -m 2048 -smp 4 -display none -vga std -nic none \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.secboot.4m.fd -drive "if=pflash,format=raw,file=$d/vars.fd" \
  -drive "if=none,id=cible,format=raw,discard=unmap,file=$d/disque.img" -device nvme,serial=essai,drive=cible \
  -device qemu-xhci -drive "if=none,id=cle,format=raw,readonly=on,file=$iso" -device usb-storage,drive=cle \
  -audiodev none,id=son -device ich9-intel-hda -device hda-duplex,audiodev=son \
  -serial "file:$d/serie.log" -monitor "unix:$d/moniteur,server=on,wait=off" -qmp "unix:$d/qmp,server=on,wait=off" -rtc "base=$heure"
until [ -S "$d/qmp" ]; do
  systemctl is-active -q essai-cle.service || { echo "KEY-OS RED: the virtual PC did not start: $(journalctl -u essai-cle.service -n 3 -o cat --no-pager | tr '\n' ' ')"; exit 1; }
  timeout 1 tail -f /dev/null || true   # the door may be waiting for room: asked again each second, the unit says if it died
done
python3 -I "$ici/essai.py" "$d/qmp" "$photos" $sb $luks
# Switched off by its own power button: the journal is complete on the disk.
p=$(systemctl show -p MainPID --value essai-cle.service)
[ "$p" = 0 ] || timeout 90 tail --pid="$p" -f /dev/null || { echo "KEY-OS RED: the PC does not switch off"; exit 1; }
l=$(losetup -rfP --show "$d/disque.img"); r=$(sh "$ici/../disque-gpt.sh" partitions "$l" | awk -F'\t' '$2 == "Arch" { print $1 }')
if [ -n "$luks" ]; then
  [ "$(blkid -p -s TYPE -o value "$r")" = crypto_LUKS ] || { echo "KEY-OS RED the disk is not encrypted"; exit 1; }
  python3 -I "$ici/essai.py" phrase | tr -d '\n' | cryptsetup open --readonly --key-file - "$r" essai-cle || { echo "KEY-OS RED the phrase, as written, does not open the disk from another Linux"; exit 1; }
  r=/dev/mapper/essai-cle; echo "KEY-OS OK the disk is encrypted, its phrase opens it from another Linux too"
fi
mount -o ro,subvol=@ "$r" "$m"; mount -o ro,subvol=@var_log "$r" "$m/var/log"
rouge=0; juge() { if eval "$2"; then echo "KEY-OS OK $1"; else echo "KEY-OS RED $1"; rouge=1; fi; }
j="journalctl -D $m/var/log/journal --no-pager -o cat"
/opt/virt-fw/bin/virt-fw-vars -i "$d/vars.fd" --print --verbose > "$photos/start-list.txt" 2>&1
juge "keyboard of the owner" 'grep -qx XKBLAYOUT=fr "$m/etc/vconsole.conf"'
juge "language of the owner" 'grep -qx LANG=fr_FR.UTF-8 "$m/etc/locale.conf"'
if [ -n "$win" ]; then
  sh "$ici/disque-windows.sh" etat "$d/disque.img" > "$d/windows.apres"
  juge "Windows untouched: its partitions in their place, the same to the byte" '[ "$(grep -c . "$d/windows.avant")" = 8 ] && [ "$(cat "$d/windows.avant")" = "$(cat "$d/windows.apres")" ]'
  juge "Linux starts first, Windows still in the start list" 'sh "$ici/disque-windows.sh" ordre "$photos/start-list.txt"'
  juge "clock kept in local time beside Windows" 'grep -qx LOCAL "$m/etc/adjtime"'
else
  juge "Linux starts first" 'sh "$ici/disque-windows.sh" ordre "$photos/start-list.txt" seul'
  juge "clock kept in universal time without Windows" 'grep -qx UTC "$m/etc/adjtime"'; fi
[ -z "$sb" ] || juge "installed system started with Secure Boot enforced" '$j -k | grep -qi "secure boot enabled"'
juge "session opened by the welcome screen" '$j | grep -q "New session .* of user .*camille"'
juge "desktop (coquille) started in it" '$j _SYSTEMD_USER_UNIT=coquille.service + USER_UNIT=coquille.service | grep -q "Started"'
# Its last words, in the language this PC was given, read where the script reads them: never copied here. Guard 200.
fini=$(sed -n 's/^fini=//p' "$ici/../premier-demarrage/textes.fr.txt")
juge "first startup over, nothing asked" '[ -n "$fini" ] && $j | grep -qF "$fini"'
juge "no unit failed at startup" '! $j | grep -E "^Failed to start|Failed with result" | grep -v "coquille-depot" | tee "$photos/failed.txt" | grep -q .'
juge "the installed system calls itself healthy" '$j | grep "coquille sante:" | tee "$photos/health.txt" | grep -q "healthy"'
grep -h "sick" "$photos/health.txt" || true
juge "updates of the OS asked online first, the local copy behind" 'grep -A3 "^.coquille.$" "$m/etc/pacman.conf" | grep "^Server" | tr "\n" " " | grep -q "^Server = https://.* Server = file://"'
juge "packages of the key only (none left to update from it)" '[ -z "$(ls "$m/var/lib/pacman/sync" | grep -vE "^(core|extra|coquille)[.]")" ]'
echo "KEY-OS disk used: $(du -m "$d/disque.img" | cut -f1) MB, packages: $(ls "$m/var/lib/pacman/local" | wc -l)"
umount -R "$m"; [ -z "$luks" ] || cryptsetup close essai-cle
losetup -d "$l"
exit $rouge
