# GTK 3 colours (Thunar) GENERATED from gtk4.css: one single source. Each variable of gtk4.css MUST come out as
# @define-color, and gtk3.css MUST hold no colour written by hand (it would diverge silently).
# couvre: gtk4.css gtk3.css gtk3.sh
# sabotage: a copy of gtk3.css with a colour written by hand; a gtk4.css whose light set loses a colour
. "$(dirname "$0")/commun.sh"
# Two sets (light mode, 12/21): dark = `:root` before « @media », light = the `@media (prefers-color-scheme: light)` block.
# Each set comes out WHOLE, with its accent, and both have the same number of colours (a colour without its counterpart = RED).
compte() { sed -n "$1p" "$2" | grep -cE '^[[:space:]]*--[a-z-]+:[[:space:]]*#[0-9a-fA-F]{6};'; }
juge() { # juge <gtk3.css> <gtk4.css> <sombre|clair> <accent>
  if [ "$3" = clair ]; then bloc='/^@media/,$'; else bloc='1,/^@media/'; fi
  g3=$(sh "$racine/gtk3.sh" "$2" "$1" "$3" 2>/dev/null); n4=$(compte "$bloc" "$2"); n3=$(printf '%s\n' "$g3" | grep -c '^@define-color [a-z_]* #')
  [ "$n4" -ge 10 ] && [ "$n3" = "$n4" ] && [ "$n4" = "$(compte '/^@media/,$' "$2")" ] && [ "$n4" = "$(compte '1,/^@media/' "$2")" ] \
    && printf '%s\n' "$g3" | grep -qx "@define-color accent_bg_color $4;" && ! grep -qE '#[0-9a-fA-F]{3,6}\b' "$1"; }
juge "$racine/gtk3.css" "$racine/gtk4.css" sombre '#7dcfff' && juge "$racine/gtk3.css" "$racine/gtk4.css" clair '#007197' \
  && ok "GTK 3: two colour sets drawn from gtk4.css, none hard-coded" || ko "GTK 3: colours not drawn from gtk4.css or colour hard-coded in gtk3.css"
t=$(mktemp); { cat "$racine/gtk3.css"; echo 'button { color: #123456; }'; } > "$t"
juge "$t" "$racine/gtk4.css" sombre '#7dcfff' && ko "GTK 3 guard BLIND: a hard-coded colour passes" || ok "GTK 3 guard seen red on a hard-coded colour"
u=$(mktemp); sed '/^@media/,$ { /--accent-bg-color/d; }' "$racine/gtk4.css" > "$u"
juge "$racine/gtk3.css" "$u" clair '#007197' && ko "GTK 3 guard BLIND: a light colour without counterpart passes" || ok "GTK 3 guard seen red on a missing light colour"
rm -f "$t" "$u"
exit $rouge
