#!/bin/sh
# THE ONLY WAY TO LOCK THE SCREEN (31/12/2026): Super+L, the power menu, hypridle (absence, sleep) and Hyprland itself
# when a locked session comes back after a crash (`--locked-cmd`, hyprland-lancer.sh) all run THIS file.
# Why one door: a lock screen that dies leaves the session locked with nothing to type the password in, and Hyprland then
# asks for commands in a console. Here it is started again until the session is open.
# 🛑 Never `hyprlock` started elsewhere (guard 243). 🛑 Hyprland accepts the second one only with
# `misc.allow_session_lock_restore` (hyprland.lua).
set -u
# Its words go to the journal (`journalctl -t coquille-verrou`), whoever started it; without a journal it locks all the same.
if [ -z "${VERROU_JOURNAL:-}" ]; then
  export VERROU_JOURNAL=1
  systemd-cat true 2>/dev/null && exec systemd-cat -t coquille-verrou sh "$0"
fi
# One lock screen per Hyprland, asked to the kernel. The file belongs to ONE Hyprland: after a crash, the lock screen of
# the dead one, not gone yet, never stops the new one.
ici=${XDG_RUNTIME_DIR:-/tmp}/hypr/${HYPRLAND_INSTANCE_SIGNATURE:-none}
if [ -d "$ici" ]; then
  exec 9> "$ici/coquille-verrou"
  flock -n 9 || exit 0
fi
n=0
# 0 = opened by its user. Anything else: a crash; still locked = again. Hyprland gone = no answer = finished.
until hyprlock; do
  [ "$(hyprctl locked 2>/dev/null)" = true ] || exit 1
  n=$((n + 1))
  echo "verrou: the lock screen stopped, started again ($n)" >&2
  # A lock screen that cannot start at all must not take a whole core for ever.
  [ "$n" -lt 20 ] || exit 1
done
