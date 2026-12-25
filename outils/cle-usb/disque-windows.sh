#!/bin/sh
# THE DISK OF A PC SOLD WITH WINDOWS, made as a file for the key's trial (outils/cle-usb/essai.sh --avec-windows).
# Laid out like Windows' own setup leaves it once its owner freed room: ESP, MSR, NTFS, the hole, recovery at the END.
# Usage (root): disque-windows.sh creer <image, already at its size>   its table, its file systems, some files in each
#               disque-windows.sh etat <image>                         one line per partition of Windows: its place in the
#                                                                      table, then the sha256 of EVERY byte of it
#               disque-windows.sh entree <firmware variables>          Windows' own start entry, first, as on a PC sold with it
#               disque-windows.sh ordre <variables printed> [seul]      0 = Linux first in the start order, Windows still in it
#                                                                      (seul: a PC without Windows)
# 🛑 `etat` before and after an installation must be the same text: nothing of Windows moved, not one byte.
set -eu
PARTIES=4
image=${2:?image}
case ${1:-} in
  creer)
    fin=$(($(stat -c %s "$image") / 512 / 2048 * 2048 - 1026048))   # 500 MiB of recovery, aligned, room for the second table
    printf '%s\n' 'label: gpt' \
      'start=2048, size=204800, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="EFI system partition"' \
      'size=32768, type=E3C9E316-0B5C-4DB8-817D-F92DF00215AE, name="Microsoft reserved partition"' \
      'size=4194304, type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7, name="Basic data partition"' \
      "start=$fin, size=1024000, type=DE94BBA4-06D1-4D40-A16A-BFD50179D6AC, name=\"Recovery\"" | sfdisk -q "$image"
    l=$(losetup -fP --show "$image"); t=$(mktemp -d); trap 's=$?; set +e; losetup -d "$l"; rm -rf "$t"; exit $s' EXIT
    echo "not a program: this trial never starts Windows" > "$t/f"
    mkfs.fat -F 32 -n SYSTEM "${l}p1" >/dev/null
    mmd -i "${l}p1" ::/EFI ::/EFI/Microsoft ::/EFI/Microsoft/Boot ::/EFI/Boot
    for f in Microsoft/Boot/bootmgfw.efi Microsoft/Boot/BCD Boot/bootx64.efi; do mcopy -i "${l}p1" "$t/f" "::/EFI/$f"; done
    for x in 3:Windows 4:Recovery; do   # it talks about sectors per track: said only when it fails
      mkntfs -q -Q -F -L "${x#*:}" "${l}p${x%:*}" > "$t/dit" 2>&1 || { cat "$t/dit" >&2; exit 1; }
    done
    head -c 3000000 /dev/urandom > "$t/f"; ntfscp -q "${l}p3" "$t/f" document.bin
    sync ;;
  etat)
    # Read in the file itself, never through a loop device: on a disk kept in memory that one fills every hole it reads
    # (2.6 GB held for 80 MB written, 25/12/2026).
    sfdisk -d "$image" | grep "^$image[1-$PARTIES] :" | while read -r l; do
      echo "$l"; b=$(echo "$l" | sed 's/.*start= *\([0-9]*\).*/\1/'); n=$(echo "$l" | sed 's/.*size= *\([0-9]*\).*/\1/')
      dd if="$image" bs=1M iflag=skip_bytes,count_bytes skip=$((b * 512)) count=$((n * 512)) status=none | sha256sum
    done ;;
  entree) /opt/virt-fw/bin/virt-fw-vars -i "$image" -o "$image.neuf" --append-boot-filepath '\EFI\Microsoft\Boot\bootmgfw.efi' >/dev/null 2>&1; mv -f "$image.neuf" "$image" ;;
  ordre)
    awk -v seul="${3:-}" '/^name=Boot[0-9A-F]+ / { n = substr($1, 10) } /boot entry:/ { e = tolower($0); if (index(e, "\\efi\\microsoft\\boot\\bootmgfw.efi")) w = n; else if (e ~ /title="linux"/) l = n }
      /boot order:/ { sub(/.*boot order: */, ""); gsub(/[ ,]+/, " "); o = " " $0 " " }
      END { exit !(l != "" && index(o, " " l " ") == 1 && (seul != "" || w != "" && index(o, " " w " "))) }' "$image" ;;
  *) echo "usage: disque-windows.sh creer|etat <image> | entree <variables> | ordre <variables printed>" >&2; exit 2 ;;
esac
