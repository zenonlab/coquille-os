#!/bin/sh
# THE LINUX OF THIS PC SAYS ITS VERSION TO WINDOWS (28/12/2026: Windows restarted into a Linux installed weeks before, too old
# to show its login screen, and nothing could say so). Windows opens one partition of Linux, the startup one (/efi, FAT):
# « <version of the coquille> <day> » is written there after every pacman transaction (marque-version.hook), the first
# installation included. The day is that of the last update, whatever it brought. Read by outils/version-linux.ps1.
# Usage (root): marque-version.sh [<folder, default /efi>]. Not mounted = nothing to say (a trial VM without a startup partition).
set -eu
e=${1:-/efi}
mountpoint -q "$e" || exit 0
v=$(pacman -Q coquille); printf '%s %s\n' "${v#coquille }" "$(date +%F)" > "$e/coquille.new"
mv -f "$e/coquille.new" "$e/coquille.version"   # a cut in the middle leaves the old mark whole
