# The bench's ORDER is the first task of the work list that needs no bench (operator, 30/11/2026: « you must never
# wait for a quota; the bench tells you what you must do »). Paid on 30/11: an hour of waiting « for the quota ».
# assay shows it on a quota refusal (NEXT TASK, plan::next_task, C7); here: the single list of the remaining work,
# tests/banc/a-faire.txt, always HAS such a task.
# couvre: tests/banc/a-faire.txt
# sabotage: a list without any task doable without a bench
. "$(dirname "$0")/commun.sh"
libre() {   # libre <list>: defect
  [ -n "$(grep '^- ' "$1" | grep -v '^- (banc)' | grep -v '^- (opérateur)')" ] || echo "no task doable without a bench"; }
[ -z "$(libre "$racine/tests/banc/a-faire.txt")" ] && ok "a-faire.txt: at least one task doable without a bench" \
  || ko "a-faire.txt without a task doable without a bench (write the next one)"
t=$(mktemp); printf -- '- (banc) play 42\n- (opérateur) key\n' > "$t"
[ -n "$(libre "$t")" ] && ok "free-task guard seen red on a list without free work" || ko "free-task guard BLIND"
rm -f "$t"
exit $rouge
