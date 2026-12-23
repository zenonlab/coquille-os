# couvre: coquille/src/settings/network_private.rs coquille/src/settings/network_private_piece.rs coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs coquille/src/bus/values.rs paquets.txt coquille/src/settings/vpn coquille/src/settings/common.slint
# plafond: 40
# --- OpenVPN (OS gap 10/21, doc coquille-openvpn.md), like a user, BY NAME. REAL OpenVPN server in
# the `essai-ovpn` network namespace (veth ov0/ov1, EC certificates made here, credentials checked BY THE SERVER). An .ovpn
# placed in Téléchargements is offered; « Importer » ⇒ official plugin, PRIVATE connection (user:arch) never activated
# by itself; « Connecter » ⇒ credentials asked; typed ⇒ kept by NetworkManager (password-flags 0), never in the journal;
# tunnel up, server reached THROUGH the tunnel; « Déconnecter » ⇒ tunnel removed; reconnection without asking anything again.
# The VM has no NetworkManager connection (eth0 for SSH): a plugin VPN requires an active BASE connection (measured:
# « Could not find source connection ») ⇒ ov0 is handed to it for the duration of the route. Full clean-up at the end.
D=$HOME/Téléchargements; C=/etc/NetworkManager/conf.d/92-essai-ovpn.conf; W=/tmp/essai-ovpn; MDP=mot-de-passe-essai
K=/etc/NetworkManager/system-connections
menage() {
  sudo -n nmcli connection delete essai-ovpn essai-base >/dev/null 2>&1
  # NetworkManager STOPPED (end of a previous run) ⇒ nmcli deletes nothing: files removed directly (46).
  sudo -n rm -f $K/essai-ovpn.nmconnection $K/essai-base.nmconnection
  [ -f $W/srv.pid ] && sudo -n kill "$(sudo -n cat $W/srv.pid)" 2>/dev/null
  sudo -n ip netns del essai-ovpn 2>/dev/null; sudo -n ip link del ov0 2>/dev/null
  nm_fin "$C"; sudo -n rm -rf $W; rm -f "$D/essai-ovpn.ovpn"
  rm -f ~/.local/share/networkmanagement/certificates/nm-openvpn/essai-ovpn-*
}
menage
mkdir -p "$D" $W
o() { openssl "$@" 2>/dev/null; }
o req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout $W/ca.key -out $W/ca.pem -days 2 -subj /CN=essai-ca
o req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout $W/srv.key -out $W/srv.csr -subj /CN=essai-srv
o x509 -req -in $W/srv.csr -CA $W/ca.pem -CAkey $W/ca.key -CAcreateserial -out $W/srv.pem -days 2
printf '#!/bin/sh\n[ "$(sed -n 1p "$1")" = essai ] && [ "$(sed -n 2p "$1")" = %s ]\n' "$MDP" > $W/verif.sh; chmod 755 $W/verif.sh
printf 'dev tun\nproto udp\nlocal 10.77.0.1\nport 1194\ntopology subnet\nserver 10.8.0.0 255.255.255.0\nca %s/ca.pem\ncert %s/srv.pem\nkey %s/srv.key\ndh none\nverify-client-cert none\nusername-as-common-name\nscript-security 2\nauth-user-pass-verify %s/verif.sh via-file\ndata-ciphers AES-256-GCM\nlog %s/srv.log\nwritepid %s/srv.pid\n' $W $W $W $W $W $W > $W/srv.conf
sudo -n ip netns add essai-ovpn; sudo -n ip link add ov0 type veth peer name ov1; sudo -n ip link set ov1 netns essai-ovpn
sudo -n ip netns exec essai-ovpn sh -c 'ip addr add 10.77.0.1/24 dev ov1; ip link set ov1 up; ip link set lo up'
sudo -n ip netns exec essai-ovpn openvpn --config $W/srv.conf --daemon essai-ovpn
attendre "sudo -n grep -q 'Initialization Sequence Completed' $W/srv.log" 50 || ko "openvpn: trial server not ready ($({ sudo -n tail -2 $W/srv.log | tr '\n' ' '; } 2>&1 | extrait '' 3))"
printf 'client\ndev tun\nproto udp\nremote 10.77.0.1 1194\nauth-user-pass\ndata-ciphers AES-256-GCM\n<ca>\n%s\n</ca>\n' "$(cat $W/ca.pem)" > "$D/essai-ovpn.ovpn"
nm_essai "$C" ov0
sudo -n nmcli connection add type ethernet con-name essai-base connection.autoconnect no ifname ov0 ipv4.method manual ipv4.addresses 10.77.0.2/24 \
  ipv4.gateway 10.77.0.1 ipv4.route-metric 9999 ipv6.method disabled >/dev/null && sudo -n nmcli --wait 5 connection up essai-base >/dev/null \
  || ko "openvpn: base connection ov0 refused"
