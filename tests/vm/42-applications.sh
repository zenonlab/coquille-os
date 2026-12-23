# couvre: coquille/src/settings/software.rs coquille/src/settings/software_piece.rs coquille/src/apps.rs coquille/fr.coquille.paquets.policy mimeapps.list coquille/src/settings/system coquille/src/settings/common.slint
# plafond: 60
# --- Settings > Applications (feature 6), like a user, BY NAME: search « l3afpad » in the official
# repositories, install it (password, snap-pac snapshot), choose it as the default « Text » app (its
# MimeType read by the socle, written in mimeapps.list, seen by gio), then uninstall it. mimeapps.list put back at the end.
sudo -n pacman -Rns --noconfirm l3afpad >/dev/null 2>&1
cp ~/.config/mimeapps.list /tmp/mimeapps.avant
journal_repere
fermer_fenetre coquille-reglages
ouvrir reglages applications
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Images : suivante »"' \
  && vert "applications: page open, default app categories present" || ko "applications: page missing"
cliquer_nom coquille-reglages "Recherche de logiciels"; wtype "l3afpad"; cliquer_nom coquille-reglages "Rechercher"
attendre "$J | grep -q 'result(s) for « l3afpad »: l3afpad'" 30 \
  && vert "applications: « l3afpad » found in the repositories" || ko "applications: wrong search ($(journal_extrait 'result\|pacman -Ss' 1))"
n0=$(instantanes_avant)
# pacman's state at a red: last journal line, lock, and what still runs (flaky of 05/12: unreadable, a pacman still
# downloading and a refused click looked the same).
pacman_vu() {
  # 08/12: the red showed only the SEARCH line, nothing running, no lock: the install never started. The last three
  # lines, the polkit agent's trace and the open windows now tell a refused click from a password never asked.
  printf '%s, lock: %s, running: %s, windows: %s' "$(sh -c "$J" | grep -E 'software|pacman|password|polkit|AT-SPI|nothing under' | tail -3 | tr '\n' '|')" \
    "$(ls /var/lib/pacman/db.lck 2>/dev/null || echo none)" "$(pgrep -a -f '[p]acman -[SR]|[p]kexec' | cut -c1-80 | tr '\n' ';')" \
    "$(hyprctl clients | grep -oi '^[[:space:]]*class: [a-z-]*' | tr '\n' ' ')"
}
# l3afpad and its dependencies from the route reserve, never downloaded during the route (guard 149).
paquet_reserve l3afpad && archive_locale on || ko "applications: l3afpad not served locally ($(ls $_RESERVE 2>&1 | extrait '' 3))"
cliquer_nom coquille-reglages "Installer l3afpad"; mdp_admin "applications (installer)"
attendre "$J | grep -q 'software installed: l3afpad'" 40 && pacman -Q l3afpad >/dev/null 2>&1 \
  && vert "applications: l3afpad installed by the coquille" || ko "applications: not installed ($({ pacman_vu; } 2>&1 | extrait '' 3))"
[ "$(instantanes_avant)" -gt "$n0" ] && snapper --jsonout -c root list | grep -q '"description": "/usr/bin/pacman -S --noconfirm' \
  && vert "applications: snapshot taken BEFORE the installation (snap-pac)" || ko "applications: no snapshot ($n0 ⇒ $({ instantanes_avant; } 2>&1 | extrait '' 3))"
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Désinstaller l3afpad »"' \
  && vert "applications: l3afpad listed among the installed apps" || ko "applications: l3afpad missing from the list"
# The shipped editor (Mousepad) is the default: « suivante » goes round the installed editors, one click at a time.
for _tour in 1 2 3 4; do
  _avant=$(grep '^text/plain=' ~/.config/mimeapps.list); case "$_avant" in text/plain=l3afpad.desktop*) break ;; esac
  cliquer_nom coquille-reglages "Texte : suivante"
  attendre "! grep -qxF '$_avant' ~/.config/mimeapps.list" || ko "applications: « suivante » changes nothing after $_avant"
done
grep -q "^text/plain=l3afpad.desktop;" ~/.config/mimeapps.list && gio mime text/plain 2>/dev/null | grep -q l3afpad.desktop \
  && grep -q "^image/png=org.gnome.Loupe.desktop" ~/.config/mimeapps.list \
  && vert "applications: l3afpad = default Text app (seen by gio), the other defaults intact" || ko "applications: default not written ($(extrait_fichier ~/.config/mimeapps.list text/plain 5))"
cliquer_nom coquille-reglages "Désinstaller l3afpad"; mdp_admin "applications (uninstall)"
attendre "$J | grep -q 'software uninstalled: l3afpad'" 30 && ! pacman -Q l3afpad >/dev/null 2>&1 \
  && vert "applications: l3afpad uninstalled by the coquille" || ko "applications: not uninstalled ($({ pacman_vu; } 2>&1 | extrait '' 3))"
archive_locale off
fermer_ouverte coquille-reglages
cp /tmp/mimeapps.avant ~/.config/mimeapps.list
sudo -n snapper -c root cleanup number >/dev/null 2>&1
exit $rouge
