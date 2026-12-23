#!/bin/sh
# System snapshots (snapper + snap-pac, official repositories): called by coquille.install (pacman, root) at
# install AND at every update of the package. Idempotent.
# - `root` config set ONCE if / is btrfs (otherwise nothing: the Updates page says so).
# - snap-pac then takes a snapshot BEFORE and AFTER every pacman transaction, terminal included.
# 🛑 Settings reimposed at every pass (a config edited by hand comes back to the contract):
#   NUMBER_LIMIT=10 / NUMBER_LIMIT_IMPORTANT=4: space is DECLARED (5 pairs kept, the oldest
#   deleted by snapper-cleanup.timer, once a day, nothing in memory in between); TIMELINE_CREATE=no: no
#   hourly snapshot (the Time Machine-like backup is function 8); ALLOW_GROUPS=wheel + SYNC_ACL: the
#   coquille READS the list without a password (snapperd, activated by D-Bus).
set -u
[ "$(findmnt -no FSTYPE /)" = btrfs ] || { echo "coquille: / is not btrfs, no snapshot possible"; exit 0; }
if [ ! -f /etc/snapper/configs/root ]; then
  snapper --no-dbus -c root create-config / || { echo "coquille: snapper could not create the root config"; exit 0; }
fi
snapper --no-dbus -c root set-config NUMBER_LIMIT=10 NUMBER_LIMIT_IMPORTANT=4 TIMELINE_CREATE=no ALLOW_GROUPS=wheel SYNC_ACL=yes
systemctl --no-reload enable --now snapper-cleanup.timer >/dev/null 2>&1 || true
