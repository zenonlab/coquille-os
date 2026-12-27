#!/bin/sh
# THE SCREEN THAT ASKS FOR THE PHRASE OF THE ENCRYPTED DISK (27/12/2026), in the language and the colours of the OS.
# GRUB's own question is English, white on black, and names the disk by its number. This one is ours: a font, a script and
# the texts, EMBEDDED in GRUB's signed file (a small archive GRUB calls « memdisk »): nothing can be read from the disk yet.
# Usage (root, after grub-install, before the signature by sbctl):
#   sh outils/grub-phrase.sh <target root> <modules> <locale>
# 🛑 The key that checks every file GRUB reads stays embedded, and the files of the archive carry their own signature:
#    check_signatures is never lowered, not even for one line.
# 🛑 Whatever fails on the way to the drawn screen (no font, no picture mode) falls back to the plain text of the
#    firmware: the phrase is ALWAYS asked. The keyboard is the firmware's (disque-chiffre.sh stores the phrase for it).
set -eu
ici=$(cd "$(dirname "$0")" && pwd)
m=${1:?"target root"}; mods=${2:?"modules"}; langue=${3:?"locale"}
g=/var/lib/grub-gpg; image=$m/efi/EFI/BOOT/BOOTX64.EFI; load=$m/boot/grub/x86_64-efi/load.cfg
police=/usr/share/fonts/TTF/JetBrainsMonoNerdFont-Regular.ttf
refus() { echo "REFUSED: $*" >&2; exit 2; }
[ -s "$image" ] && [ -s "$load" ] || refus "GRUB is not installed yet"
textes=$ici/cle-usb/textes.${langue%%_*}.txt; [ -s "$textes" ] || textes=$ici/cle-usb/textes.en.txt
# mot <name>: this text, safe between the double quotes of a GRUB script.
mot() { sed -n "s/^$1=//p" "$textes" | sed 's/[\\"$]/\\&/g'; }
# lignes <name>: this text as GRUB lines with our margin; GRUB cuts a long line itself, without any margin.
lignes() { sed -n "s/^$1=//p" "$textes" | fold -s -w 44 | sed 's/ *$//; s/[\\"$]/\\&/g; s/.*/  echo "    &"/'; }
uuid=$(sed -n 's/^cryptomount -u \([0-9a-f-]*\).*/\1/p' "$load"); [ -n "$uuid" ] || refus "GRUB knows no encrypted disk"
# Where GRUB finds its files once the disk is open: asked to GRUB's own tool (a btrfs subvolume is part of the path).
chemin=$(arch-chroot "$m" grub-mkrelpath /boot/grub) && [ -n "$chemin" ] || refus "the folder of GRUB has no path"
t=$(mktemp -d -p "${m%/}/root"); trap 's=$?; set +e; rm -rf "$t"; exit $s' EXIT
r=${t#"${m%/}"}; mkdir -p "$t/a/fonts"
cat > "$t/a/phrase.cfg" <<FIN
if loadfont (memdisk)/fonts/phrase.pf2; then
  set gfxmode=auto
  terminal_output gfxterm
  background_color "#1a1b26"
fi
set color_normal=light-gray/black
set essai=0
while true; do
  clear
  echo; echo; echo; echo
  set color_normal=light-cyan/black
$(lignes demarrage_titre)
  set color_normal=light-gray/black
  echo
$(lignes demarrage_aide)
  echo
  if [ "\$essai" = 1 ]; then
    set color_normal=yellow/black
$(lignes demarrage_refus)
    set color_normal=light-gray/black
    echo
  fi
  echo -n "    $(mot demarrage_invite) "
  read --silent phrase
  echo
  echo
$(lignes demarrage_ouvre)
  if cryptomount -u $uuid -p "\$phrase"; then break; fi
  set essai=1
done
unset phrase
unset essai
clear
terminal_output console
set root=cryptouuid/$(echo "$uuid" | tr -d -)
set prefix=(\$root)$chemin
configfile \$prefix/grub.cfg
FIN
# The letters of the languages the OS speaks, no more: Latin, Greek, Cyrillic, the signs of a sentence.
cp "$m$police" "$t/police.ttf" 2>/dev/null || refus "the font of the desktop is not in the target ($police)"
arch-chroot "$m" grub-mkfont -s 26 -n "Phrase" -r 0x20-0x7e,0xa0-0x17f,0x370-0x52f,0x2010-0x2026 -o "$r/a/fonts/phrase.pf2" "$r/police.ttf" >/dev/null 2>&1 \
  || refus "font of the phrase screen not made"
for f in phrase.cfg fonts/phrase.pf2; do
  arch-chroot "$m" gpg --homedir "$g" --batch --yes --ignore-valid-from --ignore-time-conflict --detach-sign -o "$r/a/$f.sig" "$r/a/$f" 2>/dev/null \
    || refus "$f not signed"
done
(cd "$t/a" && bsdtar --format ustar --uid 0 --gid 0 -cf ../memdisk.tar ./*) || refus "archive not made"
bsdtar -tf "$t/memdisk.tar" | sed 's|^[.]/||' | grep -qx 'phrase.cfg.sig' || refus "archive without its signature"
printf '%s\n' 'normal (memdisk)/phrase.cfg' > "$t/debut.cfg"
# The same key, SBAT and lock option as grub-install, plus what the screen needs.
# shellcheck disable=SC2086 # modules, several words
arch-chroot "$m" grub-mkimage -O x86_64-efi -o "$r/grub.efi" -c "$r/debut.cfg" -m "$r/memdisk.tar" -p '(memdisk)/' \
  --pubkey "$g/grub.pub" --sbat "$g/sbat.csv" --disable-shim-lock \
  $mods memdisk tar gfxterm gfxterm_background font read 2> "$t/erreur" || refus "GRUB not made: $(tail -n 1 "$t/erreur")"
install -m 700 "$t/grub.efi" "$image"
echo "phrase screen: in $(basename "$textes" .txt | cut -d. -f2), embedded in GRUB"
