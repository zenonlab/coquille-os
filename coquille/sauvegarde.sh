#!/bin/sh
# Backup of the snapper snapshots onto a plugged btrfs disk (Settings > Backup, function 8, 30/11/2026).
# Run as ROOT by `pkexec /usr/lib/coquille/sauvegarde.sh …` (polkit action fr.coquille.sauvegarde); tool = snbk
# from the snapper package (man snbk(8), snapper-backup-configs(5) read on 30/11: configs /etc/snapper/backup-configs/*.json,
# hourly snapper-backup.timer, service `snbk --automatic transfer-and-delete`). Nothing is reimplemented.
#   activer <snapper config> <mount point>     writes coquille-<config>.json, timer active, backup started
#   desactiver <snapper config>                 removes the config; none left ⇒ timer stopped
#   maintenant                                  starts the backup right away (without waiting for the hour)
# Codes: 0 done · 2 arguments refused · 3 not enough space · 4 disk refused (not btrfs, or the system disk).
# 🛑 ROOT script called with ARGUMENTS: each one is VALIDATED here (never trust the caller). A 1st send copies the
#    WHOLE subvolume: the space is checked BEFORE (measured on 30/11: target disk full ⇒ unmount stuck in D state).
set -eu
D=/etc/snapper/backup-configs
nom_ok() { case "$1" in ''|*[!a-z0-9_-]*) return 1 ;; esac; }
case "${1:-}" in
  activer)
    c=${2:-}; m=${3:-}
    nom_ok "$c" || { echo "config refused: $c" >&2; exit 2; }
    # Subvolume of the config = SUBVOLUME key of /etc/snapper/configs/<config> (snapper-configs(5)).
    [ -f "/etc/snapper/configs/$c" ] || { echo "unknown snapper config: $c" >&2; exit 2; }
    sv=$(sed -n 's/^SUBVOLUME="\(.*\)"$/\1/p' "/etc/snapper/configs/$c")
    [ -d "$sv" ] || { echo "subvolume not found: $sv" >&2; exit 2; }
    case "$m" in /run/media/*|/media/*|/mnt/*) ;; *) echo "mount point refused: $m" >&2; exit 2 ;; esac
    [ "$(findmnt -no FSTYPE --mountpoint "$m")" = btrfs ] || { echo "not a mounted btrfs disk: $m" >&2; exit 4; }
    [ "$(findmnt -no SOURCE --mountpoint "$m")" != "$(findmnt -no SOURCE /)" ] || { echo "system disk refused" >&2; exit 4; }
    besoin=$(du -sxb "$sv" | cut -f1); libre=$(df -B1 --output=avail "$m" | tail -1 | tr -d ' ')
    [ "$libre" -gt "$besoin" ] || { echo "not enough space: $besoin bytes to copy, $libre free" >&2; exit 3; }
    mkdir -p "$D" "$m/sauvegardes/$c"
    printf '{\n  "config": "%s",\n  "target-mode": "local",\n  "automatic": true,\n  "source-path": "%s",\n  "target-path": "%s"\n}\n' \
      "$c" "$sv" "$m/sauvegardes/$c" > "$D/coquille-$c.json.tmp"
    mv "$D/coquille-$c.json.tmp" "$D/coquille-$c.json"
    systemctl enable --now snapper-backup.timer
    systemctl start --no-block snapper-backup.service ;;
  desactiver)
    c=${2:-}; nom_ok "$c" || { echo "config refused: $c" >&2; exit 2; }
    rm -f "$D/coquille-$c.json"
    ls "$D"/*.json >/dev/null 2>&1 || systemctl disable --now snapper-backup.timer ;;
  maintenant)
    systemctl start --no-block snapper-backup.service ;;
  *) echo "usage: sauvegarde.sh activer <config> <montage> | desactiver <config> | maintenant" >&2; exit 2 ;;
esac
