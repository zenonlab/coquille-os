#!/bin/sh
# BENCH WITHOUT PIPE NOISE (02/12/2026): `… | head` closes the pipe while the command is still writing; the bench
# showed « grep: write error: Broken pipe » in the middle of its verdict (measured on 02/12). A bench message must be
# readable as is: grep stops by itself (`grep -m N`) or awk exits (`exit`), never a pipe to head in the bench
# (tests/banc.sh and its gestures tests/banc/assay/*.sh since 04/12).
# couvre: tests/banc.sh tests/banc/assay
# sabotage: a `grep | head` put back into a bench gesture
. "$(dirname "$0")/commun.sh"
juger() { for f in "$@"; do grep -v '^[[:space:]]*#' "$f" | grep -nE '\|[[:space:]]*head([[:space:]]|$)' | sed "s|^|${f##*/}:|" | cut -c1-120; done; }
d=$(juger "$racine/tests/banc.sh" "$racine"/tests/banc/assay/*.sh)
t=$(mktemp); { cat "$racine/tests/banc/assay/rust.sh"; echo 'grep -aE "^error" /tmp/banc-rust.txt | head -20'; } > "$t"; s=$(juger "$t"); rm -f "$t"
[ -z "$d" ] && ok "bench: no pipe to head (verdict without noise)" || ko "bench: pipe to head: $d"
[ -n "$s" ] && ok "broken pipe guard seen red on its sabotage" || ko "broken pipe guard BLIND"
# The routes' filter of the bench writes into a pipe: each `print` followed by fflush(), otherwise the journal of
# the bench lags by blocks of 4 KiB (05/12: `detacher.sh etat` said « 0 routes started » while 40 routes ran).
sans_vidage() { awk '/awk / {a = 1} a && /print/ && !/fflush\(\)/ {print FILENAME ":" FNR ": " $0} /\x27/ && a && /}\x27$/ {a = 0}' "$1"; }
[ -z "$(sans_vidage "$racine/tests/banc/assay/parcours.sh")" ] && ok "bench: the routes' filter flushes every line (journal read live)" \
  || ko "bench: routes' filter without fflush(): $(sans_vidage "$racine/tests/banc/assay/parcours.sh")"
t=$(mktemp); sed 's/print; fflush(); sub/print; sub/' "$racine/tests/banc/assay/parcours.sh" > "$t"
[ -n "$(sans_vidage "$t")" ] && ok "flush guard seen red on its sabotage" || ko "flush guard BLIND"; rm -f "$t"
exit $rouge
