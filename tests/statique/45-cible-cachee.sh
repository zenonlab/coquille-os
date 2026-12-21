# A shared component (Bouton, ButtonRound, fields…) hidden by `visible: false` does NOT announce itself to the AT-SPI reading:
# its Target carries `name: root.visible ? root.name : ""` (empty name = not read). 30/11/2026, measured: « Compte suivant »
# of the greeter, hidden with a single account, was listed by `coquille ordi liste` then « not taken (nothing under the point) ».
# couvre: coquille/theme/components.slint
# sabotage: a component's Target that reuses root.name without condition
. "$(dirname "$0")/commun.sh"
fautes() { grep -n 'Target[[:space:]]*{[[:space:]]*name:[[:space:]]*root\.name[[:space:]]*;' "$1" | grep -v '^[0-9]*:[[:space:]]*//'; }
f=$(fautes "$racine/coquille/theme/components.slint")
[ -z "$f" ] && ok "components: a hidden element does not announce itself to the reading" || ko "Target without a visibility condition in components.slint: $f"
t=$(mktemp -d); printf '    Target { name: root.name; }\n' > "$t/a.slint"
[ -n "$(fautes "$t/a.slint")" ] && ok "hidden targets guard seen red on sabotage" || ko "hidden targets guard BLIND"
rm -rf "$t"
exit $rouge
