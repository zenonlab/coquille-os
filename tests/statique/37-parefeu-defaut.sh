# Firewall ACTIVE by default (the workshop's specification, function 10): the package's first installation enables it; an
# update never turns it back on (user's choice kept). Seen off in the VM on 30/11: nothing enabled it.
# couvre: coquille/coquille.install coquille/parefeu.sh coquille/coquille-parefeu.service tests/vm/46-reseau-prive.sh
# sabotage: a post_install without the firewall ; a post_upgrade that turns it back on ; a reload inside a chroot ; a route that leaves it off
. "$(dirname "$0")/commun.sh"
fonction() { awk -v f="$2() {" 'index($0, f) == 1 { d = 1; next } d && /^}/ { d = 0 } d' "$1" | grep -v '^[[:space:]]*#'; }
fautes() {   # fautes <coquille.install>
  fonction "$1" post_install | grep -q 'parefeu.sh activer' || echo "post_install does not enable the firewall"
  fonction "$1" post_upgrade | grep -q 'parefeu.sh activer' && echo "post_upgrade turns the firewall back on (user's choice overwritten)"
  fonction "$1" post_upgrade | grep -q 'is-active coquille-parefeu.service; then sh /usr/lib/coquille/parefeu.sh charger' || echo "post_upgrade does not reload the new package's rules (or without condition)"
  fonction "$1" post_upgrade | grep -q '! systemd-detect-virt -q --chroot && systemctl -q is-active coquille-parefeu.service' || echo "post_upgrade may run nft inside a chroot (offline update hangs)"
  grep -q '^ExecStart=/usr/lib/coquille/parefeu.sh charger$' "$racine/coquille/coquille-parefeu.service" || echo "service on a frozen rules file (not « charger »)"
  true
}
i="$racine/coquille/coquille.install"
f=$(fautes "$i")
[ -z "$f" ] && ok "firewall enabled at the first installation, never turned back on by an update" || ko "default firewall: $f"
grep -q '^  activer)' "$racine/coquille/parefeu.sh" && ok "parefeu.sh knows « activer »" || ko "parefeu.sh without « activer »"
t=$(mktemp); sed '/parefeu.sh activer/d' "$i" > "$t"
[ -n "$(fautes "$t")" ] && ok "default firewall guard seen red on an installation without firewall" || ko "default firewall guard BLIND (installation)"
sed 's|^post_upgrade() {|post_upgrade() {\n  sh /usr/lib/coquille/parefeu.sh activer|' "$i" > "$t"
[ -n "$(fautes "$t")" ] && ok "default firewall guard seen red on an update that turns it back on" || ko "default firewall guard BLIND (update)"
sed "s/! systemd-detect-virt -q --chroot && //" "$i" > "$t"
[ -n "$(fautes "$t")" ] && ok "firewall guard seen red on an update that reloads inside a chroot" || ko "firewall guard BLIND (chroot)"
sed '/parefeu.sh charger/d' "$i" > "$t"
[ -n "$(fautes "$t")" ] && ok "firewall guard seen red on an update that keeps the old rules" || ko "firewall guard BLIND (frozen rules)"
# The route that turns it off MUST turn it back on AFTER its last cleanup (VM left without firewall on 30/11).
remis() { awk '/^menage$/ { m = NR } /parefeu.sh activer/ && !/^[[:space:]]*#/ { a = NR } END { exit !(a > m && m > 0) }' "$1"; }
v="$racine/tests/vm/46-reseau-prive.sh"
remis "$v" && ok "firewall route: default (on) put back at the end" || ko "firewall route: VM left with the firewall OFF"
sed '/parefeu.sh activer/d' "$v" > "$t"
remis "$t" && ko "« default put back » guard BLIND" || ok "« default put back » guard seen red on a route that leaves it off"
rm -f "$t"
exit $rouge
