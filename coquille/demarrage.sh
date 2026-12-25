#!/bin/sh
# Which system starts: Windows or Linux (09/12/2026, operator: « choose without the F11 menu »). Run as ROOT by
# `pkexec /usr/lib/coquille/demarrage.sh …` (polkit action fr.coquille.demarrage), from the launcher (power mode
# « Restart into Windows ») and Settings > Power (« System started by default »). Reader: coquille/src/boot_choice.rs.
#   windows                 UEFI BootNext = the Windows entry (ONE boot), then reboot. Exit 3 if no Windows entry.
#   defaut windows|linux    UEFI BootOrder: that entry first (the others keep their order). Linux entry absent ⇒
#                           created with `--create-only` (never `--create`: it reorders BootOrder by itself).
# 🛑 The FIRMWARE chooses, never GRUB: our GRUB enforces GPG signatures, a Windows chainload would need a .sig on the
#    Windows ESP that Windows Update rewrites. Tool = efibootmgr (man efibootmgr(8), version 18).
# 🛑 Entries found by their LOADER PATH, never by their name: Windows = \EFI\Microsoft\Boot\bootmgfw.efi; Linux =
#    \EFI\BOOT\BOOTX64.EFI on the partition mounted at /efi (its PARTUUID). Same rule as boot_choice.rs.
# Codes: 2 argument refused, 3 entry missing, 4 no UEFI (BIOS boot).
set -eu
[ -d "${EFIVARFS_PATH:-/sys/firmware/efi/efivars}" ] || { echo "no UEFI variables" >&2; exit 4; }
# `efibootmgr -v` lines: `Boot0003* Linux	HD(1,GPT,<partuuid>,…)/\EFI\BOOT\BOOTX64.EFI` (version 18; older ones wrapped the
# path in `File(…)`). 🛑 Only the PATH is looked for, never what surrounds it: the wrapper was, and no entry was ever found
# (25/12/2026, guard 220 plays this script with the real tool). awk compares in lower case.
entree_windows() {
  efibootmgr -v | awk 'index(tolower($0), "\\efi\\microsoft\\boot\\bootmgfw.efi") && /^Boot[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]/ { print substr($0, 5, 4); exit }'
}
partuuid_efi() {
  findmnt -no PARTUUID /efi | tr 'A-Z' 'a-z'
}
entree_linux() {
  p=$(partuuid_efi)
  [ -n "$p" ] || return 0
  efibootmgr -v | awk -v p="$p" 'index(tolower($0), p) && index(tolower($0), "\\efi\\boot\\bootx64.efi") && /^Boot[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]/ { print substr($0, 5, 4); exit }'
}
creer_linux() {
  src=$(findmnt -no SOURCE /efi)
  nom=$(basename "$src")
  disque=/dev/$(lsblk -no PKNAME "$src")
  part=$(cat "/sys/class/block/$nom/partition")
  efibootmgr -q --create-only --disk "$disque" --part "$part" --label Linux --loader '\EFI\BOOT\BOOTX64.EFI'
  entree_linux
}
# BootOrder with $1 first, the others in their order.
premier() {
  ordre=$(efibootmgr | sed -n 's/^BootOrder: //p')
  reste=$(printf '%s' "$ordre" | tr ',' '\n' | grep -vix "$1" | paste -sd, -)
  if [ -n "$reste" ]; then echo "$1,$reste"; else echo "$1"; fi
}
case "${1:-}" in
  windows)
    w=$(entree_windows)
    [ -n "$w" ] || { echo "no Windows boot entry" >&2; exit 3; }
    efibootmgr -q --bootnext "$w"
    exec systemctl reboot
    ;;
  defaut)
    case "${2:-}" in
      windows) e=$(entree_windows) ;;
      linux) e=$(entree_linux); [ -n "$e" ] || e=$(creer_linux) ;;
      *) echo "usage: demarrage.sh defaut windows|linux" >&2; exit 2 ;;
    esac
    [ -n "$e" ] || { echo "no $2 boot entry" >&2; exit 3; }
    efibootmgr -q --bootorder "$(premier "$e")"
    ;;
  *) echo "usage: demarrage.sh windows | defaut windows|linux" >&2; exit 2 ;;
esac
