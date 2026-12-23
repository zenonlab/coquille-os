# couvre: coquille/src/settings/network_private.rs coquille/src/settings/network_private_piece.rs coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs coquille/src/bus/values.rs paquets.txt coquille/strongswan-nm.conf coquille/src/settings/vpn coquille/src/settings/common.slint
# plafond: 40
# --- Post-quantum IKEv2 VPN (doc coquille-ikev2.md), as a user, BY NAME. REAL strongSwan server in the network
# namespace `essai-ike` (veth ik0/ik1, P-384 certificates made here, EAP-MSCHAPv2 checked BY THE SERVER, which offers
# ONLY X25519 + ML-KEM-768). "Ajouter un VPN IKEv2" ⇒ server, username, password typed, post-quantum left ON (default)
# ⇒ private connection (user:arch), never activated on its own, password kept by NetworkManager (file 600), never in
# the journal; "Connect" ⇒ the server SELECTS a KE1_ML_KEM proposal (its own log), inner address 10.9.0.x, server
# reached THROUGH the tunnel; "Disconnect" ⇒ tunnel gone. The server CA goes to /etc/ssl/certs (charon-nm reads the
# system authorities when the connection names none; NetworkManager has a private /tmp). Full cleanup at the end.
C=/etc/NetworkManager/conf.d/93-essai-ike.conf; W=/tmp/essai-ike; CA=/etc/ssl/certs/essai-ike-ca.pem
MDP=mot-de-passe-essai-long; K=/etc/NetworkManager/system-connections
menage() {
  sudo -n nmcli connection delete 10.78.0.1 essai-ikbase >/dev/null 2>&1
  # NetworkManager STOPPED (end of a previous run) ⇒ nmcli deletes nothing: files removed directly.
  sudo -n rm -f $K/10.78.0.1.nmconnection $K/essai-ikbase.nmconnection
  # The test server is the ONLY `charon` (exact name; charon-nm is the client): a survivor kept /run/charon.pid and
  # the next server refused to start (measured 2026-12-05: `ip netns pids` missed it). Stopped by name, exit awaited.
  # KILL, not TERM: measured twice on 2026-12-05, this test server ignores SIGTERM; it holds no state worth keeping.
  # A charon-nm left by an older run (hung before the fix) would hold the bus name: removed, the route starts clean.
  sudo -n pkill -9 -x charon-nm; sudo -n pkill -9 -x charon; sudo -n rm -f /run/charon.pid; attendre '! pgrep -x charon >/dev/null' 50 || ko "ikev2: previous test server still running ($({ pgrep -a -x charon; } 2>&1 | extrait '' 3))"
  sudo -n ip netns del essai-ike 2>/dev/null; sudo -n ip link del ik0 2>/dev/null
  nm_fin "$C"; sudo -n rm -rf $W $CA
}
menage
sudo -n mkdir -p $W/swanctl/x509 $W/swanctl/x509ca $W/swanctl/private
o() { sudo -n openssl "$@" 2>/dev/null; }
o req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-384 -nodes -keyout $W/ca.key -out $W/ca.pem -days 2 -subj /CN=essai-ike-ca
o req -newkey ec -pkeyopt ec_paramgen_curve:P-384 -nodes -keyout $W/srv.key -out $W/srv.csr -subj /CN=10.78.0.1
printf 'subjectAltName=IP:10.78.0.1\nextendedKeyUsage=serverAuth\n' | sudo -n tee $W/ext.cnf >/dev/null
o x509 -req -in $W/srv.csr -CA $W/ca.pem -CAkey $W/ca.key -CAcreateserial -out $W/srv.pem -days 2 -extfile $W/ext.cnf
sudo -n cp $W/srv.pem $W/swanctl/x509/; sudo -n cp $W/srv.key $W/swanctl/private/; sudo -n cp $W/ca.pem $CA
printf 'charon {\n filelog { srv { path = %s/srv.log\n default = 1\n ike = 2\n cfg = 2 } }\n plugins { vici { socket = unix://%s/charon.vici } }\n}\nswanctl { socket = unix://%s/charon.vici }\n' $W $W $W | sudo -n tee $W/strongswan.conf >/dev/null
printf 'connections { essai { version = 2\n proposals = aes256gcm16-prfsha384-x25519-ke1_mlkem768\n pools = p\n local { auth = pubkey\n certs = srv.pem\n id = 10.78.0.1 }\n remote { auth = eap-mschapv2\n eap_id = %%any }\n children { net { local_ts = 0.0.0.0/0\n esp_proposals = aes256gcm16-x25519-ke1_mlkem768 } } } }\npools { p { addrs = 10.9.0.0/24 } }\nsecrets { eap-essai { id = essai\n secret = %s } }\n' "$MDP" | sudo -n tee $W/swanctl/swanctl.conf >/dev/null
sudo -n ip netns add essai-ike; sudo -n ip link add ik0 type veth peer name ik1; sudo -n ip link set ik1 netns essai-ike
# 10.10.10.1 = a server address ONLY the tunnel reaches (10.78.0.1 is on the client's own link: its connected route
# wins over a route-based VPN, so a ping there proves the LAN, never the tunnel).
sudo -n ip netns exec essai-ike sh -c 'ip addr add 10.78.0.1/24 dev ik1; ip link set ik1 up; ip link set lo up; ip addr add 10.10.10.1/32 dev lo'
sudo -n ip netns exec essai-ike setsid -f sh -c "STRONGSWAN_CONF=$W/strongswan.conf exec /usr/lib/strongswan/charon >$W/charon.out 2>&1"
attendre "sudo -n test -S $W/charon.vici" 50 || ko "ikev2: test server not started ($({ sudo -n tail -2 $W/charon.out | tr '\n' ' '; } 2>&1 | extrait '' 3))"
# Redirection INSIDE the root shell: $W belongs to root, a redirect by this user shell fails before swanctl even runs
# (measured 2026-12-05: "configuration refused" with an empty output).
sudo -n sh -c "STRONGSWAN_CONF=$W/strongswan.conf swanctl --load-all --file $W/swanctl/swanctl.conf > $W/load.out 2>&1" \
  || ko "ikev2: test server configuration refused ($({ sudo -n tail -3 $W/load.out | tr '\n' ' '; } 2>&1 | extrait '' 3) ; charon: $({ sudo -n tail -3 $W/charon.out | tr '\n' ' '; } 2>&1 | extrait '' 3))"
