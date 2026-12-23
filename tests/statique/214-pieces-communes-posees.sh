# A COMMON PIECE IS PLACED WHOLE, AND NEVER DRAWN AGAIN BY HAND (23/12/2026, dashboard: two switches drawn 18 px too low, one
# out of its card). `Switch`, `Button`, `ButtonRound` centre themselves in their row; placed by hand (`y:`), an element
# without `height:` takes its PARENT's, and they centre in that. Refused here, file:line named:
# - one of them with a `y:` of its own and no `height:`;
# - a `Rectangle` with a border, a background that follows the pointer and a `TouchArea`: a button drawn by hand
#   (`Button`, `ButtonRound` do it, all alike).
# couvre: *.slint
# sabotage: a Switch placed by y without height ; a ButtonRound placed so on several lines ; a button drawn by hand
. "$(dirname "$0")/commun.sh"
juge() {   # juge <file.slint>...: one « file:line: fault » per piece badly placed or drawn again
  awk '
    FNR == 1 { n = 0; buf = "" }
    { l = $0; gsub(/"[^"]*"/, "\"\"", l); sub(/\/\/.*$/, "", l); rest = l
      while (match(rest, /[{};]/)) {
        c = substr(rest, RSTART, 1); buf = buf substr(rest, 1, RSTART - 1); rest = substr(rest, RSTART + 1)
        if (c == "{") {
          sub(/[ \t]+$/, "", buf); k = buf; sub(/^.*[^A-Za-z0-9_-]/, "", k)
          if (n > 0 && k == "TouchArea") touch[n] = 1
          n++; kind[n] = (buf ~ /component/) ? "" : k; line[n] = FNR; y[n] = h[n] = touch[n] = edge[n] = hover[n] = 0 }
        else if (c == "}") {
          if (n > 0) {
            if (kind[n] ~ /^(Switch|Button|ButtonRound)$/ && y[n] && !h[n])
              print FILENAME ":" line[n] ": " kind[n] " placed by y without height"
            if (kind[n] == "Rectangle" && touch[n] && edge[n] && hover[n])
              print FILENAME ":" line[n] ": a button drawn by hand (Button, ButtonRound)"
            n-- } }
        else {
          if (buf ~ /^[ \t]*y[ \t]*:/) y[n] = 1
          if (buf ~ /^[ \t]*height[ \t]*:/) h[n] = 1
          if (buf ~ /^[ \t]*border-width[ \t]*:/) edge[n] = 1
          if (buf ~ /^[ \t]*background[ \t]*:.*has-hover/) hover[n] = 1 }
        buf = "" }
      buf = buf rest " " }' "$@"
}
fichiers=$(find "$racine/coquille/src" -name '*.slint' | sort)
km=$(memo_cle $fichiers)
if memo_lire 214-pieces-communes-posees "$km" > /dev/null; then ok "common pieces placed: kept verdict (same .slint files)"; exit $rouge; fi
d=$(juge $fichiers)
[ -z "$d" ] && ok "common pieces: each one placed by hand has its height, no button drawn by hand" \
  || ko "common piece badly placed or drawn again: $(echo "$d" | sed "s|$racine/||" | tr '\n' ';')"
# sabotages
t=$(mktemp -d)
cat > "$t/bon.slint" <<'FIN'
export component X inherits Rectangle {
    Switch { x: 4px; y: 8px; height: 24px; name: "a; {b"; }
    HorizontalLayout { y: 4px; Button { text: "ok"; } }
    ButtonRound {
        y: 8px;
        height: 32px;
        click => { root.go(); }
    }
    Rectangle { border-width: 1px; background: z.has-hover ? red : blue; }
    Rectangle { background: z.has-hover ? red : blue; z := TouchArea { } }
}
FIN
sed 's/ height: 24px;//' "$t/bon.slint" > "$t/a.slint"
sed '/^        height: 32px;$/d' "$t/bon.slint" > "$t/b.slint"
sed 's/^    Rectangle { background:/    Rectangle { border-width: 1px; background:/' "$t/bon.slint" > "$t/c.slint"
[ -z "$(juge "$t/bon.slint")" ] && [ -n "$(juge "$t/a.slint")" ] && [ -n "$(juge "$t/b.slint")" ] && [ -n "$(juge "$t/c.slint")" ] \
  && ok "guard 214 seen red on its sabotages (and green on pieces well placed, a row that lights up)" \
  || ko "guard 214 blind: good « $(juge "$t/bon.slint") », switch « $(juge "$t/a.slint") », round « $(juge "$t/b.slint") », drawn « $(juge "$t/c.slint") »"
rm -rf "$t"
[ "$rouge" = 0 ] && memo_garder 214-pieces-communes-posees "$km" vert
exit $rouge
