# AN INACTIVE BUTTON IS NEVER ACTIVATED IN SILENCE (08/12/2026): a TouchArea with `enabled:` drops a click, but the
# AT-SPI activation (coquille ordi, VM routes, any AI) injects one and the kernel logs « activated » (found 08/12 while
# reading route 42's flaky red; not proven its cause). The Target beside such a TouchArea MUST carry `active:` (src/atspi.rs then
# shows it dimmed and refuses its DoAction, test inactive_element_refused_and_dimmed).
# couvre: *.slint
# sabotage: Button's Target without active ; a TouchArea's Target without active in a piece
. "$(dirname "$0")/commun.sh"
juge() {   # juge <file.slint>...: « file:line » of a Target beside a disableable TouchArea without `active:`
  awk 'FNR == 1 { touch = 0; armed = 0 }
    /^[[:space:]]*\/\// { next }
    /TouchArea[[:space:]]*\{/ { touch = FNR }
    /enabled:/ && touch && FNR - touch <= 3 { armed = FNR }
    /Target[[:space:]]*\{/ && armed && FNR - armed <= 12 { if ($0 !~ /active:/) print FILENAME ":" FNR; armed = 0 }' "$@"
}
fichiers=$(find "$racine/coquille/src" "$racine/coquille/theme" -name '*.slint')
d=$(juge $fichiers)
[ -z "$d" ] && ok "inactive buttons: every Target beside a disableable TouchArea says whether it is active" \
  || ko "Target without active: beside a TouchArea with enabled: $(echo "$d" | sed "s|$racine/||" | tr '\n' ' ')"
t=$(mktemp -d)
sed 's/Target { name: root.visible ? root.name : ""; active: root.active; }/Target { name: root.visible ? root.name : ""; }/' \
  "$racine/coquille/theme/components.slint" > "$t/a.slint"
printf 'R := Rectangle {\n    z := TouchArea {\n        enabled: false;\n    }\n    Target { name: "x"; }\n}\n' > "$t/b.slint"
[ -n "$(juge "$t/a.slint")" ] && [ -n "$(juge "$t/b.slint")" ] && ok "guard 124 seen red on its two sabotages" \
  || ko "guard 124 blind to a Target without active: (components $(juge "$t/a.slint"), piece $(juge "$t/b.slint"))"
rm -rf "$t"
exit $rouge
