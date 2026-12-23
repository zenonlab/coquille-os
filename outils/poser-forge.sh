#!/bin/sh
# FORGE ON THIS LINUX OS (06/12/2026; 20/12/2026: from the signed tools package): forge + stack (the build door of
# every Rust project), assay (the gates every stack hook runs) and admit (the machine's memory door) are SHIPPED by
# the package zenonlab-outils (outils/zenonlab-outils/PKGBUILD, [coquille] repository, updated by pacman like the
# coquille). This script sets the MACHINE up around them, in ONE root command. Idempotent: replaying = updating.
# Usage (root): sh /usr/lib/zenonlab/outils/poser-forge.sh   (run by the package's install script at every install
#   and upgrade, and by outils/installer.sh, which stops on its refusal)
# 🛑 Builds NOTHING: until 20/12 it compiled the tools once at install and nothing ever updated them (admit's floor fix
#    would never have reached an installed system). A tool is changed by publishing it, then a new package. Guard 64.
# 1. Copies an older install left in /usr/local/bin (they would come first in PATH, never updated) are removed.
# 2. /etc/forge-machine.conf (pacman's `backup`: this machine's edits kept): keys forge learned since are added.
# 3. /usr/bin/cargo = forge's wrapper (cargo-lock.sh): every cargo of the machine under the same lock.
# 4. The evict-idle units (shipped in /usr/lib/systemd/system) enabled. Then the proofs: lock, gates, memory door.
# 🛑 Refused where lieux.sh says the build door is Windows' forge.exe (WSL): a Linux lock beside the Windows
#    mutex would let two builds run at once. Guard 64.
set -eu
ici=$(cd "$(dirname "$0")" && pwd)
# lieux.sh: beside the shipped copy (/usr/lib/zenonlab/coquille/outils), or in the repository this script lives in.
if [ -f "$ici/../coquille/outils/lieux.sh" ]; then . "$ici/../coquille/outils/lieux.sh"; else echo "REFUSED: lieux.sh missing beside $ici"; exit 2; fi
[ "$PORTE_FORGE" = linux ] || { echo "REFUSED: this machine's build door is $PORTE_FORGE's forge (lieux.sh)"; exit 2; }
[ "$(id -u)" = 0 ] || { echo "REFUSED: root only (sudo sh $0)"; exit 2; }
b=/usr/bin
for t in forge stack assay admit; do [ -x "$b/$t" ] || { echo "REFUSED: $b/$t missing (pacman -S zenonlab-outils)"; exit 2; }; done
# 1. The copies poser-forge.sh built into /usr/local before 20/12/2026: /usr/local/bin comes first in PATH.
rm -f /usr/local/bin/forge /usr/local/bin/stack /usr/local/bin/assay /usr/local/bin/admit /usr/local/bin/forge-machine.conf
rm -f /etc/systemd/system/forge-evict-idle.service /etc/systemd/system/forge-evict-idle.timer /etc/systemd/system/forge-evict-idle.shutdown.service
# 2. A key forge learned since this machine's file was written (every key is required: forge would refuse every
# build) is added with its value from the shipped default; a key already there is never changed.
m=/etc/forge-machine.conf; d=$ici/forge-machine-linux.conf
[ -f "$m" ] || install -m 644 "$d" "$m"
awk 'NR == FNR { if ($1 !~ /^#/ && NF) have[$1] = 1; next } $1 !~ /^#/ && NF && !($1 in have)' "$m" "$d" >> "$m"
# AFTER the shipped values (before, a new key would be written off and this machine would never get its value): a key
# that left forge is taken out (forge refuses it otherwise), the file is proven readable.
"$b/forge" --fill-machine "$m" || { echo "REFUSED: forge does not read $m"; exit 3; }
# The park of evicted build folders (park of the machine file): written by the root evictor AND by the user's builds,
# so world-writable with the sticky bit, like /tmp; forge keeps each parked file's owner.
park=$(sed -n 's/^park \(\/.*\)/\1/p' "$m"); [ -z "$park" ] || install -d -m 1777 "$park"
# 3. The cargo wrapper, shipped beside the tools (forge's tools/cargo-lock.sh).
sh "$ici/../cargo-lock.sh"
# 4. Idle build folders evicted with no build running (13/12/2026) and parked before the machine stops (20/12/2026).
# In a chroot (installer, pacstrap) systemd is not running: enabled only, they start at the first boot.
# ⚠️ `--no-block` is REQUIRED: this runs inside pacman's scriptlet, and a start job queued behind an unfinished boot
# never ends (run 50949391546, 2026-12-22: systemd-firstboot held sysinit.target, pacman waited 600 s). The units are
# still enabled AND started, systemd does it when the boot allows; the install never waits on it.
if [ -d /run/systemd/system ]; then systemctl daemon-reload && systemctl --no-block enable --now forge-evict-idle.timer forge-evict-idle.shutdown.service; else systemctl enable forge-evict-idle.timer forge-evict-idle.shutdown.service; fi
tmp=$(mktemp -d /dev/shm/poser-forge.XXXXXX 2>/dev/null || mktemp -d); trap 'rm -rf "$tmp"' EXIT
# Proof: the machine file is read and the machine lock is taken, then given back (stdin closed at once).
held=$("$b/forge" --hold-lock < /dev/null 2>&1) || true
# assay refuses a repository tracking no file (it would measure nothing): the proof tracks one clean file.
mkdir "$tmp/essai" && git -C "$tmp/essai" init -q && echo clean > "$tmp/essai/a.txt" && git -C "$tmp/essai" add a.txt
(cd "$tmp/essai" && "$b/assay" gates > /dev/null 2>&1) || { echo "REFUSED: assay shipped but its gates do not pass on a clean repository"; exit 3; }
# The memory door answers: it reads its machine file (/etc/admit.conf, absent = floor sized on this machine: an eighth of its RAM, at most 3072) and its ledger.
"$b/admit" status > /dev/null 2>&1 || { echo "REFUSED: admit shipped but « admit status » does not answer"; exit 3; }
case $held in HELD*) echo "forge, stack, assay and admit set up: machine lock taken and given back ($m)" ;;
  *) echo "REFUSED: forge shipped but its machine lock was not taken: $held"; exit 3 ;; esac
