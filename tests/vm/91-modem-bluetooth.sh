# couvre: coquille/src/settings/ethernet.rs coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs coquille/src/settings/radios_piece.rs tests/vm_materiel.sh
# plafond: 45
# --- A PHONE SHARING ITS CONNECTION BY BLUETOOTH (PAN/NAP, 14/12/2026, doc coquille-modem-usb.md; USB: route 83).
# Two linked simulated controllers (bt_virtuel): hci1 = the PHONE, which offers a network access point (BlueZ
# NetworkServer1 « nap » on the bridge br-tel, DHCP by dnsmasq), hci0 = the computer, paired to it, then
# NetworkManager joins it (connection type bluetooth, bt-type panu) ⇒ Settings shows « <phone> (Bluetooth) :
# connecté, adresse IP 192.168.44.x ». Delivered state given back: server, bridge, connection, NetworkManager stopped.
C=/etc/NetworkManager/conf.d/94-essai-pan.conf; W=/tmp/essai-pan; NOM="Téléphone d'essai"
menage() {
  sudo -n pkill -f '[e]ssai-pan/nap.py'; sudo -n pkill -x btmon
  sudo -n sh -c "[ -f $W/dnsmasq.pid ] && kill \$(cat $W/dnsmasq.pid); ip netns del essai-tel; ip link del br-tel" 2>/dev/null
  sudo -n nmcli connection delete essai-pan >/dev/null 2>&1; nm_fin "$C"
  bt_fin; sudo -n rm -rf $W /tmp/essai-pan-up.log
}
menage
python3 -c 'import dbus' 2>/dev/null || ko "Bluetooth network: python-dbus missing (run tests/vm_materiel.sh in the VM)"
bt_virtuel || ko "Bluetooth network: btvirt missing (run tests/vm_materiel.sh in the VM)"
sudo -n mkdir -p $W
prop="busctl get-property org.bluez"
busctl call org.bluez /org/bluez/hci1 org.freedesktop.DBus.Properties Set ssv org.bluez.Adapter1 Alias s "$NOM"
busctl call org.bluez /org/bluez/hci1 org.freedesktop.DBus.Properties Set ssv org.bluez.Adapter1 Discoverable b true
# The phone's network: BlueZ puts its side of the link (bnep) in the bridge br-tel; the phone's address and DHCP live
# in ITS network namespace `essai-tel` (veth tel0 in the bridge, tel1 inside), like the Wi-Fi box `essai-box`.
# 🛑 NEVER the DHCP server in the computer's own stack: the DELIVERED firewall (inet coquille, input policy drop)
# refuses udp 67 there, a real phone is never behind it. MEASURED 15/12/2026: DISCOVER frames crossed the link, dnsmasq
# saw none (firewall), NetworkManager « getting IP configuration » until its 45 s ran out.
sudo -n sh -c "ip netns add essai-tel && ip link add br-tel type bridge && ip link add tel0 type veth peer name tel1 netns essai-tel \
  && ip link set tel0 master br-tel && ip link set tel0 up && ip link set br-tel up \
  && ip netns exec essai-tel sh -c 'ip link set lo up && ip addr add 192.168.44.1/24 dev tel1 && ip link set tel1 up' \
  && ip netns exec essai-tel dnsmasq --interface=tel1 --bind-interfaces --dhcp-range=192.168.44.10,192.168.44.50,1h --port=0 --pid-file=$W/dnsmasq.pid --dhcp-leasefile=$W/baux" \
  || ko "Bluetooth network: the phone's network (bridge br-tel, namespace essai-tel, DHCP) not placed"
printf '%s\n' 'import dbus, signal' \
  "dbus.Interface(dbus.SystemBus().get_object('org.bluez', '/org/bluez/hci1'), 'org.bluez.NetworkServer1').Register('nap', 'br-tel')" \
  'print("nap ready", flush=True)' 'signal.pause()' | sudo -n tee $W/nap.py >/dev/null
