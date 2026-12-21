# couvre: coquille/src/settings hypridle.conf hyprland.lua coquille/theme/components.slint
# plafond: 20
# --- Settings > Power. Like a user, BY NAME (AT-SPI): energy profile changed ⇒ the
# power-profiles-daemon (activated ON DEMAND, never at startup) switches to the profile AND keeps it; sleep delay
# changed ⇒ ~/.config/hypr/hypridle.conf rewritten AND hypridle restarted (new process); simulated battery
# (kernel test_power module) told in the interface language. Everything is put back as before through the same door.
pp() { busctl get-property org.freedesktop.UPower.PowerProfiles /org/freedesktop/UPower/PowerProfiles org.freedesktop.UPower.PowerProfiles ActiveProfile 2>/dev/null | cut -d'"' -f2; }
conf=~/.config/hypr/hypridle.conf
rendre_batterie || ko "power: simulated battery (test_power) missing"
ouvrir reglages alimentation
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Équilibré »"' || ko "power: profiles missing"
# Battery: the sentence shown is a text, not a command (outside AT-SPI): here UPower must see it; the sentence
# itself is proven by the Rust test `battery_en_french` and by the capture looked at.
# 🛑 UPower learns of the battery through the udev event, AFTER the modprobe: read only once = random red (02/12,
# background queue, 0.46 s). We WAIT for the event (guard 81).
attendre 'upower -i /org/freedesktop/UPower/devices/DisplayDevice | grep -q "present: *yes"' \
  && vert "power: simulated battery seen by UPower" || ko "power: UPower does not see the simulated battery"
cliquer_nom coquille-reglages "Économie d'énergie" \
  && attendre '[ "$(busctl get-property org.freedesktop.UPower.PowerProfiles /org/freedesktop/UPower/PowerProfiles org.freedesktop.UPower.PowerProfiles ActiveProfile 2>/dev/null | cut -d\" -f2)" = power-saver ]' \
  && vert "power: « Économie d'énergie » profile chosen by its name, without a password" \
  || ko "power: profile left at « $({ pp; } 2>&1 | extrait '' 3) » ($(journalctl --user -u coquille --since -15s -o cat 2>&1 | extrait -i 'profile\|power' 2))"
attendre 'sed -n "/^\[State\]/,/^\[/p" /var/lib/power-profiles-daemon/state.ini | grep -qx "Profile=power-saver"' \
  && vert "power: profile kept by the daemon (state.ini)" || ko "power: profile not saved ($(cat /var/lib/power-profiles-daemon/state.ini 2>&1 | extrait '' 10))"
cliquer_nom coquille-reglages "Équilibré"
attendre '[ "$(busctl get-property org.freedesktop.UPower.PowerProfiles /org/freedesktop/UPower/PowerProfiles org.freedesktop.UPower.PowerProfiles ActiveProfile 2>/dev/null | cut -d\" -f2)" = balanced ]' || ko "power: profile not put back ($({ pp; } 2>&1 | extrait '' 3))"
# Sleep: « later » on going to sleep (Never ⇒ 1 min) ⇒ config rewritten + hypridle RESTARTED.
p0=$(pgrep -x hypridle | head -1)
[ -n "$p0" ] && [ "$(systemctl --user is-active hypridle.service)" = active ] \
  || ko "power: hypridle not running as a service before the setting (pid « $p0 », service $({ systemctl --user is-active hypridle.service; } 2>&1 | extrait '' 3); journal: $({ journalctl --user -u hypridle -n 4 -o cat --no-pager 2>&1 | tr '\n' ' ' | cut -c1-300; } 2>&1 | extrait '' 3))"
t_clic=$(date +%s.%N)
cliquer_nom coquille-reglages "Plus tard : Mettre l'ordinateur en veille après"
# Enriched message (red of 30/11: config seen unchanged at 5 s, hypridle yet restarted at 6.8 s ⇒ SLOW writing or
# different text; cause NOT measured): writing delay since the click and sleep lines read.
attendre "grep -q 'systemctl suspend' $conf" && vert "power: sleep set by its name, hypridle config rewritten" \
  || ko "power: hypridle config unchanged ($(grep -c listener $conf) listeners; written $({ awk -v a="$(stat -c %.3Y $conf)" -v b="$t_clic" 'BEGIN { printf "%.1f", a - b }'; } 2>&1 | extrait '' 3) s after the click; $(extrait_fichier $conf -E 'timeout|on-timeout' 5); journal: $(journalctl --user -u coquille --since -12s -o cat --no-pager 2>&1 | extrait -i 'sleep\|AT-SPI' 2))"
attendre "[ -n \"\$(pgrep -x hypridle)\" ] && [ \"\$(pgrep -x hypridle | head -1)\" != '$p0' ]" \
  && vert "power: hypridle restarted on its new config ($p0 ⇒ $(pgrep -x hypridle | head -1))" \
  || ko "power: hypridle not restarted ($({ pgrep -x hypridle | tr '\n' ' '; } 2>&1 | extrait '' 3))"
[ "$(pgrep -xc hypridle)" = 1 ] || ko "power: $({ pgrep -xc hypridle; } 2>&1 | extrait '' 3) hypridle at the same time"
cliquer_nom coquille-reglages "Plus tôt : Mettre l'ordinateur en veille après"
attendre "! grep -q 'systemctl suspend' $conf" || ko "power: sleep not put back to Never"
rendre_batterie
fermer_ouverte coquille-reglages
