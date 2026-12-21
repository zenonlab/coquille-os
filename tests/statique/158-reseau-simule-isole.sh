# A SIMULATED device's network (phone, box, modem) lives OUTSIDE the computer it serves, as a real one does:
# 1. its DHCP server (dnsmasq --dhcp-range) runs under `ip netns exec`: in the computer's own stack the DELIVERED firewall
#    (inet coquille, input policy drop) refuses udp 67, a real phone is never behind it. Paid on 15/12/2026: route 91,
#    DISCOVER frames crossed the Bluetooth link, dnsmasq saw none, « getting IP configuration » for 45 s.
# 2. systemd-networkd of the VM keeps only the real card: preparer.sh places the `Path=!pci-*` ⇒ `Unmanaged=yes` rule,
#    otherwise the image's `Name=en*` takes every virtual card by its altname (bnep « enx… » pulled out of its bridge).
# couvre: tests/vm
# sabotage: a route that starts dnsmasq in the computer's stack; preparer.sh without the networkd rule
. "$(dirname "$0")/commun.sh"
# One logical line = the lines joined by their trailing `\`; comments ignored.
fautes() { awk '{ if (FNR == 1) { l = ""; d = FNR }
    if (l == "") d = FNR
    if ($0 ~ /\\$/) { l = l substr($0, 1, length($0) - 1) " "; next }
    l = l $0
    if (l !~ /^[[:space:]]*#/ && l ~ /dnsmasq[^|;]*--dhcp-range/ && l !~ /netns exec/) print FILENAME ":" d
    l = "" }' "$@"; }
regle() { grep -q 'Path=!pci-\*' "$1" && grep -q 'Unmanaged=yes' "$1" && grep -q 'networkctl reload' "$1"; }
f=$(fautes "$racine"/tests/vm/[0-9][0-9]-*.sh "$racine"/tests/vm/commun.sh)
[ -z "$f" ] && ok "routes: every simulated DHCP server runs in its own network namespace" \
  || ko "simulated DHCP server in the computer's own stack (the delivered firewall refuses it): $f"
regle "$racine/tests/vm/preparer.sh" && ok "preparation: systemd-networkd leaves the virtual cards alone" \
  || ko "tests/vm/preparer.sh no longer places the networkd rule Path=!pci-* ⇒ Unmanaged=yes"
t=$(mktemp -d)
printf 'sudo -n sh -c "ip link add br type bridge \\\n  && dnsmasq --interface=br --dhcp-range=1,2"\n' > "$t/91-x.sh"
printf 'sudo -n ip netns exec n sh -c "ip link set lo up \\\n  && dnsmasq --interface=x --dhcp-range=1,2"\n# dnsmasq --dhcp-range in a comment\npgrep -x dnsmasq\n' > "$t/92-y.sh"
[ "$(fautes "$t/91-x.sh")" = "$t/91-x.sh:1" ] && ok "namespace guard seen red on sabotage (dnsmasq in the computer's stack)" || ko "namespace guard BLIND"
[ -z "$(fautes "$t/92-y.sh")" ] && ok "namespace guard quiet on netns exec, a comment and a read" || ko "namespace guard false positive: $(fautes "$t/92-y.sh")"
grep -v 'Unmanaged=yes' "$racine/tests/vm/preparer.sh" > "$t/preparer.sh"
regle "$t/preparer.sh" && ko "networkd rule guard BLIND" || ok "networkd rule guard seen red on sabotage (rule removed)"
rm -rf "$t"
exit $rouge
