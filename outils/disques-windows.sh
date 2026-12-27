#!/bin/sh
# WINDOWS' DISKS, READABLE UNDER LINUX (25/12/2026): each NTFS volume of the PC at $DISQUES_WINDOWS/<its UUID>, for the
# big files that stay on Windows' side (AI models: more than the Linux partition holds). Called by outils/premier-demarrage.sh.
# Usage (root): sh outils/disques-windows.sh [uid]   prints one folder per volume; replayable, a volume already there is
#                                                   kept. uid = who reads them, alone (default: who called sudo)
# 🛑 READ-ONLY, always: Linux never writes on Windows' disks (same rule as every mount of this repository).
# 🛑 Mounted by systemd at the FIRST READ only (noauto + automount): no volume read at startup, and a disk taken out or
#    a volume locked by Windows never holds the startup back (nofail, 5 s).
# 🛑 A volume is named by its UUID, never by a letter: Linux does not know Windows' letters.
# A virtual PC (the try-out window's session) is LENT Windows' folders by its host instead of a disk (dossiers_confies,
# lieux.sh): laid under the same folder, by the name each carries, read-only on both sides.
# Guard: tests/statique/219-disques-et-ateliers.sh.
set -eu
ici=$(cd "$(dirname "$0")" && pwd)
. "$ici/../coquille/outils/lieux.sh"
table=${FSTAB:-/etc/fstab}
[ "$(id -u)" = 0 ] || [ -n "${FSTAB:-}" ] || { echo "REFUSED: to be run as root (it writes $table)" >&2; exit 2; }
qui=${1:-${SUDO_UID:-0}}
vus=$(sh "$ici/disque-gpt.sh" partitions)
neuf=
poser() {   # poser <name under $DISQUES_WINDOWS> <its line of the table>: laid once, then named
  if ! awk -v d="$DISQUES_WINDOWS/$1" '$1 !~ /^#/ && $2 == d { t = 1 } END { exit !t }' "$table"; then
    mkdir -p "$DISQUES_WINDOWS/$1"
    # A table whose last line has no end would swallow ours.
    [ -z "$(tail -c 1 "$table")" ] || echo >> "$table"
    echo "$2" >> "$table"; neuf="$neuf $1"
  fi
  echo "$DISQUES_WINDOWS/$1"
}
quand=nofail,noauto,x-systemd.automount,x-systemd.device-timeout=5s
for p in $(printf '%s\n' "$vus" | awk -F'\t' '$3=="ntfs"{print $1}'); do
  u=$(blkid -p -s UUID -o value "$p" 2>/dev/null || true)
  [ -n "$u" ] || { echo "  $p: no UUID, left out" >&2; continue; }
  poser "$u" "UUID=$u $DISQUES_WINDOWS/$u ntfs3 ro,uid=$qui,umask=077,$quand 0 0"
done
# access=<uid>: that account alone, whatever the host says of the files.
for c in $(dossiers_confies); do
  poser "$c" "$c $DISQUES_WINDOWS/$c 9p ro,access=$qui,trans=virtio,version=9p2000.L,msize=262144,cache=loose,$quand 0 0"
done
if [ -n "$neuf" ] && [ -z "${FSTAB:-}" ]; then
  systemctl daemon-reload
  for u in $neuf; do systemctl start "$(systemd-escape --path --suffix=automount "$DISQUES_WINDOWS/$u")"; done
fi
