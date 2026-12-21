# VM routes: a route arrives as `bash -c` text through SSH (tests/vm/lancer.sh), so ALL its text is in
# the arguments of a living process. A `ps … | grep "<string written in clear>"` finds ITSELF there: red for life
# (48-comptes, 30/11/2026: « password in argument » seen at each run, account nonetheless created). The searched string
# MUST be a variable built at run time (e.g. MDP="essai-coquille-$((0 + 1))").
# couvre: tests/vm
# sabotage: a route that searches a password written in clear in ps
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <folder>: ps -e… | grep on a literal string (without $), comments excluded
  for f in "$1"/*.sh; do
    grep -nE 'ps -e[a-z]*.*\|[[:space:]]*grep' "$f" 2>/dev/null | grep -v '^[0-9]*:[[:space:]]*#' \
      | grep -vE 'grep( -[a-zA-Z]+)* "?\$' | sed "s|^|$(basename "$f"):|"
  done
}
f=$(fautes "$racine/tests/vm")
[ -z "$f" ] && ok "VM routes: ps searched by a variable, never by a string of the route's text" || ko "ps searches a string written in clear (finds itself): $(echo "$f" | cut -c1-160)"
t=$(mktemp -d); printf 'ps -eo args | grep -q "[e]ssai-coquille-1" && ko fuite\n' > "$t/01-a.sh"
[ -n "$(fautes "$t")" ] && ok "ps-itself guard seen red on sabotage" || ko "ps-itself guard BLIND"
printf 'ps -eo pid,args | grep -F "$MDP" | grep -v grep\n' > "$t/01-a.sh"
[ -z "$(fautes "$t")" ] && ok "ps-itself guard: a variable passes" || ko "ps-itself guard refuses a variable"
rm -rf "$t"
exit $rouge
