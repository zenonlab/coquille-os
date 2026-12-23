# couvre: coquille/src/settings/ethernet.rs coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs coquille/src/settings/radios_piece.rs
# plafond: 40
# --- A PHONE SHARING ITS CONNECTION BY USB (14/12/2026, doc coquille-modem-usb.md): the opposite of route 65 (there the
# computer shares). A REAL USB network gadget is simulated (dummy_hcd + g_ncm of the kernel: the « phone » side is a
# gadget interface, the computer side the kernel's own USB network driver, like a phone in USB modem mode); the phone
# side lives in ITS network namespace `essai-modem` with a DHCP server (dnsmasq), like a phone. NetworkManager takes
# the new port with its automatic Ethernet connection, nothing configured by hand ⇒ Settings shows it « connecté,
# adresse IP 10.44.0.x ». Delivered state given back: gadget unplugged, namespace gone, NetworkManager stopped.
C=/etc/NetworkManager/conf.d/93-essai-modem.conf; W=/tmp/essai-modem
menage() {
  sudo -n sh -c "[ -f $W/dnsmasq.pid ] && kill \$(cat $W/dnsmasq.pid); ip netns del essai-modem" 2>/dev/null
  sudo -n modprobe -r g_ncm 2>/dev/null; sudo -n modprobe -r dummy_hcd 2>/dev/null
  nm_fin "$C"; sudo -n rm -rf $W
  sudo -n sh -c 'rm -f /etc/NetworkManager/system-connections/*essai-modem* /run/NetworkManager/system-connections/*' 2>/dev/null
}
menage
mkdir -p $W
# The kernel names both sides by WHERE the interface hangs (/sys/class/net links): under the gadget = the phone side,
# under dummy_hcd's USB bus = the computer side (a USB network driver took it). Read, never guessed from a name.
# 🛑 `attendre` gets a STRING (sh -c never knows this script's functions): the same test is written inline there.
cote() {   # cote gadget|dummy_hcd: the interface hanging under that side, empty if not there yet
  ls -l /sys/class/net/ | awk -v s="$1" 'index($NF, "/" s) { n = $(NF-2) } END { print n }'
}
sudo -n modprobe dummy_hcd && sudo -n modprobe g_ncm || ko "modem: the USB network gadget (dummy_hcd + g_ncm) not plugged ($({ lsmod | grep -E 'g_ncm|dummy'; } 2>&1 | extrait '' 3))"
attendre 'ls -l /sys/class/net/ | grep -q /gadget && ls -l /sys/class/net/ | grep -q /dummy_hcd' || ko "modem: the two sides never appeared ($({ ls /sys/class/net; } 2>&1 | extrait '' 3))"
T=$(cote gadget); O=$(cote dummy_hcd)
jalon "gadget plugged: phone side $T, computer side $O"
sudo -n ip netns add essai-modem && sudo -n ip link set "$T" netns essai-modem \
  && sudo -n ip netns exec essai-modem sh -c "ip link set lo up && ip addr add 10.44.0.1/24 dev $T && ip link set $T up \
     && dnsmasq --interface=$T --bind-interfaces --dhcp-range=10.44.0.10,10.44.0.50,1h --port=0 --pid-file=$W/dnsmasq.pid --dhcp-leasefile=$W/baux" \
  || ko "modem: the phone side (namespace essai-modem, dnsmasq) not placed"
nm_essai "$C" "$O"
attendre "nmcli -t -f DEVICE,STATE device | grep -qx '$O:connected'" 100 \
  || ko "modem: NetworkManager never connected $O ($({ nmcli -t -f DEVICE,TYPE,STATE device; } 2>&1 | extrait '' 4); leases: $(extrait_fichier $W/baux '' 2))"
IP=$(nmcli -g IP4.ADDRESS device show "$O" 2>/dev/null | cut -d/ -f1)
case "$IP" in 10.44.0.*) vert "modem: the phone's DHCP gave the computer $IP" ;; *) ko "modem: no address from the phone ($({ nmcli -g IP4.ADDRESS device show "$O"; } 2>&1 | extrait '' 2))" ;; esac
pkill -USR1 hyprlock
fermer_fenetre coquille-reglages
ouvrir reglages wifi
attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -qF '$O : connecté, adresse IP $IP'" \
  && vert "modem: Settings shows « $O : connecté, adresse IP $IP »" \
  || ko "modem: Settings does not show the phone's connection ($(coquille ordi liste coquille-reglages 2>&1 | extrait '' 6))"
fermer_ouverte coquille-reglages
menage
attendre '! ls -l /sys/class/net/ | grep -q /dummy_hcd && ! ip netns list | grep -q essai-modem' && vert "modem: unplugged, delivered state given back" \
  || ko "modem: not given back ($({ ls /sys/class/net; ip netns list; } 2>&1 | extrait '' 3))"
