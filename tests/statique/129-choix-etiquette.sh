# A CHOICE'S VALUE IS READ BY NAME (08/12/2026): before, only its two arrows were AT-SPI targets, so « HDR: Disabled »,
# a scale or a format could be read neither by an agent nor by a route (step 5: the whole OS controllable by an agent).
# Choice (theme/components.slint) exposes « <label>: <value> » as a label (genre 3); every caller MUST give `label:`.
# couvre: *.slint
# sabotage: a Choice without label ; Choice's Target removed from components.slint
# Same file, the folded « Advanced » area: one copy, AdvancedHeader of components.slint (a page writing its own
# « Advanced » header would drift from it, 08/12).
. "$(dirname "$0")/commun.sh"
juge() {   # juge <file.slint>...: « file:line » of a `Choice {` with no `label:` on its line or the 3 next ones
  awk 'FNR == 1 { open = 0 }
    /^[[:space:]]*\/\// { next }
    open && /label:/ { open = 0 }
    open && FNR - open > 3 { print FILENAME ":" open; open = 0 }
    /(^|[^A-Za-z])Choice[[:space:]]*\{/ && $0 !~ /component Choice/ { if ($0 ~ /label:/) open = 0; else open = FNR }
    END { if (open) print FILENAME ":" open }' "$@"
}
expose() {   # expose <components.slint>: the Choice component names its value through a label Target
  awk '/export component Choice/ { c = 1 } c && /^}/ { c = 0 } c && /Target \{ name: root.label/ && /genre: 3/ { f = 1 } END { exit !f }' "$1"
}
fichiers=$(find "$racine/coquille/src" -name '*.slint')
d=$(juge $fichiers)
[ -z "$d" ] && ok "choices: every Choice gives its label, its value is read by name" \
  || ko "Choice without label: (its value unreadable by name): $(echo "$d" | sed "s|$racine/||" | tr '\n' ' ')"
expose "$racine/coquille/theme/components.slint" && ok "choices: Choice exposes « label: value » as a genre-3 target" \
  || ko "Choice no longer exposes its value (Target { name: root.label … genre: 3 } missing in theme/components.slint)"
a=$(grep -rln --include=*.slint '@tr("Advanced")' "$racine/coquille/src")
[ -z "$a" ] && ok "advanced area: one copy (AdvancedHeader)" || ko "« Advanced » header copied outside AdvancedHeader: $(echo "$a" | sed "s|$racine/||" | tr '
' ' ')"
t=$(mktemp -d)
printf 'X := Rectangle {\n    Choice {\n        value: "a";\n        name-previous: "p";\n        name-next: "n";\n    }\n}\n' > "$t/a.slint"
sed '/Target { name: root.label/d' "$racine/coquille/theme/components.slint" > "$t/c.slint"
[ -n "$(juge "$t/a.slint")" ] && ! expose "$t/c.slint" && ok "guard 129 seen red on its two sabotages" \
  || ko "guard 129 blind (caller $(juge "$t/a.slint"), component exposed anyway)"
rm -rf "$t"
exit $rouge
