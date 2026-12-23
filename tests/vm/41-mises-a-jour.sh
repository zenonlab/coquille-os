# couvre: coquille/src/settings/updates.rs coquille/src/settings/updates/health.rs coquille/src/settings/updates_piece.rs coquille/src/output.rs coquille/instantanes.sh coquille/fr.coquille.paquets.policy coquille/coquille.install coquille/coquille.service vm_theme.sh coquille/src/settings/system coquille/src/settings/common.slint
# plafond: 45
# --- Settings > Updates (feature 5), like a user, BY NAME. VM repositories frozen on the official
# archive (vm_theme.sh); ONE known update made up: ffmpegthumbnailer (leaf, no process)
# downgraded from 2.3.1-1 to 2.3.0-2. 🛑 NEVER pacman-contrib: its 1.13.0-2 has a checkupdates that fails under pacman's
# sandbox (Landlock, measured on 30/11): the route would break the tool it tests.
# Annuler ⇒ nothing installed, no snapshot; « arch » ⇒ installed, pair of before/after snapshots taken by
# snap-pac, list back to zero.
ANCIEN=https://archive.archlinux.org/packages/f/ffmpegthumbnailer/ffmpegthumbnailer-2.3.0-2-x86_64.pkg.tar.zst
version() { pacman -Q ffmpegthumbnailer | cut -d' ' -f2; }
# Both versions from the route reserve (paquet_reserve): no download once the VM disk has them (guard 149).
paquet_reserve ffmpegthumbnailer "$ANCIEN" || ko "updates: ffmpegthumbnailer not put in the route reserve"
sudo -n pacman -U --noconfirm "$_RESERVE/${ANCIEN##*/}" >/dev/null 2>&1
[ "$(version)" = 2.3.0-2 ] || ko "updates: downgrade of ffmpegthumbnailer impossible ($({ version; } 2>&1 | extrait '' 3))"
# NO network for the databases: checkupdates and pacman -Syu sync core/extra from a local frozen copy (guard 149).
archive_locale on || ko "updates: local copy of the frozen databases not set (archive_locale)"
journal_repere
fermer_fenetre coquille-reglages
ouvrir reglages mises-a-jour
attendre "$J | grep -q 'update(s): ffmpegthumbnailer'" 20 \
  && vert "updates: the known update is found (ffmpegthumbnailer alone)" \
  || ko "updates: wrong list ($(journal_extrait 'update(s)\|checkupdates' 1))"
sh -c "$J" | grep -q "update(s): ffmpegthumbnailer$" || ko "updates: other packages than ffmpegthumbnailer ($(journal_extrait 'update(s)' 1))"
n0=$(instantanes_avant)
# 1) Annuler at the password window: nothing installed, no snapshot.
cliquer_nom coquille-reglages "Tout mettre à jour"
attendre 'coquille ordi liste coquille-motdepasse 2>/dev/null | grep -q "« Annuler »"' || ko "updates: no password request"
cliquer_nom coquille-motdepasse "Annuler"
attendre "$J | grep -q 'update (code Some(126))'" \
  && [ "$(version)" = 2.3.0-2 ] && [ "$(instantanes_avant)" = "$n0" ] \
  && vert "updates: Annuler ⇒ nothing installed, no snapshot" || ko "updates: cancellation badly held ($({ version; } 2>&1 | extrait '' 3), snapshots $n0 ⇒ $({ instantanes_avant; } 2>&1 | extrait '' 3))"
# 2) Password: installed, before/after pair, empty list.
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Tout mettre à jour »"'
cliquer_nom coquille-reglages "Tout mettre à jour"
mdp_admin "updates (2nd request)"
attendre "$J | grep -q 'update installed'" 25 \
  && [ "$(version)" = 2.3.1-1 ] && vert "updates: installed by the coquille (ffmpegthumbnailer $(version))" \
  || ko "updates: not installed ($({ version; } 2>&1 | extrait '' 3); $(journal_extrait 'update' 1))"
[ "$(instantanes_avant)" -gt "$n0" ] && snapper --jsonout -c root list | grep -q '"description": "/usr/bin/pacman -Syu --noconfirm"' \
  && vert "updates: snapshot taken BEFORE the update (snap-pac)" || ko "updates: no snapshot before ($n0 ⇒ $({ instantanes_avant; } 2>&1 | extrait '' 3))"
attendre "$J | grep -q '0 update(s)'" \
  && vert "updates: list read again, system up to date" || ko "updates: list not read again after the installation"
fermer_ouverte coquille-reglages
# Space: the route's snapshots are bounded at once (the config keeps 10, daily clean-up otherwise).
sudo -n snapper -c root cleanup number >/dev/null 2>&1
archive_locale off
! grep -q archive-locale /etc/pacman.d/mirrorlist || ko "updates: local archive left in the mirrorlist"
exit $rouge
