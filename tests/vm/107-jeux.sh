# couvre: coquille/jeux.sh coquille/fr.coquille.jeux.policy coquille/coquille-jeu.target coquille/src/settings/games.rs coquille/src/settings/games_piece.rs coquille/src/settings/software_piece.rs coquille/src/settings/display coquille/src/settings/common.slint coquille/src/bus/gpu.rs coquille/src/gamemode
# plafond: 60
# --- Settings > Games, like a user, BY NAME: « Install Steam » (password, snapshot, multilib opened, drivers named), then
# « Open Steam » on the strongest card, a game window starts coquille-jeu.target, its end stops it; the card is changed.
# 🛑 Steam itself is NOT here (400 MB, an account): a fake multilib repository serves a `steam` whose program writes its
# environment and opens a window with the class Proton gives to games. The real packages are checked apart (doc
# coquille-jeux.md). Its packages are not signed: pacman's signature check is off DURING this route only, on the VM.
# DELIVERED state given back: packages, pacman.conf, gpu.conf, sync database, cache.
d=/var/tmp/essai-jeux; conf=$HOME/.config/coquille/gpu.conf; vu=/tmp/essai-jeux-env
sudo -n rm -rf "$d"; mkdir -p "$d"; rm -f "$vu" /tmp/essai-jeux-gpu
[ -f "$conf" ] && cp "$conf" /tmp/essai-jeux-gpu; rm -f "$conf"
sudo -n cp /etc/pacman.conf "$d/pacman.conf"
avant_jeux=$(pacman -Qq | grep -x 'vulkan-swrast\|ntsync-autoload')
pilotes="mesa vulkan-swrast $(pacman -Qq | grep '^vulkan-' | grep -v 'loader\|headers\|tools\|layers\|swrast' | tr '\n' ' ')"
faux() {   # faux <name>: a package built by hand (pacman reads .PKGINFO), its files already under $d/<name>
  mkdir -p "$d/$1/usr/share/essai-jeux"; echo "$1" > "$d/$1/usr/share/essai-jeux/$1"
  printf 'pkgname = %s\npkgbase = %s\npkgver = 1-1\npkgdesc = route 107 test package\narch = any\nsize = 4\n' "$1" "$1" > "$d/$1/.PKGINFO"
  (cd "$d/$1" && bsdtar --zstd -cf "$d/$1-1-1-any.pkg.tar.zst" .PKGINFO usr)
}
mkdir -p "$d/steam/usr/bin" "$d/steam/usr/share/applications"
printf '#!/bin/sh\nenv > %s\nexec foot --app-id steam_app_424242\n' "$vu" > "$d/steam/usr/bin/steam"; chmod 755 "$d/steam/usr/bin/steam"
printf '[Desktop Entry]\nType=Application\nName=Steam\nExec=/usr/bin/steam %%U\n' > "$d/steam/usr/share/applications/steam.desktop"
faux steam || ko "games: test package steam not built"
for _pilote in $pilotes; do faux "lib32-$_pilote" || ko "games: test package lib32-$_pilote not built"; done
sudo -n rm -f /var/cache/pacman/pkg/steam-1-1-any* /var/cache/pacman/pkg/lib32-*-1-1-any*
paquet_reserve vulkan-swrast ntsync-autoload && archive_locale on || ko "games: route reserve not served"
sudo -n mkdir -p /tmp/archive-locale/multilib && sudo -n cp "$d"/*.pkg.tar.zst /tmp/archive-locale/multilib/ \
  && sudo -n repo-add -q /tmp/archive-locale/multilib/multilib.db.tar.gz /tmp/archive-locale/multilib/*.pkg.tar.zst >/dev/null 2>&1 \
  || ko "games: test multilib repository not made"
sudo -n sed -i 's/^SigLevel.*Required DatabaseOptional.*/SigLevel = Never/' /etc/pacman.conf
n0=$(instantanes_avant)
journal_repere
fermer_fenetre coquille-reglages
ouvrir reglages jeux
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Installer Steam »"' \
  && vert "games: page open, Steam not installed" || ko "games: page missing ($({ coquille ordi liste coquille-reglages; } 2>&1 | extrait '' 6))"
