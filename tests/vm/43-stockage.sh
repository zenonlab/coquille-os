# couvre: coquille/src/settings/space.rs coquille/src/settings/space_piece.rs coquille/src/sizes.rs coquille/src/xdg.rs coquille/src/settings/storage coquille/src/settings/common.slint
# plafond: 45
# --- Settings > Storage (feature 7), like a user, BY NAME: a downloaded package not installed
# (mousepad, `pacman -Sw`), 2 MB thrown in the trash, 300 kB of thumbnails ⇒ sizes read on opening; each
# « Nettoyer » empties its place (package cache behind the password), sizes read again afterwards.
vu() { sh -c "$J" | grep -q "$1"; }
sudo -n pacman -Rns --noconfirm mousepad >/dev/null 2>&1
# From the route reserve (guard 149): « Nettoyer » empties /var/cache/pacman/pkg, never the reserve.
paquet_reserve mousepad && archive_locale on && sudo -n pacman -Sw --noconfirm mousepad >/dev/null 2>&1
archive_locale off
ls /var/cache/pacman/pkg/mousepad-[0-9]* >/dev/null 2>&1 || ko "storage: mousepad not downloaded (preparation)"
head -c 2000000 /dev/zero > ~/a-jeter.bin && gio trash ~/a-jeter.bin || ko "storage: trash not served (preparation)"
mkdir -p ~/.cache/thumbnails/normal && head -c 300000 /dev/zero > ~/.cache/thumbnails/normal/essai.png
journal_repere
fermer_fenetre coquille-reglages
ouvrir reglages stockage
attendre "$J | grep -q 'storage: cache'" 30 || ko "storage: sizes never read ($(journal_extrait stockage 2))"
# « / » alone OR followed by other disks: nothing guarantees a 2nd mount in the VM (red of 01/12 without the disk of 44).
vu "storage: disks: /\( \|$\)" && vert "storage: system disk read" || ko "storage: disks ($(journal_extrait 'disks' 1))"
set -- $(sh -c "$J" | grep 'storage: cache' | tail -1 | sed 's/.*cache \([0-9]*\) trash \([0-9]*\) thumbnails \([0-9]*\).*/\1 \2 \3/')
[ "${1:-0}" -gt 0 ] && [ "${2:-0}" -ge 2000000 ] && [ "${3:-0}" -ge 300000 ] \
  && vert "storage: cache $1, trash $2, thumbnails $3 bytes measured" || ko "storage: wrong sizes ($*)"
cliquer_nom coquille-reglages "Nettoyer : Miniatures"
attendre "$J | grep -q 'cleaned: Thumbnails'" && [ ! -e ~/.cache/thumbnails ] \
  && vert "storage: thumbnails erased" || ko "storage: thumbnails left ($(journal_extrait 'cleaned' 1))"
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Nettoyer : Corbeille »"'
cliquer_nom coquille-reglages "Nettoyer : Corbeille"
attendre "$J | grep -q 'cleaned: Trash'" && [ -z "$(ls -A ~/.local/share/Trash/files 2>/dev/null)" ] \
  && vert "storage: trash emptied" || ko "storage: trash not emptied ($(ls ~/.local/share/Trash/files 2>&1 | extrait '' 2))"
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Nettoyer : Cache des paquets »"'
cliquer_nom coquille-reglages "Nettoyer : Cache des paquets"
mdp_admin "stockage"
attendre "$J | grep -q 'cleaned: Package cache'" 30 && ! ls /var/cache/pacman/pkg/mousepad-[0-9]* >/dev/null 2>&1 \
  && vert "storage: package cache cleaned (downloaded mousepad removed)" || ko "storage: cache not cleaned ($(journal_extrait 'Cache' 1))"
attendre "$J | grep -q 'trash 0 thumbnails 0'" \
  && vert "storage: sizes read again after cleaning" || ko "storage: sizes not read again ($(journal_extrait 'storage: cache' 1))"
fermer_ouverte coquille-reglages
exit $rouge
