#!/bin/sh
# EACH PROJECT'S OWN WORKSHOP under Linux (25/12/2026): a project brought by repliquer-projets.sh may carry, at its root,
#   outils/paquets-arch.txt   the Arch packages it needs to be built (one per line, # comments): installed here
#   outils/vers-linux.sh      brings its data over from Windows: `[--avec-secrets] <mounted home> <written home>`, with
#                             $DISQUES_WINDOWS = the folder where Windows' disks are readable (outils/disques-windows.sh)
# Usage (user, never root): sh outils/repliquer-ateliers.sh [--avec-secrets] <mounted Windows home> <written Windows home>
# 🛑 This repository never names a project: they are FOUND in Desktop and Apps. A project that needs something of its own
#    says it in ITS repository, never here.
# 🛑 One project that fails is said by its name and never stops the others; the code comes out at the end.
# 🛑 The password (sudo) is asked only at a terminal and only when a package is missing; elsewhere the command is said.
# Guard: tests/statique/219-disques-et-ateliers.sh.
set -eu
secrets=; if [ "${1:-}" = --avec-secrets ]; then secrets=--avec-secrets; shift; fi
src=${1:?"mounted Windows home"}; win=${2:?"written Windows home (C:/Users/name)"}
ici=$(cd "$(dirname "$0")" && pwd)
. "$ici/../coquille/outils/lieux.sh"
export DISQUES_WINDOWS
code=0
voulus=$(for l in "$HOME"/Desktop/*/outils/paquets-arch.txt "$HOME"/Apps/*/outils/paquets-arch.txt; do
  if [ -f "$l" ]; then sed 's/#.*//' "$l"; fi
done | awk 'NF { print $1 }' | sort -u)
# `pacman -T` prints what is missing and answers 127 for it. An empty list would test nothing: not asked.
# shellcheck disable=SC2086 # word lists on purpose, here and below
manque=$([ -z "$voulus" ] || pacman -T $voulus | tr '\n' ' ')
if [ -n "$manque" ]; then
  # Never `-Sy`: a fresh list over an older system is half an upgrade, which Arch does not support.
  commande="pacman -S --needed --noconfirm $manque"
  if [ -t 0 ] || sudo -n true 2>/dev/null; then
    echo "  packages of your projects: $manque"
    sudo $commande || { echo "  PACKAGES not installed (update the system, then play this again): $manque"; code=1; }
  else echo "  PACKAGES of your projects missing: sudo $commande"; code=1; fi
fi
for s in "$HOME"/Desktop/*/outils/vers-linux.sh "$HOME"/Apps/*/outils/vers-linux.sh; do
  if [ -f "$s" ]; then
    # shellcheck disable=SC2086 # empty or one word
    sh "$s" $secrets "$src" "$win" || { echo "  DATA of $(basename "${s%/outils/vers-linux.sh}") not brought whole"; code=1; }
  fi
done
exit $code
