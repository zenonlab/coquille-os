# A route that looks for a window by its class compares CASE-FREE and ANCHORED: `grep -i "^[[:space:]]*class: X"`
# (or -ix "[[:space:]]*class: X"). Case-free: Hyprland reports Thunar as « thunar » or « Thunar » depending on how it
# was started (15/12/2026: 11 « 0 Thunar windows » with Thunar on screen). Anchored: hyprctl clients also prints
# « initialClass: X », which a case-free « class: » matches too, so every window counted twice (15/12, pass
# 1797345918: 11 « 2 Thunar windows (expected 1) », 37 « window missing » at its 10 openings).
# couvre: tests/vm coquille/*.desktop
# sabotage: a route grep « class: thunar » without -i, or with -i but unanchored ; a work window (own .desktop) closed by echap_si ; a work window closed right after its opening without fermer_ouverte ; a bare `pkill -x` in a route
. "$(dirname "$0")/commun.sh"
fautes() {
  grep -HnE "grep( -[a-zA-Z]+)*[[:space:]]+(-e[[:space:]]+)?['\"][^'\"]*class: " "$@" |
    grep -vE "grep -[a-zA-Z]*i[a-zA-Z]*[[:space:]]+(-e[[:space:]]+)?['\"]\^\[\[:space:\]\]\*class: |grep -([a-zA-Z]*i[a-zA-Z]*x|[a-zA-Z]*x[a-zA-Z]*i)[a-zA-Z]*[[:space:]]+['\"]\[\[:space:\]\]\*class: |^[^:]*:[0-9]+:[[:space:]]*#"
}
f=$(fautes "$racine"/tests/vm/[0-9][0-9]-*.sh "$racine"/tests/vm/commun.sh)
[ -z "$f" ] && ok "routes: every window class is looked for case-free and anchored" || ko "window class compared case-sensitive or unanchored (thunar/Thunar, initialClass): $f"
t=$(mktemp -d)
printf '%s\n' "attendre 'hyprctl clients | grep -q \"class: thunar\"'" "n=\$(hyprctl clients | grep -c 'class: thunar')" "n=\$(hyprctl clients | grep -ci 'class: thunar')" > "$t/11-a.sh"
printf '%s\n' "attendre 'hyprctl clients | grep -qi \"^[[:space:]]*class: thunar\"'" "grep -qix '[[:space:]]*class: \$1'" "# grep -q \"class: x\" in a comment" > "$t/12-b.sh"
[ "$(fautes "$t/11-a.sh" | wc -l)" = 3 ] && [ -z "$(fautes "$t/12-b.sh")" ] && ok "class guard seen red on case-sensitive and unanchored greps, quiet on anchored -i, -ix and comments" || ko "class guard BLIND or false positive"
# A route never ENDS on `echap_si`: Escape goes only to the focused window and nothing waits for the close, so the probe
# saw the window left (15/12, pass 1797346577: 38 « windows (none) -> coquille-reglages »). Its last word = fermer_fenetre.
fin_echap() { for _f in "$@"; do grep -v '^[[:space:]]*$' "$_f" | tail -1 | grep -q '^echap_si ' && echo "$_f"; done; }
e=$(fin_echap "$racine"/tests/vm/[0-9][0-9]-*.sh)
[ -z "$e" ] && ok "no route ends on echap_si (closes are awaited by fermer_fenetre)" || ko "route ends on echap_si (focus-dependent, not awaited): $e"
printf '%s\n' "x" "echap_si coquille-reglages" "" > "$t/13-c.sh"; printf '%s\n' "echap_si x" "fermer_fenetre coquille-reglages" > "$t/14-d.sh"
[ "$(fin_echap "$t/13-c.sh")" = "$t/13-c.sh" ] && [ -z "$(fin_echap "$t/14-d.sh")" ] && ok "ending-on-echap_si guard seen red on its sabotage" || ko "ending-on-echap_si guard BLIND or false positive"
# A WORK window (one with its own coquille/<class>.desktop: it stays open when the focus leaves) is never closed by
# `echap_si` anywhere: another window took the focus, Escape went elsewhere, the window stayed (15/12, pass 1797353925:
# 29 « windows (none) -> coquille-reglages » after foot). Read from the .desktop files, never a written list.
travail() { for _w in "$racine"/coquille/coquille-*.desktop; do _c=$(basename "$_w" .desktop); grep -l "^[[:space:]]*echap_si $_c\$" "$@"; done; }
w=$(travail "$racine"/tests/vm/[0-9][0-9]-*.sh)
[ -z "$w" ] && ok "no route closes a work window by echap_si (fermer_fenetre awaits it)" || ko "work window closed by echap_si (focus-dependent): $w"
printf '%s\n' "echap_si coquille-reglages" "x" > "$t/15-e.sh"
[ "$(travail "$t/15-e.sh")" = "$t/15-e.sh" ] && ok "work-window guard seen red on its sabotage" || ko "work-window guard BLIND"
# A work window closed after `ouvrir <piece>` is closed by fermer_ouverte (waits until it is on screen), unless a line
# between them already waited on its class: the opening's journal line comes BEFORE the window maps (15/12, pass
# 1797354138: 29 closed nothing, Settings appeared after). fermer_fenetre stays for a close with no opening before it.
sans_attente() { for _w in "$racine"/coquille/coquille-*.desktop; do _c=$(basename "$_w" .desktop)
  awk -v c="$_c" -v p="${_c#coquille-}" '{ s = $0; sub(/^[[:space:]]+/, "", s) }
    s ~ ("^ouvrir " p "( |$)") { o = 1; next } index($0, "class: " c) { o = 0; next }
    s == "fermer_fenetre " c { if (o) print FILENAME ":" FNR; o = 0 } s == "fermer_ouverte " c { o = 0 }' "$@"; done; }
w=$(sans_attente "$racine"/tests/vm/[0-9][0-9]-*.sh)
[ -z "$w" ] && ok "every work window opened by a route is awaited before it is closed (fermer_ouverte)" || ko "work window closed right after its opening, never awaited on screen: $w"
printf '%s\n' "ouvrir reglages cartes" "attendre \"\$J | grep -q x\"" "fermer_fenetre coquille-reglages" > "$t/16-f.sh"
printf '%s\n' "fermer_fenetre coquille-reglages" "ouvrir reglages x" "fermer_ouverte coquille-reglages" > "$t/17-g.sh"
[ -n "$(sans_attente "$t/16-f.sh")" ] && [ -z "$(sans_attente "$t/17-g.sh")" ] && ok "awaited-close guard seen red on its sabotage, quiet on a defensive close" || ko "awaited-close guard BLIND or false positive"
grep -q 'tolower($2) == tolower(c)' "$racine/tests/vm/commun.sh" && ok "fermer_fenetre compares the class case-free" || ko "fermer_fenetre compares the class case-sensitive"
# A route stops a program through `arreter` only (waits for the process AND its windows): a bare pkill returns before the
# window leaves, and the probe after the route reds it at random (23/12, GitHub 51226572758: 02 « foot,foot »).
# A signal that stops nothing (freeze, thaw, user signal) is not an end: not judged; an end awaited on its own line is one.
nus() { grep -HnE 'pkill (-[^ ]+ )*-x ' "$@" | grep -vE '^[^:]*:[0-9]+:[[:space:]]*#|pkill -(STOP|CONT|USR[12]) ' | grep -vE "attendre ['\"]! pgrep -x"; }
w=$(nus "$racine"/tests/vm/[0-9][0-9]-*.sh)
[ -z "$w" ] && ok "every route stops its programs through arreter (awaited)" || ko "bare pkill -x in a route, its window may outlive it (arreter <program>): $w"
printf '%s\n' "pkill -x foot" "sudo -n pkill -x dhcpcd" "# pkill -x foot in a comment" "pkill -STOP -x updatedb" "pkill -9 -x charon; attendre '! pgrep -x charon'" "arreter foot" > "$t/18-h.sh"
[ "$(nus "$t/18-h.sh" | wc -l)" = 2 ] && ok "bare-pkill guard seen red on its sabotage, quiet on arreter and comments" || ko "bare-pkill guard BLIND or false positive"
rm -rf "$t"
exit $rouge
