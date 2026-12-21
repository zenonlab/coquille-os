# One-off (VM, 01/12): the sequence of route 51 (account, password, Se connecter) with the answers of `coquille ordi`.
g=$(id -u greeter)
B="sudo -n -u greeter env DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$g/bus coquille"
A="sudo -n -u greeter env XDG_RUNTIME_DIR=/run/user/$g DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$g/bus WAYLAND_DISPLAY=wayland-1 LC_ALL=fr_FR.UTF-8"
sudo -n systemctl stop essai-greetd >/dev/null 2>&1; sudo -n systemctl reset-failed essai-greetd >/dev/null 2>&1
sudo -n useradd -m essai-accueil 2>/dev/null
sudo -n systemd-run -q --unit essai-greetd /usr/bin/greetd --vt 2 --config /etc/coquille/greetd.toml
for i in $(seq 40); do pgrep -u greeter -x coquille >/dev/null && break; sleep 0.1; done
i=0; until $B ordi liste coquille-accueil 2>/dev/null | grep -q 'Compte suivant' || [ $i -ge 30 ]; do sleep 0.1; i=$((i+1)); done
$B ordi activer coquille-accueil "Compte suivant" 2>&1 | grep -v profraw
i=0; until $B ordi liste coquille-accueil 2>/dev/null | grep -q 'Mot de passe' || [ $i -ge 30 ]; do sleep 0.1; i=$((i+1)); done
echo "MdP : $($B ordi activer coquille-accueil 'Mot de passe' 2>&1 | grep -v profraw) code $?"
$A wtype faux-mot; echo "wtype code $?"
echo "SeCo : $($B ordi activer coquille-accueil 'Se connecter' 2>&1 | grep -v profraw)"
for s in 1 2 3 4 5 6; do sleep 1; echo "$s s : $($B ordi liste coquille-accueil 2>/dev/null | grep -E 'Vérification|Se connecter|Mot de passe incorrect|refus' | tr '\n' ' ')"; done
sudo -n journalctl --since -20s --no-pager -g 'authentication failure' | tail -2
sudo -n systemctl stop essai-greetd; sudo -n chvt 1; sudo -n userdel -r essai-accueil 2>/dev/null