sudo -n sh -c "setsid python3 $W/nap.py > $W/nap.log 2>&1 &"
attendre "grep -q 'nap ready' $W/nap.log" || ko "Bluetooth network: the phone's access point not registered ($(sudo -n cat $W/nap.log 2>&1 | extrait '' 3))"
# Pairing: ONE default agent that says yes answers for both controllers (busctl has no agent of its own). 🛑 The SCAN
# runs in that same living bluetoothctl (`select` hci0, `scan on`): BlueZ stops a discovery when the D-Bus client that
# started it leaves (adapter-api StartDiscovery), so `busctl call … StartDiscovery` scanned for no time (14/12: phone
# never found). Route 19 scans through the coquille, alive the whole time.
A=$($prop /org/bluez/hci1 org.bluez.Adapter1 Address | cut -d'"' -f2); D=/org/bluez/hci0/dev_$(echo "$A" | tr : _)
A0=$($prop /org/bluez/hci0 org.bluez.Adapter1 Address | cut -d'"' -f2)
agent_appareil /tmp/bt-modem.log "select $A0;scan on"   # after the coquille's own default agent (commun.sh, 20/12/2026)
attendre "$prop /org/bluez/hci0 org.bluez.Adapter1 Discovering | grep -q true" || ko "Bluetooth network: no scan on the computer's controller (hci0)"
# 15 s: BR/EDR scan (« inquiry » ~10.24 s in the Bluetooth standard), as in route 19.
attendre "busctl tree org.bluez | grep -q $D" 150 || ko "Bluetooth network: the phone ($A) never found by the scan"
busctl call --timeout=20 org.bluez "$D" org.bluez.Device1 Pair 2>/dev/null
busctl call org.bluez "$D" org.freedesktop.DBus.Properties Set ssv org.bluez.Device1 Trusted b true
attendre "$prop $D org.bluez.Device1 Paired | grep -q true" 100 || ko "Bluetooth network: pairing with the phone failed ($({ $prop "$D" org.bluez.Device1 Paired; } 2>&1 | extrait '' 2))"
# 🛑 The PHONE trusts the computer too (a real phone's « always allow » for tethering): untrusted, the phone's bluetoothd
# holds the incoming network channel for an authorization nobody gives (kernel L2CAP state 6, CONNECT2), and every retry
# of the same source CID is refused « Source CID already allocated » until NetworkManager times out. Measured 15/12/2026
# (debugfs l2cap + btmon): Trusted false on the phone side = timeout, Trusted true = 192.168.44.21 at once.
T=/org/bluez/hci1/dev_$(echo "$A0" | tr : _)
attendre "busctl tree org.bluez | grep -q $T" || ko "Bluetooth network: the phone never recorded the computer after pairing ($T)"
busctl call org.bluez "$T" org.freedesktop.DBus.Properties Set ssv org.bluez.Device1 Trusted b true
attendre "$prop $T org.bluez.Device1 Trusted | grep -q true" || ko "Bluetooth network: the phone does not trust the computer ($({ $prop "$T" org.bluez.Device1 Trusted; } 2>&1 | extrait '' 2))"
nm_essai "$C" type:bt  # the type name nmcli reports (GENERAL.TYPE « bt »), never « bluetooth » (14/12: unmanaged, no address)
# 🛑 add, up and delete go through `sudo -n` like the VPN routes that make a connection: the SSH session is no
# active seat, polkit refuses it (14/12/2026 pass 1797291923: « Insufficient privileges », no address).
# The Bluetooth trace of the activation (btmon, HCI + L2CAP + BNEP) is QUOTED by the red: 15/12 pass 1797292370 the
# NAP connect failed at once, « org.bluez.Error.Failed: Input/output error », bnep loaded, cause unseen. The trace
# comes FIRST in the red (the bench cuts a long red line: 15/12 pass 1797294404 lost it) and stays in /tmp after the route.
sudo -n rm -f /tmp/essai-pan-bt.txt; sudo -n sh -c "setsid btmon > /tmp/essai-pan-bt.txt 2>&1 & echo \$! > $W/btmon.pid"
# 🛑 `connection.autoconnect no`: ONE connect, the route's. 15/12 pass 1797329539: the trace showed TWO BNEP connects
# both refused « Source CID already allocated »: `add` (autoconnect on by default) let NetworkManager connect at once
# to the paired phone, then `up` raced it on the same link.
sudo -n nmcli connection add type bluetooth con-name essai-pan connection.autoconnect no bluetooth.bdaddr "$A" bluetooth.type panu > /tmp/essai-pan-up.log 2>&1 \
  && sudo -n nmcli --wait 10 connection up essai-pan >> /tmp/essai-pan-up.log 2>&1   # its answer is QUOTED by the red (14/12: « no address », cause thrown away)
sudo -n sh -c "kill \$(cat $W/btmon.pid)" 2>/dev/null
IP=$(nmcli -g IP4.ADDRESS connection show essai-pan 2>/dev/null | cut -d/ -f1)
case "$IP" in 192.168.44.*) vert "Bluetooth network: the phone's DHCP gave the computer $IP" ;;
  *) ko "Bluetooth network: no address from the phone (BT trace: $(extrait_fichier /tmp/essai-pan-bt.txt -iE 'bnep|psm|result|status: [^s]|reason|error|refused' 6); nmcli: $(extrait_fichier /tmp/essai-pan-up.log '' 3); $({ nmcli -t -f DEVICE,TYPE,STATE device; } 2>&1 | extrait '' 4); leases: $(extrait_fichier $W/baux '' 2))" ;; esac
pkill -USR1 hyprlock
fermer_fenetre coquille-reglages
ouvrir reglages wifi
# 🛑 \"…\" around $NOM, never '…': « Téléphone d'essai » holds an apostrophe that closed the quote (15/12 pass
# 1797345198: the line was on screen, the check could never match). Guard 160.
attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -qF \"$NOM (Bluetooth) : connecté, adresse IP $IP\"" \
  && vert "Bluetooth network: Settings shows « $NOM (Bluetooth) : connecté, adresse IP $IP »" \
  || ko "Bluetooth network: Settings does not show the phone's connection ($(coquille ordi liste coquille-reglages 2>&1 | extrait '' 6))"
fermer_ouverte coquille-reglages
menage
attendre '! ip link show br-tel >/dev/null 2>&1 && ! ip netns list | grep -q essai-tel && ! systemctl is-active -q btvirt-essai' && vert "Bluetooth network: phone gone, delivered state given back" \
  || ko "Bluetooth network: not given back ($({ ip -br link; ip netns list; systemctl is-active btvirt-essai; } 2>&1 | extrait '' 4))"
