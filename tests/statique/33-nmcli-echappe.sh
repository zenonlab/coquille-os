# VM routes: `nmcli -g` ESCAPES the colons of values (`user\:arch`, nmcli(1) « --get-values »); a
# value with colons searched as is NEVER matches (01/12: 46-reseau-prive red, import successful).
# Rule: a line that reads `nmcli -g` then searches a pattern with colons MUST remove the escaping (`tr -d '\\'`).
# couvre: tests/vm
# sabotage: nmcli -g followed by a grep "x:y" without tr
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <folder>: lines nmcli -g | grep "…:…" without tr -d (comments excluded)
  grep -n 'nmcli -g' "$1"/*.sh 2>/dev/null | grep -v '^[^:]*:[0-9]*:[[:space:]]*#' \
    | grep -E "grep[^|]*[\"'][^\"']*[[:alnum:]]:[[:alnum:]]" | grep -v "tr -d"
}
f=$(fautes "$racine/tests/vm")
[ -z "$f" ] && ok "nmcli -g: colons unescaped before comparison" || ko "nmcli -g compared with a colon pattern without tr -d: $f"
t=$(mktemp -d); printf 'nmcli -g connection.permissions connection show x | grep -q "user:arch"\n' > "$t/01-a.sh"
[ -n "$(fautes "$t")" ] && ok "nmcli -g guard seen red on sabotage" || ko "nmcli -g guard BLIND"
rm -rf "$t"
exit $rouge
