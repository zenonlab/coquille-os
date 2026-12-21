# couvre: coquille/src/password coquille/src/accounts.rs coquille/theme/components.slint hyprland.lua
# plafond: 30
# --- System password (motdepasse piece, the coquille's polkit agent). Like a user, BY NAME:
# an administration command started IN the session (pkexec, through Hyprland) opens the window; WRONG password ⇒
# refused and said, the window stays; right password ⇒ the command runs as root, the window disappears; a 2nd
# request CANCELLED ⇒ refused. No hyprpolkitagent (uninstalled): the window comes from the coquille alone.
pgrep -x hyprpolkitagent >/dev/null && ko "password: hyprpolkitagent still running"
journalctl --user -u coquille -b -o cat --no-pager | grep -q "polkit agent registered" \
  && vert "password: the coquille's polkit agent registered" \
  || ko "password: agent not registered ($(journalctl --user -u coquille -b -o cat --no-pager 2>&1 | extrait 'password' 2))"
sudo -n rm -f /tmp/pk-essai
hyprctl dispatch 'hl.dsp.exec_cmd("pkexec touch /tmp/pk-essai")' >/dev/null
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-motdepasse"' && vert "password: window opened by pkexec's request" \
  || ko "password: no window ($(journalctl --user -u coquille --since -10s -o cat 2>&1 | extrait 'password' 2))"
journalctl --user -u coquille --since -10s -o cat | grep -q "request .* for $(id -un)$" \
  && vert "password: the request targets the user (administrator through wheel), never root" \
  || ko "password: request for another account ($(journalctl --user -u coquille --since -10s -o cat 2>&1 | extrait request 1))"
fenetre coquille-motdepasse | grep -q "floating: 1" && vert "password: floating window (rule of hyprland.lua)" || ko "password: window not floating"
attendre 'coquille ordi liste coquille-motdepasse 2>/dev/null | grep -q "« Mot de passe »"' || ko "password: « Mot de passe » field missing"
cliquer_nom coquille-motdepasse "Mot de passe"; wtype "faux-mot"; cliquer_nom coquille-motdepasse "Valider"
attendre "journalctl --user -u coquille --since -10s -o cat | grep -q 'refused by the system'" \
  && vert "password: wrong password refused" || ko "password: wrong password not refused"
hyprctl clients | grep -qi "^[[:space:]]*class: coquille-motdepasse" && vert "password: the window stays for a new trial" || ko "password: window closed after a failure"
[ -e /tmp/pk-essai ] && ko "password: command started despite a wrong password"
attendre 'coquille ordi liste coquille-motdepasse 2>/dev/null | grep -q "« Mot de passe »"'
cliquer_nom coquille-motdepasse "Mot de passe"; wtype "arch"; cliquer_nom coquille-motdepasse "Valider"
attendre '[ -e /tmp/pk-essai ]' && [ "$(stat -c %U /tmp/pk-essai)" = root ] \
  && vert "password: right password, command started as administrator" || ko "password: command not started after the right password"
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-motdepasse"' && vert "password: window destroyed after the answer" || ko "password: window left open"
# Annuler: pkexec receives the refusal (code 126), nothing is started.
sudo -n rm -f /tmp/pk-essai /tmp/pk-code
# ⚠️ Hyprland launches through `sh -c`: `$?` between single quotes, otherwise this 1st shell replaces it with 0 (measured on 29/11).
hyprctl dispatch "hl.dsp.exec_cmd(\"sh -c 'pkexec touch /tmp/pk-essai; echo \$? > /tmp/pk-code'\")" >/dev/null
attendre 'coquille ordi liste coquille-motdepasse 2>/dev/null | grep -q "« Annuler »"' || ko "password: 2nd request without a window"
cliquer_nom coquille-motdepasse "Annuler"
attendre '[ -s /tmp/pk-code ]' && [ "$(cat /tmp/pk-code)" = 126 ] && [ ! -e /tmp/pk-essai ] \
  && vert "password: Annuler refuses the request (pkexec code 126)" || ko "password: cancellation not passed on (code « $(extrait_fichier /tmp/pk-code '' 1) »)"
sudo -n rm -f /tmp/pk-essai /tmp/pk-code
