#!/bin/sh
# STARTUP WITHOUT BIOS (operator, 02/12/2026: never a trip through the BIOS). Places shim, SIGNED BY MICROSOFT, in front of GRUB:
# the PC accepts it with its factory keys (measured on 02/12: its db contains « Microsoft Corporation UEFI CA 2011 » AND
# « Microsoft UEFI CA 2023 »). No Setup Mode, no key erased.
# Usage (root): sh outils/poser-shim.sh <mounted root of the installation, ESP mounted on <root>/efi>
# What it places on the ESP (removable path, no NVRAM entry):
#   EFI/BOOT/BOOTX64.EFI = shimx64.efi (Microsoft) · EFI/BOOT/grubx64.efi = OUR GRUB (signed by sbctl's db key,
#   .sbat section REQUIRED by shim ≥ 15.3) · EFI/BOOT/mmx64.efi = MokManager · /MOK.cer = sbctl's db certificate (DER).
# 1st startup: the key is STAGED from Windows (outils/mok-depuis-windows.ps1: MokNew + MokAuth) ⇒ MokManager opens on « Enroll MOK »
#   (the only human screen, imposed by shim: no machine can validate instead, it is the proof of presence).
# 🛑 NEVER fbx64.efi on the ESP: shim would start the « fallback », which WRITES NVRAM entries (the PC's order would change).
# 🛑 shim comes from Fedora's OFFICIAL package, PINNED by sha256 (never the AUR, never « the latest »); a revocation
#    (dbx) of the PC would make it refused: changing version = new URL + new sha256 + VM proof with Microsoft keys.
set -eu
racine=${1:?"mounted root"}
url=https://dl.fedoraproject.org/pub/fedora/linux/releases/45/Everything/x86_64/os/Packages/s/shim-x64-16.1-7.x86_64.rpm
sha=04b7132d6316bff71427120b6aba85eb4490b2621ccb2f2559bd321ccb25f028
cache=/var/cache/shim; rpm=$cache/$(basename "$url"); d=$cache/usr/lib/efi/shim/16.1-7/EFI/fedora
refus() { echo "REFUSED: $*"; exit 2; }
for p in curl bsdtar sha256sum sbverify objdump openssl arch-chroot; do
  command -v "$p" >/dev/null || refus "$p missing: pacman -S curl libarchive sbsigntools binutils openssl arch-install-scripts"
done
mkdir -p "$cache"
[ -f "$rpm" ] || curl -sfL -o "$rpm" "$url" || refus "shim download impossible ($url)"
echo "$sha  $rpm" | sha256sum -c - >/dev/null 2>&1 || { rm -f "$rpm"; refus "unexpected shim sha256: file erased"; }
(cd "$cache" && bsdtar -xf "$rpm")
b=$racine/efi/EFI/BOOT
[ -f "$b/BOOTX64.EFI" ] || refus "$b/BOOTX64.EFI missing (GRUB not installed yet)"
objdump -h "$b/BOOTX64.EFI" 2>/dev/null | grep -q '\.sbat' || [ -f "$b/grubx64.efi" ] || refus "GRUB without a .sbat section: shim would refuse it (grub-install --sbat)"
# GRUB goes behind shim (only once: replayable without breaking).
if ! sbverify --list "$b/BOOTX64.EFI" 2>/dev/null | grep -q 'Microsoft Windows UEFI Driver Publisher'; then
  mv "$b/BOOTX64.EFI" "$b/grubx64.efi"
fi
# 🛑 GRUB MUST pass the STRICTEST SBAT policy this shim carries (.sbatlevel section: « previous » and
#    « latest »): otherwise a PC that received the revocation refuses GRUB, blue screen without startup. Measured on 02/12:
#    shim 16.1 latest = grub,5; our GRUB declared 4 (Arch's outdated sbat.csv) before installer.sh's fix.
t=$(mktemp); objcopy -O binary --only-section=.sbatlevel "$d/shimx64.efi" "$t"
exige=$(strings "$t" | sed -n 's/^grub,\([0-9]*\)$/\1/p' | sort -n | tail -1)
objcopy -O binary --only-section=.sbat "$b/grubx64.efi" "$t"
porte=$(sed -n 's/^grub,\([0-9]*\),.*/\1/p' "$t"); rm -f "$t"
[ -n "$exige" ] && [ -n "$porte" ] && [ "$porte" -ge "$exige" ] || refus "GRUB declares grub,${porte:-?} < grub,${exige:-?} required by shim"
install -m 644 "$d/shimx64.efi" "$b/BOOTX64.EFI"
install -m 644 "$d/mmx64.efi" "$b/mmx64.efi"
rm -f "$b/fbx64.efi"
arch-chroot "$racine" sbctl remove-file /efi/EFI/BOOT/BOOTX64.EFI >/dev/null 2>&1 || true
arch-chroot "$racine" sbctl sign -s /efi/EFI/BOOT/grubx64.efi >/dev/null
openssl x509 -in "$racine/var/lib/sbctl/keys/db/db.pem" -outform DER -out "$racine/efi/MOK.cer"
echo "shim placed: BOOTX64.EFI (Microsoft) → grubx64.efi (sbctl); MOK.cer to enrol at the 1st startup"
