# EVERY CLICKABLE AREA IS REACHABLE BY NAME (08/12/2026, goal step 5: an agent controls the whole OS through AT-SPI,
# `coquille ordi`). Measured on 05/12: 27 TouchAreas with a click and no Target (dashboard 12, bar 6, dock 3, capture 3,
# corners 1, Settings 2), invisible to an agent and to the VM routes (route 72 could not read the Settings sidebar).
# Rule: a Slint `TouchArea` with `clicked` or `pointer-event` (a click read by hand) needs a `Target` in the element that
# holds it (beside it, inside it, or inside a sibling): per element, Targets >= clickable TouchAreas. Exception = a
# DRAWN zone only, closed list of TYPES below, each with its reason; an exception that matches nothing = RED (dead).
# A hover-only area (corners: gesture on pointer entry, dock: unfold) has no click and is out of this rule.
# couvre: *.slint
# sabotage: an unnamed TouchArea with clicked planted in a piece ; a dead exception ; a TouchArea named only by a Target outside its element
. "$(dirname "$0")/commun.sh"
# Closed TYPES: drawn = the pointer's path or position IS the value (selection, drag); slider = a click at the centre
# would set 50 %, never a value (the value goes through arrows, a Choice or `coquille reglage`).
TYPES="drawn slider"
# path relative to the root | TouchArea id | type | reason
EXCEPTIONS='coquille/src/capture/ui.slint|selection|drawn|capture area = the pointer path; by name: « Plein écran », « Fenêtre »
coquille/src/settings/display/ui.slint|screen-drag|drawn|dragging a screen; by name: the « Position » Choice of each screen card
coquille/theme/components.slint|slide|slider|Cursor: arrows or a Choice beside it (LineVolume, brightness), others declared in coquille-zones-nommees.md'
juge() {   # juge <file.slint>...: « file:line:id » of each clickable TouchArea its element does not name
  awk '
    function close_block(   p, i) {
      if (kind[d] == "touch" && click[d]) { p = d - 1; nclick[p]++; cl[p, nclick[p]] = start[d] ":" id[d] }
      for (i = ntarget[d] + 1; i <= nclick[d]; i++) print FILENAME ":" cl[d, i]
      nclick[d] = 0; ntarget[d] = 0; kind[d] = ""; click[d] = 0
      d--
    }
    function segment(s,   k) {
      if (s ~ /(^|[^A-Za-z-])(clicked|pointer-event)[[:space:]]*(\([^)]*\))?[[:space:]]*=>/)
        for (k = d; k > 0; k--) if (kind[k] == "touch") { click[k] = 1; break }
    }
    FNR == 1 { while (d > 0) close_block(); d = 0; nclick[0] = 0; ntarget[0] = 0 }
    /^[[:space:]]*\/\// { next }
    {
      line = $0
      sub(/\/\/.*/, "", line)
      gsub(/"([^"\\]|\\.)*"/, "\"\"", line)
      seg = ""
      n = length(line)
      for (c = 1; c <= n; c++) {
        ch = substr(line, c, 1)
        if (ch != "{" && ch != "}") { seg = seg ch; continue }
        segment(seg)
        if (ch == "{") {
          if (seg ~ /(^|[^A-Za-z-])Target[[:space:]]*$/) for (k = 0; k <= d; k++) ntarget[k]++
          d++; nclick[d] = 0; ntarget[d] = 0; click[d] = 0; kind[d] = ""
          if (seg ~ /(^|[^A-Za-z-])TouchArea[[:space:]]*$/) {
            kind[d] = "touch"; start[d] = FNR; nm = "-"
            if (seg ~ /:=[[:space:]]*TouchArea[[:space:]]*$/) {
              nm = seg; sub(/[[:space:]]*:=[[:space:]]*TouchArea[[:space:]]*$/, "", nm); sub(/.*[^A-Za-z0-9_-]/, "", nm)
            }
            id[d] = nm
          }
        } else if (d > 0) close_block()
        seg = ""
      }
      segment(seg)
    }
    END { while (d > 0) close_block() }' "$@"
}
verdict() {   # verdict <offenders> <exceptions>: lines « unnamed: … », « dead: … », « type: … » (empty = green)
  printf '%s\n' "$1" | sed "s|^$racine/||" | EX="$2" awk -F'|' -v types=" $TYPES " '
    BEGIN { n = split(ENVIRON["EX"], l, "\n"); for (i = 1; i <= n; i++) { if (l[i] == "") continue; split(l[i], f, "|")
      if (index(types, " " f[3] " ") == 0 || f[4] == "") print "type: " f[1] " " f[2] " (type « " f[3] " » not in: " types ", or no reason)"
      k[f[1] ":" f[2]] = 1; used[f[1] ":" f[2]] = 0 } }
    $0 != "" { split($0, o, ":"); key = o[1] ":" o[3]; if (key in k) used[key] = 1; else print "unnamed: " $0 }
    END { for (x in used) if (!used[x]) print "dead: " x }'
}
fichiers=$(find "$racine/coquille/src" "$racine/coquille/theme" -name '*.slint' | sort)
# Verdict kept (doc coquille-banc-memo.md): the key = every .slint read (list sorted) + this guard (exceptions inside).
km=$(memo_cle $fichiers)
if memo_lire 130-zone-nommee "$km" > /dev/null; then ok "named areas: kept verdict (same .slint files)"; exit $rouge; fi
v=$(verdict "$(juge $fichiers)" "$EXCEPTIONS")
[ -z "$v" ] && ok "named areas: every clickable TouchArea is named by a Target, $(printf '%s\n' "$EXCEPTIONS" | wc -l) typed drawn zones" \
  || ko "clickable area not reachable by name (add Target { name: @tr(…) } beside it, or a TYPED exception): $(echo "$v" | tr '\n' ';')"
t=$(mktemp -d)
printf 'X := Rectangle {\n    Rectangle {\n        z := TouchArea { clicked => { root.go(); } }\n    }\n    Target { name: "elsewhere"; }\n}\n' > "$t/a.slint"
printf 'X := Rectangle {\n    TouchArea {\n        clicked => { root.go(); }\n        Target { name: "ok"; }\n    }\n    Rectangle { y := TouchArea { pointer-event(e) => { root.go(); } } Target { name: "ok2"; } }\n}\n' > "$t/bon.slint"
s1=$(verdict "$(juge "$t/a.slint")" "")
s2=$(verdict "" "coquille/x.slint|gone|drawn|reason")
s3=$(verdict "$(juge "$t/bon.slint")" "")
s4=$(verdict "" "coquille/x.slint|gone|free|reason")
case "$s1" in *unnamed:*a.slint:3:z*) r1=1 ;; *) r1=0 ;; esac
[ "$r1" = 1 ] && [ -n "$(echo "$s2" | grep '^dead: ')" ] && [ -z "$s3" ] && [ -n "$(echo "$s4" | grep '^type: ')" ] \
  && ok "guard 130 seen red on its sabotages (unnamed area, Target outside its element, dead and untyped exceptions; green on named ones)" \
  || ko "guard 130 blind (unnamed: $s1 | dead: $s2 | good: $s3 | untyped: $s4)"
rm -rf "$t"
[ "$rouge" = 0 ] && memo_garder 130-zone-nommee "$km" vert
exit $rouge
