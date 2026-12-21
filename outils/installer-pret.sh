#!/bin/sh
# Check of the universal launcher (outils/installer-linux.ps1) BEFORE any write: everything installer.sh will take
# outside Arch's repositories already exists. Today: the coquille's SIGNED pacman repository (outils/depot-paquets.sh verifier:
# database and packages checked against the project's key). Output: folder of the repository (code 0) or named REFUSAL (code 2).
set -eu
depot=$(cd "$(dirname "$0")/.." && pwd)
v=$(sh "$depot/outils/depot-paquets.sh" verifier) || { echo "$v" | tail -1; exit 2; }
echo "$v" | tail -1
