#!/bin/sh
# THE INSTALL KEY STARTS WITH SECURE BOOT ON, WITH NOTHING TO DO ON THE PC (23/12/2026: « it works on their machine »).
# Every PC trusts Microsoft; Microsoft signed Fedora's shim; that shim trusts Fedora's GRUB and Fedora's kernel. So the
# key carries those three files AS THEY ARE, and the rest of the live stays Arch: no key of ours to enrol before installing.
# Usage: sh demarrage-signe.sh prendre <sha256> <url>   prints the path of the checked file (kept in /var/cache/shim)
#        sh demarrage-signe.sh paquet <folder>           a pacman repository `cle`: the package `linux` = Fedora's kernel
#        sh demarrage-signe.sh efi <EFI/BOOT folder>     GRUB, MokManager and grub.cfg (BOOTX64.EFI comes from `paquet`)
#        sh demarrage-signe.sh verifier <iso>            reads the written image back: each file's signature
# 🛑 Never a file built or signed here in this chain: shim would refuse it on every PC but ours.
# 🛑 PINNED by sha256 (demarrage-signe.txt), never « the latest »: a new version = new line + the key's trial (essai.sh).
# 🛑 grub.cfg writes NO boot option: Fedora's GRUB reads the entry archiso already writes (loader/entries, `blscfg`).
# Known, not done here: a PC that received a revocation newer than Fedora's own GRUB (shim's SbatLevel_Variable.txt)
# refuses the key as it refuses Fedora's; the guide's way out (Secure Boot off) stays for it.
set -eu
ici=$(cd "$(dirname "$0")" && pwd); reserve=${RESERVE_SIGNEE:-/var/cache/shim}; liste=${LISTE_SIGNEE:-$ici/demarrage-signe.txt}
cache=${CACHE_PACMAN:-/var/cache/pacman/pkg}
refus() { echo "REFUSED: $*" >&2; exit 2; }
prendre() {
  _f=$reserve/$(basename "$2"); mkdir -p "$reserve"
  [ -f "$_f" ] || { curl -sfL -o "$_f.part" "$2" && mv "$_f.part" "$_f"; } || refus "download impossible ($2)"
  echo "$1  $_f" | sha256sum -c - >/dev/null 2>&1 || { rm -f "$_f"; refus "unexpected sha256: $(basename "$2") erased"; }
  echo "$_f"
}
ouvrir() {   # ouvrir <word of the list> <target>: that package's files
  grep "^$1 " "$liste" > /dev/null || refus "no « $1 » in $liste"
  grep "^$1 " "$liste" | while read -r _ s u; do f=$(prendre "$s" "$u") && bsdtar -xf "$f" -C "$2" || exit 1; done || refus "« $1 » not opened"
}
shim() {   # shim <target>: the shim poser-shim.sh pins (url and sha256 READ there, never written twice)
  p=$ici/../poser-shim.sh; f=$(prendre "$(sed -n 's/^sha=//p' "$p")" "$(sed -n 's/^url=//p' "$p")") && bsdtar -xf "$f" -C "$1" || refus "shim not opened"
}
trouver() { _t=$(find "$1" -name "$2" | head -n 1); [ -n "$_t" ] && echo "$_t" || refus "$2 not in the package"; }
paquet() {
  t=$(mktemp -d); trap 'rm -rf "$t"' EXIT; mkdir -p "$t/r" "$t/p/usr/lib" "$t/p/usr/share/coquille-cle" "$t/p/usr/share/libalpm/hooks" "$1"
  ouvrir noyau "$t/r"; shim "$t/r"
  mv "$t/r/lib/modules" "$t/p/usr/lib/modules"; v=$(ls "$t/p/usr/lib/modules"); m=$t/p/usr/lib/modules/$v
  [ -s "$m/vmlinuz" ] && [ -d "$m/kernel" ] || refus "one kernel expected, with its modules: « $v »"
  echo linux > "$m/pkgbase"   # mkinitcpio's own hook then treats it like Arch's kernel (vmlinuz-linux, its initramfs)
  install -m 644 "$(trouver "$t/r" shimx64.efi)" "$t/p/usr/share/coquille-cle/shimx64.efi"
  # archiso writes systemd-boot as BOOTX64.EFI, from the live: the file a PC starts first must be Microsoft's shim.
  printf '%s\n' '[Trigger]' 'Operation = Install' 'Type = Package' 'Target = linux' '[Action]' 'Description = Signed startup of the key' 'When = PostTransaction' \
    'Exec = /usr/bin/install -m644 /usr/share/coquille-cle/shimx64.efi /usr/lib/systemd/boot/efi/systemd-bootx64.efi' > "$t/p/usr/share/libalpm/hooks/95-coquille-cle.hook"
  printf '%s\n' 'pkgname = linux' 'pkgbase = linux' "pkgver = $(echo "$v" | sed 's/[.]x86_64$//; s/-/./g')-1" 'pkgdesc = Fedora kernel, signed: the install key only' \
    'url = https://fedoraproject.org' "builddate = $(date +%s)" 'packager = coquille' "size = $(du -sb "$t/p" | cut -f1)" 'arch = x86_64' 'license = GPL-2.0-only' \
    'depend = coreutils' 'depend = initramfs' 'depend = kmod' > "$t/p/.PKGINFO"
  # 🛑 Same name, other bytes at each build: pacman refuses the copy the last build left in its cache (« corrupted »),
  #    so one key out of two failed (23/12/2026). Every such copy goes, older versions too: the cache never grows with them.
  rm -f "$cache"/linux-*.fc[0-9]*-x86_64.pkg.tar.zst
  f=$1/linux-$(sed -n 's/^pkgver = //p' "$t/p/.PKGINFO")-x86_64.pkg.tar.zst
  (cd "$t/p" && bsdtar --uid 0 --gid 0 --uname root --gname root -cf - .PKGINFO usr) | zstd -q -T0 -3 -f -o "$f"
  repo-add -q "$1/cle.db.tar.zst" "$f" >/dev/null
  echo "signed kernel: $v"
}
efi() {
  t=$(mktemp -d); trap 'rm -rf "$t"' EXIT; ouvrir grub "$t"; shim "$t"; mkdir -p "$1"
  install -m 644 "$(trouver "$t" grubx64.efi)" "$(trouver "$t" mmx64.efi)" "$1/"
  # 🛑 `blscfg` writes entries that call `load_video`, a function every Fedora grub.cfg defines: without it, an error on
  #    the screen and « Press any key », ten seconds lost at each start of the key (seen 23/12/2026).
  printf '%s\n' 'set timeout=2' 'function load_video { set gfxpayload=keep; }' 'blscfg' > "$1/grub.cfg"
}
verifier() {   # what a PC will read: the FAT partition of the image, never the folders it was made from
  t=$(mktemp -d); trap 'rm -rf "$t"' EXIT; mal=""
  d=$(sfdisk -d "$1" 2>/dev/null | sed -n 's/.*start= *\([0-9]*\),.*C12A7328-F81F-11D2-BA4B-00A0C93EC93B.*/\1/p' | head -n 1); [ -n "$d" ] || refus "no EFI partition in $1"
  while read -r chemin signataire; do
    n=$(basename "$chemin"); mcopy -n -i "$1@@$((d * 512))" "::$chemin" "$t/$n" 2>/dev/null || { mal="$mal [$chemin missing]"; continue; }
    sbverify --list "$t/$n" 2>/dev/null | grep -q "$signataire" || mal="$mal [$chemin not signed by « $signataire »]"
  done <<FIN
/EFI/BOOT/BOOTX64.EFI Microsoft Windows UEFI Driver Publisher
/EFI/BOOT/grubx64.efi fedora-signer
/EFI/BOOT/mmx64.efi fedora
/arch/boot/x86_64/vmlinuz-linux Fedora Secure Boot Signer
FIN
  mcopy -n -i "$1@@$((d * 512))" ::/EFI/BOOT/grub.cfg "$t/grub.cfg" 2>/dev/null || mal="$mal [grub.cfg missing]"
  [ -z "$mal" ] || refus "the key would not start with Secure Boot on:$mal"
  echo "startup chain signed: Microsoft, then Fedora"
}
case ${1:-} in
  prendre) prendre "$2" "$3" ;;
  paquet) paquet "$2" ;;
  efi) efi "$2" ;;
  verifier) verifier "$2" ;;
  *) echo "usage: sh $0 prendre <sha256> <url> | paquet <folder> | efi <folder> | verifier <iso>"; exit 2 ;;
esac
