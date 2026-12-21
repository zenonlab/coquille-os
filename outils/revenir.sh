#!/bin/sh
# ROLLBACK of the system (net 1 of the goal of 01/12/2026), installed in /usr/local/bin/revenir by outils/installer.sh.
# Usage (root): revenir            ⇒ lists the snapshots (number, date, pacman command that created it)
#                revenir <number>   ⇒ the system becomes this snapshot AT THE NEXT STARTUP; /home is never touched.
# ⚠️ Arch wiki method (Snapper, « restoring / to its previous snapshot ») for the FLAT layout (@ mounted by its NAME
#    in fstab and GRUB): `snapper rollback` changes the DEFAULT subvolume, which this layout does not use ⇒ no effect
#    (measured in the VM on 01/12). Here: current @ renamed @casse-<date> (kept, never erased), then @ recreated from the snapshot.
# Starting a snapshot WITHOUT changing anything: GRUB menu « Arch Linux snapshots » (grub-btrfs), read only.
set -eu
[ "$(id -u)" -eq 0 ] || { echo "REFUSED: to be run as root (sudo revenir)"; exit 2; }
# `revenir --device <block device> <number>`: SAME swap, run from the INITRAMFS before the root is mounted (hook
# coquille-essai, next-boot trial of the automatic update, coquille/essai-demarrage.sh): / is not mounted yet, the
# device is given. 🛑 Only busybox tools on this path (mount, mktemp, mv, date) + btrfs: no findmnt, no snapper.
dev=
if [ "${1:-}" = --device ]; then
  [ $# -eq 3 ] || { echo "REFUSED: --device <device> <number>"; exit 2; }
  dev=$2; shift 2
fi
if [ $# -eq 0 ]; then snapper -c root list; echo "Roll back: sudo revenir <number>"; exit 0; fi # not in the initramfs: --device always names a number
n=$1
case $n in *[!0-9]*|'') echo "REFUSED: snapshot number expected"; exit 2;; esac
# Codes (read by Settings > Updates, majs::fin_retour): 0 set for the next startup, 2 usage refusal,
# 3 layout without @ (/ mounted flat: the preview VM, an installation made by hand): NOTHING is touched.
if [ -z "$dev" ]; then
  case ",$(findmnt -no OPTIONS /)," in *,subvol=/@,*) ;; *) echo "REFUSED: / is not the @ subvolume (the installer's layout)"; exit 3;; esac # not in the initramfs: no --device only
  dev=$(findmnt -no SOURCE / | sed 's/\[.*//') # not in the initramfs: no --device only
fi
[ -b "$dev" ] || { echo "REFUSED: $dev is not a block device"; exit 2; }
t=$(mktemp -d); mount -o subvolid=5 "$dev" "$t"
# 🛑 `set +e` first: under set -e a failed umount would end the trap AND replace the exit code read by Settings
#    (majs::end_back) with umount's 32, while the snapshot is set. Guard 125.
trap 's=$?; set +e; umount "$t" && rmdir "$t"; exit $s' EXIT
[ -d "$t/@snapshots/$n/snapshot" ] || { echo "REFUSED: snapshot $n not found (revenir without an argument for the list)"; exit 2; }
casse="@casse-$(date +%Y%m%d-%H%M%S)"
mv "$t/@" "$t/$casse"
# 🛑 Copy failed AFTER the renaming = no @ any more = system that no longer starts: the old @ is PUT BACK (code 4).
btrfs subvolume snapshot "$t/@snapshots/$n/snapshot" "$t/@" >/dev/null || { mv "$t/$casse" "$t/@"; echo "FAILURE: snapshot $n not copied, current system put back"; exit 4; }
echo "At the next startup, the system will be snapshot $n. Old system kept: $casse (erase: btrfs subvolume delete)."
