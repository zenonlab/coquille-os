# couvre: coquille/src/home/mod.rs coquille/src/home/greetd.rs coquille/src/home/ui.slint coquille/accueil.lua coquille/greetd.toml coquille/greetd-coquille.conf coquille/src/accounts.rs coquille/src/main.rs
# plafond: 45
# --- Login screen (feature 15), like a user. A 2nd greetd (VT 2, OUR configuration
# /etc/coquille/greetd.toml, --vt option of greetd(1)) shows the greeter account's welcome screen. « essai » account chosen BY
# NAME (AT-SPI of greeter's bus), wrong password ⇒ PAM refusal; right password ⇒ essai's session opened by
# logind and welcome screen CLOSED (nothing stays). arch's desktop (VT 1) is never touched; the clean-up comes back to it.
g=$(id -u greeter 2>/dev/null)
acc() { sudo -n -u greeter env XDG_RUNTIME_DIR=/run/user/$g DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$g/bus WAYLAND_DISPLAY=wayland-1 LC_ALL=fr_FR.UTF-8 "$@"; }
acc_clic() { attendre "sudo -n -u greeter env DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$g/bus coquille ordi activer coquille-accueil '$1'" 50 || ko "login: « $1 » not found in the welcome screen"; }
# 🛑 Clean-up BOUNDED command by command (30/11: 1st real session opened, clean-up frozen, route cut at 75 s without
# saying where): each step has 10 s (timeout(1)) and the one that exceeds is NAMED in red.
_borne() { timeout 10 "$@" >/dev/null 2>&1; [ $? -ne 124 ] || ko "login: clean-up frozen on « $* » (10 s)"; }
# Order of a real logout: the user's session first, greetd next. ⚠️ NOT enough (MEASURED on
# 30/11: session closed first, `systemctl stop essai-greetd` still frozen > 10 s; cause NOT measured, product stake:
# same blocking = PC shutdown delayed). Stop requested WITHOUT waiting, then awaited 10 s; beyond, the red NAMES what
# remains in the unit (state + processes of the group): that is the missing measure.
menage() { _borne sudo -n loginctl terminate-user essai-accueil
  attendre "! pgrep -u essai-accueil" 50 || echo "login: processes of essai-accueil still alive"
  sudo -n systemctl --no-block stop essai-greetd 2>/dev/null
  attendre '! systemctl -q is-active essai-greetd' 100 || ko "login: greetd does not stop in 10 s ($({ systemctl show -p SubState --value essai-greetd; } 2>&1 | extrait '' 3); left: $({ systemctl status essai-greetd --no-pager -n0 2>/dev/null | sed -n '/CGroup/,$p' | tr -s ' \n' ' ' | cut -c1-300; } 2>&1 | extrait '' 3))"
  _borne sudo -n chvt 1
  # 🛑 The return to tty1 is CHECKED (03/12: left on tty2, tty1 session never active, Hyprland in a crash loop).
  attendre '[ "$(cat /sys/class/tty/tty0/active)" = tty1 ]' 50 || ko "login: active terminal $(extrait_fichier /sys/class/tty/tty0/active '' 1) after chvt 1 (expected tty1)"
  _borne sudo -n systemctl reset-failed essai-greetd; _borne sudo -n userdel -r essai-accueil; }
