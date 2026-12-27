# BENCH LOCKS (operator, 30/11/2026: « 2 benches in a row = forbidden; the full suite rare; make it impossible »):
# test-time quota (assay C7), automatic full suite at ratio × its duration (C12), reds replayed free on fixed code
# only (C9), `--tout` removed, routes played ONLY by the bench (lancer.sh refuses without BANC_JOUEUR). The rules of
# the original counter and full-suite scripts live as assay's oracles (crates/assay/src/old_bench.rs, C20, 20/12/2026).
# Harness lock: ~/.claude/hooks/garde-tests-longs-core.js.
# couvre: tests/banc.sh tests/banc assay.conf tests/vm/lancer.sh coquille/outils/lieux.sh tests/vm/commun.sh
# sabotage: the operator's ratio changed ; a giant reserve ; the work list removed from assay.conf
. "$(dirname "$0")/commun.sh"
k=$(memo_cle "$racine/assay.conf" "$racine/tests/banc.sh" "$racine/tests/vm/lancer.sh" "$racine/tests/vm/commun.sh" "$racine/coquille/outils/lieux.sh")-$([ -f "$racine/tests/banc/a-faire.txt" ] && echo liste)
if memo_lire 31-serrures "$k" > /dev/null; then ok "serrures-banc: kept verdict (same settings and bench scripts)"; exit $rouge; fi
liste() {   # liste <assay.conf>: defect
  grep -q '^work-list tests/banc/a-faire.txt$' "$1" && [ -f "$racine/tests/banc/a-faire.txt" ] || echo "output without a next order (work-list missing from assay.conf)"; }
# The OPERATOR's values (formerly tests/banc/compteur.conf, removed on 20/12/2026 with its script): 1 s of green
# test = 30 s of waiting, reserve 1 s (no burst). NEVER changed without his agreement: this guard is their lock.
quota() {   # quota <assay.conf>: defect
  q=$(awk '$1 == "ratio" || $1 == "full" {print $1, $2}' "$1" | sort | paste -sd' ')
  [ "$q" = "full 1 ratio 30" ] || echo "quota « $q » is not the operator's « full 1 ratio 30 » (changed without his agreement?)"; }
[ -z "$(liste "$racine/assay.conf")" ] && ok "bench: ORDER drawn from tests/banc/a-faire.txt (assay.conf work-list)" || ko "bench: $(liste "$racine/assay.conf")"
[ -z "$(quota "$racine/assay.conf")" ] && ok "bench: assay.conf's quota is the operator's (ratio 30, full 1)" || ko "bench: $(quota "$racine/assay.conf")"
sh "$racine/tests/banc.sh" --tout > /dev/null 2>&1; [ $? = 2 ] && ok "bench: --tout refused" || ko "bench: --tout still accepted"
env -u BANC_JOUEUR sh "$racine/tests/vm/lancer.sh" 00-services 2>&1 | grep -q '^REFUSED' && ok "routes: refused outside the bench" || ko "routes: lancer.sh plays without the bench"
t=$(mktemp -d)
sed 's/^ratio 30$/ratio 3/' "$racine/assay.conf" > "$t/ratio.conf"; sed 's/^full 1$/full 99999/' "$racine/assay.conf" > "$t/plein.conf"
sed '/^work-list /d' "$racine/assay.conf" > "$t/liste.conf"
[ -n "$(quota "$t/ratio.conf")" ] && [ -n "$(quota "$t/plein.conf")" ] && [ -n "$(liste "$t/liste.conf")" ] \
  && ok "bench locks seen red on three sabotages (ratio changed, giant reserve, no work list)" || ko "bench locks BLIND"
rm -rf "$t"
[ "$rouge" = 0 ] && memo_garder 31-serrures "$k" vert
exit $rouge
