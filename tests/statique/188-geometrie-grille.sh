# THE GEOMETRY OF THE COQUILLE COMES FROM ITS THEME'S GRID, NEVER FROM A PIECE (21/12/2026, operator: « make an ugly
# interface architecturally impossible, like a framework »). Width, height, position, minimum, maximum and every other
# length of a piece = Theme.dim-<n> (or a rhythm scale, guard 187): a CLOSED grid in coquille/theme/tokens.txt
# (1, even up to 160, then multiples of 10; `unbounded`), like Tailwind's numbered scale or Material's grid. A size
# that is missing is added THERE (on the grid), never written in a piece. Refused here, file:line named: any non-zero
# px literal in the code of coquille/src/**/*.slint and theme/components.slint (comments and strings skipped; a unit
# conversion `* 1px`, `/ 1px`, `1px *` is not a value), and a `dim` token off the grid.
# Exceptions = closed TYPES (none today), dead = red.
# couvre: *.slint coquille/theme/tokens.txt
# sabotage: a width in px ; a negative x in px inside an expression ; a dim token off the grid ; a dead exception ; an exception of an unknown type
. "$(dirname "$0")/commun.sh"
# file (relative to coquille/)|type|reason
EXCEPTIONS=''
TYPES=' canvas '
juge() {   # juge <file.slint>...: one « file:line: literal » per px literal outside the theme
  awk '
    FNR == 1 { FILE = FILENAME }
    { l = $0; gsub(/"([^"\\]|\\.)*"/, "\"\"", l); sub(/\/\/.*$/, "", l)
      gsub(/[*\/][ \t]*1px/, "", l); gsub(/1px[ \t]*\*/, "", l)
      rest = l
      while (match(rest, /(^|[^A-Za-z0-9_.-])-?[0-9]+(\.[0-9]+)?px/)) {
        m = substr(rest, RSTART, RLENGTH); sub(/^[^-0-9]/, "", m)
        if (m !~ /^-?0+(\.0+)?px$/) print FILE ":" FNR ": " m " (Theme.dim-<n>, coquille/theme/tokens.txt)"
        rest = substr(rest, RSTART + RLENGTH) } }' "$@"
}
grille() {   # grille <tokens.txt>: one line per dim token off the grid
  awk '$1 == "dim" && $2 != "unbounded" {
    v = $3 + 0
    if (!(v == 1 || (v > 0 && v <= 160 && v % 2 == 0) || (v > 160 && v % 10 == 0)) || $2 != $3) print "dim " $2 " " $3 " off the grid" }
    $1 == "dim" && $2 == "unbounded" && $3 != "100000" { print "dim unbounded is not 100000" }' "$1"
}
comp="$racine/coquille/theme/components.slint"
jetons="$racine/coquille/theme/tokens.txt"
fichiers=$(find "$racine/coquille/src" -name '*.slint' | sort)
km=$(memo_cle $fichiers "$comp" "$jetons")
if memo_lire 188-geometrie-grille "$km" > /dev/null; then ok "geometry: kept verdict (same .slint files and tokens)"; exit $rouge; fi
juger_fichiers "$racine/coquille" "$EXCEPTIONS" "$TYPES" juge $fichiers "$comp"
d=$juges
[ -z "$d" ] && ok "geometry: every width, height, position and length comes from the theme's grid" \
  || ko "geometry written in a piece: $(echo "$d" | sed "s|$racine/||" | tr '\n' ';')"
g=$(grille "$jetons")
[ -z "$g" ] && ok "geometry: every dim token of tokens.txt is on the grid" || ko "tokens.txt: $(echo "$g" | tr '\n' ';')"
# sabotages
t=$(mktemp -d)
printf 'export component X inherits Rectangle {\n    Rectangle { width: 36px; }\n}\n' > "$t/a.slint"
printf 'export component X inherits Rectangle {\n    Rectangle { x: max(-12px, root.shift); }\n}\n' > "$t/b.slint"
printf '%s\n' 'export component X inherits Rectangle {' '    // width: 36px; (old)' '    Label { text: "12px"; }' \
  '    Rectangle { width: Theme.dim-36; height: 0px; x: root.n * 1px; y: -Theme.dim-2; }' '    out property <int> n: self.width / 1px;' '}' > "$t/bon.slint"
printf 'dim 36 36\ndim 1 1\ndim 170 170\ndim unbounded 100000\n' > "$t/bons.txt"
printf 'dim 37 37\n' > "$t/impair.txt"
printf 'dim 36 40\n' > "$t/menteur.txt"
mkdir -p "$t/q/src" && cp "$t/bon.slint" "$t/q/src/bon.slint" && cp "$t/a.slint" "$t/q/src/a.slint"
mort=$(exceptions_typees "$t/q" 'src/bon.slint|canvas|r' "$TYPES" juge)
inconnu=$(exceptions_typees "$t/q" 'src/a.slint|libre|r' "$TYPES" juge)
vive=$(exceptions_typees "$t/q" 'src/a.slint|canvas|r' "$TYPES" juge)
[ -n "$(juge "$t/a.slint")" ] && [ -n "$(juge "$t/b.slint")" ] && [ -z "$(juge "$t/bon.slint")" ] \
  && [ -z "$(grille "$t/bons.txt")" ] && [ -n "$(grille "$t/impair.txt")" ] && [ -n "$(grille "$t/menteur.txt")" ] \
  && has "$mort" 'KO dead' && has "$inconnu" 'KO exception of an unknown type' && has "$vive" 'EXCL ' \
  && ok "guard 188 seen red on its sabotages (and green on good geometry, on a live exception)" \
  || ko "guard 188 blind: width « $(juge "$t/a.slint") », negative « $(juge "$t/b.slint") », good « $(juge "$t/bon.slint") », grid « $(grille "$t/bons.txt") » « $(grille "$t/impair.txt") » « $(grille "$t/menteur.txt") », dead « $mort », unknown « $inconnu », live « $vive »"
rm -rf "$t"
[ "$rouge" = 0 ] && memo_garder 188-geometrie-grille "$km" vert
exit $rouge
