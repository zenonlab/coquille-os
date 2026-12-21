# THE COMPOSITOR'S PID IS ASKED TO HYPRLAND, NEVER READ IN THE PROCESS LIST (17/12/2026, fake PC, twice: « Hyprland
# restarted while the desktop was awaited » with `pgrep -n` (973 then 971), then with « the newest Hyprland whose parent
# is not a Hyprland » (918 then 939)). Hyprland forks children (exec-once, exec) that carry its name until their exec,
# and a double fork hands them to systemd --user: no rule on the process list tells them apart. Hyprland's own record
# does: `hyprctl instances` (pid of each running instance), read by hyprland_compositeur (tests/vm/commun.sh),
# compositeur() (outils/essai-banc.sh) and the probe of tests/vm/lancer.sh.
# Rule: a shell line, outside comments, that CAPTURES a Hyprland pid from pgrep (`$(pgrep ... Hyprland)`) is RED; a
# pgrep that only asks « is one running? » (`pgrep -x Hyprland >/dev/null`, an `attendre` condition) stays green.
# couvre: *.sh
# sabotage: a route capturing a Hyprland pid from pgrep ; hyprland_compositeur back on the process list
. "$(dirname "$0")/commun.sh"
capture() {   # capture <folder>: the lines that capture a Hyprland pid from pgrep (empty = compliant)
  grep -rnE --include='*.sh' --exclude-dir=.git --exclude-dir=statique '^[^#]*\$\(pgrep[^)]*Hyprland' "$1" 2>/dev/null
}
autorite() {  # autorite <commun.sh> <essai-banc.sh> <lancer.sh>: each reader asks `hyprctl instances`
  grep -q '^hyprland_compositeur() { hyprctl instances ' "$1" || echo "hyprland_compositeur no longer asks hyprctl instances"
  awk '/^compositeur\(\) \{/ { c = 1 } c && /hyprctl instances/ { ok = 1 } c && /^}/ { c = 0 } END { exit !ok }' "$2" \
    || echo "compositeur() of essai-banc.sh no longer asks hyprctl instances"
  grep -q 'assay-probe hyprland=$(hyprctl instances ' "$3" || echo "the probe of lancer.sh no longer asks hyprctl instances"
}
v=$racine/tests/vm
m=$(capture "$racine"; autorite "$v/commun.sh" "$racine/outils/essai-banc.sh" "$v/lancer.sh")
[ -z "$m" ] && ok "the compositor's pid is asked to Hyprland (hyprctl instances), never read in the process list" \
  || ko "$(echo "$m" | cut -c1-200 | tr '\n' ';')"
t=$(mktemp -d); mkdir -p "$t/tests/vm"
printf '%s\n' '_hp=$(pgrep -u "$u" -x Hyprland)' > "$t/tests/vm/99-x.sh"
printf '%s\n' '# $(pgrep -n -x Hyprland) in a comment' 'pgrep -x Hyprland >/dev/null && echo up' > "$t/tests/vm/98-y.sh"
s=$(capture "$t")
sed 's/^hyprland_compositeur() { hyprctl instances /hyprland_compositeur() { for p in $(pgrep -x Hyprland); do :; done; /' "$v/commun.sh" > "$t/c"
r=$(autorite "$t/c" "$racine/outils/essai-banc.sh" "$v/lancer.sh")
case "$s|$r" in *"99-x.sh"*"|"*"hyprland_compositeur no longer"*)
  case "$s" in *"98-y.sh"*) ko "Hyprland pid guard reads a comment or a liveness pgrep: « $s »" ;;
    *) ok "guard seen red on its two sabotages" ;; esac ;;
  *) ko "Hyprland pid guard BLIND: « $s » « $r »" ;; esac
rm -rf "$t"
exit $rouge
