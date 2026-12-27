#!/bin/sh
# FOREIGN LOAD named to the bench (assay C13 `load-check`, 17/12/2026): tests/banc/assay/charge.sh prints the heavy jobs
# of the memory door that are NOT the bench's own. Replayed on a fake door (CHARGE_PORTE, never set by the bench):
# the bench's VM, MOK proof and builds are never named; a foreign VM and a foreign build are; a missing door, a failing
# door and an unreadable ledger line excuse nothing (code 2). And every job this repository starts through
# lancer_par_porte is KNOWN to charge.sh (excluded as the bench's, or named foreign on purpose): a new heavy job
# of the bench left unknown would excuse the bench's own slowness.
# couvre: tests/banc/assay/charge.sh coquille/outils/lieux.sh outils/*.sh vm_*.sh *.sh .gitattributes
# sabotage: the MOK proof called foreign ; an unreadable line ignored ; a job of the repository unknown to charge.sh
. "$(dirname "$0")/commun.sh"
c=$racine/tests/banc/assay/charge.sh
t=$(mktemp -d)
printf '#!/bin/sh\nprintf "1\\t0\\ty\\t2600\\tbench VM\\r\\n2\\t0\\tn\\t2600\\tMOK proof VM\\r\\n3\\t1\\ty\\t4000\\tforge coquille\\r\\n4\\t1\\ty\\t4000\\tforge coquille-wt-x\\r\\n5\\t0\\tn\\t2600\\ttrial VM\\r\\n6\\t1\\ty\\t3000\\tforge assay\\r\\n7\\t0\\tn\\t8600\\tinstall key trial\\r\\n"\n' > "$t/porte"
printf '#!/bin/sh\nprintf "1\\t0\\ty\\t2600\\ttrial VM\\nbroken line\\n"\n' > "$t/casse"
printf '#!/bin/sh\nexit 7\n' > "$t/echec"
chmod +x "$t/porte" "$t/casse" "$t/echec"
juge() {   # juge <charge.sh>: names every case that differs; empty = compliant
  o=$(CHARGE_PORTE="$t/porte" sh "$1" 2>/dev/null); x=$?
  [ "$x" = 0 ] && [ "$o" = "$(printf 'trial VM\nforge assay')" ] || echo "foreign jobs: code $x, « $(echo "$o" | tr '\n' '|') » (want « trial VM|forge assay »)"
  CHARGE_PORTE="$t/absente" sh "$1" > /dev/null 2>&1; [ $? = 2 ] || echo "a missing door excused something"
  CHARGE_PORTE="$t/echec" sh "$1" > /dev/null 2>&1; [ $? = 2 ] || echo "a failing door excused something"
  CHARGE_PORTE="$t/casse" sh "$1" > /dev/null 2>&1; [ $? = 2 ] || echo "an unreadable ledger line was ignored"
  # (« $2 » = declarer_besoin handing its caller's name on: every caller is read here by its own name.)
  # Every name lancer_par_porte is given in the repository is known to charge.sh (the line « bench VM » of lieux.sh too).
  git -C "$racine" grep -h -o -E '(lancer_par_porte|declarer_besoin) [^ ]* "[^"]*"' -- '*.sh' ':!tests/statique/*' | sed 's/.*"\(.*\)"/\1/' | grep -vxF '$2' | sort -u | while IFS= read -r n; do
    grep -qF "\"$n\"" "$1" || grep -qF "« $n »" "$1" || echo "job « $n » of the repository unknown to charge.sh (excluded or named foreign)"
  done
}
f=$(juge "$c")
[ -z "$f" ] && ok "foreign load: bench's own jobs never named, foreign ones named, a broken door excuses nothing, every job of the repository known" || ko "charge.sh: $(echo "$f" | tr '\n' ';')"
sed 's/ || \$5 == "MOK proof VM"//' "$c" > "$t/a.sh"
[ -n "$(juge "$t/a.sh")" ] && ok "seen red: the MOK proof called foreign" || ko "guard BLIND: the MOK proof called foreign"
sed 's/print "load-check: unreadable ledger line: " \$0 > "\/dev\/stderr"; bad = 1/bad = 0/' "$c" > "$t/b.sh"
[ -n "$(juge "$t/b.sh")" ] && ok "seen red: an unreadable line ignored" || ko "guard BLIND: an unreadable line ignored"
grep -v '^# Foreign on purpose' "$c" > "$t/d.sh"
[ -n "$(juge "$t/d.sh")" ] && ok "seen red: a job of the repository unknown to charge.sh" || ko "guard BLIND: a job unknown to charge.sh"
rm -rf "$t"
exit $rouge
