# couvre: coquille/src/settings/battery_apps.rs coquille/src/process.rs coquille/src/switches.rs coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs coquille/src/dashboard/system.rs coquille/src/settings/system coquille/src/settings/common.slint
# plafond: 45
# --- Battery usage per app (OS gap 2/21, doc coquille-batterie-applis.md): OFF by default; turned on in
# Settings > Power, measured ONLY on battery (kernel test_power module: mains cut, discharging) and
# panel open. A greedy programme (`yes`) MUST come first; mains plugged back ⇒ measure stopped.
# DELIVERED state = off (file missing), simulated battery put back to its delivered values (`rendre_batterie`): given back at the end.
conf=$HOME/.config/coquille/batterie-applis.conf
# Mains AND USB simulated: test_power plugs both, UPower `OnBattery` is only true if they are ALL cut (measured 04/12).
rm -f "$conf"
regler_batterie off discharging || ko "battery per app: simulated battery (test_power) refused"
attendre 'busctl get-property org.freedesktop.UPower /org/freedesktop/UPower org.freedesktop.UPower OnBattery | grep -q true' || ko "battery per app: UPower does not see the machine on battery (OnBattery)"
journal_repere
ouvrir reglages alimentation
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Usage de la batterie par appli »"' || ko "battery per app: switch missing from Power"
sh -c "$J" | grep -q "battery per app" && ko "battery per app: measured while it is off" || vert "battery per app: off by default, nothing measured"
yes > /dev/null &
gourmand=$!
cliquer_nom coquille-reglages "Usage de la batterie par appli"
attendre "grep -qx 'actif = oui' $conf" && vert "battery per app: turned on, choice written" || ko "battery per app: the switch does not write « actif = oui »"
attendre "$J | grep -q 'battery per app: on battery, measurement started'" || ko "battery per app: no measure on battery"
attendre "$J | grep -q 'battery per app: yes '" 140 && vert "battery per app: the greedy programme comes first ($(sh -c "$J" | grep 'battery per app: yes' | tail -1 | sed 's/.*appli : //'))" \
  || ko "battery per app: « yes » missing ($(journal_extrait 'battery per app' 1))"
kill $gourmand
regler_batterie on charging
# 3 s at most: the stop comes from UPower's SIGNAL (temporary listener), never from the 10 s tick.
attendre "$J | grep -q 'battery per app: on mains, measurement stopped'" 30 && vert "battery per app: mains plugged back, measure stopped at once" || ko "battery per app: measure continued on mains (UPower's signal not received)"
cliquer_nom coquille-reglages "Usage de la batterie par appli"
attendre "grep -qx 'actif = non' $conf" && vert "battery per app: off again by the switch" || ko "battery per app: the switch does not turn it off again"
fermer_ouverte coquille-reglages
rm -f "$conf"
rendre_batterie