menage
[ -n "$g" ] && [ -f /etc/coquille/greetd.toml ] || ko "login: greetd or its configuration missing (package, packaging)"
sudo -n useradd -m essai-accueil && echo 'essai-accueil:essai-coquille-1' | sudo -n chpasswd
t0=$(date +%s)
# 🛑 No welcome screen BEFORE ours: a 2nd welcome screen of the greeter account (same session bus, same AT-SPI name) received
# the clicks in our place (hypothesis of the red of 30/11: « Compte suivant » activated 4 times, account left at « arch »).
_deja=$(pgrep -u greeter -x coquille | while read -r p; do echo "$p:$(ps -o unit= -p "$p" 2>/dev/null)"; done | tr '\n' ' ')
[ -z "$_deja" ] || ko "login: greeter account's welcome screen ALREADY started before the route (pid:unit $_deja)"
sudo -n systemd-run -q --unit essai-greetd /usr/bin/greetd --vt 2 --config /etc/coquille/greetd.toml
attendre 'pgrep -u greeter -x coquille' 150 && vert "login: welcome screen shown by greetd (greeter account)" || ko "login: welcome screen missing"
# Account chosen BY ITS NAME: « Compte suivant » until reading « Compte : essai-accueil » (never an assumed number of clicks:
# an account left by another route shifted the list, 01/12).
# 🛑 After each click, wait until the account shown CHANGES (the welcome screen redraws after the click): read right away,
# it gave the old one and the loop toggled forever between two accounts (red of 01/12, measured: 0.3 s later the
# right account is shown).
L="sudo -n -u greeter env DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$g/bus coquille ordi liste coquille-accueil 2>/dev/null | grep 'Compte :'"
_vu() { sh -c "$L" | grep -q "« Compte : essai-accueil »"; }
# Sequence of accounts SEEN kept for the message: red of 30/11 (6 clicks without change in the bench) NOT reproduced by
# hand the same day (arch ⇒ essai-accueil in 0.5 s); the next red will say what was shown.
_suite=""
for _i in 1 2 3 4 5 6; do _vu && break; _av=$(sh -c "$L"); _suite="$_suite [${_av#*« }"; acc_clic "Compte suivant"; attendre "[ \"\$($L)\" != \"$_av\" ]" 30; _ap=$(sh -c "$L"); _suite="$_suite ⇒ ${_ap#*« } at $(date +%T.%N | cut -c1-12)"; done
_vu && vert "login: essai-accueil account chosen by its name" || ko "login: essai-accueil account never shown (seen:$_suite; human accounts: $({ awk -F: '$3 >= 1000 && $3 < 60000 {print $1}' /etc/passwd | tr '\n' ' '; } 2>&1 | extrait '' 3); active VT: $({ sudo -n fgconsole 2>&1; } 2>&1 | extrait '' 3); full list: $({ sh -c "${L% | grep*}" | tr '\n' ' '; } 2>&1 | extrait '' 3); welcome screen journal outside AT-SPI: $({ sudo -n journalctl -t coquille-accueil --since @$t0 -o short-precise --no-pager | tail -16 | cut -c8-200 | tr '\n' ' '; } 2>&1 | extrait '' 3))"
acc_clic "Mot de passe"; acc wtype "faux-mot"
acc_clic "Se connecter"
attendre "sudo -n journalctl --since @$t0 --no-pager -g 'authentication failure' | grep -q 'user=essai-accueil'" 50 \
  && vert "login: wrong password refused by the system" || ko "login: refusal missing from the journal"
# 🛑 After a refusal, PAM holds the answer ~2 s (pam_unix's failure delay, measured on 01/12: « Vérification… » at 1 s,
# « Se connecter » at 2 s): we wait for the button to come back, never a guessed delay, before typing the right password.
attendre "sudo -n -u greeter env DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$g/bus coquille ordi liste coquille-accueil 2>/dev/null | grep -q '« Se connecter »'" 50 || ko "login: the welcome screen stays on « Vérification… » after a refusal"
acc_clic "Mot de passe"; acc wtype "essai-coquille-1"
acc_clic "Se connecter"
attendre 'loginctl list-sessions --no-legend | grep -qw essai-accueil' 100 && vert "login: session of essai open" || ko "login: session not open"
# 🛑 An OPEN logind session proves nothing: on 11/12 (real PC) it opened, then died in 150 ms (the greeter started
# `uwsm`, absent) and the greeter came back. The user's DESKTOP must run: its compositor, under the user.
attendre 'pgrep -u essai-accueil -x Hyprland' 100 && vert "login: the user's desktop (Hyprland) runs" || ko "login: session opened but its desktop never ran: $(sudo -n journalctl -b -u essai-greetd --no-pager 2>&1 | extrait -iE 'session|error|exec' 5)"
attendre '! pgrep -u greeter -x coquille' 50 && vert "login: welcome screen closed after logging in (nothing stays)" || ko "login: welcome screen left"
menage
exit $rouge
