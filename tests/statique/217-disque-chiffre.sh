#!/bin/sh
# THE ENCRYPTED DISK (24/12/2026, doc coquille-disque-chiffre.md): outils/disque-chiffre.sh PLAYED with a fake cryptsetup.
# Refused: a phrase the firmware's American keyboard cannot type; the phrase on a command line; a phrase stored only as
# written (an AZERTY owner locked out of their PC); a computation GRUB cannot hold; a disk the kernel cannot open alone.
# The screen that asks for it (outils/grub-phrase.sh, 27/12/2026) is PLAYED too: in the PC's language, every file signed, the
# key that checks them embedded, a wrong phrase asked again.
# couvre: outils/disque-chiffre.sh outils/grub-phrase.sh outils/cle-usb/textes.en.txt outils/cle-usb/textes.fr.txt outils/installer.sh outils/cle-usb/assistant.sh
# sabotage: empty phrase accepted ; AltGr accepted ; phrase stored as written only ; computation left to cryptsetup ; phrase as an argument ; key of the kernel readable ; phrase judged after a write ; packages before the key ; disk left open ; phrase not judged by the assistant ; screen in another language ; screen without its key ; file of the screen unsigned ; wrong phrase never asked again ; signatures lowered ; screen made after the signature
. "$(dirname "$0")/commun.sh"
s=$racine/outils/disque-chiffre.sh; i=$racine/outils/installer.sh; d=$(mktemp -d); a=""; mkdir -p "$d/bin"
# The fake: what it was asked, and what the key files held, by slot.
cat > "$d/bin/cryptsetup" <<'FAUX'
#!/bin/sh
echo "$*" >> "$FAUX_D/appels"
case $1 in
  luksUUID) echo 1111-2222 ;;
  luksFormat|luksAddKey) c=; while [ $# -gt 0 ]; do [ "$1" = --key-slot ] && c=$2; f=$1; shift; done; cat "$f" > "$FAUX_D/case$c" ;;
esac
FAUX
chmod +x "$d/bin/cryptsetup"
# One run of xkbcli per sign: the table of a keyboard is made once, the script under trial reads it.
sed -n '/^touches()/,/^}/p' "$s" > "$d/touches.sh"
( . "$d/touches.sh"; touches fr "" > "$d/fr" & touches us "" > "$d/us"; wait )
copie() { sed 's|^touches() {.*|touches() { cat "'"$d"'/$1"; return; }\nancien() {|' "$1" > "$2"; }
juge() {   # juge <disque-chiffre.sh>: what differs from the truth
  copie "$1" "$d/c.sh"; rm -f "$d"/case? "$d/appels"; rm -rf "$d/racine"; mkdir -p "$d/racine/etc" "$d/etat"
  sed -i "s|/run/coquille-chiffre|$d/etat|g; s|\[ -b \"\$p\" \]|[ -n \"\$p\" ]|; s|^    modprobe .*||" "$d/c.sh"
  for x in 'Azerty le 24=0' '=2' 'court=2' 'abc@defgh=2' 'abc<defgh=2' 'abc€defgh=2'; do
    printf '%s\n' "${x%=*}" | sh "$d/c.sh" juger fr///fr 2>/dev/null; [ $? = "${x##*=}" ] || echo "phrase « ${x%=*} » badly judged"
  done
  sh "$d/c.sh" juger fr///fr < /dev/null 2>/dev/null && echo "no phrase at all taken for one"
  printf 'Azerty mw 24;\n' | FAUX_D=$d PATH="$d/bin:$PATH" sh "$d/c.sh" poser "$d/disque" fr///fr > "$d/sortie" 2>&1 || echo "poser fails: $(tail -n 1 "$d/sortie")"
  [ "$(cat "$d/case0" 2>/dev/null)" = 'Qwerty ;z @$,' ] || echo "GRUB cannot open the disk: slot 0 is « $(cat "$d/case0" 2>/dev/null) »"
  [ "$(cat "$d/case1" 2>/dev/null)" = 'Azerty mw 24;' ] || echo "the phrase as written opens nothing"
  [ "$(stat -c %s "$d/case2" 2>/dev/null)" = 64 ] || echo "no key for the kernel"
  grep -q 'zerty\|werty' "$d/appels" && echo "phrase on a command line"
  [ "$(grep -c -- '--pbkdf argon2id --pbkdf-memory 262144 --pbkdf-parallel 1 --pbkdf-force-iterations 4' "$d/appels")" = 2 ] || echo "computation not the one GRUB can do"
  sh "$d/c.sh" systeme "$d/racine" || echo "systeme fails"
  [ "$(stat -c %a "$d/racine/etc/cryptsetup-keys.d/coquille-root.key" 2>/dev/null)" = 600 ] || echo "the kernel's key is readable by others"
  grep -q '^coquille-root UUID=1111-2222 /etc/cryptsetup-keys.d/coquille-root.key ' "$d/racine/etc/crypttab.initramfs" || echo "the kernel is not told what to open"
  ( HOOKS=(); FILES=(); . "$d/racine/etc/mkinitcpio.conf.d/coquille-chiffre.conf"; [ "${HOOKS[*]} ${FILES[*]}" = "sd-encrypt /etc/cryptsetup-keys.d/coquille-root.key" ] ) 2>/dev/null || echo "first image without what opens the disk"
}
v=$(juge "$s"); [ -z "$v" ] && ok "encrypted disk: same keys for GRUB, the owner and the kernel, no phrase on a command line" || ko "disque-chiffre.sh: $v"
sab() { sed "$2" "$s" > "$d/s"; [ "$(cat "$d/s")" != "$(cat "$s")" ] && [ -n "$(juge "$d/s")" ] || a="$a [$1]"; }
sab "empty phrase accepted" 's/END { if (!NR) exit 3 }//'
sab "a sign without its key accepted" 's/if (!(c\[i\] in touche).*exit 3; //'
sab "phrase stored as written only" "s/printf '%s' \"[\$]grub\" > /printf '%s' \"\$ecrite\" > /"
sab "computation left to cryptsetup" 's/ --pbkdf-memory 262144//'
sab "phrase as an argument" 's|^    cryptsetup luksFormat|& --label "$ecrite"|'
sab "key of the kernel readable" 's/install -m 600/install -m 644/'
sab "kernel not told" 's|^nom=.*|&; chmod() { :; }|; s|> "$m/etc/crypttab.initramfs"|> /dev/null|'
# AltGr is refused where the table is made: played on the real one.
grep -q '^64 ' "$d/fr" && ko "touches: « @ » (AltGr on a French keyboard) taken for a plain key" || ok "encrypted disk: a sign that needs AltGr has no key"
ordre() {   # ordre <installer.sh>: the phrase judged before any write, the key before the packages, the disk closed at the end
  avant "$1" 'disque-chiffre[.]sh" juger' '^sgdisk -n' && avant "$1" 'disque-chiffre[.]sh" poser' '^mkfs[.]btrfs' \
    && avant "$1" 'disque-chiffre[.]sh" systeme' '^pacstrap ' && [ "$(grep -c 'disque-chiffre.sh" fermer' "$1")" -ge 3 ] || echo "encryption steps out of order"
}
v=$(ordre "$i"); [ -z "$v" ] && ok "installer: phrase judged before any write, key before the packages, disk closed" || ko "installer.sh: $v"
sed '/disque-chiffre.sh" juger/d' "$i" > "$d/s"; [ -n "$(ordre "$d/s")" ] || a="$a [phrase judged after a write]"
sed '/disque-chiffre.sh" systeme/d' "$i" > "$d/s"; [ -n "$(ordre "$d/s")" ] || a="$a [packages before the key]"
sed 's/; sh "[$]ici\/disque-chiffre.sh" fermer$//' "$i" > "$d/s"; [ -n "$(ordre "$d/s")" ] || a="$a [disk left open]"
dit() { appelle "$1" 'disque-chiffre[.]sh" juger "[$]clavier"' || echo "the assistant takes any phrase"; }
v=$(dit "$racine/outils/cle-usb/assistant.sh"); [ -z "$v" ] && ok "key: a phrase that cannot be typed at the start is said at once" || ko "assistant.sh: $v"
sed 's/juger "[$]clavier"/juger us/' "$racine/outils/cle-usb/assistant.sh" > "$d/s"; [ -n "$(dit "$d/s")" ] || a="$a [phrase not judged by the assistant]"
# The screen: GRUB's tools are fakes that keep what they were given; its script is read by GRUB's own checker.
g=$racine/outils/grub-phrase.sh; mkdir -p "$d/g"
faux() { printf '#!/bin/sh\n%s\n' "$2" > "$d/g/$1"; chmod +x "$d/g/$1"; }
faux arch-chroot 'FAUX_M=$1; export FAUX_M; shift; exec "$@"'
faux grub-mkrelpath 'echo /@/boot/grub'
faux grub-mkfont 'while [ $# -gt 1 ]; do [ "$1" = -o ] && echo font > "$FAUX_M$2"; shift; done'
faux gpg 'for x; do f=$x; done; echo sig > "$FAUX_M$f.sig"'
faux grub-mkimage 'echo "$*" > "$FAUX_D/image"; while [ $# -gt 1 ]; do case $1 in -o) echo efi > "$FAUX_M$2" ;; -m) cp "$FAUX_M$2" "$FAUX_D/memdisk.tar" ;; esac; shift; done'
ecran() {   # ecran <grub-phrase.sh>: what is wrong with the screen it makes
  rm -rf "$d/m" "$d/x" "$d/image" "$d/memdisk.tar"; mkdir -p "$d/m/efi/EFI/BOOT" "$d/m/boot/grub/x86_64-efi" "$d/m/root" "$d/m/usr/share/fonts/TTF" "$d/x" "$d/o"
  echo grub > "$d/m/efi/EFI/BOOT/BOOTX64.EFI"; echo 'cryptomount -u 12ab-34 ' > "$d/m/boot/grub/x86_64-efi/load.cfg"; echo p > "$d/m/usr/share/fonts/TTF/JetBrainsMonoNerdFont-Regular.ttf"
  cp "$1" "$d/o/grub-phrase.sh"; [ -e "$d/o/cle-usb" ] || ln -s "$racine/outils/cle-usb" "$d/o/cle-usb"
  FAUX_D=$d PATH="$d/g:$PATH" sh "$d/o/grub-phrase.sh" "$d/m" "normal" fr_FR.UTF-8 > "$d/sortie" 2>&1 || { echo "not made: $(tail -n 1 "$d/sortie")"; return; }
  bsdtar -xf "$d/memdisk.tar" -C "$d/x"; c=$(cat "$d/x/phrase.cfg")
  [ "$(cat "$d/m/efi/EFI/BOOT/BOOTX64.EFI")" = efi ] || echo "GRUB not replaced"
  grub-script-check "$d/x/phrase.cfg" 2>/dev/null || echo "GRUB cannot read it"
  has "$c" "$(sed -n 's/^demarrage_titre=//p' "$racine/outils/cle-usb/textes.fr.txt")" || echo "not in the PC's language"
  has "$c" 'cryptomount -u 12ab-34 ' && has "$c" 'cryptouuid/12ab34' && has "$c" ')/@/boot/grub' || echo "the disk or its folder is not the one GRUB knows"
  has "$c" check_signatures && echo "signatures lowered"
  for x in phrase.cfg fonts/phrase.pf2; do [ -s "$d/x/$x.sig" ] || echo "$x without its signature"; done
  has " $(cat "$d/image")" ' --pubkey /var/lib/grub-gpg/grub.pub' || echo "the key that checks the files is not embedded"
  echo "$c" | awk '/while true/ { b = 1 } /cryptomount/ && b { c = 1 } /set essai=1/ && c { e = 1 } /^done/ && e { o = 1 } END { exit !o }' || echo "a wrong phrase is not asked again"
}
v=$(ecran "$g"); [ -z "$v" ] && ok "screen of the phrase: the PC's language, signed, its key embedded, a wrong phrase asked again" || ko "grub-phrase.sh: $v"
sab_e() { sed "$2" "$g" > "$d/s"; [ "$(cat "$d/s")" != "$(cat "$g")" ] && [ -n "$(ecran "$d/s")" ] || a="$a [$1]"; }
sab_e "screen in another language" 's/^textes=.*; \[/textes=$ici\/cle-usb\/textes.en.txt; [/'
sab_e "screen without its key" 's/--pubkey "[$]g.grub.pub"//'
sab_e "file of the screen unsigned" 's/^for f in phrase.cfg fonts.phrase.pf2; do/for f in phrase.cfg; do/'
sab_e "wrong phrase never asked again" 's/^  set essai=1$/  break/'
sab_e "signatures lowered" 's/^set essai=0$/set check_signatures=no\n&/'
place() { avant "$1" '^ *grub-install |grub-install --target' 'grub-phrase[.]sh" ' && avant "$1" 'grub-phrase[.]sh" ' 'poser-shim[.]sh' || echo "the screen is not made between GRUB and its signature"; }
v=$(place "$i"); [ -z "$v" ] && ok "installer: the screen of the phrase is made before GRUB is signed" || ko "installer.sh: $v"
sed '/grub-phrase.sh/d' "$i" > "$d/s"; [ -n "$(place "$d/s")" ] || a="$a [screen made after the signature]"
rm -rf "$d"
[ -z "$a" ] && ok "encrypted disk guard seen red on its sabotages" || ko "encrypted disk guard BLIND:$a"
exit $rouge
