#!/bin/sh
# A ROUTE THAT REWRITES A PACKAGE REPOSITORY RE-READS IT WITH `pacman -Syy` (20/12/2026). `-Sy` re-reads a database
# only when it looks newer; two versions of route 93's test repository written within the same second left pacman on
# the OLD database: « Could not open file …hyprbanc-essai-2-1… », red once then green on the same code (flaky list,
# pass 1797792573). Rule: a route (tests/vm) that runs `repo-add` syncs with `-Syy`, never a bare `-Sy`.
# couvre: tests/vm
# sabotage: route 93's repository re-read with -Sy
. "$(dirname "$0")/commun.sh"
juge() {   # juge <file>...: « file:line » of a bare `pacman -Sy` in a route that rewrites a repository (repo-add)
  for f; do
    grep -q 'repo-add' "$f" 2>/dev/null || continue
    grep -nE 'pacman[[:space:]]+-Sy([[:space:]]|$|[^y])' "$f" | grep -vE '^[0-9]+:[[:space:]]*#' | sed "s|^|$f:|" | cut -d: -f1,2
  done; }
t=$(mktemp -d)
trouve=$(juge "$racine"/tests/vm/*.sh)
[ -z "$trouve" ] && ok "a route that rewrites a repository re-reads it with pacman -Syy" || ko "repository rewritten then re-read with -Sy (same second = old database kept): $trouve"
sed 's/pacman -Syy >/pacman -Sy >/' "$racine/tests/vm/93-maj-sante.sh" > "$t/93.sh"
[ -n "$(juge "$t/93.sh")" ] && ok "repository re-read guard seen red on its sabotage (93 back on -Sy)" || ko "repository re-read guard BLIND"
rm -rf "$t"
exit $rouge