pkill -USR1 hyprlock
fermer_fenetre coquille-reglages
ouvrir reglages vpn-parefeu
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Importer : essai-ovpn.ovpn"' \
  && vert "openvpn: .ovpn file of Téléchargements offered" || ko "openvpn: file not offered"
journal_repere
cliquer_nom coquille-reglages "Importer : essai-ovpn.ovpn"
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Connecter : essai-ovpn"' 50 \
  && [ "$(nmcli -g connection.autoconnect connection show essai-ovpn)" = no ] \
  && nmcli -g connection.permissions connection show essai-ovpn | tr -d '\\' | grep -q "user:arch" \
  && vert "openvpn: imported by the plugin, private (user:arch), never activated by itself" \
  || ko "openvpn: import failed (autoconnect $({ nmcli -g connection.autoconnect connection show essai-ovpn 2>&1; } 2>&1 | extrait '' 3); permissions $({ nmcli -g connection.permissions connection show essai-ovpn 2>&1; } 2>&1 | extrait '' 3); $(journal_extrait -i 'vpn' 3))"
cliquer_nom coquille-reglages "Connecter : essai-ovpn"
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Mot de passe du VPN"' 50 \
  && vert "openvpn: credentials asked at connection" || ko "openvpn: no credentials form"
coquille ordi taper coquille-reglages "Identifiant du VPN" essai && coquille ordi taper coquille-reglages "Mot de passe du VPN" "$MDP" \
  || ko "openvpn: credentials fields not written"
cliquer_nom coquille-reglages "Se connecter"
attendre 'ip -br addr show tun0 2>/dev/null | grep -q 10.8.0. && coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Déconnecter : essai-ovpn"' 80 \
  && ping -c1 -W2 10.8.0.1 >/dev/null \
  && vert "openvpn: connected, server reached THROUGH the tunnel (10.8.0.1)" \
  || ko "openvpn: connection failed ($({ nmcli -t -f NAME,STATE connection show --active | tr '\n' ' '; } 2>&1 | extrait '' 3); server: $({ sudo -n tail -3 $W/srv.log | tr '\n' ' ' | cut -c1-300; } 2>&1 | extrait '' 3); $({ sudo -n journalctl -u NetworkManager -o cat -n 4 --no-pager | tr '\n' ' ' | cut -c1-300; } 2>&1 | extrait '' 3))"
sudo -n nmcli -g vpn.data connection show essai-ovpn | grep -q "password-flags = 0" && sudo -n nmcli -g vpn.data connection show essai-ovpn | grep -q "username = essai" \
  && [ "$(sudo -n stat -c %a $K/essai-ovpn.nmconnection)" = 600 ] \
  && vert "openvpn: credentials kept by NetworkManager (root-only file, 600)" || ko "openvpn: credentials not kept ($({ sudo -n nmcli -g vpn.data connection show essai-ovpn 2>&1 | cut -c1-200; } 2>&1 | extrait '' 3))"
[ "$(sh -c "$J" | grep -c "$MDP")" = 0 ] && vert "openvpn: password never written in the journal" || ko "openvpn: PASSWORD IN THE JOURNAL"
cliquer_nom coquille-reglages "Déconnecter : essai-ovpn"
attendre '! ip link show tun0 >/dev/null 2>&1' 50 && vert "openvpn: disconnected (tunnel removed)" || ko "openvpn: tunnel left"
cliquer_nom coquille-reglages "Connecter : essai-ovpn"
attendre 'ip -br addr show tun0 2>/dev/null | grep -q 10.8.0.' 80 && ! coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Mot de passe du VPN" \
  && vert "openvpn: reconnected without asking anything again" || ko "openvpn: reconnection failed or credentials asked again"
cliquer_nom coquille-reglages "Déconnecter : essai-ovpn"
attendre '! ip link show tun0 >/dev/null 2>&1' 50
menage
fermer_ouverte coquille-reglages
exit $rouge
