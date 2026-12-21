# A FILLED TEXT FIELD KEEPS ITS NAME (08/12/2026, seen on ikev2.png: « vpn.example.org » and « alice » with no name,
# the grey prompt was the only one and vanished at the first letter). FieldText and FieldPwd (theme/components.slint)
# float `label` (default = `name`) at the top of the box once filled, box height unchanged (no layout jump).
# Two halves: every caller gives a non-empty `name:` (and never blanks `label:`), and both components still draw
# `root.label` with the value slid down when filled.
# couvre: *.slint
# sabotage: a FieldText without name ; a FieldPwd with an empty label ; FieldText's label line removed from components.slint
. "$(dirname "$0")/commun.sh"
juge() {   # juge <file.slint>...: « file:line » of a FieldText/FieldPwd use with no non-empty name, or an empty label
  awk 'FNR == 1 { open = 0 }
    /^[[:space:]]*\/\// { next }
    !open && /(^|[^A-Za-z])Field(Text|Pwd)[[:space:]]*\{/ && $0 !~ /component Field/ {
      open = FNR; depth = 0; named = 0; blank = 0
      $0 = substr($0, index($0, "Field")) }
    open {
      if ($0 ~ /(^|[^-A-Za-z])name:[[:space:]]*[^"[:space:];]/ || $0 ~ /(^|[^-A-Za-z])name:[[:space:]]*"[^"]/) named = 1
      if ($0 ~ /(^|[^-A-Za-z])label:[[:space:]]*""/) blank = 1
      line = $0; o = gsub(/\{/, "", line); line = $0; c = gsub(/\}/, "", line); depth += o - c
      if (depth <= 0) { if (!named || blank) print FILENAME ":" open; open = 0 } }
    END { if (open) print FILENAME ":" open }' "$@"
}
expose() {   # expose <components.slint>: FieldText AND FieldPwd draw root.label, default name, value slid when filled
  awk '/export component Field(Text|Pwd)/ { c = $3; n[c] = 0 } c && /^}/ { c = "" }
    c && /property <string> label: root\.name;/ { n[c]++ }
    c && /text: root\.label;/ { n[c]++ }
    c && /y: root\.(text|pwd) != "" && root\.label != "" \? caption\.y \+ caption\.height : 0px;/ { n[c]++ }
    END { exit !(n["FieldText"] == 3 && n["FieldPwd"] == 3) }' "$1"
}
fichiers=$(find "$racine/coquille/src" -name '*.slint')
# Verdict kept (doc coquille-banc-memo.md): the key = every .slint read (list sorted) and components.slint.
km=$(memo_cle $(echo "$fichiers" | sort) "$racine/coquille/theme/components.slint")
if memo_lire 131-champ-etiquette "$km" > /dev/null; then ok "fields: kept verdict (same .slint files)"; exit $rouge; fi
d=$(juge $fichiers)
[ -z "$d" ] && ok "fields: every FieldText/FieldPwd gives its name, kept above the value once filled" \
  || ko "FieldText/FieldPwd without a name (or with an empty label: nothing says what the value is once typed): $(echo "$d" | sed "s|$racine/||" | tr '\n' ' ')"
expose "$racine/coquille/theme/components.slint" && ok "fields: FieldText and FieldPwd float their label at the top once filled" \
  || ko "FieldText/FieldPwd no longer float their name (label: root.name, text: root.label, value slid under the caption) in theme/components.slint"
t=$(mktemp -d)
printf 'X := Rectangle {\n    FieldText {\n        prompt: "a";\n        validate => { root.go(); }\n    }\n}\n' > "$t/a.slint"
printf 'X := Rectangle {\n    FieldPwd { name: @tr("P"); label: ""; prompt: "p"; }\n}\n' > "$t/b.slint"
printf 'X := Rectangle {\n    FieldText { name: @tr("Server"); name-display: "x"; prompt: "s"; }\n}\n' > "$t/bon.slint"
awk '/export component FieldText/ { c = 1 } c && /^}/ { c = 0 } !(c && /text: root\.label;/)' \
  "$racine/coquille/theme/components.slint" > "$t/c.slint"
[ -n "$(juge "$t/a.slint")" ] && [ -n "$(juge "$t/b.slint")" ] && [ -z "$(juge "$t/bon.slint")" ] && ! expose "$t/c.slint" \
  && ok "guard 131 seen red on its three sabotages (and green on a named field)" \
  || ko "guard 131 blind (no name: $(juge "$t/a.slint"), empty label: $(juge "$t/b.slint"), good one: $(juge "$t/bon.slint"))"
rm -rf "$t"
[ "$rouge" = 0 ] && memo_garder 131-champ-etiquette "$km" vert
exit $rouge
