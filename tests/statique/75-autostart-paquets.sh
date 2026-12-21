#!/bin/sh
# PACKAGE AUTOSTARTS ONLY (02/12/2026): route 00-services refuses any daemon started at session opening
# by a PACKAGE (/etc/xdg/autostart) without the packaging lock. An entry of ~/.config/autostart is a
# choice of the user (Claude Code placed by repliquer.sh, Réglages > Démarrage): counting it makes the bench red
# wrongly (measured on 02/12: claude-code.desktop). This check refuses a 00-services without the SourcePath filter.
# couvre: tests/vm/00-services.sh
# sabotage: SourcePath filter removed
. "$(dirname "$0")/commun.sh"
juger() {
  b=$(grep -v '^[[:space:]]*#' "$1")
  has "$b" "systemctl --user show -P SourcePath" || { echo "user autostarts counted as package daemons"; return; }
  has "$b" '/etc/xdg/autostart/*) ;; *) continue' || echo "SourcePath filter without the « package only » rule"
}
p="$racine/tests/vm/00-services.sh"; d=$(juger "$p")
t=$(mktemp); grep -v 'show -P SourcePath' "$p" > "$t"; s=$(juger "$t"); rm -f "$t"
[ -z "$d" ] && ok "00-services: only package autostarts are judged" || ko "00-services: $d"
[ -n "$s" ] && ok "autostarts guard seen red on its sabotage" || ko "autostarts guard BLIND (removed filter not seen)"
exit $rouge
