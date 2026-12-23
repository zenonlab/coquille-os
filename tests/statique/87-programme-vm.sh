# VM PROGRAMME = THE ONE PLACED BY THE BENCH (02/12/2026): vm_theme.sh played by hand reinstalled the package over
# the placed programme; the background queue played 19, 21, 36 on another programme (3 unverifiable reds). vm_coquille.sh
# writes the fingerprint (size + date in the VM); tests/vm/lancer.sh compares it before any series (UNKNOWN, code 3,
# fingerprint KEPT); the background queue STOPS on this refusal (never a loop): assay's plan::queue_stops, tested (C11).
# couvre: vm_coquille.sh tests/vm/lancer.sh
# sabotage: comparison removed ; fingerprint erased on refusal ; desktop placement kept ; restart without forgetting the placements ; restarted VM played without placements ; shell restarted before the session
. "$(dirname "$0")/commun.sh"
juge() {   # juge <vm_coquille.sh> <lancer.sh>
  sc() { grep -v '^[[:space:]]*#' "$1"; }
  sc "$1" | grep -q 'stat -c "%s %Y" /usr/bin/coquille' && sc "$1" | grep -qF 'tail -1 > "$(etat_git "$ici")/banc/programme-vm"' || echo "vm_coquille.sh no longer writes the fingerprint"
  avant "$1" 'until systemctl --user show-environment .*WAYLAND_DISPLAY=' 'systemctl --user restart coquille[.]service' \
    || echo "vm_coquille.sh restarts the shell before the session has imported its Wayland environment (no compositor, start limit)"
  sc "$2" | grep -q "stat -c \"%s %Y\" /usr/bin/coquille' 2>/dev/null)" && sc "$2" | grep -qF '[ "$_p" != "$(cat "$_pv")" ]' || echo "lancer.sh no longer compares the fingerprint"
  sc "$2" | grep -qF 'emballage" "$_pv"' && echo "lancer.sh erases the fingerprint on refusal (2nd call played on the wrong programme)"
  sc "$2" | grep -A1 '^oublier_poses()' | grep -qF '"$_etat/assay/bureau"' || echo "lancer.sh does not forget the desktop placement (D: lost at restart, 58 red of 04/12)"
  [ "$(sc "$2" | grep -c '^[[:space:]]*oublier_poses$')" -ge 4 ] || echo "lancer.sh: a restart or a replaced programme keeps its placement marks"
  sc "$2" | grep -A2 '^[[:space:]]*if \[ \$c -eq 4 \]; then$' | grep -qw 'oublier_poses' && ! sc "$2" | grep -q 'eq 4.*vm_copier_theme' \
    || echo "lancer.sh: restarted VM (theme missing) played without its placements (58 red of 04/12)"
}
V="$racine/vm_coquille.sh"; L="$racine/tests/vm/lancer.sh"
r=$(juge "$V" "$L")
[ -z "$r" ] && ok "VM: routes played only on the programme placed by the bench, queue stopped otherwise" || ko "VM: $(echo "$r" | tr '\n' ';')"
t=$(mktemp); a=""
sed 's/\[ "\$_p" != "\$(cat "\$_pv")" \]/false/' "$L" > "$t"; [ -n "$(juge "$V" "$t")" ] || a="$a [comparison]"
sed 's|"\$_etat/banc/emballage"; }$|"$_etat/banc/emballage" "$_pv"; }|' "$L" > "$t"; [ -n "$(juge "$V" "$t")" ] || a="$a [fingerprint erased]"
sed 's| "\$_etat/assay/bureau"||' "$L" > "$t"; [ -n "$(juge "$V" "$t")" ] || a="$a [desktop kept]"
awk '/vm_arreter.sh/ && p ~ /^[[:space:]]*oublier_poses$/ {sub(/oublier_poses/, "true", p)} NR>1{print p} {p=$0} END{print p}' "$L" > "$t"; [ -n "$(juge "$V" "$t")" ] || a="$a [restart without forgetting]"
awk '/^[[:space:]]*if \[ \$c -eq 4 \]; then$/ {print "if [ $c -eq 4 ]; then sh \"$depot/vm_copier_theme.sh\"; fi"; s=1; next} s && /^[[:space:]]*fi$/ {s=0; next} !s' "$L" > "$t"; [ -n "$(juge "$V" "$t")" ] || a="$a [theme copied and played]"
grep -v 'until systemctl --user show-environment' "$V" > "$t"; [ -n "$(juge "$t" "$L")" ] || a="$a [shell before the session]"
rm -f "$t"
[ -z "$a" ] && ok "VM programme guard seen red on its sabotages" || ko "VM programme guard BLIND:$a"
exit $rouge
