#!/bin/sh
# LOCAL COPY of the coquille's signed pacman repository (02/12/2026). Usage: depot-local.sh <source repository> <local copy>
# The installed system reads the repository LOCALLY (operator, 02/12: « it is private », nothing online); its source is D: (Windows
# disk, mounted READ-ONLY, fstab of outils/installer.sh). pacman reads the COPY, never D: directly:
# 🛑 MEASURED on 02/12 (VM): a missing file:// repository makes EVERY `pacman -Syu` fail (« failed to synchronize all
#    databases »); D: missing (Windows in fast startup, disk unplugged) would then block every update.
# Refreshed at every boot (coquille-depot.service): D: only changes while Windows runs (dual boot).
# Also called by installer.sh (initial copy): ONE single writer of the copy.
# Safety: signatures are checked by pacman (SigLevel = Required, `depot-paquets.sh conf`): an altered source
# is copied but REFUSED at install time. Space: exact mirror of the source (3 packages kept by
# `depot-paquets.sh publier`), old copy replaced, never stacked.
# 🛑 REAL files only (.tar.zst + .sig): repo-add's coquille.db links are remade here (a link made by WSL
#    on NTFS is not a link for the ntfs3 driver).
set -eu
src=${1:?"source repository"}; dst=${2:?"local copy"}
[ -f "$src/coquille.db.tar.zst" ] || { echo "source repository missing ($src): local copy kept"; exit 0; }
# 🛑 NEVER cmp: it comes from diffutils, missing from the base group of the installed system AND from a fresh WSL Arch (measured on
#    02/12 on the fake PC: « cmp: command not found »). sha256sum = coreutils, everywhere.
meme() { [ -f "$1" ] && [ -f "$2" ] && [ "$(sha256sum < "$1")" = "$(sha256sum < "$2")" ]; }
if meme "$src/coquille.db.tar.zst" "$dst/coquille.db.tar.zst" && meme "$src/coquille.db.tar.zst.sig" "$dst/coquille.db.tar.zst.sig"; then
  echo "local copy up to date"; exit 0
fi
# 🛑 THE MOST RECENT WINS: the installed OS publishes INTO this copy too (lieux.sh: DEPOT_PAQUETS = DEPOT_LOCAL on the OS,
#    D: is read-only there). D: only replaces it if it carries a MORE RECENT package (vercmp, pacman's tool);
#    otherwise a publication made under Linux would be overwritten by the old Windows repository at boot (downgrade).
# 🛑 Judged PER PACKAGE NAME (20/12/2026: the repository also ships zenonlab-outils): a newer tools package beside an
#    unchanged coquille IS newer (compared on the coquille alone, the tools would never reach an installed system).
#    D: wins when it carries a newer version of some package AND the copy has no package newer than D:'s (or absent
#    from D:: published on the OS). Both at once = copy kept, both named: never a silent downgrade. Guard 83.
nom_de() { sed 's#.*/##; s#-[^-]*-[^-]*-[^-]*\.pkg\.tar\.zst$##'; }
dernier() { ls "$1"/"$2"-[0-9]*.pkg.tar.zst 2>/dev/null | sed "s#.*/$2-##; s#-x86_64\.pkg\.tar\.zst\$##" | sort -V | tail -1; }
plus=; moins=
for nom in $(ls "$src"/*.pkg.tar.zst "$dst"/*.pkg.tar.zst 2>/dev/null | nom_de | sort -u); do
  a=$(dernier "$src" "$nom"); b=$(dernier "$dst" "$nom")
  if [ -z "$b" ]; then c=1; elif [ -z "$a" ]; then c=-1; else c=$(vercmp "$a" "$b"); fi
  if [ "$c" -gt 0 ]; then plus="$plus $nom"; elif [ "$c" -lt 0 ]; then moins="$moins $nom"; fi
done
if [ -z "$plus" ] || [ -n "$moins" ]; then
  echo "local copy kept: newer on D::${plus:- none}; newer in the copy:${moins:- none}"; exit 0
fi
# Folder of the wheel group (2775): the administrator publishes into it from the OS without sudo (depot-paquets.sh publier).
neuf="$dst.neuf"; rm -rf "$neuf"; mkdir -p "$neuf"; chgrp wheel "$neuf" 2>/dev/null || true; chmod 2775 "$neuf"
for f in "$src"/coquille.db.tar.zst "$src"/coquille.files.tar.zst "$src"/*.pkg.tar.zst; do
  [ -f "$f" ] || continue
  # install -m 0644, never cp: seen from Linux, the files of D: (NTFS) are all executable (755, measured on 02/12
  # on the fake PC); a package has nothing to execute.
  install -m 0644 "$f" "$neuf/"; [ -f "$f.sig" ] && install -m 0644 "$f.sig" "$neuf/"
done
for b in db files; do
  ln -s "coquille.$b.tar.zst" "$neuf/coquille.$b"; ln -s "coquille.$b.tar.zst.sig" "$neuf/coquille.$b.sig"
done
rm -rf "$dst.ancien"; [ -d "$dst" ] && mv "$dst" "$dst.ancien"
mv "$neuf" "$dst"; rm -rf "$dst.ancien"
echo "local copy refreshed: $(ls "$dst"/*.pkg.tar.zst | wc -l) package(s)"
