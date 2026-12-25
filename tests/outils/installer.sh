#!/bin/sh
# Installs the tools of the static guards that the system packages do not carry, at the version the repository
# decides; a guard that finds another version refuses (stale tool = RED). Same gesture under WSL and on the OS. Network
# required. 🛑 THE place for what a check needs and a new PC does not have (23/12/2026, fake PC: sgdisk and cargo's index
# absent, guards 199 and 202 red there, green here): guard 207 refuses a check's command that no list provides.
# (The copy guard 90 needs only `assay` on the PATH, like guard 111: no node tool since 06/12/2026.)
set -eu
ici=$(cd "$(dirname "$0")" && pwd); . "$ici/../../coquille/outils/lieux.sh"
# hunspell + en_US + fr_FR: dictionaries of the English names guard (110); gptfdisk: the installer's disks, played on
# files (202); efibootmgr: the choice of the system, played (220). System packages, official repositories.
command -v pacman > /dev/null && pacman -S --needed --noconfirm hunspell hunspell-en_us hunspell-fr gptfdisk mtools jq efibootmgr > /dev/null
# cargo's INDEX of the crates coquille/Cargo.lock names (31 MB, no crate downloaded): guard 199 judges the lock offline.
cargo update --quiet --workspace --locked --manifest-path "$ici/../../coquille/Cargo.toml"
# slint-tr-extractor: Slint's official extractor of the `@tr` texts (translation guard). 🛑 Its version IS the Slint
# version the coquille compiles with, read from coquille/Cargo.lock, never written here; noted in `.slint`, and a guard
# that finds another version refuses. Built in memory (/dev/shm), never on a disk.
v=$(awk '/^name = "slint"$/ { getline; gsub(/version = |"/, ""); print }' "$ici/../../coquille/Cargo.lock")
[ -n "$v" ] || { echo "REFUSED: no slint version in coquille/Cargo.lock" >&2; exit 1; }
CARGO_TARGET_DIR=/dev/shm/outils-rust-cible cargo install --locked --quiet --version "=$v" --root "$OUTILS_RUST" slint-tr-extractor
rm -rf /dev/shm/outils-rust-cible
echo "$v" > "$OUTILS_RUST/.slint"
echo "tools installed: $OUTILS_RUST (slint-tr-extractor $v)"
