#!/bin/sh
# THE PACKAGE FOLLOWS THE CODE BY ITSELF (20/12/2026, pass 1797766363: the fake PC chain refused « the newest package
# is older than the code it ships », nothing built it, two lines of the list UNKNOWN).
#   sh outils/paquet-frais.sh    exit 0 = the signed repository ships THIS tree's code (built then published when it
#                                did not); 1 = refused, named on the last line.
# 🛑 Only the two STALE refusals of `depot-paquets.sh verifier` (coquille, tools) trigger a build: any other one (signature, key, no repository)
#    is named and left to a human, never « repaired » by a build. Then checked again: a build that did not make it
#    fresh is a refusal, never assumed.
# 🛑 A REAL installation's tool (the fake PC, an install), NEVER the bench VM's: the bench places the tree and may
#    never build a package (guard 19, 145 s thrown away on 30/11). Caller: tests/banc/faux-pc-porte.sh. Guard 176.
# Native OS: not wired (the package is built through compiler.ps1 under WSL; native = refused by name, never guessed).
set -u
r=$(cd "$(dirname "$0")/.." && pwd)
. "$r/coquille/outils/lieux.sh"
# A TEST NOBODY SAW FAIL PROTECTS NOTHING (31/12/2026: three routes shipped so, found only because the operator asked).
m=$(cd "$r" && assay defects) || { echo "routes never seen red on their defect: $(echo "$m" | tr '\n' ' ')(sh tests/banc/detacher.sh lancer --sabotages)"; exit 1; }
# Two packages, two stale refusals (the coquille first, then the tools: zenonlab-outils, 20/12/2026): each round
# builds the ONE package `verifier` names, publishes it, asks again. Three rounds at most: a third stale answer means a
# build that does not make it fresh, refused by name (never a loop).
v=$(sh "$r/outils/depot-paquets.sh" verifier 2>&1)
for tour in 1 2 3; do
  case $v in
    *"tools package is older than what it ships"*) profil=outils nom=zenonlab-outils ;;
    *"older than the code it ships"*) profil=release nom=coquille ;;
    *) break ;;
  esac
  [ "$tour" -lt 3 ] || { echo "still stale after two builds: $(echo "$v" | tail -n 1)"; exit 1; }
  [ "$ATELIER" = wsl ] || { echo "package stale and no package build wired on the native OS: $(echo "$v" | tail -n 1)"; exit 1; }
  echo "$nom package older than what it ships: built then published"
  ( cd "$r" && "$POWERSHELL" -NoProfile -ExecutionPolicy Bypass -File "$(chemin_windows "$r/coquille/outils/compiler.ps1")" -Paquet -Profil "$profil" ) | tail -n 3
  sh "$r/outils/depot-paquets.sh" publier "$nom" | tail -n 1
  v=$(sh "$r/outils/depot-paquets.sh" verifier 2>&1)
done
echo "$v" | grep -q '^repository checked' || { echo "coquille repository refused: $(echo "$v" | tail -n 1)"; exit 1; }
echo "$v" | head -n 1
