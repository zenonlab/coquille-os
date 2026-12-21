# A VM route NEVER rewrites a variable of tests/vm/commun.sh (`_t0`, `_a_n`…): 30/11/2026, 39-alimentation
# set `_t0=$(date +%s.%N)`; the verdicts' clock became a calculation error (« [ ms] ») for the whole rest of the
# route. A route's variables take a name of their own.
# couvre: tests/vm
# sabotage: a route that rewrites _t0
. "$(dirname "$0")/commun.sh"
reservees=$(grep -v '^[[:space:]]*#' "$racine/tests/vm/commun.sh" | grep -oE '(^|[^a-zA-Z0-9_])_[a-z0-9_]+=' | grep -oE '_[a-z0-9_]+' | sort -u)
# ⚡ ONE grep for all the variables and all the files (alternation), never a file × variable loop:
# 04/12, ~60 routes × N variables × 3 processes = the static step over budget.
re="(^|[^a-zA-Z0-9_\$])($(echo $reservees | tr ' ' '|'))="
fautes() {   # fautes <file…>: assignments of a reserved variable outside comments
  grep -HnE "$re" "$@" | grep -v '^[^:]*:[0-9]*:[[:space:]]*#' | sed 's|^.*/||'
}
[ -n "$reservees" ] && ok "variables of commun.sh read ($(echo $reservees | wc -w))" || ko "no variable read in commun.sh (blind guard)"
f=$(fautes "$racine"/tests/vm/[0-9]*.sh)
[ -z "$f" ] && ok "VM routes: no variable of commun.sh rewritten" || ko "route that rewrites a variable of commun.sh: $(echo "$f" | head -3 | cut -c1-160)"
t=$(mktemp -d); printf 'x=1\n_t0=$(date +%%s.%%N)\n' > "$t/99-essai.sh"
[ -n "$(fautes "$t/99-essai.sh")" ] && ok "commun.sh variables guard seen red on sabotage (_t0)" || ko "commun.sh variables guard BLIND"
printf '# _t0=1 en commentaire\nt_clic=1\n' > "$t/99-essai.sh"
[ -z "$(fautes "$t/99-essai.sh")" ] && ok "variables guard: comment and own name pass" || ko "variables guard refuses an own name"
rm -rf "$t"
exit $rouge
