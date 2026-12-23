# couvre: hyprlock.conf hypridle.conf coquille/src/settings/power.rs
# plafond: 40
# --- Lock, absence and sleep lived as a user, with real keys (23/12/2026): Super+L locks at once and the password opens;
# after an absence with the screens off, the first key lights them again AND counts in the password; the PC sleeps only
# once locked, wakes up locked, and the desktop is still there. hyprlock's own signal is never used to unlock here.
# Seen red with the old hyprlock.conf: 2.4 s with the desktop in view before the lock.
case "$($HOPT input:kb_layout)" in fr*) lettre_a=16 ;; *) lettre_a=30 ;; esac
mdp() { for touche in $lettre_a 19 46 35 28; do ydotool key $touche:1 $touche:0 >/dev/null; done; }   # « arch » then Enter, by KEY
ecrans() { hyprctl monitors | grep -c "dpmsStatus: $1"; }
etat() { echo "locked $(hyprctl locked), hyprlock $(pgrep -x hyprlock || echo none), screens on $(ecrans 1)"; journalctl --user -b -n 400 --no-pager -o cat | grep -E 'ession got|Got Prep|gathered|timed out' | tail -4; }
coq=$(systemctl --user show -P MainPID coquille.service)
# TWO moments (Hyprland 0.57.2, SessionLock.cpp): `hyprctl locked` is true as soon as the lock is ASKED (desktop hidden); the
# lock takes keys only once EVERY screen has drawn it, or after 5 s: hyprlock throws away every key before that (onKey). Typing
# on the first one lost the password's first letters on GitHub (run 51283704887). The second one is written by hypridle,
# « session got locked », sent with the event hyprlock waits for: `prise` waits for it before any password.
# The VM's 2nd screen draws nothing (no renderer for its copies, ecran2.sh): off for this route, on again at its end.
repere_prise() { prise="journalctl --user --after-cursor='$(journalctl --user -n 0 --show-cursor --no-pager | sed -n 's/^-- cursor: //p')' --no-pager -o cat | grep -q 'session got locked'"; }
hyprctl eval 'hl.monitor({ output = "Virtual-2", mode = "preferred", position = "auto", disabled = true })' >/dev/null
attendre '! hyprctl monitors | grep -q "^Monitor Virtual-2"' || ko "lock: the 2nd screen stayed on ($(hyprctl monitors 2>&1 | extrait '^Monitor' 3))"
repere_prise; debut=$(date +%s%N)
ydotool key 125:1 38:1 38:0 125:0 >/dev/null   # Super+L
attendre 'hyprctl locked | grep -qi true' 60 || ko "lock: Super+L never locked ($(etat 2>&1 | extrait '' 6))"
delai=$(( ($(date +%s%N) - debut) / 1000000 ))
[ "$delai" -le 1500 ] && vert "lock: locked $delai ms after Super+L" || ko "lock: desktop in view $delai ms before the lock ($(etat 2>&1 | extrait '' 6))"
attendre "$prise" 60 && vert "lock: keys taken $(( ($(date +%s%N) - debut) / 1000000 )) ms after Super+L" || ko "lock: drawn on no screen, keys thrown away ($(etat 2>&1 | extrait '' 6))"
mdp; attendre '! pgrep -x hyprlock' && vert "lock: the password opens" || ko "lock: the password typed does not open ($(etat 2>&1 | extrait '' 6))"
# Absence: the delivered delays (10 and 15 min) shortened in a copy, played by a hypridle of this route.
absence=$(mktemp); sed -e 's/timeout = 600/timeout = 1/' -e 's/timeout = 900/timeout = 3/' ~/.config/hypr/hypridle.conf > "$absence"
repere_prise; systemctl --user stop hypridle.service; systemd-run --user --quiet --collect --unit=essai-absence hypridle -c "$absence"
attendre 'hyprctl locked | grep -qi true && ! hyprctl monitors | grep -q "dpmsStatus: 1"' 120 && vert "absence: locked, screens off" || ko "absence: not locked or screens left on ($(etat 2>&1 | extrait '' 6))"
attendre "$prise" 60 || ko "absence: the lock takes no key ($(etat 2>&1 | extrait '' 6))"
mdp; attendre '! pgrep -x hyprlock && ! hyprctl monitors | grep -q "dpmsStatus: 0"' && vert "absence: screens lit by the first key, which counts in the password" \
  || ko "absence: screens dark or password refused ($(etat 2>&1 | extrait '' 6))"
systemctl --user stop essai-absence.service; rm -f "$absence"; systemctl --user start hypridle.service
attendre 'systemd-inhibit --list --no-pager | grep -q hypridle' || ko "sleep: hypridle does not hold sleep back ($(systemd-inhibit --list --no-pager 2>&1 | extrait '' 5))"
# Sleep: the PC's clock wakes it 3 s after it is asleep. The alarm is set by the sleep service itself (drop-in of /run),
# never before the request: an alarm that rings while the lock is being placed wakes nobody.
sudo -n mkdir -p /run/systemd/system/systemd-suspend.service.d
printf '%s\n' '[Service]' "ExecStartPre=/bin/sh -c 'echo 0 > /sys/class/rtc/rtc0/wakealarm; echo +3 > /sys/class/rtc/rtc0/wakealarm'" | sudo -n tee /run/systemd/system/systemd-suspend.service.d/essai.conf >/dev/null
sudo -n systemctl daemon-reload
curseur=$(journalctl -b -n 0 --show-cursor --no-pager | sed -n 's/^-- cursor: //p')
sudo -n systemd-run --quiet --collect systemctl suspend
attendre "journalctl -b --after-cursor='$curseur' --no-pager -o cat | grep -q 'PM: suspend exit'" 200 || ko "sleep: never asleep then awake ($(journalctl -b --after-cursor="$curseur" --no-pager -o cat 2>&1 | extrait -E 'PM:|suspend' 5))"
ordre=$(journalctl -b --after-cursor="$curseur" --no-pager -o cat | awk '/Wayland session got locked/ { v = 1 } /PM: suspend entry/ { print (v ? "locked first" : "asleep first"); exit }')
[ "$ordre" = "locked first" ] && vert "sleep: asleep only once locked" || ko "sleep: $ordre, the desktop shows at wake-up ($(etat 2>&1 | extrait '' 6))"
hyprctl locked | grep -qi true || ko "sleep: awake without a lock ($(etat 2>&1 | extrait '' 6))"
mdp; attendre '! pgrep -x hyprlock' && vert "sleep: awake, the password opens" || ko "sleep: the password does not open after waking ($(etat 2>&1 | extrait '' 6))"
[ "$(systemctl --user show -P MainPID coquille.service)" = "$coq" ] && attendre 'hyprctl layers | grep -q "namespace: coquille-barre," && hyprctl layers | grep -q "namespace: coquille-dock,"' \
  && vert "sleep: desktop still there, coquille never restarted" || ko "sleep: bar or dock lost ($(hyprctl layers 2>&1 | extrait namespace 6))"
sudo -n rm -rf /run/systemd/system/systemd-suspend.service.d; sudo -n systemctl daemon-reload
hyprctl eval 'hl.monitor({ output = "Virtual-2", mode = "preferred", position = "auto", scale = 1, disabled = false })' >/dev/null
attendre 'hyprctl monitors | grep -q "^Monitor Virtual-2"' || ko "sleep: the 2nd screen did not come back ($(hyprctl monitors 2>&1 | extrait '^Monitor' 3))"
