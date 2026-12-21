# Each VM route starts WITHOUT an inherited polkit authorisation: commun.sh revokes the temporary authorisations
# (`auth_admin_keep`) THROUGH Hyprland, in the graphical session (30/11/2026: 38, 45, 46 red in the background queue, the
# password window never shown after a neighbour route that had typed « arch »).
# couvre: tests/vm/commun.sh
# sabotage: the revocation removed ; the revocation started from SSH (outside the graphical session)
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <commun.sh>
  grep -v '^[[:space:]]*#' "$1" | grep -q 'hl.dsp.exec_cmd(.*pkcheck --revoke-temp' || echo "revocation missing or outside the graphical session"
  grep -v '^[[:space:]]*#' "$1" | grep -v 'hl.dsp.exec_cmd' | grep -q 'pkcheck --revoke-temp' && echo "revocation started from SSH (session differs: no effect)"
  true
}
c="$racine/tests/vm/commun.sh"
f=$(fautes "$c")
[ -z "$f" ] && ok "VM routes: polkit authorisations revoked in the session before each route" || ko "polkit: $f"
t=$(mktemp); grep -v 'pkcheck --revoke-temp' "$c" > "$t"
[ -n "$(fautes "$t")" ] && ok "polkit guard seen red on the revocation removed" || ko "polkit guard BLIND (removed)"
sed 's|^hyprctl dispatch "hl.dsp.exec_cmd(.*pkcheck --revoke-temp.*|pkcheck --revoke-temp; echo $? > /tmp/banc-pk|' "$c" > "$t"
[ -n "$(fautes "$t")" ] && ok "polkit guard seen red on a revocation started from SSH" || ko "polkit guard BLIND (SSH)"
rm -f "$t"
exit $rouge
