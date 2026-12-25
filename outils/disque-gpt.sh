#!/bin/sh
# THE one place that reads a disk's GPT facts (outils/*.sh): never lsblk for a GUID, a partition name or a filesystem.
#   sh disque-gpt.sh <GPT GUID>            the path of the WSL disk whose table carries that GUID, or a named refusal
#                                          (code 2) listing every disk seen with what it answered
#   sh disque-gpt.sh partitions <disk>...  one line per partition: path<TAB>GPT partition name<TAB>filesystem
#                                          (empty field = none); every disk when none is named
# 🛑 Everything is asked of the DISK itself (`blkid -p`, low-level probe, blkid(8)), never of lsblk: lsblk reads
#    GUIDs, names and filesystems from the udev database (lsblk(8)), still empty right after `wsl --mount --bare`
#    while udev handles the new disk. Paid on 20/12/2026: pass 1797775559, fake PC installation refused « no disk
#    with GPT … seen by WSL »; pass 1797779053, the Arch partition came back empty (« mount: … on , »). The same
#    read guarded installer.sh's « a Linux installation already exists »: empty, it would have let it pass.
#    Only the device tree (PATH, TYPE) comes from lsblk: the kernel's sysfs, never udev. Guard 71.
# 🛑 Asking a disk takes root: a plain user is REFUSED by name, never answered « nothing on it » (25/12/2026, seen in
#    the VM: every field empty, so the first startup, which runs as the user, said « no Windows on this PC »). Guard 71.
set -eu
lisible() { [ -r "$1" ] || { echo "REFUSED: $1 cannot be read by $(id -un): to be run as root" >&2; exit 2; }; }
if [ "${1:-}" = partitions ]; then
  shift
  [ $# -gt 0 ] || set -- $(lsblk -dnpo PATH)
  for d in "$@"; do
    for p in $(lsblk -lnpo PATH,TYPE "$d" | awk '$2=="part"{print $1}'); do
      lisible "$p"
      n=$(blkid -p -s PART_ENTRY_NAME -o value "$p" 2>/dev/null || true)
      f=$(blkid -p -s TYPE -o value "$p" 2>/dev/null || true)
      printf '%s\t%s\t%s\n' "$p" "$n" "$f"
    done
  done
  exit 0
fi
guid=${1:?"GPT GUID of the disk, or: partitions <disk>..."}
vu=""
for d in $(lsblk -dnpo PATH); do
  g=$(blkid -p -s PTUUID -o value "$d" 2>/dev/null || true)
  [ "$g" = "$guid" ] && { echo "$d"; exit 0; }
  vu="$vu $d=${g:-none}"
done
echo "REFUSED: no disk with GPT « $guid » seen by WSL (seen:${vu:- no disk})" >&2
exit 2
