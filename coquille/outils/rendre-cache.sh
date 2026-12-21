#!/bin/sh
# Memory handed back to the host machine, first step of forge's make-room (forge.conf) when a floor of the machine
# is crossed during a compilation, before the bench VM is stopped. Under Windows (WSL's Arch, root): WSL's page
# cache dropped and its free pages compacted, so Windows gets the memory back. On the native OS: nothing to hand
# back, a success. The system is known by outils/lieux.sh ONLY (guard 64): never test /proc/version here.
cd "$(dirname "$0")/.." || exit 1
. outils/lieux.sh
rendre_memoire_hote
