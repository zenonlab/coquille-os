# Clicks of the VM routes: in a WINDOW, always by the element's NAME (`cliquer_nom` of tests/vm/commun.sh,
# AT-SPI standard through `coquille ordi`, without a mouse), never by a hard-coded coordinate. Paid on 29/11: a message
# placed above a list shifted it by 34 px and route 31's « Associer » click landed beside it 1 to 3 times
# in 20. Only TYPED exception (closed list):
#   barre = icons of the bar (30 px layer stuck at the top, nothing shifts it): `cliquer $((larg - N)) 15`.
# 🛑 A `cliquer_nom` NEVER depends on a condition that would skip it silently (`... && cliquer_nom`): it waits for
# the element itself and says ROUGE if it is missing. Paid on 29/11: `activewindow ... && cliquer_nom` skipped the click
# when the window was late, misleading red further on (« Activer () »).
# couvre: tests/vm
# sabotage: a click `cliquer $(regl 389 285)` put back in a route ; a conditional `&& cliquer_nom`
. "$(dirname "$0")/commun.sh"
defauts() {   # defauts <routes folder>: clicks outside the door, one per line
  # ⚡ ONE awk for all the lines (04/12: 108 lines × 5 processes × 3 passes, the static step over budget).
  grep -n 'cliquer' "$1"/[0-9][0-9]-*.sh | grep -v ':[[:space:]]*#' | grep -v 'jalon ' | awk '{
    split($0, a, ":"); sub(/^.*\//, "", a[1]); ou = a[1] ":" a[2]
    if (index($0, "&& cliquer_nom")) print ou ": conditional click (skipped silently if the condition fails)"
    r = $0; gsub(/cliquer_nom [^;&|]*/, "", r); gsub(/cliquer \$\(\(larg - [0-9]+\)\) 15/, "", r)
    if (index(r, "cliquer ")) print ou ": click by coordinate (cliquer_nom, or typed exception barre)" }'; }
d=$(defauts "$racine/tests/vm")
[ -z "$d" ] && ok "routes' clicks: by name, without a mute condition; only the bar (typed) by position" || ko "clicks: $(echo "$d" | tr '\n' ';')"
t=$(mktemp -d); cp "$racine"/tests/vm/[0-9][0-9]-*.sh "$t/"; printf '  cliquer $(regl 389 285)\n' >> "$t/18-wifi.sh"
[ -n "$(defauts "$t")" ] && ok "clicks guard seen red on a click by coordinates" || ko "clicks guard BLIND (coordinates)"
cp "$racine"/tests/vm/18-wifi.sh "$t/18-wifi.sh"; printf 'vrai && cliquer_nom coquille-reglages "Activer"\n' >> "$t/18-wifi.sh"
[ -n "$(defauts "$t")" ] && ok "clicks guard seen red on a conditional click" || ko "clicks guard BLIND (conditional click)"
rm -rf "$t"
exit $rouge
