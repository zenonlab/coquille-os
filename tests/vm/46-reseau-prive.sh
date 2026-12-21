# couvre: coquille/src/settings/network_private.rs coquille/src/settings/network_private_piece.rs coquille/parefeu.sh coquille/coquille-parefeu.service coquille/fr.coquille.parefeu.policy coquille/src/settings/vpn coquille/src/settings/common.slint
# plafond: 45
# --- Settings > Private network and firewall (feature 10), like a user, BY NAME.
# Firewall: switch ⇒ password ⇒ nftables table `inet coquille` (input refused, SSH kept because sshd is
# enabled in the VM); turned off ⇒ password ⇒ table removed. VPN: a WireGuard file placed in Téléchargements is
# offered; « Importer » ⇒ user connection; « Connecter » ⇒ interface up; « Toujours activé » ⇒
# autoconnect; « Déconnecter » ⇒ interface removed. Fictitious server (192.0.2.1, documentation network) and routes
# 10.66.0.0/24 only: the VM's SSH is never diverted. Full clean-up at the end.
D=$HOME/Téléchargements; C=/etc/NetworkManager/conf.d/91-essai-vpn.conf
menage() {
  sudo -n nmcli connection delete essai-vpn >/dev/null 2>&1
  # 🛑 NetworkManager STOPPED (end of the previous run) ⇒ nmcli deletes nothing: the imported connection stayed and the
  # file was no longer « offered » (01/12). Connection file removed directly (keyfile, nm-settings-keyfile(5)).
  sudo -n rm -f /etc/NetworkManager/system-connections/essai-vpn.nmconnection
  sudo -n /usr/lib/coquille/parefeu.sh desactiver >/dev/null 2>&1
  nm_fin "$C"; rm -f "$D/essai-vpn.conf"
}
cle() { head -c 32 /dev/urandom | base64; }
menage
mkdir -p "$D"
printf '[Interface]\nPrivateKey = %s\nAddress = 10.66.0.2/32\n\n[Peer]\nPublicKey = %s\nEndpoint = 192.0.2.1:51820\nAllowedIPs = 10.66.0.0/24\n' "$(cle)" "$(cle)" > "$D/essai-vpn.conf"
# The VPN interface must be MANAGED (90-vm-essai.conf only leaves wlan0 to NetworkManager, to keep eth0 for SSH).
nm_essai "$C" essai-vpn
pkill -USR1 hyprlock
fermer_fenetre coquille-reglages
ouvrir reglages vpn-parefeu
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Importer : essai-vpn.conf"' \
  && vert "private network: WireGuard file of Téléchargements offered" || ko "private network: file not offered"
cliquer_nom coquille-reglages "Importer : essai-vpn.conf"
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Connecter : essai-vpn"' 50 \
  && nmcli -g connection.permissions connection show essai-vpn | tr -d '\\' | grep -q "user:arch" \
  && vert "private network: VPN imported in the user's name, without a password" || ko "private network: import failed ($(journalctl --user -u coquille -o cat -n 30 --no-pager 2>&1 | extrait -i vpn 2))"
cliquer_nom coquille-reglages "Connecter : essai-vpn"
attendre 'ip link show essai-vpn >/dev/null 2>&1 && coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Déconnecter : essai-vpn"' 50 \
  && vert "private network: VPN connected (essai-vpn interface up)" || ko "private network: connection failed ($({ nmcli -t -f NAME,STATE connection show --active | tr '\n' ' '; } 2>&1 | extrait '' 3); $({ sudo -n journalctl -u NetworkManager -o cat -n 4 --no-pager | tr '\n' ' '; } 2>&1 | extrait '' 3))"
cliquer_nom coquille-reglages "Toujours activé : essai-vpn"
attendre '[ "$(nmcli -g connection.autoconnect connection show essai-vpn)" = yes ]' \
  && vert "private network: « always on » kept by NetworkManager" || ko "private network: autoconnect not set"
cliquer_nom coquille-reglages "Déconnecter : essai-vpn"
attendre '! ip link show essai-vpn >/dev/null 2>&1' 50 && vert "private network: VPN disconnected" || ko "private network: interface left"
cliquer_nom coquille-reglages "Pare-feu"
mdp_admin "pare-feu (allumer)"
attendre 'sudo -n nft list chain inet coquille entree 2>/dev/null | grep -q "policy drop"' 50 \
  && sudo -n nft list chain inet coquille entree | grep -q "tcp dport 22 accept" \
  && vert "firewall: on (input refused, SSH kept: sshd enabled)" || ko "firewall: rules missing"
# A label is not in the AT-SPI tree (buttons only): the re-reading is read in the page's journal.
attendre "journalctl --user -u coquille -o cat -n 40 --no-pager | grep -q 'StateFirewall (code Some(0))'" \
  && vert "firewall: state read again by the page" || ko "firewall: page not read again"
cliquer_nom coquille-reglages "Pare-feu"
mdp_admin "pare-feu (couper)"
attendre '! sudo -n nft list table inet coquille >/dev/null 2>&1' 50 && vert "firewall: off (table removed)" || ko "firewall: table left"
menage
# 🛑 DELIVERED state put back: firewall ON (the package's default). Left off, every following proof ran on a state
# that no user has (seen on a capture on 30/11). Guard: tests/statique/37-parefeu-defaut.sh.
sudo -n /usr/lib/coquille/parefeu.sh activer >/dev/null 2>&1 || ko "firewall: default (on) not put back"
fermer_ouverte coquille-reglages
exit $rouge
