#!/bin/sh
# Graphics drivers chosen BY THE KERNEL, never by a name (14/12/2026, doc coquille-pilotes-graphiques.md, guard 151).
# Usage: pilotes-graphiques.sh <target root> [<pci modalias>...]   (modaliases read on Windows by installer-linux.ps1:
# WSL sees no real card). For each card: the TARGET's `linux` kernel says which module takes it (modprobe -R on its
# modalias); a line of pilotes-graphiques.txt for that module installs its packages in the target, then the kernel is
# asked AGAIN: the line's new module takes the card ⇒ kept; it does not (card too old for it) ⇒ packages REMOVED.
# 🛑 NEVER keep the packages without that second answer: nvidia-utils blacklists the in-kernel module, a card the new
#    module refuses would then have NO driver (black screen at the 1st boot, nothing on screen to repair it).
# 🛑 NEVER name a maker, a model or a module here: the table is the data (guard 150 judges this file).
# CONF_PACMAN (from the install USB key, installer.sh): packages taken by pacstrap with that config, never the network.
# Then, for the module that takes the card in the END, its companions (« avec » lines: Vulkan, video decoding).
# Test seams (guard 151 only): MODPROBE, CHROOT and PACSTRAP replace modprobe, arch-chroot and pacstrap.
set -eu
m=$1; shift
table="$(dirname "$0")/pilotes-graphiques.txt"
modprobe_=${MODPROBE:-modprobe}; chroot_=${CHROOT:-arch-chroot}
# The kernel of package `linux` (its modules directory holds pkgbase), never the first directory found (linux-lts too).
noyau=''
for d in "$m"/usr/lib/modules/*/; do
  [ "$(cat "$d/pkgbase" 2>/dev/null)" = linux ] && noyau=$(basename "$d")
done
[ -n "$noyau" ] || { echo "REFUSED: no kernel of package linux in $m/usr/lib/modules"; exit 2; }
poser() {   # poser <packages...>: into the target, from the key's packages (CONF_PACMAN) or the target's own repositories
  if [ -n "${CONF_PACMAN:-}" ]; then "${PACSTRAP:-pacstrap}" -C "$CONF_PACMAN" -c "$m" "$@" >/dev/null
  else "$chroot_" "$m" pacman -S --needed --noconfirm "$@" >/dev/null; fi
}
prend() { "$modprobe_" -d "$m" -S "$noyau" -R "$1" 2>/dev/null | tr '\n' ' '; }   # prend <modalias>: modules, one line
compagnons() {   # compagnons <modalias>: packages the table wants beside the module that takes this card now
  for mod in $(prend "$1"); do sed -n "s/^avec $mod //p" "$table"; done | tr '\n' ' '
}
gardes=''
for carte in "$@"; do
  avant=$(prend "$carte")
  # First table line whose first word is one of the modules the kernel binds today.
  ligne=$(grep -vE '^[[:space:]]*(#|$)|^(fichier|avec) ' "$table" | while read -r mod reste; do
    case " $avant " in *" $mod "*) echo "$mod $reste"; break ;; esac
  done)
  if [ -z "$ligne" ]; then echo "graphics $carte: in-kernel driver kept (${avant:-no module})"; continue; fi
  apres=$(echo "$ligne" | cut -d' ' -f2); paquets=$(echo "$ligne" | cut -d' ' -f3-)
  # shellcheck disable=SC2086
  poser $paquets
  case " $(prend "$carte") " in
    *" $apres "*) gardes="$gardes $apres"; echo "graphics $carte: $apres installed ($paquets)"
       # Files of the table for the KEPT module only (vendor profile of the compositor: VRAM at rest).
       grep -E "^fichier $apres " "$table" | while read -r _ _ dest source; do
         install -Dm644 "$(dirname "$0")/$source" "$m/$dest"; echo "graphics: /$dest laid for $apres"
       done ;;
    *) # 🛑 Packages another card already KEPT stay (removing them would take that card's driver): this card is then
       #    said driverless, never silently.
       case " $gardes " in
         *" $apres "*) echo "graphics $carte: WITHOUT DRIVER: $apres does not take it and stays for another card" ;;
         *) # shellcheck disable=SC2086
            "$chroot_" "$m" pacman -Rns --noconfirm $paquets >/dev/null
            echo "graphics $carte: $apres does not take this card, packages removed, in-kernel driver kept (${avant})" ;;
       esac ;;
  esac
done
# Once every card has its module: a card's companions never depend on the order of the cards.
for carte in "$@"; do
  avec=$(compagnons "$carte")
  # shellcheck disable=SC2086
  [ -z "$avec" ] || { poser $avec; echo "graphics $carte: with $avec"; }
done
