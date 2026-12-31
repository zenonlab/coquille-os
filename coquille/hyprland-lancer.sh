#!/bin/sh
# Hyprland comes back ALONE after a crash: no question, no button, no command (31/12/2026).
# Run by the OFFICIAL launcher, `start-hyprland --path /usr/lib/coquille/hyprland-lancer.sh`: it restarts Hyprland after
# a crash and then adds `--safe-mode` until the session ends (0.57.2, start/src/main.cpp), which drops our config and
# opens a box of questions. Here the option is REMOVED, so the usual desktop returns; it is KEPT only when crashes
# repeat (limits: reprise.sh): then our config may be the cause.
# 🛑 Every other argument goes through untouched (`--watchdog-fd`). `--locked` = the session was locked: it comes back
# LOCKED, and `--locked-cmd` brings its lock screen with it, else Hyprland asks for commands in a console.
# 🛑 Times come from /proc/uptime, never the date: the clock jumps at startup when the network sets it.
set -u
. "$(dirname "$0")/reprise.sh"
crashed=
for a in "$@"; do
  [ "$a" = --safe-mode ] && crashed=1
done
if [ -n "${XDG_RUNTIME_DIR:-}" ]; then
  if [ -n "$crashed" ] && [ -f "$REPRISE_OUVERTES" ]; then mv -f "$REPRISE_OUVERTES" "$REPRISE_ROUVRIR"
  else rm -f "$REPRISE_OUVERTES" "$REPRISE_ROUVRIR"; fi   # a normal login never opens what an earlier session had
fi
if [ -n "$crashed" ] && [ -n "${XDG_RUNTIME_DIR:-}" ]; then
  now=$(cut -d. -f1 /proc/uptime)
  echo "$now" >> "$REPRISE_CHUTES"
  : > "$REPRISE_REVENU"; : > "$REPRISE_ANNONCE"
  recent=$(awk -v from="$((now - REPRISE_FENETRE_S))" '$1 >= from { n++ } END { print n + 0 }' "$REPRISE_CHUTES")
  # Falling twice in a row in spite of the plugin: it may be the cause, the next start does without it.
  # The same for the applications: one of them may bring the desktop down each time it opens.
  [ "$recent" -lt 2 ] || { REPRISE_CARTE=0; REPRISE_APPLIS=0; }
  [ "$REPRISE_APPLIS" != 0 ] || rm -f "$REPRISE_ROUVRIR"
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
n=$#
while [ "$n" -gt 0 ]; do
  a=$1
  shift
  n=$((n - 1))
  if [ "$a" = --locked ]; then set -- "$@" --locked-cmd /usr/lib/coquille/verrou.sh; else set -- "$@" "$a"; fi
done
export REPRISE_CARTE REPRISE_CARTE_ATTENTE_S   # read by hyprland.lua and the plugin
# Every core busy, the pointer stays smooth: the lowest real-time rank, as KDE's KWin does; Hyprland 0.57 never asks for it.
# 🛑 -R (reset on fork): nothing Hyprland opens inherits it. Refused by the kernel (priorite/limits.conf absent) = plain start.
if [ "$BUREAU_PRIORITE" != 0 ] && chrt -R -r 1 true 2>/dev/null; then exec chrt -R -r 1 Hyprland "$@"; fi
exec Hyprland "$@"
