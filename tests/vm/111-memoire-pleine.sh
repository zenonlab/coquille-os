# couvre: coquille/memoire coquille/coquille.service coquille/coquille.install hyprland.lua
# plafond: 60
# --- MEMORY FULL FOR REAL (30/12/2026): an application takes more than the PC has. It MUST be closed, and the desktop MUST stay
# alive: same Hyprland, same coquille, and a small application opened beside it still there. ---
attendre 'systemctl is-active -q systemd-oomd.service' && vert "memory watcher running" || ko "systemd-oomd not running ($(systemctl status systemd-oomd 2>&1 | extrait '' 4))"
attendre 'swapon --show=NAME --noheadings | grep -q zram0' && vert "spare memory in memory (zram)" || ko "no zram swap ($({ swapon --show; } 2>&1 | extrait '' 3))"
systemctl --user daemon-reload
attendre 'oomctl | grep -q "app[.]slice"' && vert "applications watched" || ko "app.slice not watched ($(oomctl 2>&1 | extrait '' 8))"
c=$(systemctl --user show -p MainPID --value coquille.service); h=$(hyprland_compositeur)
grep -q 'session[.]slice' "/proc/$c/cgroup" && vert "the desktop is out of the watched part" || ko "coquille still with the applications ($(extrait_fichier "/proc/$c/cgroup" '' 2))"
systemd-run --user --scope -q --collect --slice=app.slice --unit=essai-voisin foot > /dev/null 2>&1 &
attendre 'systemctl --user is-active -q essai-voisin.scope' || ko "small application not started"
journal_repere
# Random data: it does not compress, the spare memory fills too.
systemd-run --user --scope -q --collect --slice=app.slice --unit=essai-gourmand sh -c 'head -c 6G /dev/urandom | tail -c 6G > /dev/null' > /dev/null 2>&1 &
attendre 'systemctl --user is-active -q essai-gourmand.scope' || ko "greedy application not started"
attendre '! systemctl --user is-active -q essai-gourmand.scope' 400 && vert "greedy application closed" || ko "greedy application still there ($(free -m 2>&1 | extrait '' 3))"
[ "$(systemctl --user show -p MainPID --value coquille.service)" = "$c" ] && [ "$(hyprland_compositeur)" = "$h" ] \
  && vert "desktop alive: same Hyprland, same coquille" || ko "the desktop was closed too ($({ systemctl --user status coquille.service; } 2>&1 | extrait '' 4))"
systemctl --user is-active -q essai-voisin.scope && vert "the small application beside it is still there" || ko "a small application was closed instead"
sudo -n journalctl -b --since '2 min ago' -o cat 2>/dev/null | grep -qiE 'essai-gourmand.*oomd killed|Killed .*essai-gourmand|Out of memory: Killed' && vert "closed for lack of memory, not by itself" \
  || ko "no memory kill in the journal ($(sudo -n journalctl -b --since '2 min ago' -o cat 2>&1 | extrait -i oom 4))"
arreter foot
systemctl --user reset-failed 2>/dev/null
