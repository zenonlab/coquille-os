# READABLE BY CONSTRUCTION (23/12/2026: the small grey texts of every window had a contrast of 2.5 to 1, seen on a capture
# of Settings; 99 uses). WCAG 2.2, 1.4.3: a text needs 4.5 to 1 against what it is written on. Every colour of the theme is
# judged as a text colour in BOTH modes, against the surfaces it is written on; a colour that never writes a text is a
# TYPED exception below, and such a colour used by a `color:` of the coquille is RED.
# couvre: coquille/theme/tokens.txt coquille/src coquille/theme/components.slint outils/cle-usb/assistant.sh
# sabotage: the former grey ; the former light red ; a text written in a colour that is no text colour ;
# the installation key's console on a colour the theme no longer has
. "$(dirname "$0")/commun.sh"
# surface = written ON, never with; line = a stroke or a dimmed shape. The rest is text.
EXCEPTIONS="background:surface background-deep:surface card:surface highlight:surface terminal-black:surface border:line inactive:line black:surface white:surface"
faibles() { awk -v exc="$EXCEPTIONS" '
  function hex(s,  i, v) { v = 0; for (i = 1; i <= 2; i++) v = v * 16 + index("0123456789abcdef", substr(s, i, 1)) - 1; return v / 255 }
  function lin(c) { return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ^ 2.4 }
  function lum(h) { h = tolower(h); return 0.2126 * lin(hex(substr(h, 2, 2))) + 0.7152 * lin(hex(substr(h, 4, 2))) + 0.0722 * lin(hex(substr(h, 6, 2))) }
  function ratio(a, b,  x, y) { x = lum(a); y = lum(b); return x > y ? (x + 0.05) / (y + 0.05) : (y + 0.05) / (x + 0.05) }
  BEGIN { n = split(exc, e, " "); for (i = 1; i <= n; i++) { split(e[i], p, ":"); no[p[1]] = 1 } }
  $1 == "color" { dark[$2] = $3; if (!($2 in light)) light[$2] = $3 }
  $1 == "light" { light[$2] = $3 }
  END {
    for (x in no) if (!(x in dark)) print x "(dead exception)"
    for (c in dark) if (!(c in no)) {
      judged++
      # hovered rows hold the three greys of a text, never an accent alone
      m = split("background background-deep card" (c ~ /^(text|text-soft|gray)$/ ? " highlight" : ""), s, " ")
      for (i = 1; i <= m; i++) {
        if (ratio(dark[c], dark[s[i]]) < 4.5) printf "%s on %s, dark: %.1f\n", c, s[i], ratio(dark[c], dark[s[i]])
        if (ratio(light[c], light[s[i]]) < 4.5) printf "%s on %s, light: %.1f\n", c, s[i], ratio(light[c], light[s[i]])
      }
    }
    if (judged < 5) print "no text colour read"
  }' "$1"; }
# A text colour that is none: `color:` (never background-color or selection-background-color) naming an exception.
muets() { motif=$(for x in $EXCEPTIONS; do case $x in *:line) printf '%s|' "${x%%:*}" ;; esac; done)
  grep -rnE "(^|[^-a-z])color:[^;]*Theme[.](${motif%|})([^-a-z]|\$)" "$@" --include='*.slint' | cut -c1-160; }
T="$racine/coquille/theme/tokens.txt"
f=$(faibles "$T"); m=$(muets "$racine/coquille/src" "$racine/coquille/theme/components.slint")
[ -z "$f" ] && ok "contrast: every text colour reads at 4.5 to 1 or more, dark and light" || ko "contrast under 4.5 to 1 (tokens.txt, then sh coquille/theme/generer.sh ecrire): $(echo $f)"
[ -z "$m" ] && ok "contrast: no text written in a stroke colour" || ko "text written in a stroke colour (use Theme.gray): $m"
# The installation key's console copies the dark palette (16 colours, index then rrggbb): each one is a token.
console() { sed -n 's/^ *for c in \([0-9a-f ]*\); do printf .*/\1/p' "$1" | tr ' ' '\n' | awk -v tokens="$(awk '$1 == "color" { printf "%s ", tolower(substr($3, 2)) }' "$T")" '
  BEGIN { n = split(tokens, t, " "); for (i = 1; i <= n; i++) known[t[i]] = 1 }
  NF { seen++; if (!(substr($1, 2) in known)) print "#" substr($1, 2) }
  END { if (seen != 16) print "palette of 16 colours not read (" seen + 0 ")" }'; }
K="$racine/outils/cle-usb/assistant.sh"; c=$(console "$K")
[ -z "$c" ] && ok "contrast: the installation key's console has the theme's colours" || ko "installation key's console away from tokens.txt: $(echo $c)"
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT; a=""
sed 's/^\(color gray  *\)#[0-9a-f]*/\1#565f89/' "$T" > "$t/a"; has "$(faibles "$t/a")" 'gray on card, dark: 2.5' || a="$a [former grey]"
sed 's/^\(light red  *\)#[0-9a-f]*/\1#f52a65/' "$T" > "$t/b"; has "$(faibles "$t/b")" 'red on card, light: 3.3' || a="$a [former light red]"
echo 'Label { text: "x"; color: root.on ? Theme.text : Theme.inactive; }' > "$t/x.slint"; [ -n "$(muets "$t")" ] || a="$a [stroke colour as text]"
sed 's/ 8[0-9a-f]\{6\} / 8565f89 /' "$K" > "$t/k"; [ -n "$(console "$t/k")" ] || a="$a [former grey on the key]"
[ -z "$a" ] && ok "contrast guard seen red on its 4 sabotages" || ko "contrast guard BLIND:$a"
exit $rouge
