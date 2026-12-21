#!/bin/sh
# SINGLE SOURCE of the files of the coquille package's PACKAGING: the PKGBUILD, its `install=` script, and every file
# that package() installs besides the programme, READ in the PKGBUILD (a new `install` line enters by itself).
# 🛑 Why (30/11/2026): the list was written by hand in banc.sh (PKGBUILD, service, .desktop); the clock's polkit
#   rule, the packages' polkit action and the snapshots script were NOT tracked: changing them never rebuilt
#   the package, the VM kept the old version silently. Guard: tests/statique/29-emballage.sh.
# usage: sh emballage.sh <PKGBUILD>          one name per line, relative to the PKGBUILD's folder, sorted
#        sh emballage.sh --poses <PKGBUILD>  « mode source destination » of each `install -Dm` line of package()
#                                            (programme excluded): what vm_emballage.sh places in the VM, WITHOUT makepkg
#        sh emballage.sh --depends <PKGBUILD> one package name per line: the PKGBUILD's depends=, versions cut
#                                            (16/12/2026: greetd-tuigreet added to depends never reached the bench VM,
#                                            text login fallback dead, profile hyprland-casse red « no text login »)
if [ "${1:-}" = --depends ]; then
  p=${2:?usage: emballage.sh --depends <PKGBUILD>}
  bash -c '. "$1" >/dev/null 2>&1; printf "%s\n" "${depends[@]}"' _ "$p" | sed 's/[<>=].*//' | grep -v '^$'
  exit 0
fi
if [ "${1:-}" = --poses ]; then
  p=${2:?usage: emballage.sh --poses <PKGBUILD>}
  sed -n '/^package()/,/^}/p' "$p" | tr -d "\"'" \
    | awk '$1 == "install" && $2 ~ /^-Dm[0-7]+$/ && $3 !~ /^\$/ { sub(/^-Dm/, "", $2); sub(/^\$pkgdir/, "", $4); print $2, $3, $4 }'
  exit 0
fi
p=${1:?usage: emballage.sh <PKGBUILD>}
{
  echo PKGBUILD
  sed -n 's/^install=//p' "$p"
  sed -n '/^package()/,/^}/p' "$p" | awk '$1 == "install" { for (i = 2; i <= NF; i++) if ($i !~ /^-/) { print $i; break } }' | grep -v '^"\$'
} | tr -d "\"'" | sort -u
