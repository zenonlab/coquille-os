# A route variable whose value holds an apostrophe (NOM="Téléphone d'essai") placed inside '…' in an `attendre "…"`
# string: the apostrophe closes the quote, the check can never match (15/12/2026 pass 1797345198: route 91, the line
# « Téléphone d'essai (Bluetooth) : connecté » was on screen and the route stayed red). Such a value goes in \"…\".
# couvre: tests/vm
# sabotage: '$NOM' inside an attendre string, NOM holding an apostrophe
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <route>...: file:line of each attendre that puts an apostrophe value between '…'
  for f in "$@"; do
    for v in $(grep -oE "^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*=\"[^\"]*'[^\"]*\"" "$f" | sed -E 's/^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*)=.*/\1/' | sort -u); do
      grep -nE "attendre \".*'[^'\"]*\\\$\{?$v\b" "$f" | grep -v '^[0-9]*:[[:space:]]*#' | sed "s|^|$f:|"
    done
  done
}
f=$(fautes "$racine"/tests/vm/[0-9][0-9]-*.sh)
[ -z "$f" ] && ok "routes: no value holding an apostrophe is put between '…' in an attendre string" || ko "apostrophe value inside '…' of an attendre (it closes the quote; write \\\"…\\\"): $f"
t=$(mktemp -d)
printf '%s\n' "NOM=\"Téléphone d'essai\"" "attendre \"x | grep -qF '\$NOM (Bluetooth)'\"" > "$t/91-a.sh"
printf '%s\n' "NOM=\"Téléphone d'essai\"" "attendre \"x | grep -qF \\\"\$NOM (Bluetooth)\\\"\"" "M=\"plain\"" "attendre \"x | grep -q '\$M'\"" > "$t/92-b.sh"
[ -n "$(fautes "$t/91-a.sh")" ] && [ -z "$(fautes "$t/92-b.sh")" ] && ok "apostrophe guard seen red on sabotage, quiet on \\\"…\\\" and on a plain value" || ko "apostrophe guard BLIND or false positive: $(fautes "$t/91-a.sh" "$t/92-b.sh")"
rm -rf "$t"
exit $rouge