cliquer_nom coquille-reglages "Installer Steam"; mdp_admin "games (install)"
attendre "$J | grep -q 'games: installation ended (code Some(0))'" 40 \
  && vert "games: installation ended without a fault" || ko "games: installation ($(journal_extrait 'jeux\|games\|error\|erreur' 6))"
_manque=$(for _p2 in steam lib32-mesa lib32-vulkan-swrast vulkan-swrast ntsync-autoload; do pacman -Qq "$_p2" >/dev/null 2>&1 || echo "$_p2"; done)
[ -z "$_manque" ] && [ "$(pacman-conf --repo multilib Server | wc -l)" -gt 0 ] \
  && vert "games: multilib open, Steam, 32-bit drivers and ntsync installed" || ko "games: missing after installation ($({ echo "$_manque"; } 2>&1 | extrait '' 5))"
[ "$(instantanes_avant)" -gt "$n0" ] && vert "games: snapshot taken before" || ko "games: no snapshot ($n0 before)"
# Strongest card: the VM's two cards are equal, the one the firmware did not start on wins.
forte=$(for c in /sys/class/drm/card[0-9]; do [ "$(cat "$c/device/boot_vga" 2>/dev/null)" = 1 ] || basename "$(readlink -f "$c/device")"; done | sort -u | sed -n 1p)
grep -qx "steam.desktop = $forte" "$conf" \
  && vert "games: card proposed first = the one that does not carry the first screen ($forte)" || ko "games: card ($(extrait_fichier "$conf" '' 4), expected $forte)"
cliquer_nom coquille-reglages "Ouvrir Steam"
pci=pci-$(echo "$forte" | tr ':.' '__')
attendre "grep -qx 'DRI_PRIME=$pci' $vu 2>/dev/null" && vert "games: Steam opened on that card ($pci)" || ko "games: Steam without its card ($(extrait_fichier "$vu" 'DRI_PRIME\|LIBGL' 3))"
attendre 'systemctl --user is-active -q coquille-jeu.target' \
  && vert "games: a game window starts coquille-jeu.target" || ko "games: target not started ($(journal_extrait 'game mode' 3))"
arreter foot
attendre '! systemctl --user is-active -q coquille-jeu.target' \
  && vert "games: the last game closed stops it" || ko "games: target still active ($(journal_extrait 'game mode' 3))"
cliquer_nom coquille-reglages "Carte suivante pour Jeux"
attendre "! grep -qx 'steam.desktop = $forte' '$conf' && grep -q '^steam.desktop = ' '$conf'" \
  && vert "games: another card chosen, written at once" || ko "games: card not changed ($(extrait_fichier "$conf" '' 4))"
fermer_ouverte coquille-reglages
_retire=$(for _p2 in steam vulkan-swrast ntsync-autoload $(for _pilote in $pilotes; do echo "lib32-$_pilote"; done); do
  case " $(echo $avant_jeux) " in *" $_p2 "*) ;; *) pacman -Qq "$_p2" 2>/dev/null ;; esac; done)
# shellcheck disable=SC2086 # one word per package
[ -z "$_retire" ] || sudo -n pacman -Rns --noconfirm $_retire >/dev/null 2>&1
sudo -n cp "$d/pacman.conf" /etc/pacman.conf; sudo -n rm -f /var/lib/pacman/sync/multilib.db* /var/cache/pacman/pkg/steam-1-1-any* /var/cache/pacman/pkg/lib32-*-1-1-any*
archive_locale off
sudo -n modprobe -rq ntsync
sudo -n rm -rf "$d"; rm -f "$vu" "$conf"; [ -f /tmp/essai-jeux-gpu ] && mv /tmp/essai-jeux-gpu "$conf"
sudo -n snapper -c root cleanup number >/dev/null 2>&1
! pacman -Qq steam >/dev/null 2>&1 && ! pacman-conf --repo-list | grep -qx multilib && ! grep -q archive-locale /etc/pacman.d/mirrorlist \
  && vert "games: delivered state given back" || ko "games: test packages or repository left behind"
exit $rouge