nm_essai "$C" ik0
sudo -n nmcli connection add type ethernet con-name essai-ikbase connection.autoconnect no ifname ik0 ipv4.method manual ipv4.addresses 10.78.0.2/24 \
  ipv4.gateway 10.78.0.1 ipv4.route-metric 9999 ipv6.method disabled >/dev/null && sudo -n nmcli --wait 5 connection up essai-ikbase >/dev/null \
  || ko "ikev2: base connection ik0 refused"
pkill -USR1 hyprlock
fermer_fenetre coquille-reglages
ouvrir reglages vpn-parefeu
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Ajouter un VPN IKEv2"' || ko "ikev2: no Add button"
journal_repere
cliquer_nom coquille-reglages "Ajouter un VPN IKEv2"
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Mot de passe du VPN"' || ko "ikev2: form not shown"
coquille ordi taper coquille-reglages "Serveur VPN" 10.78.0.1 && coquille ordi taper coquille-reglages "Identifiant du VPN" essai \
  && coquille ordi taper coquille-reglages "Mot de passe du VPN" "$MDP" || ko "ikev2: form fields not written"
cliquer_nom coquille-reglages "Ajouter"
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Connecter : 10.78.0.1"' 50 \
  && [ "$(nmcli -g connection.autoconnect connection show 10.78.0.1)" = no ] \
  && nmcli -g connection.permissions connection show 10.78.0.1 | tr -d '\\' | grep -q "user:arch" \
  && sudo -n nmcli -g vpn.data connection show 10.78.0.1 | grep -q "ke1_mlkem1024" \
  && [ "$(sudo -n stat -c %a $K/10.78.0.1.nmconnection)" = 600 ] \
  && vert "ikev2: created post-quantum by default, private (user:arch), never on its own, password in a root-only file" \
  || ko "ikev2: creation failed ($({ sudo -n nmcli -g vpn.data connection show 10.78.0.1 2>&1 | cut -c1-200; } 2>&1 | extrait '' 3) ; $(journal_extrait -i 'vpn' 3))"
