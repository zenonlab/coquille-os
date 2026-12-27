# couvre: coquille/depot-local.sh coquille/coquille-depot.service outils/depot-paquets.sh coquille/outils/lieux.sh vm_theme.sh vm_copier_theme.sh
# plafond: 20
# --- Signed repository of the coquille served LOCALLY (Théo, 02/12: « it is private », nothing online), by the SAME path as
# the installed system (vm_theme.sh like outils/installer.sh): copy of D: mounted READ-ONLY, local copy
# refreshed by coquille-depot.service, pacman on the copy with SigLevel = Required. Proven: the service keeps the
# copy up to date, pacman receives and installs the repository's LATEST package, D: refuses writing, an ALTERED package is
# refused, D: MISSING blocks neither the copy nor `pacman -Sy`. Nothing is left: trial folders erased.
. /tmp/theme/lieux.sh
d="$MONTAGE_PAQUETS/$DEPOT_NOM"; e=/tmp/essai-depot
sudo -n rm -rf $e; mkdir -p $e/db $e/cache
sudo -n systemctl daemon-reload
sudo -n systemctl start coquille-depot.service \
  && cmp -s "$d/coquille.db.tar.zst" "$DEPOT_LOCAL/coquille.db.tar.zst" \
  && vert "local repository: local copy kept up to date by coquille-depot.service" \
  || ko "local repository: local copy different from D: ($({ journalctl -u coquille-depot.service -n 8 -o cat 2>/dev/null; } 2>&1 | extrait '^local copy\|^source repository' 3))"
dernier=$(ls "$d"/coquille-*.pkg.tar.zst | sort -V | tail -1 | sed 's#.*/coquille-##; s#-x86_64.pkg.tar.zst##')
[ "$(pacman -Q coquille | cut -d' ' -f2)" = "$dernier" ] \
  && vert "local repository: pacman installed the repository's latest package ($dernier), signature required" \
  || ko "local repository: installed $({ pacman -Q coquille; } 2>&1 | extrait '' 3), latest of the repository $dernier"
grep -q "^Server = file://$DEPOT_LOCAL\$" /etc/pacman.conf && ! grep -q "^Server = file://$d" /etc/pacman.conf \
  && vert "local repository: pacman reads the local copy, never D: directly" || ko "local repository: pacman.conf does not read the local copy"
sudo -n touch "$d/essai" 2>/dev/null && { sudo -n rm -f "$d/essai"; ko "local repository: D: accepts writing"; } \
  || vert "local repository: D: mounted read-only"
# Package ALTERED by one byte on « D: »: copied by the same script, REFUSED by pacman (SigLevel = Required).
cp -r "$d" $e/d; p=$(ls $e/d/coquille-*.pkg.tar.zst | sort -V | tail -1)
# The byte is INVERTED and the change PROVEN: a fixed « X » changes nothing where the byte already is one, and a
# read-only copy swallows the write (GitHub run 51197720096: « accepted », nothing said whether it had been altered).
o=$(od -An -tu1 -j5000 -N1 "$p" | tr -d ' '); chmod u+w "$p"
printf "\\$(printf '%03o' $((255 - o)))" | dd of="$p" bs=1 seek=5000 conv=notrunc 2>/dev/null
cmp -s "$p" "$d/${p##*/}" && ko "local repository: the trial package was NOT altered (byte $o, $({ ls -l "$p"; } 2>&1 | extrait '' 1))"
sh /tmp/theme/depot-local.sh $e/d $e/copie >/dev/null
{ sed '/^\[core\]/,$d' /etc/pacman.conf; sed "s#^Server = .*#Server = file://$e/copie#" /tmp/theme/depot.conf; } > $e/pacman.conf
sudo -n pacman --config $e/pacman.conf --dbpath $e/db -Sy >/dev/null 2>&1
r=$(sudo -n env LC_ALL=C pacman --config $e/pacman.conf --dbpath $e/db --cachedir $e/cache -Swdd --noconfirm coquille 2>&1)
echo "$r" | grep -q "invalid or corrupted package" \
  && vert "local repository: altered package REFUSED by pacman" || ko "local repository: altered package accepted ($({ echo "$r"; } 2>&1 | extrait '' 8); $({ grep -i siglevel $e/pacman.conf; } 2>&1 | extrait '' 3))"
# D: MISSING: copy kept, pacman -Sy without error (a missing file:// would block ALL pacman -Syu, measured 02/12).
avant=$(md5sum "$DEPOT_LOCAL/coquille.db.tar.zst" | cut -c1-32)
m=$(sudo -n sh /usr/lib/coquille/depot-local.sh /mnt/absent "$DEPOT_LOCAL")
[ "$(md5sum "$DEPOT_LOCAL/coquille.db.tar.zst" | cut -c1-32)" = "$avant" ] && echo "$m" | grep -q "local copy kept" \
  && archive_locale on && sudo -n pacman -Sy >/dev/null 2>&1 \
  && vert "local repository: D: missing, copy kept and pacman -Sy without error" || ko "local repository: D: missing ($m)"
archive_locale off
sudo -n rm -rf $e
