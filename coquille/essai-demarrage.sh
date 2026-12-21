#!/bin/sh
# NEXT-BOOT TRIAL of the automatic update (« a boot that does not reach the session falls back by itself », 07/12/2026).
# Runs in the INITRAMFS, before the root is mounted (hook coquille-essai: unit coquille-essai-initrd.service in a
# systemd initramfs, runtime hook in a busybox one). Reads `root=` of the kernel line, mounts the btrfs top level and
# looks at @/var/lib/coquille/essai (`<snapshot> <boots left>`, armed by maj-auto.sh / maj-hyprland.sh, removed by
# maj-demarrage-ok.sh once the session is reached):
#   - no file ⇒ nothing (the normal case: one mount, one stat);
#   - boots left > 0 ⇒ one less, written back (this boot is one more try);
#   - boots left = 0 ⇒ two boots in a row did not reach the session: file removed, then revenir.sh --device swaps @
#     for the snapshot taken before the update (old @ kept as @casse-<date>), and THIS boot goes on into it.
# Why here and not in GRUB: /boot lives on btrfs and GRUB cannot write its environment block there (save_env), and
# systemd's Automatic Boot Assessment counts in BLS entry names that only systemd-boot renames (systemd.io
# AUTOMATIC_BOOT_ASSESSMENT, read 08/12/2026: « loaders that store counters elsewhere supply their own replacement »).
# Known limit (declared): a kernel that panics BEFORE the initramfs is not counted; linux-lts stays in the menu.
# 🛑 Never fail the boot: every error ends in « nothing done », exit 0.
set -u
# 🛑 Every decision is said to the KERNEL LOG too (/dev/kmsg: kept from the first instant of the boot, read by
# `journalctl -b` and the serial console). Paid on 17/12/2026 (fake PC): the trial file was consumed, the swap did not
# happen, and not one line of this script reached the journal: stdout of an initrd unit ordered this early is lost.
# Guard 154 points it at a file (COQUILLE_ESSAI_KMSG), the boot never sets it.
kmsg=${COQUILLE_ESSAI_KMSG:-/dev/kmsg}
dire() { echo "$*"; { [ -w "$kmsg" ] || [ ! -e "$kmsg" ]; } && echo "<5>$*" >> "$kmsg" 2>/dev/null; return 0; }
dev=${1:-}
if [ -z "$dev" ]; then
  for a in $(cat /proc/cmdline); do
    case $a in root=*) r=${a#root=} ;; esac
  done
  case ${r:-} in
    UUID=*) dev=/dev/disk/by-uuid/${r#UUID=} ;;
    PARTUUID=*) dev=/dev/disk/by-partuuid/${r#PARTUUID=} ;;
    LABEL=*) dev=/dev/disk/by-label/${r#LABEL=} ;;
    /dev/*) dev=$r ;;
    *) dire "coquille-essai: root= unreadable: nothing done"; exit 0 ;;
  esac
fi
# Mount point and swap door: fixed in the initramfs; guard 154 replays this script on a fake top level by these two
# variables (the boot never sets them).
t=${COQUILLE_ESSAI_MONTAGE:-/run/coquille-essai}
revenir=${COQUILLE_REVENIR:-/usr/lib/coquille/revenir.sh}
mkdir -p "$t"
mount -t btrfs -o subvolid=5 "$dev" "$t" 2>/dev/null || { dire "coquille-essai: $dev not mounted: nothing done"; exit 0; }
f=$t/@/var/lib/coquille/essai
# 🛑 « Not armed » names what the folder holds (17/12/2026, fake PC: armed by `retour`, the witness written beside it
# was there after the boot, yet the hook said « no trial armed »: which folder it saw is the measure).
if [ ! -f "$f" ]; then
  dire "coquille-essai: no trial armed ($dev; $t/@/var/lib/coquille: $(ls -A "$t/@/var/lib/coquille" 2>&1 | tr "\\n" " "))"
  umount "$t"; exit 0
fi
read -r pre left < "$f" || left=
case "$pre:$left" in
  *[!0-9:]*|:*|*:) dire "coquille-essai: unreadable trial ($f): removed, nothing done"; rm -f "$f"; umount "$t"; exit 0 ;;
esac
if [ "$left" -gt 0 ]; then
  printf '%s %s\n' "$pre" $((left - 1)) > "$f"
  sync
  umount "$t"
  dire "coquille-essai: trial of snapshot $pre, $((left - 1)) boot(s) left after this one"
  exit 0
fi
rm -f "$f"
sync
umount "$t"
dire "coquille-essai: the session was not reached after the update: back to snapshot $pre"
# revenir.sh's own words go to the kernel log too: a failed swap must name its cause (17/12: silent).
o=$(mktemp 2>/dev/null || echo /tmp/coquille-essai-revenir)
sh "$revenir" --device "$dev" "$pre" > "$o" 2>&1; c=$?
while IFS= read -r l; do dire "coquille-essai: revenir: $l"; done < "$o"
rm -f "$o"
if [ "$c" = 0 ]; then dire "coquille-essai: back to snapshot $pre done"; else dire "coquille-essai: return to $pre failed (code $c): this boot goes on unchanged"; fi
exit 0
