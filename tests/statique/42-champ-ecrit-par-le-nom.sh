# Every input field of the coquille (TextInput) is WRITTEN by name (AT-SPI EditableText, `coquille ordi taper`):
# it MUST carry a Target of genre 1 (field) or 2 (masked), placed on it. Without it, the AI sees only a button or
# nothing, and falls back on wtype, so on the USER's keyboard (30/11/2026: text lost without a focused window).
# Rule: in each .slint, number of `TextInput {` ≤ number of `Target { … genre: … }` (comments ignored).
# couvre: coquille/src coquille/theme
# sabotage: a TextInput without a Target with genre
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <folder…>: files where fields have no Target with genre
  find "$@" -name '*.slint' | while read -r f; do
    n=$(grep -v '^[[:space:]]*//' "$f" | grep -c 'TextInput[[:space:]]*{')
    g=$(grep -v '^[[:space:]]*//' "$f" | grep -c 'Target[[:space:]]*{.*genre:')
    if [ "$n" -gt "$g" ]; then echo "$(basename "$f") ($n champ(s), $g cible(s) de champ)"; fi
  done
}
f=$(fautes "$racine/coquille/src" "$racine/coquille/theme")
[ -z "$f" ] && ok "coquille: each input field is written by name (Target with genre)" || ko "field without a Target of genre 1 or 2 (invisible to coquille ordi taper): $f"
t=$(mktemp -d)
printf 'component A inherits Rectangle {\n    champ := TextInput { }\n    // Target { name: "x"; genre: 1; }\n}\n' > "$t/a.slint"
[ -n "$(fautes "$t")" ] && ok "fields guard seen red on sabotage (Target in a comment)" || ko "fields guard BLIND"
printf 'component A inherits Rectangle {\n    champ := TextInput { }\n    Target { name: "x"; genre: 1; }\n}\n' > "$t/a.slint"
[ -z "$(fautes "$t")" ] && ok "fields guard: a field with its Target passes" || ko "fields guard refuses a correct field"
rm -rf "$t"
exit $rouge
