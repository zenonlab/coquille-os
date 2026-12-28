#!/bin/sh
# THE LINUX SIDE of the window's trial (outils/essai-fenetre.ps1), on the FAKE PC's disk only, plugged bare into WSL.
# Usage (root): sh outils/essai-fenetre.sh lay|read|remove <GPT GUID>
#   lay     a witness file, and a service that notes what each start sees, then turns the PC off by itself
#   read    one line per start (« START ... »), then the file system's verdict (« FILES ok » or « FILES RED ... »)
#   remove  what lay wrote
#   key     (alone, any user) the key of the code this trial proves, kept in tests/banc/preuve-fenetre.txt and preuve-vraie-fenetre.txt (guard 221)
# 🛑 The disk is refused unless it carries the fake PC's Windows label (essai-faux-pc.ps1 -Creer): this script writes a service
#    that turns the PC off, never to be laid on a real one.
set -eu
ici=$(cd "$(dirname "$0")" && pwd)
mode=${1:?usage: essai-fenetre.sh key, or lay|read|remove <GPT GUID>}
if [ "$mode" = key ]; then
  # What the trial proves: the text of these files, comments and line ends left out. 🛑 Read as BYTES, one key in every
  # locale: 28/12/2026, `tr` cut the letters of « » in two, grep called the rest binary and said so INSIDE the proof.
  cd "$ici"
  LC_ALL=C sed 's/\r$//; s/^\xef\xbb\xbf//' essayer-os.ps1 essayer-os/installed-disk.ps1 essayer-os/keyboard.cs linux-gpt.ps1 disque-wsl.ps1 natif.ps1 etat-windows.ps1 essai-fenetre.ps1 essai-vraie-fenetre.ps1 essai-tube.ps1 essai-fenetre.sh \
    | LC_ALL=C grep -av '^[[:space:]]*#' | sha256sum | cut -c1-32
  exit 0
fi
guid=${2:?GPT GUID missing}
disque=$(sh "$ici/disque-gpt.sh" "$guid")
parties=$(sh "$ici/disque-gpt.sh" partitions "$disque")
faux=
for p in $(printf '%s\n' "$parties" | awk -F'\t' '$3 == "ntfs" { print $1 }'); do
  [ "$(blkid -p -s LABEL -o value "$p")" != FAUXWIN ] || faux=1
done
[ -n "$faux" ] || { echo "REFUSED: $disque is not the fake PC's disk"; exit 2; }
racine=$(printf '%s\n' "$parties" | awk -F'\t' '$3 == "btrfs" { print $1; exit }')
[ -n "$racine" ] || { echo "REFUSED: no Linux on $disque"; exit 2; }
m=$(mktemp -d /mnt/essai-fenetre.XXXXXX)
trap 's=$?; set +e; umount "$m/home" 2>/dev/null; umount "$m" 2>/dev/null; rmdir "$m"; exit $s' EXIT
mount -o subvol=@ "$racine" "$m"; mount -o subvol=@home "$racine" "$m/home"
service=$m/etc/systemd/system/essai-fenetre.service; lien=$m/etc/systemd/system/multi-user.target.wants/essai-fenetre.service
case $mode in
  lay)
    # What the fake PC's chain leaves (essai-disque.sh banc, retour) would play in the window too: its bench, its armed return.
    rm -f "$m/etc/systemd/system/multi-user.target.wants/essai-banc.service" "$m/etc/systemd/journald.conf.d/essai-serie.conf" \
      "$m/var/lib/coquille/essai" "$m/var/lib/coquille/temoin-apres-maj" "$m/home/essai-journal"
    echo "laid from outside" > "$m/home/essai-dehors"
    cat > "$m/usr/local/bin/essai-fenetre" <<'E'
#!/bin/sh
i=0; while [ "$i" -lt 60 ] && ! pgrep -u greeter Hyprland >/dev/null; do i=$((i + 1)); sleep 1; done
accueil=no; if pgrep -u greeter Hyprland >/dev/null; then accueil=yes; fi
echo "START login=$accueil after=${i}s outside=$(cat /home/essai-dehors | tr ' ' _) windows=$(blkid -p -s TYPE -o value /dev/vd*[0-9] | grep -c ntfs) failed=$(systemctl --failed --no-legend --plain | awk '{ printf "%s,", $1 }')" >> /home/essai-journal
sync
systemctl poweroff
E
    chmod 755 "$m/usr/local/bin/essai-fenetre"
    printf '%s\n' '[Unit]' 'After=multi-user.target' '[Service]' 'ExecStart=/usr/local/bin/essai-fenetre' '[Install]' 'WantedBy=multi-user.target' > "$service"
    mkdir -p "${lien%/*}"; ln -sf /etc/systemd/system/essai-fenetre.service "$lien"
    echo "LAID" ;;
  read)
    cat "$m/home/essai-journal" 2>/dev/null || echo "NOTHING WRITTEN"
    umount "$m/home"; umount "$m"
    if v=$(btrfs check --readonly "$racine" 2>&1); then echo "FILES ok"; else echo "FILES RED $(printf '%s\n' "$v" | grep -iE 'error|bad|corrupt|wrong|missing' | sort -u | head -n 3 | tr '\n' ' ')"; fi ;;
  remove)
    rm -f "$service" "$lien" "$m/usr/local/bin/essai-fenetre" "$m/home/essai-dehors" "$m/home/essai-journal"
    echo "REMOVED" ;;
  *) echo "usage: essai-fenetre.sh lay|read|remove <GPT GUID>"; exit 2 ;;
esac
