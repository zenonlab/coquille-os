# couvre: coquille/src/settings/share_connection.rs coquille/src/settings/share_connection_piece.rs coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs coquille/parefeu.sh tests/vm_materiel.sh coquille/src/settings/wifi coquille/src/settings/common.slint
# plafond: 45
# --- Connection sharing (OS gap 8/21, doc coquille-partage-connexion.md) on the SIMULATED radio of commun.sh
# (wifi_essai). Here the roles are reversed: the COMPUTER (wlan0, NetworkManager) becomes the access point, and the radio
# of the `essai-box` network namespace (wlan1) plays a PHONE that links to it (wpa_supplicant + dhcpcd). Trial access point
# (hostapd, dnsmasq of commun.sh) stopped first: otherwise the « no dnsmasq » check would count its own.
# Off by default ⇒ no dnsmasq; name and password TYPED in their fields; on ⇒ the phone receives an
# address 10.42.0.x through the firewall turned ON (delivered state); off ⇒ no dnsmasq any more.
NOM=Partage-Essai; MDP=essai-partage-42; ID="Partage de connexion"
dans_box() { sudo -n ip netns exec essai-box "$@"; }
if wifi_essai; then
  sudo -n pkill -x hostapd; sudo -n pkill -x dnsmasq; attendre '! pgrep -x dnsmasq && ! pgrep -x hostapd'
  dans_box ip addr flush dev wlan1
  jalon "open Wi-Fi settings"; ouvrir reglages wifi; attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-reglages"'
  attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Mot de passe du partage"' \
    && ! pgrep -x dnsmasq >/dev/null && vert "Sharing: off by default, fields offered, no dnsmasq" \
    || ko "Sharing: default state ($(coquille ordi liste coquille-reglages 2>&1 | extrait -i partage 3); dnsmasq $({ pgrep -x dnsmasq; } 2>&1 | extrait '' 3))"
  jalon "name and password typed"
  coquille ordi taper coquille-reglages "Nom du réseau partagé" "$NOM" && coquille ordi taper coquille-reglages "Mot de passe du partage" "$MDP" \
    || ko "Sharing: fields not written"
  cliquer_nom coquille-reglages "$ID"
  attendre "nmcli -g GENERAL.STATE connection show '$ID' 2>/dev/null | grep -q activated" 150 \
    && vert "Sharing: access point « $NOM » turned on by the switch" || ko "Sharing: not on ($(nmcli -g GENERAL.STATE connection show "$ID" 2>&1 | extrait '' 2))"
  perm=$(nmcli -g connection.permissions connection show "$ID" 2>/dev/null)
  case "$perm" in *"$(id -un)"*) vert "Sharing: the user's connection ($perm), without the administrator password" ;; *) ko "Sharing: rights « $perm »" ;; esac
  # Simulated phone: WPA2 association then DHCP lease. dhcpcd WITHOUT its scripts (`-c true`): they would rewrite the
  # VM's resolv.conf (/etc shared by the network namespace). WITHOUT its ARP probe (`-A`, dhcpcd(8) --noarp): the
  # phone's own duplicate-address check (up to ~7 s on the slow VM) is not what this route proves, and it ate the
  # whole -t budget on 13/12/2026 (« probing address 10.42.0.126/24 timed out », dhcpcd exited, offer received).
  printf 'ctrl_interface=/run/telephone-partage\nnetwork={\n ssid="%s"\n psk="%s"\n key_mgmt=WPA-PSK\n}\n' "$NOM" "$MDP" > /tmp/telephone-partage.conf
  dans_box wpa_supplicant -B -i wlan1 -c /tmp/telephone-partage.conf -P /tmp/telephone-partage.pid >/dev/null
  jalon "phone's dhcpcd"
  dans_box timeout 20 dhcpcd -4 -1 -A -w -t 15 -c /usr/bin/true wlan1 >/tmp/telephone-dhcpcd.log 2>&1
  a=$(dans_box ip -4 -br addr show wlan1 | awk '{print $3}')
  case "$a" in 10.42.0.*) vert "Sharing: a phone links to it and receives the address $a" ;; *) ko "Sharing: no address received (« $a »; phone $(dans_box wpa_cli -p /run/telephone-partage -i wlan1 status 2>&1 2>&1 | extrait wpa_state 5); kept by NetworkManager: $({ nmcli -s -g 802-11-wireless.ssid,802-11-wireless-security.psk,802-11-wireless.mode connection show "$ID" 2>&1 | tr '\n' ' '; } 2>&1 | extrait '' 3); phone's dhcpcd: $({ tail -4 /tmp/telephone-dhcpcd.log | tr '\n' ' '; } 2>&1 | extrait '' 3); DHCP (dnsmasq, dhcpcd): $(echo arch | sudo -S journalctl --since -20s -o cat 2>/dev/null 2>&1 | extrait -iE 'dnsmasq|dhcp' 5))" ;; esac
  sudo -n kill "$(cat /tmp/telephone-partage.pid 2>/dev/null)" 2>/dev/null; sudo -n pkill -x dhcpcd
  cliquer_nom coquille-reglages "$ID"
  attendre '! pgrep -x dnsmasq >/dev/null' 100 && vert "Sharing: off ⇒ no dnsmasq any more" || ko "Sharing: dnsmasq still alive ($({ pgrep -ax dnsmasq; } 2>&1 | extrait '' 3))"
else ko "simulated Wi-Fi: tools missing (run tests/vm_materiel.sh in the VM)"; fi
wifi_fin
