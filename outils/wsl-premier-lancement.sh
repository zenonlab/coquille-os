#!/bin/sh
# FIRST LAUNCH of a new WSL Arch, WITHOUT an interactive shell (universal launcher, « PC without WSL Arch » branch).
# Microsoft doc (wsl-distribution.conf): the [oobe] command only runs at the first INTERACTIVE shell; the launcher never
# opens one (wsl -d … -- sh …), so on a new PC pacman's keys would not exist and pacman -Sy would fail.
# The command is READ in /etc/wsl-distribution.conf (never written here: the image can change it); image without [oobe]
# = nothing to do. Then check: pacman's keyring must hold keys, otherwise REFUSAL (code 2).
# Usage (root, in the distribution): sh wsl-premier-lancement.sh
conf=/etc/wsl-distribution.conf
cmd=$(awk -F= '/^\[/{s=$0} s=="[oobe]" && $1~/^[[:space:]]*command[[:space:]]*$/{sub(/^[[:space:]]+/,"",$2); print $2}' "$conf" 2>/dev/null)
if [ -n "$cmd" ]; then $cmd >/dev/null 2>&1 || { echo "REFUSED: first launch ($cmd) failed"; exit 2; }; fi
n=$(pacman-key --list-keys 2>/dev/null | grep -c '^pub')
[ "$n" -gt 0 ] || { echo "REFUSED: pacman's keyring empty after the first launch"; exit 2; }
echo "first launch done: $n keys in pacman's keyring"
