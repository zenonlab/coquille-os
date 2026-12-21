# couvre: coquille/src/settings/boot_health.rs coquille/coquille-sante.service coquille/coquille.service coquille/src/share.rs
# plafond: 20
# --- Health of the real hardware at session start (13/12/2026, doc coquille-sante-demarrage.md). The healthy VM is
# said « healthy », the report is kept and the session marked reached (the greeter's backup session reads it); a
# failed unit and a Hyprland config error are each SEEN sick. Delivered state given back: test unit reset, kept
# settings file restored, Hyprland reloaded, report healthy again.
etat=$HOME/.local/state/coquille/sante; garde=$HOME/.config/coquille/hyprland.lua; copie=/tmp/sante-garde.lua
sante() { J="journalctl --user -u coquille-sante --since @$(date +%s) --no-pager -o cat"; systemctl --user start coquille-sante.service; }
systemctl --user show -p Wants --value coquille.service | grep -qw coquille-sante.service \
  && vert "health: started with the shell (Wants of coquille.service)" || ko "health: coquille.service does not want it ($({ systemctl --user show -p Wants --value coquille.service; } 2>&1 | extrait '' 3))"
rm -f /tmp/coquille-session-reached
sante
grep -qx healthy "$etat" && [ -e /tmp/coquille-session-reached ] \
  && vert "health: healthy VM said healthy, session marked reached" || ko "health: healthy VM not said healthy ($(journal_extrait sante 5))"
systemd-run --user --quiet --unit=sante-essai false
attendre '[ "$(systemctl --user is-failed sante-essai.service)" = failed ]' || ko "health: the test unit never failed ($({ systemctl --user is-failed sante-essai.service; } 2>&1 | extrait '' 3))"
sante
grep -q 'failed units: .*sante-essai.service' "$etat" && vert "health: a failed unit is said sick" || ko "health: failed unit not seen ($(extrait_fichier "$etat" '' 3))"
systemctl --user reset-failed sante-essai.service
cp "$garde" "$copie" 2>/dev/null; avait=$?
printf '\nhl.config({ general = { sante_option_inconnue = 1 } })\n' >> "$garde"; hyprctl reload >/dev/null
sante
grep -q 'Hyprland config errors: .*sante_option_inconnue' "$etat" && vert "health: a Hyprland config error is said sick" || ko "health: config error not seen ($(extrait_fichier "$etat" '' 3))"
if [ "$avait" -eq 0 ]; then cp "$copie" "$garde"; else rm -f "$garde"; fi
rm -f "$copie"; hyprctl reload >/dev/null
sante
grep -qx healthy "$etat" && vert "health: healthy again once given back" || ko "health: not healthy after the give-back ($(extrait_fichier "$etat" '' 3))"
# Hardware report on demand (14/12, doc coquille-rapport-materiel.md): verdict plus kernel ids, never the host's name.
rapport=$HOME/.local/state/coquille/sante-rapport
coquille sante --rapport >/dev/null 2>&1
grep -qx healthy "$rapport" && grep -q '^device graphics: pci [0-9a-f]\{4\}:[0-9a-f]\{4\}$' "$rapport" \
  && vert "health: hardware report names the graphics card by its kernel id" || ko "health: hardware report wrong ($(extrait_fichier "$rapport" '' 5))"
# Host name read from the KERNEL: the VM has no `hostname` program (inetutils), an empty pattern matched every line
# (14/12: false red « carries the host name »). Empty name = said, never judged.
hote=$(cat /proc/sys/kernel/hostname 2>/dev/null)
if [ -z "$hote" ]; then ko "health: host name unreadable in /proc/sys/kernel/hostname"
elif grep -qiF "$hote" "$rapport"; then ko "health: the hardware report carries the host name « $hote »"; else vert "health: the hardware report names no host"; fi
rm -f "$rapport"
