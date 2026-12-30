#!/bin/sh
# Started by the session startup entry (~/.config/autostart/claude-code.desktop, placed by repliquer.sh).
# Restart with RESUME (operator, 01/12/2026): `claude-demarrage.sh reprendre` sets the marker (folder of the
# conversation) then restarts; at the next startup, this same script restarts the LAST conversation of this folder
# (`claude --resume <id>` in the launch folder; `--continue` if the id is missing) and erases the marker.
# 🛑 Claude ASKS the operator before each real restart: this script never starts by itself in `reprendre` mode.
# ⚠️ Marker read ONCE then erased: an ordinary startup never resumes an old conversation by surprise.
# HAND-OVER from Windows (outils/passer-a-linux.ps1 -> outils/passage-linux.sh): ~/.local/state/claude-passage holds the
# goal prompt; read ONCE then erased, Claude starts on it in the home folder (where its memory lives).
set -eu
marqueur="${XDG_STATE_HOME:-$HOME/.local/state}/claude-reprendre"
passage="${XDG_STATE_HOME:-$HOME/.local/state}/claude-passage"
claude="$HOME/.local/bin/claude"
# The person's own switch, the one their Windows launcher reads: pinned there, pinned here (30/12/2026: the same person got a
# Claude that asked before each command). Absent = Claude's own settings decide.
mode=; [ ! -f "$HOME/.claude/hooks/.hyperrush" ] || mode=--dangerously-skip-permissions
# Its terminal closed with it: Claude died at startup and the person saw an empty desktop, no word (27/12/2026). A failure
# leaves its own message on screen, with a command line below. Guard 67.
ouvre() { "$claude" $mode "$@" && exit 0; echo "claude: code $?"; [ ! -t 0 ] || exec "${SHELL:-/bin/sh}"; exit 1; }
# Their two words typed in a terminal (links placed by repliquer.sh): a Claude here, or the last conversation of this folder.
case ${0##*/} in
  clauded) ouvre "$@";;
  claudedc) ouvre --continue "$@";;
esac
case ${1:-} in
  reprendre)
    # 🛑 Folder = the one where Claude was STARTED (current folder of its process, /proc/$CLAUDE_PID/cwd), NEVER `pwd`:
    #    the command often runs in a subfolder (cd), while the conversation is stored under the launch
    #    folder (~/.claude/projects/<encoded folder>). Resuming elsewhere = another project, another memory, and the
    #    trust question of a folder never approved (seen on 01/12 in the VM). EXACT conversation through
    #    $CLAUDE_CODE_SESSION_ID (set by Claude Code in each command, measured on 01/12), never « the most recent ».
    dossier=$(readlink "/proc/${CLAUDE_PID:-0}/cwd" 2>/dev/null || pwd)
    mkdir -p "$(dirname "$marqueur")"
    printf '%s\n%s\n' "$dossier" "${CLAUDE_CODE_SESSION_ID:-}" > "$marqueur"
    echo "marker set ($dossier, conversation ${CLAUDE_CODE_SESSION_ID:-the most recent}): it will resume at the next startup"
    [ "${2:-}" = "--sans-redemarrer" ] || systemctl reboot
    ;;
  "")
    if [ -f "$passage" ]; then
      invite=$(cat "$passage"); rm -f "$passage"
      cd "$HOME"; ouvre "$invite"
    fi
    if [ -f "$marqueur" ]; then
      dossier=$(sed -n 1p "$marqueur"); session=$(sed -n 2p "$marqueur"); rm -f "$marqueur"
      cd "$dossier" 2>/dev/null || cd "$HOME"
      [ -n "$session" ] && ouvre --resume "$session"
      ouvre --continue
    fi
    cd "$HOME"; ouvre
    ;;
  *) echo "usage: claude-demarrage.sh [reprendre [--sans-redemarrer]]"; exit 2;;
esac
