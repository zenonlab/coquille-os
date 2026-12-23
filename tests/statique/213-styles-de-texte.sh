# A PIECE NAMES THE STYLE OF ITS TEXT, IT NEVER WRITES IT AGAIN (23/12/2026, operator: « reusable elements, like really
# professional systems »). Measured that day: font, size, weight and colour rewritten at ~230 texts. They live once, in
# `Label { look: TextStyle.x }` (theme/components.slint). Refused here, file:line named:
# - `font-family: Theme.font-interface` anywhere but a text field (`TextInput`, which has no Label);
# - in a Label, a `font-size:` that a style already carries (14, 13, 12, 11, 18): name the style. A size no style has
#   (a clock, a big number) stays written at the call; a `color:` there says a meaning.
# couvre: *.slint
# sabotage: the interface font written in a Label ; a style's size written in a Label ; the same after a nested block ; the enum of the styles emptied
. "$(dirname "$0")/commun.sh"
juge() {   # juge <file.slint>...: one « file:line: fault » per style written again
  awk '
    FNR == 1 { n = 0; buf = "" }
    { l = $0; gsub(/"[^"]*"/, "\"\"", l); sub(/\/\/.*$/, "", l); rest = l
      while (match(rest, /[{};]/)) {
        c = substr(rest, RSTART, 1); buf = buf substr(rest, 1, RSTART - 1); rest = substr(rest, RSTART + 1)
        if (c == "{") { sub(/[ \t]+$/, "", buf); k = buf; sub(/^.*[^A-Za-z0-9_-]/, "", k); kind[++n] = k }
        else if (c == "}") { if (n > 0) n-- }
        else {
          if (buf ~ /(^|[^A-Za-z-])font-family[ \t]*:[ \t]*Theme[.]font-interface[ \t]*$/ && kind[n] != "TextInput" && kind[n] != "Text")
            print FILENAME ":" FNR ": the interface font written again (Label carries it)"
          if (kind[n] == "Label" && buf ~ /(^|[^A-Za-z-])font-size[ \t]*:[ \t]*Theme[.]size-text(-body|-footnote|-small|-title)?[ \t]*$/)
            print FILENAME ":" FNR ": the size of a style written in a Label (look: TextStyle.x)" }
        buf = "" }
      buf = buf rest " " }' "$@"
}
styles() { awk '/^export enum TextStyle [{]/ { n = gsub(/[a-z]+[ ]*[,}]/, "&") } END { exit !(n >= 6) }' "$1"; }
comp="$racine/coquille/theme/components.slint"
fichiers=$(find "$racine/coquille/src" -name '*.slint' | sort)
km=$(memo_cle $fichiers "$comp")
if memo_lire 213-styles-de-texte "$km" > /dev/null; then ok "text styles: kept verdict (same .slint files)"; exit $rouge; fi
d=$(juge $fichiers "$comp")
[ -z "$d" ] && ok "text styles: every text names its style, no font nor style size written in a piece" \
  || ko "text style written again in a piece: $(echo "$d" | sed "s|$racine/||" | tr '\n' ';')"
styles "$comp" && ok "text styles: TextStyle carries its six styles" || ko "TextStyle lost a style in theme/components.slint"
# sabotages
t=$(mktemp -d)
printf 'export component X inherits Rectangle {\n    default-font-family: Theme.font-interface;\n    // font-family: Theme.font-interface; (old)\n    Label { fit: Fit.line; look: TextStyle.note; text: "a; {b"; }\n    Label { fit: Fit.line; font-size: Theme.size-text-clock; }\n    Glyph { font-size: Theme.size-text; }\n    TextInput { font-family: Theme.font-interface; font-size: Theme.size-text; }\n}\n' > "$t/bon.slint"
sed 's/look: TextStyle[.]note;/font-family: Theme.font-interface;/' "$t/bon.slint" > "$t/a.slint"
sed 's/look: TextStyle[.]note;/font-size: Theme.size-text-body;/' "$t/bon.slint" > "$t/b.slint"
printf 'export component X inherits Rectangle {\n    t := Label {\n        fit: Fit.line;\n        states [ a when true: { } ]\n        font-size: Theme.size-text;\n    }\n}\n' > "$t/c.slint"
sed 's/^export enum TextStyle.*/export enum TextStyle { body }/' "$comp" > "$t/comp.slint"
[ -z "$(juge "$t/bon.slint")" ] && [ -n "$(juge "$t/a.slint")" ] && [ -n "$(juge "$t/b.slint")" ] && [ -n "$(juge "$t/c.slint")" ] \
  && ! styles "$t/comp.slint" \
  && ok "guard 213 seen red on its sabotages (and green on good texts, a field, an icon, a clock)" \
  || ko "guard 213 blind: good « $(juge "$t/bon.slint") », font « $(juge "$t/a.slint") », size « $(juge "$t/b.slint") », nested « $(juge "$t/c.slint") »"
rm -rf "$t"
[ "$rouge" = 0 ] && memo_garder 213-styles-de-texte "$km" vert
exit $rouge
