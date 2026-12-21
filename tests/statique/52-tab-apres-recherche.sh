# In the launcher, Tab (preview of the chosen file) leaves only AFTER the end of the search: `chercher_lanceur` of
# tests/vm/commun.sh. Paid on 30/11/2026: 28 and 50 sent Tab right after the text (empty or changing list:
# « Tab opens nothing », red in the background queue). Return as well, helpers of commun.sh included: paid on
# 16/12/2026, `lancer_foot` typed « foot » then Return at once, the search not done, no foot, launcher left open (94 red).
# couvre: tests/vm
# sabotage: text then Tab chained without waiting for the search ; text then Return chained in a helper
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <routes folder>
  # Return only where the line waits for the LAUNCHER (a password field's Return, 21, is no search).
  grep -n -E "wtype '[^']*' *[;&|]+ *wtype -k (Tab|Return)" "$1"/[0-9]*.sh "$1"/commun.sh 2>/dev/null | grep -v '^[^:]*:[0-9]*:[[:space:]]*#' \
    | grep -E 'wtype -k Tab|lanceur' | grep -v '# mode ia: ' || true   # typed exception: the AI mode has no search (27)
}
f=$(fautes "$racine/tests/vm")
[ -z "$f" ] && ok "VM routes: launcher's Tab and Return only after the end of the search" || ko "Tab or Return chained to the text: $(echo "$f" | head -2 | cut -c1-140)"
grep -q '^chercher_lanceur()' "$racine/tests/vm/commun.sh" && ok "commun.sh provides chercher_lanceur" || ko "chercher_lanceur missing from commun.sh"
t=$(mktemp -d); printf "attendre x && { wtype 'zznote'; wtype -k Tab; }\n" > "$t/99-essai.sh"
[ -n "$(fautes "$t")" ] && ok "Tab guard seen red on text then Tab chained" || ko "Tab guard BLIND"
rm -f "$t/99-essai.sh"; printf "x() { attendre 'class: coquille-lanceur' && { wtype 'foot'; wtype -k Return; }; }\n" > "$t/commun.sh"
[ -n "$(fautes "$t")" ] && ok "Return guard seen red on text then Return chained in commun.sh" || ko "Return guard BLIND in commun.sh"
rm -rf "$t"
exit $rouge