cliquer_nom coquille-reglages "Connecter : 10.78.0.1"
attendre 'ip -br addr 2>/dev/null | grep -q " 10\.9\.0\." && coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Déconnecter : 10.78.0.1"' 80 \
  && sudo -n grep -q 'selected proposal: IKE:.*KE1_ML_KEM_768' $W/srv.log \
  && ip route get 10.10.10.1 | grep -q 'dev nm-xfrm' && ping -c1 -W2 10.10.10.1 >/dev/null && ping -c1 -W2 10.78.0.1 >/dev/null \
  && vert "ikev2: connected, the server selected ML-KEM-768 (hybrid), reached THROUGH the tunnel (nm-xfrm), local network still reached" \
  || ko "ikev2: connection failed ($({ nmcli -t -f NAME,STATE connection show --active | tr '\n' ' '; } 2>&1 | extrait '' 3) ; route: $(ip route get 10.10.10.1 2>&1 | extrait '' 1) ; server: $(sudo -n cat $W/srv.log 2>&1 | extrait -E 'selected|no acceptable|failed|authentication' 3) ; $({ sudo -n journalctl -u NetworkManager -o cat -n 4 --no-pager | tr '\n' ' ' | cut -c1-300; } 2>&1 | extrait '' 3))"
[ "$(sh -c "$J" | grep -c "$MDP")" = 0 ] && vert "ikev2: password never written to the journal" || ko "ikev2: PASSWORD IN THE JOURNAL"
cliquer_nom coquille-reglages "Déconnecter : 10.78.0.1"
attendre '! ip -br addr 2>/dev/null | grep -q " 10\.9\.0\."' 50 && vert "ikev2: disconnected (inner address gone)" || ko "ikev2: tunnel stayed up"
# Nothing at rest: no strongSwan service started at boot; charon-nm is D-Bus activated by NetworkManager on connect
# and quits by itself 180 s after the disconnection (libnm NM_VPN_SERVICE_PLUGIN_QUIT_TIMER, not settable; read in
# nm-vpn-service-plugin.c and strongSwan nm_backend.c "quit" ⇒ terminate, 2026-12-05). The route never waits 180 s.
! systemctl is-enabled -q strongswan.service 2>/dev/null && ! systemctl is-active -q strongswan.service \
  && vert "ikev2: no strongSwan service at rest (plugin started on demand only)" || ko "ikev2: strongswan.service enabled or running at rest"
# That quit is `kill(getpid(), SIGTERM)` (strongSwan nm_backend.c:64): sent here, the plugin MUST exit. Measured
# 2026-12-05 with the package config: bypass-lan deadlocks on shutdown (strongSwan #3150), the hung charon-nm keeps
# its bus name and every later IKEv2 connection fails until reboot. Closed by coquille/strongswan-nm.conf.
p=$(pgrep -x charon-nm)
[ -n "$p" ] && sudo -n kill -TERM "$p" && attendre "! [ -d /proc/$p ]" 30 \
  && vert "ikev2: the plugin exits on its quit signal (no shutdown deadlock, nothing left after disconnecting)" \
  || ko "ikev2: charon-nm HUNG on its quit signal or absent (pid '$p' ; $({ sudo -n journalctl -t charon-nm -o cat -n 2 --no-pager 2>/dev/null | tr '\n' ' '; } 2>&1 | extrait '' 3))"
menage
fermer_ouverte coquille-reglages
exit $rouge
