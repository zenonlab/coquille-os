#!/bin/sh
# THE OWNER'S OWN SESSION IN THE TRY-OUT WINDOW (operator, 26 and 27/12/2026: « the same session as on the real OS […] you
# see everything before starting on the real Linux »). Makes, ONCE, the disk that outils/essayer-os.ps1 opens: a virtual PC
# installed from the key like any PC, whose first session brings the environment over from Windows by the REAL way
# (premier-demarrage.sh, repliquer.sh), so that what the window shows is what the real PC will give.
# Usage (root, WSL's Arch): MOTDEPASSE=<password of that session> sh outils/essayer-session.sh [--refaire] [<folder of the pictures>]
#   last line: SESSION FIN <code>. --refaire = an installed system already in the window is replaced.
# 🛑 Windows is LENT, never written: the folder goes in read-only (QEMU's own refusal), and read-only again inside.
# 🛑 The disk carries the owner's secrets, like the real Linux: it stays in their own Windows folder, nowhere else.
# 🛑 THE LOGINS THAT RENEW THEMSELVES ARE NOT KEPT ON IT: two PCs renewing the same login throw each other out. The window
#    lays Claude's login of the day at each opening, without what renews it (essayer-os.ps1; session.txt says for whom).
# 🛑 The disk takes its name only once everything is green; a red leaves the window as it was.
# Guard: tests/statique/222-session-fenetre.sh.
# remade-when: product disque.qcow2 asked --refaire
set -eu
ici=$(cd "$(dirname "$0")" && pwd)
. "$ici/../coquille/outils/lieux.sh"
refus() { echo "REFUSED: $*"; exit 2; }
refaire=; if [ "${1:-}" = --refaire ]; then refaire=1; shift; fi
photos=${1:-/dev/shm/essai-session-photos}
[ "$(id -u)" -eq 0 ] || refus "to be run as root"
[ "$ATELIER" = wsl ] || refus "the window is Windows' own: nothing to prepare on the installed OS"
[ "$(printf %s "${MOTDEPASSE:-}" | wc -c)" -ge 8 ] || refus "MOTDEPASSE: the password of the session, 8 characters or more"
iso=/var/lib/coquille-cle/coquille.iso
[ -s "$iso" ] || refus "no key image ($iso): sh outils/cle-usb.sh"
# 🛑 Its screens are pictured whole: only the image cle-usb.sh made (public tree, none of the operator's pictures). Guard 30.
(cd "$(dirname "$iso")" && sha256sum --status -c coquille.iso.sha256) || refus "$iso is not the image outils/cle-usb.sh made"
maison=$(dossier_windows USERPROFILE); la=$(dossier_windows LOCALAPPDATA)/coquille-essai
[ -d "$maison/.claude" ] || refus "no environment to bring over ($maison/.claude)"
lettre=$(echo "$maison" | cut -d/ -f3); pret=/mnt/$lettre
utilisateur=$("$POWERSHELL" -NoProfile -ExecutionPolicy Bypass -Command ". '$(wslpath -w "$ici/pc-depuis-windows.ps1")'; Get-UtilisateurPc" | tr -d '\r')
[ -n "$utilisateur" ] || refus "Windows does not say its user's name"
mkdir -p "$la"
# Below 4 GB nothing was installed in it (essayer-os.ps1, Test-Installe).
[ -n "$refaire" ] || [ "$(stat -c %s "$la/disque.qcow2" 2>/dev/null || echo 0)" -lt 4294967296 ] || refus "a system is already installed in the window: --refaire replaces it"
libre=$(df --output=avail -m "$la" | tail -n 1 | tr -d ' ')
[ "$libre" -gt 100000 ] || refus "$libre MB free beside the window's disk: 100000 wanted (about 20000 written, Windows keeps its own room)"

d=/dev/shm/essai-session; neuf=$la/session.neuf.qcow2
fermer() {
  arreter_unites essai-session
  for f in suivi.log journal.log etat vivants; do cp "$d/echange/$f" "$photos/" 2>/dev/null; done
  rm -rf "$d"
}
trap 's=$?; set +e; fermer; echo "SESSION FIN $s"; exit $s' EXIT
rm -rf "$d" "$photos"; mkdir -p "$d/echange" "$photos"; rm -f "$neuf"
cp /usr/share/edk2/x64/OVMF_VARS.4m.fd "$d/vars.fd"; cp "$ici/cle-usb/session-suite.sh" "$d/echange/suite.sh"
qemu-img create -q -f qcow2 "$neuf" 120G
# cache=unsafe: thrown away whole if the PC stops halfway. No lock: a folder of Windows has none for Linux.
lancer_par_porte essai-session "session of the window" 6400 6 \
  qemu-system-x86_64 -enable-kvm -machine q35 -cpu host -m 5120 -smp 6 -display none -vga std -nic user,model=virtio-net-pci \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.4m.fd -drive "if=pflash,format=raw,file=$d/vars.fd" \
  -drive "if=none,id=cible,format=qcow2,discard=unmap,detect-zeroes=unmap,cache=unsafe,file.locking=off,file=$neuf" -device nvme,serial=essai,drive=cible \
  -device qemu-xhci -drive "if=none,id=cle,format=raw,readonly=on,file=$iso" -device usb-storage,drive=cle \
  -virtfs "local,path=$pret,mount_tag=windows-$lettre,security_model=none,readonly=on,multidevs=remap" \
  -virtfs "local,path=$d/echange,mount_tag=echange,security_model=none" \
  -monitor none -serial none -qmp "unix:$d/qmp,server=on,wait=off"
until [ -S "$d/qmp" ]; do
  systemctl is-active -q essai-session.service || { echo "SESSION RED: the virtual PC did not start: $(journalctl -u essai-session.service -n 3 -o cat --no-pager | tr '\n' ' ')"; exit 1; }
  timeout 1 tail -f /dev/null || true   # the door may be waiting for room: asked again each second, the unit says if it died
done
MOTDEPASSE=$MOTDEPASSE python3 -I "$ici/cle-usb/session.py" "$d/qmp" "$photos" "$d/echange" "$utilisateur"
p=$(systemctl show -p MainPID --value essai-session.service)
[ "$p" = 0 ] || timeout 120 tail --pid="$p" -f /dev/null || { echo "SESSION RED: the PC does not switch off"; exit 1; }
qemu-img check -q "$neuf" || { echo "SESSION RED: its disk is not whole"; exit 1; }
# The window starts on the blank settings of its own firmware: the system is found where every firmware looks.
rm -f "$la/disque.qcow2" "$la/reglages-uefi.fd"
mv "$neuf" "$la/disque.qcow2"; echo "$utilisateur" > "$la/session.txt"
echo "SESSION OK ready in the window: user $utilisateur, $(du -m "$la/disque.qcow2" | cut -f1) MB"
