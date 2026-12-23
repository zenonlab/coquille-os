# couvre: coquille/src/settings/bluetooth.rs coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs coquille/src/settings/radios_piece.rs coquille/src/settings/view.rs tests/vm_materiel.sh coquille/src/settings/audio coquille/src/settings/common.slint
# plafond: 35
# --- Route 16: Bluetooth (replaces blueman) on 2 linked VIRTUAL controllers (bluez's btvirt -l2, through
# /dev/vhci; built by tests/vm_materiel.sh, not in Arch's packages): hci0 = the computer, hci1 = the DEVICE
# (« Casque d'essai », visible); its « user » is a default bluetoothctl agent that answers yes (it answers for
# hci1; the coquille, which starts the pairing, answers for hci0: bluez asks the agent of WHOEVER calls Pair).
# With the mouse: bar (left half = turn hci0 off/on), Settings > Rechercher: the device appears, « Associer »,
# question « is the code also shown? » ⇒ « Faire confiance »: paired AND trusted. Offsets measured on
# the captures of 29/11 (materiel-bt-*.png).
D0=/org/bluez/hci0/dev_00_AA_01_01_00_01
journal_repere
if bt_virtuel; then
  prop="busctl get-property org.bluez"
  busctl call org.bluez /org/bluez/hci1 org.freedesktop.DBus.Properties Set ssv org.bluez.Adapter1 Alias s "Casque d'essai"
  busctl call org.bluez /org/bluez/hci1 org.freedesktop.DBus.Properties Set ssv org.bluez.Adapter1 Discoverable b true
  # Bar: LEFT half of the Bluetooth button (140 px from the right edge: network button without text on its right,
  # NetworkManager stopped by route 15) = turn hci0 off then on again.
  cliquer $((larg - 140)) 15; attendre "$prop /org/bluez/hci0 org.bluez.Adapter1 Powered | grep -q false" && c1=1 || c1=0
  cliquer $((larg - 140)) 15; attendre "$prop /org/bluez/hci0 org.bluez.Adapter1 Powered | grep -q true" && c2=1 || c2=0
  [ $c1$c2 = 11 ] && vert "Bluetooth: the bar turns the controller off then on again (left half)" || ko "Bluetooth: bar off/on $c1$c2"
  ouvrir reglages bluetooth; attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-reglages"'
  attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -q '« Rechercher »'" \
    || ko "Bluetooth: the Bluetooth settings never showed « Rechercher » ($(coquille ordi liste coquille-reglages 2>&1 | extrait '' 3))"
  # The device's « user »: default agent that says yes, started once the coquille said ITS default agent is set
  # (agent_appareil of commun.sh: 20/12/2026, an order « after Rechercher » was assumed and red again).
  agent_appareil /tmp/bt-appareil.log
  cliquer_nom coquille-reglages "Rechercher"
  attendre "$prop /org/bluez/hci0 org.bluez.Adapter1 Discovering | grep -q true" && vert "Bluetooth: « Rechercher » starts the scan on the computer's controller (hci0)" || ko "Bluetooth: no scan on hci0"
  # 15 s: BR/EDR scan (« inquiry » ~10.24 s in the Bluetooth standard), measured on 29/11: ~10 s on the first run.
  attendre "busctl tree org.bluez | grep -q $D0" 150 && vert "Bluetooth: « Casque d'essai » found by the scan" || ko "Bluetooth: device never found"
  cliquer_nom coquille-reglages "Associer"
  # The agent's question arrives during the link (Connected true, seen on 29/11): card placed above the list.
  attendre "$prop $D0 org.bluez.Device1 Connected | grep -q true" || ko "Bluetooth: never linked during pairing"
  cliquer_nom coquille-reglages "Faire confiance"
  attendre "$prop $D0 org.bluez.Device1 Paired | grep -q true && $prop $D0 org.bluez.Device1 Trusted | grep -q true" 100 \
    && vert "Bluetooth: paired by « Faire confiance » (paired AND trusted)" || ko "Bluetooth: pairing failed (Paired $({ $prop $D0 org.bluez.Device1 Paired; } 2>&1 | extrait '' 3), Trusted $({ $prop $D0 org.bluez.Device1 Trusted; } 2>&1 | extrait '' 3))"
else ko "simulated Bluetooth: btvirt missing (run tests/vm_materiel.sh in the VM)"; fi
fermer_ouverte coquille-reglages
bt_fin
# Bluetooth stopped: no agent question can come any more. Settings back here = a question reopened it after the close
# (16/12/2026, pass 1797443861: « windows (none) -> coquille-reglages » after this route, cause unseen): named, then closed.
if hyprctl clients | grep -qix '[[:space:]]*class: coquille-reglages'; then
  ko "Bluetooth: Settings came back after the route closed it ($(journal_extrait 'bluetooth agent asks' 4))"
  fermer_fenetre coquille-reglages
fi
