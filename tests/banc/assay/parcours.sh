#!/bin/sh
# assay's vm step (queue): sh tests/banc/assay/parcours.sh <route...>, in the foreground as in the background queue.
# The `assay` player is admitted by tests/vm/lancer.sh, which writes a verdict `assay: <route> green|red|unknown <ms>`
# per route. Added here: `assay-red: <route> <message>`: the 1st line `ROUGE  <message>` after `-- <route>`
# (the one the old `file.sh noter` read; recalled before the verdict, kept with a flaky one).
# 🛑 A SHELL error line (`bash: ligne N: $2 : variable sans liaison`) is the cause, named before the symptom it
# leads to (10/12/2026: 88-polices blamed « one family only » for an unbound $2). After `assay: <route>` the route
# is closed: the launcher's summary table never lends its lines to the last route played. Guard 135.
# An `assay-finding:` line (C28: a residue such as a window left open) IS the cause of a route red with no `ROUGE  `
# line: named as is (15/12/2026: 11, 28, 33 red « bench bug » while the finding said « windows (none) -> Thunar »).
# Code of lancer.sh returned as is (0 green, 1 red, 3 VM unreachable or frozen), through a file: a pipe would return
# awk's.
# 🛑 fflush() after EVERY line: awk writing into a pipe holds its output by blocks of 4 KiB, the journal of the bench
# (`detacher.sh etat`) said « 0 routes started » for 3 min while 40 routes ran (05/12). Guard 76.
code=$(mktemp)
{ BANC_JOUEUR=assay sh tests/vm/lancer.sh "$@"; echo $? > "$code"; } 2>&1 |
  awk '{ print; fflush(); sub(/\r$/, "") } /^-- / { p = $2; vu = 0 }
       /^(bash|sh|dash): (ligne |line )?[0-9]+: / && p != "" && !vu { print "assay-red: " p " shell error in the route (the cause, before any symptom it led to): " substr($0, 1, 260); fflush(); vu = 1 }
       /^assay-finding: / && p != "" && !vu { m = $0; sub(/^assay-finding: +/, "", m); print "assay-red: " p " " substr(m, 1, 300); fflush(); vu = 1 }
       /^ROUGE  / && p != "" && !vu { m = $0; sub(/^ROUGE +/, "", m); print "assay-red: " p " " substr(m, 1, 300); fflush(); vu = 1 }
       /^assay: / && $3 == "red" && !vu { print "assay-red: " $2 " red with no ROUGE line from the route or the launcher (bench bug: name the failure at its source)"; fflush(); vu = 1 }
       /^assay: / { p = "" }'
c=$(cat "$code"); rm -f "$code"; exit "${c:-1}"
