#!/bin/sh
# A SCRIPT THE INSTALLER LAYS IS ALSO UPDATED BY THE PACKAGE (12/12/2026: grub-signer's fix reached the real disk only by
# a reinstall, installer.sh being its only installer). Every `install … "$ici/X.sh" "$m/usr/local/bin/Y"` of
# outils/installer.sh MUST be shipped by coquille/PKGBUILD as ../outils/X.sh into /usr/lib/coquille/X.sh, AND
# coquille.install MUST turn /usr/local/bin/Y into a link to that copy. Refused: a script laid by the installer only.
# couvre: outils/installer.sh coquille/PKGBUILD coquille/coquille.install
# sabotage: package line removed ; link removed ; new installer-only script
. "$(dirname "$0")/commun.sh"
d=$(mktemp -d)
fautes() {   # fautes <installer.sh> <PKGBUILD> <coquille.install>
  grep -v '^[[:space:]]*#' "$1" | sed -n 's|.*install -m 755 "\$ici/\([^"]*\.sh\)" "\$m/usr/local/bin/\([^"]*\)".*|\1 \2|p' |
  while read -r x y; do
    grep -v '^[[:space:]]*#' "$2" | grep -q "install -Dm755 \.\./outils/$x \"\$pkgdir/usr/lib/coquille/$x\"" \
      || echo "$x: laid by the installer, never updated by the package"
    grep -v '^[[:space:]]*#' "$3" | grep -q "ln -sf /usr/lib/coquille/$x /usr/local/bin/$y" \
      || echo "/usr/local/bin/$y: not linked to the package's copy"
  done
  true
}
I="$racine/outils/installer.sh"; P="$racine/coquille/PKGBUILD"; C="$racine/coquille/coquille.install"
n=$(grep -v '^[[:space:]]*#' "$I" | grep -c 'install -m 755 "\$ici/.*\.sh" "\$m/usr/local/bin/')
f=$(fautes "$I" "$P" "$C")
[ "$n" -ge 2 ] && [ -z "$f" ] && ok "installer scripts ($n) all shipped and linked by the package" \
  || ko "installer-only scripts ($n seen): $(echo "$f" | tr '\n' ';')"
a=""
s() { [ -n "$1" ] || a="$a [$2]"; }
sed '/install -Dm755 ..\/outils\/grub-signer.sh/d' "$P" > "$d/p"; s "$(fautes "$I" "$d/p" "$C")" "package line removed"
sed '/ln -sf \/usr\/lib\/coquille\/revenir.sh/d' "$C" > "$d/c"; s "$(fautes "$I" "$P" "$d/c")" "link removed"
{ cat "$I"; echo 'install -m 755 "$ici/nouveau.sh" "$m/usr/local/bin/nouveau"'; } > "$d/i"; s "$(fautes "$d/i" "$P" "$C")" "new installer-only script"
rm -rf "$d"
[ -z "$a" ] && ok "sabotages seen red" || ko "sabotage not seen:$a"
exit $rouge
