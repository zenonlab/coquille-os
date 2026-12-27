# Simulated Wi-Fi: the trial box (hostapd + dnsmasq) lives in ITS network namespace `essai-box`, like a real router, and
# the firewall lets the client's DHCPv4 answers through. Paid on 30/11/2026: box on the same machine, firewall
# on ⇒ 0 DHCPDISCOVER received, 18 and 21 red; and the DHCPv4 rule was missing from the firewall (v6 only).
# couvre: tests/vm/commun.sh coquille/parefeu.sh tests/vm/18-wifi.sh tests/vm
# sabotage: hostapd or dnsmasq started outside the box's namespace ; DHCPv4 rule removed from the firewall ; radio turned back on without box_relevee
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <commun.sh> <parefeu.sh> <routes folder>
  for p in hostapd dnsmasq; do
    grep -v '^[[:space:]]*#' "$1" | grep -E "sudo -n [^;]*\b$p (-B|--)" | grep -vq 'ip netns exec essai-box' && echo "$p started outside essai-box"
  done
  grep -q 'iw phy .* set netns name essai-box' "$1" || echo "box radio never moved into essai-box"
  grep -q "udp sport 67 udp dport 68 accept" "$2" || echo "firewall without DHCPv4 answers"
  # PC radio cut (nmcli radio, rfkill) in a route ⇒ box_relevee after (empty scan otherwise, 30/11).
  for p in "$3"/[0-9]*.sh; do
    grep -q 'nmcli radio wifi)" = enabled' "$p" && ! grep -q 'box_relevee' "$p" && echo "$(basename "$p") turns the radio back on without waiting for the box"
  done
  true
}
c="$racine/tests/vm/commun.sh"; w="$racine/coquille/parefeu.sh"
v="$racine/tests/vm"
f=$(fautes "$c" "$w" "$v")
[ -z "$f" ] && ok "simulated Wi-Fi: box in its network namespace, DHCPv4 allowed by the firewall" || ko "trial box: $f"
t=$(mktemp -d)
sed 's|sudo -n ip netns exec essai-box hostapd|sudo -n hostapd|' "$c" > "$t/c"
[ -n "$(fautes "$t/c" "$w" "$v")" ] && ok "box guard seen red on hostapd outside its namespace" || ko "box guard BLIND (hostapd)"
sed '/udp sport 67 udp dport 68 accept/d' "$w" > "$t/w"
[ -n "$(fautes "$c" "$t/w" "$v")" ] && ok "box guard seen red on a firewall without DHCPv4" || ko "box guard BLIND (DHCPv4)"
mkdir -p "$t/vm"; sed '/box_relevee/d' "$v/18-wifi.sh" > "$t/vm/18-wifi.sh"
[ -n "$(fautes "$c" "$w" "$t/vm")" ] && ok "box guard seen red on a radio turned back on without waiting for the box" || ko "box guard BLIND (radio)"
rm -rf "$t"
exit $rouge
