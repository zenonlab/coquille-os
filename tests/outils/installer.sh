#!/bin/sh
# Installs the tools of the static guards that the system packages do not carry, at the version the repository
# decides; a guard that finds another version refuses (stale tool = RED). Same gesture under WSL and on the OS. Network
# required. (The copy guard 90 needs only `assay` on the PATH, like guard 111: no node tool since 06/12/2026.)
set -eu
ici=$(cd "$(dirname "$0")" && pwd); . "$ici/../../coquille/outils/lieux.sh"
# hunspell + en_US + fr_FR: dictionaries of the English names guard (110). System packages, official repositories.
command -v pacman > /dev/null && pacman -S --needed --noconfirm hunspell hunspell-en_us hunspell-fr > /dev/null
# slint-tr-extractor: Slint's official extractor of the `@tr` texts (translation guard). 🛑 Its version IS the Slint
# version the coquille compiles with, read from coquille/Cargo.lock, never written here; noted in `.slint`, and a guard
# that finds another version refuses. Built in memory (/dev/shm), never on a disk.
v=$(awk '/^name = "slint"$/ { getline; gsub(/version = |"/, ""); print }' "$ici/../../coquille/Cargo.lock")
[ -n "$v" ] || { echo "REFUSED: no slint version in coquille/Cargo.lock" >&2; exit 1; }
CARGO_TARGET_DIR=/dev/shm/outils-rust-cible cargo install --locked --quiet --version "=$v" --root "$OUTILS_RUST" slint-tr-extractor
rm -rf /dev/shm/outils-rust-cible
echo "$v" > "$OUTILS_RUST/.slint"
echo "tools installed: $OUTILS_RUST (slint-tr-extractor $v)"
