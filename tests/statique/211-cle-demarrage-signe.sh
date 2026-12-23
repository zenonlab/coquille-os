# THE INSTALL KEY STARTS WITH SECURE BOOT ON (23/12/2026): the files a PC checks before anything else are the signed
# ones, taken as they are; the installed system's own key is handed to the PC with a code its owner can really type.
# Everything is PLAYED: downloads from a folder, an image with its EFI partition, a fake mokutil. The real trial (a PC as
# sold, Microsoft's keys, Secure Boot enforced): outils/cle-usb/essai.sh.
# couvre: outils/cle-usb.sh outils/cle-usb/demarrage-signe.sh outils/cle-usb/demarrage-signe.txt outils/cle-usb/cle-du-pc.sh outils/cle-usb/assistant.sh outils/cle-usb/essai.py outils/installer.sh
# sabotage: a file kept without its sha256 ; an unsigned startup accepted ; a code that needs another keyboard ; a screen that gives up after ten seconds ; a key asked with Secure Boot off ; image written before it is checked ; code misread on the screen ; cursor taken for a foreign letter ; last build's kernel left in pacman's cache ; a start menu that calls what nobody wrote
. "$(dirname "$0")/commun.sh"
u=$racine/outils/cle-usb; f=$racine/outils/cle-usb.sh
km=$(memo_cle "$f" "$u/demarrage-signe.sh" "$u/demarrage-signe.txt" "$u/cle-du-pc.sh" "$u/assistant.sh" "$u/essai.py" "$racine/outils/installer.sh")
[ "$(memo_lire cle-demarrage-signe "$km")" = vert ] && { ok "signed startup of the key: kept result"; exit $rouge; }
d=$(mktemp -d); a=""; mkdir -p "$d/bin" "$d/web" "$d/k"
# 1. Pinned: every line of the list, official Fedora only; a changed file is refused AND erased.
v=$(grep -vE '^(#|$)' "$u/demarrage-signe.txt" | grep -vE '^(grub|noyau) [0-9a-f]{64} https://(dl|kojipkgs)[.]fedoraproject[.]org/[^ ]+[.]x86_64[.]rpm$')
[ -z "$v" ] && ok "signed startup: every file pinned, from Fedora's own servers" || ko "demarrage-signe.txt: $v"
echo good > "$d/web/x"; s=$(sha256sum "$d/web/x" | cut -d' ' -f1)
prend() {   # prend <demarrage-signe.sh>: the right file, then the same name with other bytes
  rm -rf "$d/cache"; v=$(RESERVE_SIGNEE=$d/cache sh "$1" prendre "$s" "file://$d/web/x" 2>&1); [ "$v" = "$d/cache/x" ] || echo "right file refused: $v"
  echo changed > "$d/cache/x"; RESERVE_SIGNEE=$d/cache sh "$1" prendre "$s" "file://$d/web/x" >/dev/null 2>&1 && echo "changed file accepted"
  [ ! -e "$d/cache/x" ] || echo "changed file kept"
}
v=$(prend "$u/demarrage-signe.sh"); [ -z "$v" ] && ok "signed startup: a file with other bytes is refused and erased" || ko "demarrage-signe.sh prendre: $v"
sed 's/^  echo "$1  $_f" | sha256sum .*/  :/' "$u/demarrage-signe.sh" > "$d/s"; [ -n "$(prend "$d/s")" ] || a="$a [file kept without its sha256]"
# The signed kernel's package, MADE from small files: the copy of the last build leaves pacman's cache, Arch's own stays.
mkdir -p "$d/x/outils/cle-usb" "$d/n/lib/modules/7.1-2.fc9.x86_64/kernel" "$d/pac"; (cd "$d/n" && echo k > lib/modules/7.1-2.fc9.x86_64/vmlinuz && bsdtar -cf "$d/web/noyau.rpm" lib && echo s > shimx64.efi && bsdtar -cf "$d/web/shim.rpm" shimx64.efi)
printf 'sha=%s\nurl=file://%s\n' "$(sha256sum "$d/web/shim.rpm" | cut -d' ' -f1)" "$d/web/shim.rpm" > "$d/x/outils/poser-shim.sh"
echo "noyau $(sha256sum "$d/web/noyau.rpm" | cut -d' ' -f1) file://$d/web/noyau.rpm" > "$d/x/liste"
noyau() {   # noyau <demarrage-signe.sh>: what is left in the cache, and the package made
  cp "$1" "$d/x/outils/cle-usb/demarrage-signe.sh"; rm -rf "$d/pac" "$d/cle"; mkdir -p "$d/pac"; : > "$d/pac/linux-7.1.2.fc9-1-x86_64.pkg.tar.zst"; : > "$d/pac/linux-7.3.arch1-1-x86_64.pkg.tar.zst"
  CACHE_PACMAN=$d/pac RESERVE_SIGNEE=$d/cache2 LISTE_SIGNEE=$d/x/liste sh "$d/x/outils/cle-usb/demarrage-signe.sh" paquet "$d/cle" 2>&1 | tail -n 1
  ls "$d/pac" "$d/cle" | grep '^linux'
}
veut="signed kernel: 7.1-2.fc9.x86_64 linux-7.1.2.fc9-1-x86_64.pkg.tar.zst linux-7.3.arch1-1-x86_64.pkg.tar.zst "
v=$(noyau "$u/demarrage-signe.sh" | tr '\n' ' '); [ "$v" = "$veut" ] && ok "signed startup: the key is made twice in a row, no kernel of the last build kept" || ko "demarrage-signe.sh paquet: « $v »"
sed 's/^  rm -f "$cache".*/  :/' "$u/demarrage-signe.sh" > "$d/s"; [ "$(noyau "$d/s" | tr '\n' ' ')" != "$veut" ] || a="$a [last build's kernel left in pacman's cache]"
# The menu of the key, MADE: the entries of `blscfg` call load_video, so it is written before they are read.
(cd "$d/n" && echo g > grubx64.efi && bsdtar -cf "$d/web/grub.rpm" grubx64.efi && echo m > mmx64.efi && bsdtar -cf "$d/web/shim.rpm" shimx64.efi mmx64.efi)
menu() {   # menu <demarrage-signe.sh>: the grub.cfg it writes
  cp "$1" "$d/x/outils/cle-usb/demarrage-signe.sh"; rm -rf "$d/cache3" "$d/efi"
  printf 'sha=%s\nurl=file://%s\n' "$(sha256sum "$d/web/shim.rpm" | cut -d' ' -f1)" "$d/web/shim.rpm" > "$d/x/outils/poser-shim.sh"
  echo "grub $(sha256sum "$d/web/grub.rpm" | cut -d' ' -f1) file://$d/web/grub.rpm" > "$d/x/liste2"
  RESERVE_SIGNEE=$d/cache3 LISTE_SIGNEE=$d/x/liste2 sh "$d/x/outils/cle-usb/demarrage-signe.sh" efi "$d/efi" >/dev/null 2>&1; cat "$d/efi/grub.cfg" 2>/dev/null
}
complet() { menu "$1" | awk '/^function load_video [{]/ { f = NR } /^blscfg$/ { b = NR } END { exit !(f && b && f < b) }'; }
complet "$u/demarrage-signe.sh" && ok "signed startup: the menu of the key calls nothing it does not define" || ko "demarrage-signe.sh efi: load_video missing before blscfg (error and ten seconds lost at each start)"
sed "s/ 'function load_video {[^']*'//" "$u/demarrage-signe.sh" > "$d/s"; complet "$d/s" && a="$a [start menu that calls what nobody wrote]"
# 2. The WRITTEN image is read back. sbverify is played by a program that prints the file: here a file IS its signer.
printf '#!/bin/sh\ncat "$2"\n' > "$d/bin/sbverify"; chmod +x "$d/bin/sbverify"
image() {   # image <signer of BOOTX64.EFI>: a disk whose second partition is the EFI one
  truncate -s 12M "$d/i"; printf 'label: gpt\nstart=2048,size=2048\nstart=4096,size=16384,type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B\n' | sfdisk -q "$d/i" >/dev/null 2>&1
  o="$d/i@@$((4096 * 512))"; mformat -i "$o" -T 16384 -h 64 -s 32 :: && mmd -i "$o" ::/EFI ::/EFI/BOOT ::/arch ::/arch/boot ::/arch/boot/x86_64
  p() { echo "$2" > "$d/k/f"; mcopy -i "$o" "$d/k/f" "::$1"; }
  p /EFI/BOOT/BOOTX64.EFI "$1"; p /EFI/BOOT/grubx64.efi fedora-signer; p /EFI/BOOT/mmx64.efi fedora; p /EFI/BOOT/grub.cfg blscfg
  p /arch/boot/x86_64/vmlinuz-linux "Fedora Secure Boot Signer"
}
relit() { PATH=$d/bin:$PATH sh "$1" verifier "$d/i" 2>&1; }
image "Microsoft Windows UEFI Driver Publisher"; v=$(relit "$u/demarrage-signe.sh"); image systemd-boot; w=$(relit "$u/demarrage-signe.sh")
if has "$v" "startup chain signed" && has "$w" "BOOTX64.EFI not signed"; then ok "signed startup: the written image is read back, an unsigned first file is refused"; else ko "demarrage-signe.sh verifier: « $v » then « $w »"; fi
sed 's/^    sbverify --list .*/    :/' "$u/demarrage-signe.sh" > "$d/s"; has "$(relit "$d/s")" "startup chain signed" && : || a="$a [unsigned startup accepted]"
juste() { avant "$1" 'demarrage-signe[.]sh" verifier' 'mv -f .*coquille[.]iso"'; }
juste "$f" && ok "signed startup: checked before the image takes its name" || ko "cle-usb.sh: the image is not checked before it is written in place"
grep -v 'demarrage-signe[.]sh" verifier' "$f" > "$d/s"; juste "$d/s" && a="$a [image written before it is checked]"
# 3. The PC's key: nothing with Secure Boot off; with it, a code any owner can type on the firmware's US keyboard.
printf '%s\n' '#!/bin/sh' 'echo "$*" >> "$TRACE"' 'case $1 in --sb-state) echo "SecureBoot $ETAT" ;; --generate-hash=*) echo hash ;; --import) [ -s "$4" ] && [ "$REFUSE" = no ] ;; esac' > "$d/bin/mokutil"; chmod +x "$d/bin/mokutil"
pose() {   # pose <cle-du-pc.sh> <enabled|disabled> <no|yes: the PC refuses>: what the assistant reads
  : > "$d/trace"; TRACE=$d/trace ETAT=$2 REFUSE=$3 PATH=$d/bin:$PATH sh "$1" "$d/web/x" 2>&1
}
cle() {   # cle <cle-du-pc.sh>: what is wrong
  [ -z "$(pose "$1" disabled no)" ] && ! grep -q import "$d/trace" || echo "a key asked with Secure Boot off"
  # Sixty codes: a letter of another place (q, w, y, z, a, m) or read for another (i, l, j, o) cannot hide.
  n=0; : > "$d/codes"; while [ $n -lt 60 ]; do pose "$1" enabled no >> "$d/codes"; n=$((n + 1)); done
  [ "$(grep -cxE 'NOTE: startup code [bcdefghknprstuvx]{8}' "$d/codes")" = 60 ] || echo "a code its owner cannot type"
  grep -qx -- '--timeout -1' "$d/trace" || echo "the screen gives up after ten seconds"
  [ "$(pose "$1" enabled yes)" = "NOTE: the PC refused the startup key" ] || echo "a refusal is not said"
}
v=$(cle "$u/cle-du-pc.sh"); [ -z "$v" ] && ok "signed startup: this PC's key asked only with Secure Boot on, with a code typed the same everywhere" || ko "cle-du-pc.sh: $v"
sed 's/bcdefghknprstuvx/a-z/' "$u/cle-du-pc.sh" > "$d/s"; has "$(cle "$d/s")" "cannot type" || a="$a [code that needs another keyboard]"
sed 's/ && mokutil --timeout -1//' "$u/cle-du-pc.sh" > "$d/s"; has "$(cle "$d/s")" "ten seconds" || a="$a [screen that gives up]"
grep -v 'sb-state' "$u/cle-du-pc.sh" > "$d/s"; has "$(cle "$d/s")" "Secure Boot off" || a="$a [key asked with Secure Boot off]"
# The two lines the assistant looks for are the ones that script prints, and the installer calls it.
v=""; for m in 'NOTE: startup code ' 'NOTE: the PC refused the startup key'; do for g in cle-du-pc.sh assistant.sh; do has "$(cat "$u/$g")" "$m" || v="$v [$g: $m]"; done; done
appelle "$racine/outils/installer.sh" 'cle-du-pc[.]sh" "[$]m/efi/MOK[.]cer"' || v="$v [installer.sh never calls it]"
[ -z "$v" ] && ok "signed startup: installer, key and assistant speak the same words" || ko "startup code lost on the way:$v"
# 4. The trial reads the code like its owner, on the screen: every letter drawn with the console font, then read back.
cat > "$d/lit.py" <<'PY'
import gzip, importlib.util, sys
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("essai", sys.argv[1])
e = importlib.util.module_from_spec(spec)
spec.loader.exec_module(e)
known = e.glyphs(gzip.open(e.FONT).read())
drawn = {c: g for g, c in known.items()}
text = "bcdefghknprstuvx"
cells = [bytes(16)] + [drawn[c] for c in text] + [bytes(14) + b"\xff\xff"]  # an empty cell, the code, the cursor
rgb = b"".join(b"\7\7\7" if c[r] >> (7 - b) & 1 else b"\0\0\0" for r in range(16) for c in cells for b in range(8))
print(e.words(8 * len(cells), 16, rgb, known) == [text])
PY
lit() { python3 -I "$d/lit.py" "$1" 2>&1 | tail -n 1; }
v=$(lit "$u/essai.py"); [ "$v" = True ] && ok "signed startup: the trial reads every letter of a code on the screen" || ko "essai.py does not read the console font: $v"
sed 's/<< (7 - b)/<< b/' "$u/essai.py" > "$d/s.py"; [ "$(lit "$d/s.py")" != True ] || a="$a [code misread on the screen]"
sed '/setdefault(CURSOR_CELL/d' "$u/essai.py" > "$d/s.py"; [ "$(lit "$d/s.py")" != True ] || a="$a [cursor taken for a foreign letter]"
rm -rf "$d"
[ -z "$a" ] && ok "signed startup guard seen red on its sabotages" || ko "signed startup guard BLIND:$a"
[ "$rouge" = 0 ] && memo_garder cle-demarrage-signe "$km" vert
exit $rouge
