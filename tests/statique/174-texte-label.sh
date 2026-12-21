# A CUT TEXT IS IMPOSSIBLE BY ARCHITECTURE (18/12/2026, operator: « the pros make some things impossible in the
# architecture »). Every text of the coquille is `Label` (theme/components.slint) whose overflow is a REQUIRED choice:
# `fit: Fit.line` (whole line, its width is its minimum: a layout makes room), `Fit.elide` (data, « … », the text stays
# whole for AT-SPI), `Fit.wrap` (prose). Icons are `Glyph`. Refused here, file:line named:
# - a bare `Text {` or `inherits Text` (only Label and Glyph inherit Text, in components.slint);
# - a Label (or a component inheriting Label) without `fit:`, or writing `wrap:`/`overflow:` over its fit;
# - a whole line (`Fit.line`) with a fixed `width:`/`max-width:` in px (it would cut it: min-width, or Fit.elide for a
#   table column). A fixed HEIGHT stays judged by the render (`preview_memory::judge_window`, both scales).
# Exceptions = closed TYPES (`probe`: the judge's own test window must draw a raw cut text), dead = red.
# couvre: *.slint
# sabotage: a bare Text ; a Label without fit ; a Label writing overflow ; a whole line with a fixed width ; a component inheriting Label without fit ; Label's wrap line removed from components.slint ; a dead exception ; an exception of an unknown type
. "$(dirname "$0")/commun.sh"
# file (relative to coquille/)|type|reason
EXCEPTIONS='src/probe/ui.slint|probe|the judge test window (a_text_clipped_by_its_panel_is_cut) needs a raw Text cut by its panel'
TYPES=' probe '
juge() {   # juge <components.slint> <file.slint>...: one « file:line: fault » per refused text
  _c=$1; shift
  awk -v comp="$_c" '
    function namebefore(s, b,   head) {   # X of « component X inherits … {» ending at b, else ""
      head = substr(s, 1, b)
      if (!match(head, /component[ \t]+[A-Za-z0-9_-]+[ \t]+inherits[ \t]+(Label|Text)[ \t]*\{$/)) return ""
      head = substr(head, RSTART, RLENGTH); sub(/^component[ \t]+/, "", head); sub(/[ \t].*/, "", head); return head }
    function flush(   s, n, off, rest, m, pre, b, d, j, c, top, tmp, line, fit, kind) {
      if (txt == "") return
      s = txt; n = length(s); off = 0; rest = s
      while (match(rest, /(inherits[ \t]+)?(Label|Text)[ \t]*\{/)) {
        m = substr(rest, RSTART, RLENGTH); pre = (off + RSTART > 1) ? substr(s, off + RSTART - 1, 1) : ""
        b = off + RSTART + RLENGTH - 1; off = b; rest = substr(s, off + 1)
        if (m !~ /^inherits/ && pre ~ /[A-Za-z0-9_.-]/) continue
        kind = (m ~ /Text[ \t]*\{$/) ? "Text" : "Label"
        tmp = substr(s, 1, b); line = gsub(/\n/, "\n", tmp) + 1
        if (kind == "Text") {
          if (m ~ /^inherits/ && FILE == comp && namebefore(s, b) ~ /^(Label|Glyph)$/) continue
          print FILE ":" line ": a bare Text (write Label with its fit, or Glyph for an icon)"; continue }
        d = 1; top = ""   # the top level of the block (nested blocks blanked)
        for (j = b + 1; j <= n; j++) {
          c = substr(s, j, 1)
          if (c == "{") d++
          if (c == "}") { d--; if (d == 0) break }
          top = top ((d == 1 || c == "\n") ? c : " ") }
        fit = match(top, /(^|[;{ \t\n])fit[ \t]*:[ \t]*Fit\.[a-z-]+/) ? substr(top, RSTART, RLENGTH) : ""
        sub(/.*Fit\./, "", fit)
        if (fit == "") print FILE ":" line ": a Label without fit (Fit.line, Fit.elide or Fit.wrap: what it does when it does not fit is a choice)"
        if (top ~ /(^|[;{ \t\n])(wrap|overflow)[ \t]*:/) print FILE ":" line ": a Label writing wrap/overflow over its fit"
        if (fit == "line" && top ~ /(^|[;{ \t\n])(max-)?width[ \t]*:[ \t]*[0-9.]+px[ \t]*;/) print FILE ":" line ": a whole line (Fit.line) with a fixed width cuts it (min-width, or Fit.elide for a table column)"
      }
      txt = "" }
    FNR == 1 { flush(); FILE = FILENAME }
    { l = $0; sub(/\/\/.*$/, "", l); txt = txt l "\n" }
    END { flush() }' "$@"
}
expose() {   # expose <components.slint>: Label binds wrap and overflow to its fit, enum Fit unchanged
  awk '/^export component Label inherits Text \{/ { c = 1 } c && /^}/ { c = 0 }
    c && /wrap: root\.fit == Fit\.wrap \? TextWrap\.word-wrap : TextWrap\.no-wrap;/ { n++ }
    c && /overflow: root\.fit == Fit\.line \? TextOverflow\.clip : TextOverflow\.elide;/ { n++ }
    /^export enum Fit \{ line, elide, wrap \}/ { n++ }
    END { exit !(n == 3) }' "$1"
}
exceptions() {   # exceptions <coquille dir> <components> <lines>: « EXCL <path> » kept, « KO <why> » refused (type, reason, dead)
  printf '%s\n' "$3" | while IFS='|' read -r f ty raison; do
    [ -z "$f" ] && continue
    has "$TYPES" " $ty " || { echo "KO exception of an unknown type « $ty » ($f): types are$TYPES"; continue; }
    [ -n "$raison" ] || { echo "KO exception without its reason: $f"; continue; }
    if [ -f "$1/$f" ] && [ -n "$(juge "$2" "$1/$f")" ]; then echo "EXCL $1/$f"
    else echo "KO dead exception (no bare Text left, or file gone): $f"; fi
  done
}
comp="$racine/coquille/theme/components.slint"
fichiers=$(find "$racine/coquille/src" -name '*.slint' | sort)
km=$(memo_cle $fichiers "$comp")
if memo_lire 174-texte-label "$km" > /dev/null; then ok "texts: kept verdict (same .slint files)"; exit $rouge; fi
ex=$(exceptions "$racine/coquille" "$comp" "$EXCEPTIONS")
for k in $(printf '%s\n' "$ex" | grep -n '^KO' | cut -d: -f1); do ko "$(printf '%s\n' "$ex" | sed -n "${k}p" | cut -c4-)"; done
excl=" $(printf '%s\n' "$ex" | sed -n 's/^EXCL //p' | tr '\n' ' ')"
a_juger=$(for f in $fichiers; do has "$excl" " $f " || echo "$f"; done)
d=$(juge "$comp" $a_juger "$comp")
[ -z "$d" ] && ok "texts: every text is a Label with its fit (or a Glyph), no whole line squeezed by a fixed width" \
  || ko "text that can be cut by construction: $(echo "$d" | sed "s|$racine/||" | tr '\n' ';')"
expose "$comp" && ok "texts: Label binds wrap and overflow to its fit (enum Fit { line, elide, wrap })" \
  || ko "Label no longer binds wrap/overflow to its fit (or enum Fit changed) in theme/components.slint"
# sabotages
t=$(mktemp -d)
printf 'export component X inherits Rectangle {\n    Text { text: "a"; }\n}\n' > "$t/a.slint"
printf 'export component X inherits Rectangle {\n    Label { text: "a"; }\n}\n' > "$t/b.slint"
printf 'export component X inherits Rectangle {\n    Label {\n        fit: Fit.elide;\n        overflow: clip;\n        text: "a";\n    }\n}\n' > "$t/c.slint"
printf 'export component X inherits Rectangle {\n    if true : Label { fit: Fit.line; width: 70px; text: "a"; }\n}\n' > "$t/d.slint"
printf 'component Y inherits Label {\n    font-size: 3px;\n}\n' > "$t/e.slint"
printf 'export component X inherits Rectangle {\n    // Text { old }\n    t := Label { fit: Fit.line; min-width: 70px; text: "a"; }\n    MyText { }\n    BarLabel { }\n    Glyph { text: "b"; }\n    Rectangle { Label { fit: Fit.elide; width: 9px; text: "c"; } }\n}\n' > "$t/bon.slint"
grep -v 'wrap: root\.fit == Fit\.wrap' "$comp" > "$t/comp.slint"
mkdir -p "$t/q/src" && cp "$t/bon.slint" "$t/q/src/bon.slint" && cp "$t/a.slint" "$t/q/src/a.slint"
mort=$(exceptions "$t/q" "$comp" 'src/bon.slint|probe|r')
inconnu=$(exceptions "$t/q" "$comp" 'src/a.slint|libre|r')
vive=$(exceptions "$t/q" "$comp" 'src/a.slint|probe|r')
[ -n "$(juge "$comp" "$t/a.slint")" ] && [ -n "$(juge "$comp" "$t/b.slint")" ] && [ -n "$(juge "$comp" "$t/c.slint")" ] \
  && [ -n "$(juge "$comp" "$t/d.slint")" ] && [ -n "$(juge "$comp" "$t/e.slint")" ] && [ -z "$(juge "$comp" "$t/bon.slint")" ] \
  && [ -z "$(juge "$comp" "$comp")" ] && ! expose "$t/comp.slint" \
  && has "$mort" 'KO dead' && has "$inconnu" 'KO exception of an unknown type' && has "$vive" 'EXCL ' \
  && ok "guard 174 seen red on its sabotages (and green on good texts, on components.slint, on a live exception)" \
  || ko "guard 174 blind: bare Text « $(juge "$comp" "$t/a.slint") », no fit « $(juge "$comp" "$t/b.slint") », overflow « $(juge "$comp" "$t/c.slint") », fixed width « $(juge "$comp" "$t/d.slint") », inherits « $(juge "$comp" "$t/e.slint") », good « $(juge "$comp" "$t/bon.slint") », components « $(juge "$comp" "$comp") », dead « $mort », unknown « $inconnu », live « $vive »"
rm -rf "$t"
[ "$rouge" = 0 ] && memo_garder 174-texte-label "$km" vert
exit $rouge
