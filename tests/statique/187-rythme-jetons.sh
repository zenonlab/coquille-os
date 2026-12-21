# THE RHYTHM OF THE COQUILLE COMES FROM ITS THEME, NEVER FROM A PIECE (21/12/2026, operator: « make an ugly interface
# architecturally impossible, like a framework »). Spacing, padding, text size, corner radius, stroke and letter
# spacing are CLOSED scales in coquille/theme/tokens.txt (Theme.space-*, Theme.size-text-*, Theme.radius-*,
# Theme.size-stroke-*, Theme.size-tracking-*): a step that is missing is added THERE, never written in a piece. Refused
# here, file:line named: a px literal in the value of one of those properties, in every .slint of coquille/src and in
# theme/components.slint (theme.slint is generated from the tokens). Ternaries count (`a ? 8px : 0px`).
# Exceptions = closed TYPES (none today), dead = red.
# couvre: *.slint coquille/theme/tokens.txt
# sabotage: a spacing in px ; a font-size in px inside a ternary ; a padding-left in px ; a border-radius in px ; a dead exception ; an exception of an unknown type
. "$(dirname "$0")/commun.sh"
# file (relative to coquille/)|type|reason
EXCEPTIONS=''
TYPES=' canvas '
juge() {   # juge <file.slint>...: one « file:line: property » per px literal in a rhythm property
  awk '
    FNR == 1 { FILE = FILENAME }
    { l = $0; sub(/\/\/.*$/, "", l)
      rest = l
      while (match(rest, /(^|[;{ \t])(spacing|padding|padding-left|padding-right|padding-top|padding-bottom|font-size|border-radius|border-width|letter-spacing)[ \t]*:[^;{}]*[0-9]px/)) {
        m = substr(rest, RSTART, RLENGTH); sub(/^[;{ \t]/, "", m); sub(/[ \t]*:.*/, "", m)
        print FILE ":" FNR ": " m " in px (Theme.<scale>-<step>, coquille/theme/tokens.txt)"
        rest = substr(rest, RSTART + RLENGTH) } }' "$@"
}
comp="$racine/coquille/theme/components.slint"
fichiers=$(find "$racine/coquille/src" -name '*.slint' | sort)
km=$(memo_cle $fichiers "$comp")
if memo_lire 187-rythme-jetons "$km" > /dev/null; then ok "rhythm: kept verdict (same .slint files)"; exit $rouge; fi
juger_fichiers "$racine/coquille" "$EXCEPTIONS" "$TYPES" juge $fichiers "$comp"
d=$juges
[ -z "$d" ] && ok "rhythm: every spacing, padding, text size, radius, stroke and tracking comes from the theme's scales" \
  || ko "rhythm written in a piece: $(echo "$d" | sed "s|$racine/||" | tr '\n' ';')"
# sabotages
t=$(mktemp -d)
printf 'export component X inherits Rectangle {\n    HorizontalLayout { spacing: 10px; }\n}\n' > "$t/a.slint"
printf 'export component X inherits Rectangle {\n    Label { fit: Fit.line; font-size: root.big ? Theme.size-text : 13px; }\n}\n' > "$t/b.slint"
printf 'export component X inherits Rectangle {\n    VerticalLayout {\n        padding-left: 6px;\n    }\n}\n' > "$t/c.slint"
printf 'export component X inherits Rectangle {\n    Rectangle { border-radius: 4px; }\n}\n' > "$t/d.slint"
printf 'export component X inherits Rectangle {\n    // spacing: 10px; (old)\n    HorizontalLayout { spacing: Theme.space-medium; padding: Theme.space-wide; }\n    Rectangle { width: 36px; height: 1px; border-radius: Theme.radius-small; }\n    Label { fit: Fit.line; font-size: root.big ? Theme.size-text-large : Theme.size-text; }\n}\n' > "$t/bon.slint"
mkdir -p "$t/q/src" && cp "$t/bon.slint" "$t/q/src/bon.slint" && cp "$t/a.slint" "$t/q/src/a.slint"
mort=$(exceptions_typees "$t/q" 'src/bon.slint|canvas|r' "$TYPES" juge)
inconnu=$(exceptions_typees "$t/q" 'src/a.slint|libre|r' "$TYPES" juge)
vive=$(exceptions_typees "$t/q" 'src/a.slint|canvas|r' "$TYPES" juge)
[ -n "$(juge "$t/a.slint")" ] && [ -n "$(juge "$t/b.slint")" ] && [ -n "$(juge "$t/c.slint")" ] && [ -n "$(juge "$t/d.slint")" ] \
  && [ -z "$(juge "$t/bon.slint")" ] \
  && has "$mort" 'KO dead' && has "$inconnu" 'KO exception of an unknown type' && has "$vive" 'EXCL ' \
  && ok "guard 187 seen red on its sabotages (and green on good rhythm, on a live exception)" \
  || ko "guard 187 blind: spacing « $(juge "$t/a.slint") », ternary « $(juge "$t/b.slint") », padding « $(juge "$t/c.slint") », radius « $(juge "$t/d.slint") », good « $(juge "$t/bon.slint") », dead « $mort », unknown « $inconnu », live « $vive »"
rm -rf "$t"
[ "$rouge" = 0 ] && memo_garder 187-rythme-jetons "$km" vert
exit $rouge
