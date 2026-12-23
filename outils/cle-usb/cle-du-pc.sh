#!/bin/sh
# THE INSTALLED SYSTEM'S OWN KEY, HANDED TO THE PC (23/12/2026). With Secure Boot on, the PC must know the key installer.sh
# made for this PC; shim asks its owner once, at the first start (MokManager: proof that somebody is there).
# Usage (root, on the install key): sh cle-du-pc.sh <certificate, DER>
#   Secure Boot off ⇒ nothing asked, nothing written. On ⇒ « NOTE: startup code <code> », the code that screen will ask.
#   Refused by the PC ⇒ « NOTE: the PC refused the startup key » (the assistant then says what to do).
# 🛑 The code is typed in the FIRMWARE, always on a US keyboard, by somebody whose keys may be printed otherwise: only
#    letters that sit at the same place on QWERTY, AZERTY and QWERTZ, without the ones read for another (i, l, j, o).
# 🛑 `--timeout -1`: that screen waits for its owner. Its usual ten seconds, missed, drop the key and nothing starts.
# The code opens nothing: it serves once, at that screen, then the PC forgets it.
set -eu
mokutil --sb-state 2>/dev/null | grep -qx 'SecureBoot enabled' || exit 0
code=$(LC_ALL=C tr -dc bcdefghknprstuvx < /dev/urandom | head -c 8)
h=$(mktemp); trap 'rm -f "$h"' EXIT
if mokutil --generate-hash="$code" > "$h" && mokutil --import "$1" --hash-file "$h" && mokutil --timeout -1; then echo "NOTE: startup code $code"
else echo "NOTE: the PC refused the startup key"; fi
