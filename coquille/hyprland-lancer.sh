#!/bin/sh
# Hyprland comes back ALONE after a crash: no question, no button, no command (31/12/2026).
# Run by the OFFICIAL launcher, `start-hyprland --path /usr/lib/coquille/hyprland-lancer.sh`: it restarts Hyprland after
# a crash and then adds `--safe-mode` until the session ends (0.57.2, start/src/main.cpp), which drops our config and
# opens a box of questions. Here the option is REMOVED, so the usual desktop returns; it is KEPT only when crashes
# repeat (limits: reprise.sh): then our config may be the cause.
# 🛑 Every other argument goes through untouched: `--locked` (a locked session comes back LOCKED), `--watchdog-fd`.
# 🛑 Times come from /proc/uptime, never the date: the clock jumps at startup when the network sets it.
set -u
. "$(dirname "$0")/reprise.sh"
crashed=
for a in "$@"; do
  [ "$a" = --safe-mode ] && crashed=1
done
if [ -n "$crashed" ] && [ -n "${XDG_RUNTIME_DIR:-}" ]; then
  now=$(cut -d. -f1 /proc/uptime)
  echo "$now" >> "$REPRISE_CHUTES"
  : > "$REPRISE_REVENU"; : > "$REPRISE_ANNONCE"
  recent=$(awk -v from="$((now - REPRISE_FENETRE_S))" '$1 >= from { n++ } END { print n + 0 }' "$REPRISE_CHUTES")
  if [ "$recent" -le "$REPRISE_CHUTES_MAX" ]; then
    echo "hyprland-lancer: Hyprland crashed, usual desktop restarted ($recent recent)" >&2
    n=$#
    while [ "$n" -gt 0 ]; do
      a=$1
      shift
      n=$((n - 1))
      [ "$a" = --safe-mode ] || set -- "$@" "$a"
    done
  else
    echo "hyprland-lancer: $recent crashes in $REPRISE_FENETRE_S s, safe mode kept" >&2
  fi
fi
exec Hyprland "$@"
