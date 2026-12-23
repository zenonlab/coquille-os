# couvre: coquille/src/settings/wifi.rs coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs coquille/src/settings/radios_piece.rs coquille/src/settings/view.rs tests/vm_materiel.sh coquille/src/settings/wifi coquille/src/settings/common.slint
# plafond: 35
# --- Wi-Fi 1/2 (replaces nm-applet + nm-connection-editor) on the SIMULATED radio of commun.sh (wifi_essai): bar
# (left half = turn off/on), Wi-Fi Settings: the network appears, password typed, eye, « Se connecter ».
# Access point that changes its password: route 21 (split on 29/11: both together = 64 s for a ceiling of 60).
# Offsets in the Settings window measured on the captures of 29/11 (materiel-wifi-*.png). Pixels of an area of the
# Settings window (fingerprint): proves that a click CHANGED the screen (password eye).
if wifi_essai; then
  [ "$(nmcli -g GENERAL.STATE device show eth0)" = '10 (unmanaged)' ] && sh -c "$etat_wlan" | grep -q '^30' \
    && vert "simulated Wi-Fi: wlan0 managed by NetworkManager, eth0 not managed (SSH intact)" || ko "simulated Wi-Fi: $({ $etat_wlan; } 2>&1 | extrait '' 3) / eth0 $({ nmcli -g GENERAL.STATE device show eth0; } 2>&1 | extrait '' 3)"
  # Bar: LEFT half of the network button (just before « › », 80 px from the right edge: neither text nor Bluetooth on its
  # right, only power) = turn the Wi-Fi off then on again.
  jalon "cliquer ((larg - 80)) 15; a"
  cliquer $((larg - 80)) 15; attendre '[ "$(nmcli radio wifi)" = disabled ]' && c1=1 || c1=0
  cliquer $((larg - 80)) 15; attendre '[ "$(nmcli radio wifi)" = enabled ]' && c2=1 || c2=0
  [ $c1$c2 = 11 ] && vert "Wi-Fi: the bar turns the radio off then on again (left half)" || ko "Wi-Fi: bar off/on $c1$c2"
  box_relevee || ko "Wi-Fi: the trial access point did not come back after the radio cut ($({ sudo -n ip netns exec essai-box ip -br link show wlan1; } 2>&1 | extrait '' 3))"
  # Wi-Fi Settings: the simulated network appears (scan requested on opening), click, password, eye, connection.
  wifi_reglages
  jalon "cliquer Essai-Coquille, mot de passe"
  cliquer_nom coquille-reglages "Essai-Coquille"; cliquer_nom coquille-reglages "Mot de passe"; wtype 'bon-mot-de-passe'
  # The eye shown = the field's AT-SPI role turns from « password text » to « entry » (FieldPwd, genre 2 ⇒ 1).
  e1=$(empreinte 306 318 520 32); cliquer_nom coquille-reglages "Mot de passe : afficher"
  attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -q 'entry « Mot de passe »\$'" \
    || ko "Wi-Fi: the eye never turned the field into plain text ($(coquille ordi liste coquille-reglages 2>&1 | extrait '« Mot de passe' 3))"
  e2=$(empreinte 306 318 520 32)
  [ -n "$e1" ] && [ "$e1" != "$e2" ] && vert "Wi-Fi: the eye changes how the password is shown" || ko "Wi-Fi: the eye changes nothing ($e1 / $e2)"
  jalon "cliquer (regl 831 380)"
  cliquer_nom coquille-reglages "Se connecter"
  # 15 s: WPA handshake + dnsmasq DHCP on the simulated radio (measured on 29/11: ~3 s, margin for a loaded VM).
  attendre "$etat_wlan | grep -q '^100'" 150 && vert "Wi-Fi: connected to Essai-Coquille with the typed password" || ko "Wi-Fi: not connected ($({ $etat_wlan; } 2>&1 | extrait '' 3))"
  jalon "perm=("
  perm=$(nmcli -g connection.permissions connection show Essai-Coquille 2>/dev/null)
  case "$perm" in *"$(id -un)"*) vert "Wi-Fi: the user's connection ($perm), without the administrator password" ;; *) ko "Wi-Fi: connection rights « $perm »" ;; esac
  # Known networks (07/12): « Forget » deletes the saved profile through NetworkManager's Settings.Connection.Delete.
  jalon "oublier Essai-Coquille"
  cliquer_nom coquille-reglages "Oublier : Essai-Coquille"
  attendre "! nmcli -g NAME connection show | grep -qx Essai-Coquille" && vert "Wi-Fi: « Forget » deletes the saved network (known networks)" \
    || ko "Wi-Fi: still saved after « Forget » ($({ nmcli -g NAME connection show | tr '\n' ' '; } 2>&1 | extrait '' 3))"
else ko "simulated Wi-Fi: tools missing (run tests/vm_materiel.sh in the VM)"; fi
wifi_fin
