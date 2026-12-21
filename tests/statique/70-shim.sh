#!/bin/sh
# BOOT WITHOUT BIOS (Théo, 02/12/2026): Microsoft-signed shim in front of GRUB, MokManager at the 1st boot (proven in a VM with
# factory Microsoft keys on 02/12, screen walked through with the keyboard). This check refuses any version that would break this route:
# - installer.sh: `--sbat` with the generation COMPILED into GRUB (Arch's sbat.csv outdated: grub,4 for a level 6 GRUB)
#   and call of poser-shim.sh; poser-shim.sh refuses a GRUB under shim's strictest SBAT policy;
# - poser-shim.sh: OFFICIAL shim pinned by sha256 (64 digits), NEVER fbx64.efi placed (it would write the PC's
#   boot order), MOK.cer placed;
# - grub-signer.sh: `--ignore-valid-from` (clock behind = kernel updated without .sig = Linux that no longer boots).
# couvre: outils/installer.sh outils/poser-shim.sh outils/grub-signer.sh
# sabotage: SBAT generation not read ; sha256 erased ; fbx64.efi installed ; --ignore-valid-from removed
. "$(dirname "$0")/commun.sh"
juger() {   # juger <installer.sh> <poser-shim.sh> <grub-signer.sh>: shows each defect
  i=$(grep -v '^[[:space:]]*#' "$1"); p=$(grep -v '^[[:space:]]*#' "$2"); g=$(grep -v '^[[:space:]]*#' "$3")
  has "$i" '--sbat "$g/sbat.csv"' || echo "installer.sh: GRUB without --sbat"
  has "$i" 'build-time Global SBAT level' || echo "installer.sh: SBAT generation not read in GRUB (Arch's sbat.csv outdated)"
  has "$p" '--only-section=.sbatlevel' || echo "poser-shim.sh: GRUB never compared with shim's SBAT policy"
  has "$i" 'poser-shim.sh' || echo "installer.sh: poser-shim.sh never called"
  echo "$p" | grep -qE '^sha=[0-9a-f]{64}$' || echo "poser-shim.sh: shim not pinned by sha256"
  has "$p" 'sha256sum -c' || echo "poser-shim.sh: sha256 never checked"
  echo "$p" | grep -qE '(install|cp)[^;]*fbx64' && echo "poser-shim.sh: fbx64.efi placed (would write the boot order)"
  has "$p" 'MOK.cer' || echo "poser-shim.sh: MOK.cer never placed"
  has "$g" '--ignore-valid-from' || echo "grub-signer.sh: signature refused if the clock is behind"
}
o="$racine/outils"; d=$(juger "$o/installer.sh" "$o/poser-shim.sh" "$o/grub-signer.sh")
a=""; t=$(mktemp)
sed 's/build-time Global SBAT level/xx/' "$o/installer.sh" > "$t"; [ -n "$(juger "$t" "$o/poser-shim.sh" "$o/grub-signer.sh")" ] || a="$a [--sbat]"
sed 's/^sha=.*/sha=/' "$o/poser-shim.sh" > "$t"; [ -n "$(juger "$o/installer.sh" "$t" "$o/grub-signer.sh")" ] || a="$a [sha256]"
sed 's#^rm -f "$b/fbx64.efi"#install -m 644 "$d/fbx64.efi" "$b/fbx64.efi"#' "$o/poser-shim.sh" > "$t"
[ -n "$(juger "$o/installer.sh" "$t" "$o/grub-signer.sh")" ] || a="$a [fbx64]"
sed 's/ --ignore-valid-from//' "$o/grub-signer.sh" > "$t"; [ -n "$(juger "$o/installer.sh" "$o/poser-shim.sh" "$t")" ] || a="$a [horloge]"
rm -f "$t"
[ -z "$d" ] && ok "shim: sbat, pinned sha256, never fbx64, signer tolerant to the clock" || ko "shim: $d"
[ -z "$a" ] && ok "shim guard seen red on its four sabotages" || ko "shim guard BLIND:$a"
exit $rouge
