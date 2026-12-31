#!/bin/sh
# WHAT RUNS IN A TERMINAL OUTLIVES THE DESKTOP (31/12/2026, real PC: Hyprland crashed, the terminal died with it and the
# work in progress was lost). THE ONLY WAY to run something in a terminal (guard 240):
#   terminal-garde.sh           the shell of EVERY foot window (foot.ini `shell=`): the user's shell inside a tmux of its
#                               own, one server per window (own scope of app.slice: memory full closes one terminal, not all)
#   terminal-garde.sh lancer <program> [arguments]   the same around ONE program: `foot -e terminal-garde.sh lancer htop`
#   terminal-garde.sh rouvrir   at each start of Hyprland: after a crash, one window per terminal left alone; after a
#                               normal login, what an earlier session left is ended (logging out ends the work)
# 🛑 Window closed by the user ⇒ its programs end, as in any terminal; only a DEAD Hyprland (hyprland_vivant, reprise.sh)
# leaves them running.
# 🛑 tmux is invisible here (terminal-garde.conf: no bar, no key taken).
set -u
ici=$(dirname "$0")
. "$ici/reprise.sh"
gardes() { for s in "${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)"/coquille-*; do if [ -S "$s" ]; then echo "${s##*/}"; fi; done; }
if [ "${1:-}" = rouvrir ]; then
  if [ -e "$REPRISE_REVENU" ]; then
    rm -f "$REPRISE_REVENU"
    for g in $(gardes); do
      if tmux -L "$g" has-session 2>/dev/null; then
        systemd-run --user --scope -q --collect --slice=app.slice foot "$0" reprendre "$g" &
      fi
    done
  else
    for g in $(gardes); do tmux -L "$g" kill-server 2>/dev/null; done
  fi
  exit 0
fi
# Switched off, no tmux, or already inside one: a plain shell, never a terminal that refuses to open.
[ "$REPRISE_TERMINAUX" != 0 ] && command -v tmux >/dev/null && [ -z "${TMUX:-}" ] || {
  [ "${1:-}" = lancer ] && { shift; exec "$@"; }
  exec "${SHELL:-/bin/sh}"
}
trap : HUP TERM   # the window is gone: go on to the decision below
if [ "${1:-}" = reprendre ]; then
  g=$2
  tmux -L "$g" attach-session
else
  # `env`: several words are run as they are, one word alone would be read again by a shell (tmux(1), new-session).
  if [ "${1:-}" = lancer ]; then shift; set -- env "$@"; else set --; fi
  g=coquille-$$-$(cut -d. -f1 /proc/uptime)
  # 🛑 Opened by a unit of the user manager (« start at login »: Claude Code), the work gets a scope of ITS OWN: left in the
  # unit, it kept it alive after the crash, then the unit ended « failed » the day the user closed the terminal.
  # Already in a scope (every other terminal, `app()` of hyprland.lua): nothing more.
  hors=; case "$(cat /proc/self/cgroup 2>/dev/null)" in
    */app.slice/*.service) if systemd-run --user --scope -q true 2>/dev/null; then hors='systemd-run --user --scope -q --collect --slice=app.slice'; fi ;;
  esac
  # shellcheck disable=SC2086 # the words of the line above, or none
  $hors tmux -L "$g" -f "$ici/terminal-garde.conf" new-session "$@"
fi
if tmux -L "$g" has-session 2>/dev/null && hyprland_vivant; then tmux -L "$g" kill-server 2>/dev/null; fi
exit 0
