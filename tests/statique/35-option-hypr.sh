# VM routes: a Hyprland option is read through the SINGLE door `$HOPT` of tests/vm/commun.sh (value only, whatever
# its type). 01/12: three home-made readers diverged, 49 expected « int: 0 » for an option that became bool in
# 0.57.2 (red for life, function nonetheless right).
# couvre: tests/vm
# sabotage: a route that reads hyprctl getoption itself
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <folder>: getoption outside commun.sh (comments excluded)
  for f in "$1"/*.sh; do
    [ "$(basename "$f")" = commun.sh ] && continue
    grep -n 'hyprctl getoption' "$f" 2>/dev/null | grep -v '^[0-9]*:[[:space:]]*#' | sed "s|^|$(basename "$f"):|"
  done
}
f=$(fautes "$racine/tests/vm")
[ -z "$f" ] && ok "Hyprland options read through the single door \$HOPT" || ko "getoption read outside commun.sh: $(echo "$f" | cut -c1-120)"
grep -q 'export HOPT=' "$racine/tests/vm/commun.sh" && ok "door \$HOPT present in commun.sh" || ko "door \$HOPT missing from commun.sh"
t=$(mktemp -d); printf "attendre 'hyprctl getoption animations:enabled | grep -q \"int: 0\"'\n" > "$t/01-a.sh"
[ -n "$(fautes "$t")" ] && ok "Hyprland options guard seen red on sabotage" || ko "Hyprland options guard BLIND"
rm -rf "$t"
exit $rouge
