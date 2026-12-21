#!/bin/sh
# ANONYMOUS PACKAGE (02/12/2026): the coquille package goes to a pacman repository (a-faire: signed repository). Measured on 02/12:
# 425 strings « /home/theo/.cargo/... » engraved in the binary (build paths in the panic messages).
# This check refuses a PKGBUILD whose build() does not remap the two path roots: the cargo registry
# (CARGO_HOME) and the repository (COQUILLE_DEPOT). The proof on a real package: strings of the binary, 0 personal path.
# couvre: coquille/PKGBUILD outils/zenonlab-outils/PKGBUILD
# sabotage: cargo registry remapping removed ; repository remapping removed ; tools source remapping removed ; a bare cargo in the tools build()
. "$(dirname "$0")/commun.sh"
juger() {   # juger <PKGBUILD>: shows each defect
  b=$(awk '/^build\(\) *\{/{d=1} d{print} d&&/^\}/{exit}' "$1" | grep -v '^[[:space:]]*#')
  has "$b" '--remap-path-prefix=${CARGO_HOME:-$HOME/.cargo}=' || echo "build(): cargo registry not remapped (machine paths in the binary)"
  has "$b" '--remap-path-prefix=${COQUILLE_DEPOT:-$startdir}=' || echo "build(): repository not remapped (machine paths in the binary)"
  echo "$b" | grep -qE '^[[:space:]]*export RUSTFLAGS="\$\{RUSTFLAGS:-\} ' || echo "build(): makepkg's RUSTFLAGS overwritten instead of completed"
}
# The TOOLS package (zenonlab-outils, 20/12/2026) builds three published repositories through ONE function `_cargo`:
# it remaps the cargo registry and the source folder it builds; build() calls cargo only through it.
juger_outils() {
  c=$(awk '/^_cargo\(\) *\{/{d=1} d{print} d&&/^\}/{exit}' "$1" | grep -v '^[[:space:]]*#')
  b=$(awk '/^build\(\) *\{/{d=1} d{print} d&&/^\}/{exit}' "$1" | grep -v '^[[:space:]]*#')
  has "$c" '--remap-path-prefix=${CARGO_HOME:-$HOME/.cargo}=' || echo "tools _cargo(): cargo registry not remapped (machine paths in the binary)"
  has "$c" '--remap-path-prefix=$d=' || echo "tools _cargo(): source folder not remapped (machine paths in the binary)"
  has "$c" 'RUSTFLAGS="${RUSTFLAGS:-} ' || echo "tools _cargo(): makepkg's RUSTFLAGS overwritten instead of completed"
  echo "$b" | grep -qE '(^|[^_])cargo ' && echo "tools build(): a cargo outside _cargo (paths not remapped)"
}
p="$racine/coquille/PKGBUILD"; d=$(juger "$p")
po="$racine/outils/zenonlab-outils/PKGBUILD"; d="$d$(juger_outils "$po")"
a=""; t=$(mktemp)
sed 's/ --remap-path-prefix=${CARGO_HOME[^ ]*//' "$p" > "$t"; [ -n "$(juger "$t")" ] || a="$a [registre]"
sed 's/ --remap-path-prefix=${COQUILLE_DEPOT[^ "]*//' "$p" > "$t"; [ -n "$(juger "$t")" ] || a="$a [repository]"
sed 's/ --remap-path-prefix=$d=\/src//' "$po" > "$t"; [ -n "$(juger_outils "$t")" ] || a="$a [tools source]"
sed 's/^  _cargo "$OUTILS_ASSAY" -p assay$/  cargo build -p assay/' "$po" > "$t"; [ -n "$(juger_outils "$t")" ] || a="$a [bare cargo]"
rm -f "$t"
[ -z "$d" ] && ok "package: build paths removed from the binary" || ko "package: $d"
[ -z "$a" ] && ok "anonymous package guard seen red on its four sabotages" || ko "anonymous package guard BLIND:$a"
exit $rouge
