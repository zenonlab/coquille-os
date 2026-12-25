#!/bin/sh
# WINDOWS' DISKS, READABLE UNDER LINUX (25/12/2026): each NTFS volume of the PC at $DISQUES_WINDOWS/<its UUID>, for the
# big files that stay on Windows' side (AI models: more than the Linux partition holds). Called by outils/premier-demarrage.sh.
# Usage (root): sh outils/disques-windows.sh [uid]   prints one folder per volume; replayable, a volume already there is
#                                                   kept. uid = who reads them, alone (default: who called sudo)
# 🛑 READ-ONLY, always: Linux never writes on Windows' disks (same rule as every mount of this repository).
# 🛑 Mounted by systemd at the FIRST READ only (noauto + automount): no volume read at startup, and a disk taken out or
#    a volume locked by Windows never holds the startup back (nofail, 5 s).
# 🛑 A volume is named by its UUID, never by a letter: Linux does not know Windows' letters.
# Guard: tests/statique/219-disques-et-ateliers.sh.
set -eu
ici=$(cd "$(dirname "$0")" && pwd)
. "$ici/../coquille/outils/lieux.sh"
table=${FSTAB:-/etc/fstab}
[ "$(id -u)" = 0 ] || [ -n "${FSTAB:-}" ] || { echo "REFUSED: to be run as root (it writes $table)" >&2; exit 2; }
qui=${1:-${SUDO_UID:-0}}
vus=$(sh "$ici/disque-gpt.sh" partitions)
neuf=
for p in $(printf '%s\n' "$vus" | awk -F'\t' '$3=="ntfs"{print $1}'); do
  u=$(blkid -p -s UUID -o value "$p" 2>/dev/null || true)
  [ -n "$u" ] || { echo "  $p: no UUID, left out" >&2; continue; }
  if ! awk -v d="$DISQUES_WINDOWS/$u" '$1 !~ /^#/ && $2 == d { t = 1 } END { exit !t }' "$table"; then
    mkdir -p "$DISQUES_WINDOWS/$u"
    # A table whose last line has no end would swallow ours.
    [ -z "$(tail -c 1 "$table")" ] || echo >> "$table"
    printf 'UUID=%s %s/%s ntfs3 ro,uid=%s,umask=077,nofail,noauto,x-systemd.automount,x-systemd.device-timeout=5s 0 0\n' "$u" "$DISQUES_WINDOWS" "$u" "$qui" >> "$table"
    neuf="$neuf $u"
  fi
  echo "$DISQUES_WINDOWS/$u"
done
if [ -n "$neuf" ] && [ -z "${FSTAB:-}" ]; then
  systemctl daemon-reload
  for u in $neuf; do systemctl start "$(systemd-escape --path --suffix=automount "$DISQUES_WINDOWS/$u")"; done
fi
