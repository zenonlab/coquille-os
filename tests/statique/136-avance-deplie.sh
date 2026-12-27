# A setting FOLDED under an « Advanced » header (AdvancedHeader + `if <header>.open:`, components 08/12/2026) is no
# AT-SPI target at all while folded: a VM route that clicks or reads it without unfolding it first can never find it.
# Paid on 10/12/2026: route 55 red « Utilisation suivante de Virtual-2: missing » since « Use » moved under « Avancé
# pour <screen> » (36 and 78 had been fixed one by one, 55 forgotten). Folded names are READ from every .slint (the
# @tr texts with {} inside an `if X.open:` block), translated by fr.po, then each word may be a shell variable
# (« Utilisation $1 de Virtual-2 »). A route that names one must call `deplier_avance` (tests/vm/commun.sh).
# couvre: tests/vm coquille/src/settings coquille/translations/fr.po coquille/src/*.slint
# sabotage: a route clicks a folded setting without deplier_avance ; a quoted name with a variable word ; a route waits for a folded name through a variable word
. "$(dirname "$0")/commun.sh"
d=$(mktemp -d)
# replies <msgid> of the texts with {} inside a folded block, one per line
replies() {
  LC_ALL=C awk '
    function ind(s) { match(s, /^[ \t]*/); return RLENGTH }
    /^[ \t]*$/ { next }
    inside && ind($0) <= base { inside = 0 }
    inside {
      l = $0
      while (match(l, /@tr\("[^"]*\{\}[^"]*"/)) { m = substr(l, RSTART + 5, RLENGTH - 6); l = substr(l, RSTART + RLENGTH); print m }
    }
    /if [a-z_-]+\.open:/ { inside = 1; base = ind($0) }' "$@"
}
# juger <folded msgids> <fr.po> <route>... : one line per route naming a folded setting without unfolding
juger() {
  LC_ALL=C awk '
    function esc(w) { gsub(/[][\\.^$*+?(){}|]/, "\\\\&", w); return w }
    FILENAME == ARGV[1] { want[$0] = 1; next }
    FILENAME == ARGV[2] {
      if ($0 ~ /^msgid "/) id = substr($0, 8, length($0) - 8)
      else if ($0 ~ /^msgstr "/) {
        s = substr($0, 9, length($0) - 9)
        if ((id in want) && s != "") {
          n = split(s, w, " "); r = ""; lit = ""; nl = 0
          for (i = 1; i <= n; i++) {
            r = r (i > 1 ? " " : "") (w[i] == "{}" ? "[^\"»]*" : "(" esc(w[i]) "|\\$[{]?[A-Za-z0-9_]+[}]?)")
            if (w[i] != "{}") { lit = lit " " w[i]; nl++ }
          }
          # A template with fewer than 2 words of its own (« {} de {} ») names nothing: never a pattern.
          if (nl >= 2) { pat[++np] = "[\"«] ?" r; words[np] = lit }
        }
        id = ""
      }
      next
    }
    FNR == 1 { if (seen != "" && !unfold[seen]) print hit[seen]; seen = FILENAME }
    /^[ \t]*#/ { next }
    /deplier_avance|Avancé pour/ { unfold[FILENAME] = 1 }
    # A match must keep at least 2 of the words of the template (never a line of variables only).
    function kept(m, i,   k, c, t) { sub(/^["«] ?/, "", m); c = 0; k = split(words[i], t, " "); for (; k > 0; k--) if (index(" " m " ", " " t[k] " ")) c++; return c >= 2 }
    {
      for (i = 1; i <= np; i++) if (!(FILENAME in hit) && match($0, pat[i]) && kept(substr($0, RSTART, RLENGTH), i))
        hit[FILENAME] = FILENAME ":" FNR ": names a folded « Advanced » setting without deplier_avance"
    }
    END { if (seen != "" && (seen in hit) && !unfold[seen]) print hit[seen] }' "$@"
}
po="$racine/coquille/translations/fr.po"
replies $(find "$racine/coquille/src" -name '*.slint') > "$d/plies"
[ -s "$d/plies" ] || ko "folded settings: no @tr text with {} found inside an \`if X.open:\` block (reader blind)"
r=$(juger "$d/plies" "$po" "$racine"/tests/vm/[0-9]*.sh | grep .)
[ -z "$r" ] && ok "VM routes: every folded « Advanced » setting is unfolded first ($(wc -l < "$d/plies") folded names)" || ko "VM routes: $(echo "$r" | sed "s|$racine/||" | tr '\n' ';')"
a=""
sab() { [ -n "$(juger "$d/plies" "$po" "$d/r.sh" | grep .)" ] || a="$a [$s]"; }
s="click without unfolding"; printf 'ouvrir reglages ecrans\ncliquer_nom coquille "Rotation suivante de Virtual-2"\n' > "$d/r.sh"; sab
s="quoted name with a variable word"; printf 'choisir() { cliquer_nom coquille "Utilisation $1 de Virtual-2"; }\n' > "$d/r.sh"; sab
s="variable word"; printf "attendre 'coquille ordi liste coquille | grep -q \"« Utilisation \$v de DP-1\"'\n" > "$d/r.sh"; sab
# Controls: unfolded first, a commented line, and a name outside the folded block are never accused.
printf 'deplier_avance "$e"\ncliquer_nom coquille "Rotation suivante de $e"\n' > "$d/r.sh"
[ -z "$(juger "$d/plies" "$po" "$d/r.sh" | grep .)" ] || a="$a [unfolded route accused]"
printf '# cliquer_nom coquille "Rotation suivante de Virtual-2"\ncliquer_nom coquille "Position suivante de Virtual-2"\n' > "$d/r.sh"
[ -z "$(juger "$d/plies" "$po" "$d/r.sh" | grep .)" ] || a="$a [comment or unfolded setting accused]"
rm -rf "$d"
[ -z "$a" ] && ok "sabotages seen red" || ko "sabotage not seen:$a"
exit $rouge
