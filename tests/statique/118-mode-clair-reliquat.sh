# A LIGHT-MODE LEFTOVER IS SWITCHED OFF BY ITS WRITER, NEVER ERASED (07/12/2026). The light mode lives in the
# coquille's PROCESS (Slint colour scheme), not only in its file: a run of route 69 stopped mid-way (the background
# queue stops as soon as the tree changes) leaves the coquille light, and `rm -f` + `coquille apparence` only put the
# APPS back to dark. Paid on 07/12: flaky 69, « Settings not dark at the start (brightness 648) ». Route 69 MUST turn
# a leftover off through Settings (`cliquer_nom … "Mode clair"`) BEFORE its first `rm -f "$I"`.
# couvre: tests/vm/69-mode-clair.sh
# sabotage: the leftover branch removed; the branch placed after the first rm
. "$(dirname "$0")/commun.sh"
# reliquat <file>: empty if a leftover test (`actif = oui` read in "$I") followed by the click on « Mode clair »
# comes before the first `rm -f "$I"`, else the reason.
reliquat() {
  awk '/^[ \t]*#/ { next }
    /grep -Eq .\^ \*actif \*= \*oui. "\$I"/ && !rm { test = 1 }
    test && /cliquer_nom coquille-reglages "Mode clair"/ && !rm { clic = 1 }
    /rm -f "\$I"/ && !rm { rm = 1 }
    END { if (!test || !clic) print "no leftover switched off through Settings before the first rm -f \"$I\"" }' "$1"
}
r=$(reliquat "$racine/tests/vm/69-mode-clair.sh")
[ -z "$r" ] && ok "route 69: a light-mode leftover is switched off through Settings before the reset" || ko "route 69: $r"
d=$(mktemp -d)
grep -v 'actif \*= \*oui. "\$I" 2>/dev/null; then' "$racine/tests/vm/69-mode-clair.sh" > "$d/a.sh"
# Branch moved right after the first rm.
awk '/^if grep -Eq/ { hold = 1 } hold { buf = buf $0 "\n"; if (/^fi$/) hold = 0; next } { print }
  /rm -f "\$I"; coquille apparence/ && !done { printf "%s", buf; done = 1 }' "$racine/tests/vm/69-mode-clair.sh" > "$d/b.sh"
sa=$(reliquat "$d/a.sh"); sb=$(reliquat "$d/b.sh")
[ -n "$sa" ] && [ -n "$sb" ] && ok "light-mode leftover guard seen red on its two sabotages" || ko "light-mode leftover guard BLIND (removed: ${sa:-green}; after rm: ${sb:-green})"
rm -rf "$d"
exit $rouge
