#!/bin/sh
# THE REPOSITORY ONLINE (24/12/2026, doc coquille-depot-en-ligne.md): files on GitHub, no server. What would hurt a user:
# a block that trusts without a signature or that nothing backs up when GitHub is out of reach; a release published
# before every file arrived whole; an upload failure that leaves a draft or publishes it; an eviction that erases a
# release it did not make; a package without the notices of the libraries it is built with.
# PLAYED with a fake GitHub (function `appel`) and a fake cargo; the real one is asked by `depot-en-ligne.sh verifier`.
# couvre: outils/depot-en-ligne.sh outils/depot-paquets.sh outils/licences-tierces.sh coquille/PKGBUILD coquille/outils/lieux.sh README.md
# sabotage: signature not required ; online address alone ; copy asked first ; published before the files ; damaged file published ; foreign release erased ; library without its notice accepted ; notices not shipped ; late address accused ; address never right accepted
. "$(dirname "$0")/commun.sh"
d=$(mktemp -d); a=""; mkdir -p "$d/envoi" "$d/bin" "$d/r/outils" "$d/r/coquille/outils" "$d/cargo/registry/src/x/libre-1.0.0" "$d/cargo/registry/src/x/nue-2.0.0"
E=$racine/outils/depot-en-ligne.sh; D=$racine/outils/depot-paquets.sh; L=$racine/outils/licences-tierces.sh; P=$racine/coquille/PKGBUILD
cp "$racine/coquille/outils/lieux.sh" "$d/r/coquille/outils/"
bloc() {   # bloc <depot-paquets.sh>: the block an installed PC receives
  cp "$1" "$d/r/outils/depot-paquets.sh"
  attendu=$(. "$racine/coquille/outils/lieux.sh"; printf '[coquille]\nSigLevel = Required\nServer = %s\nServer = file://%s' "$DEPOT_EN_LIGNE" "$DEPOT_LOCAL")
  [ "$(sh "$d/r/outils/depot-paquets.sh" conf en-ligne | grep .)" = "$attendu" ] || echo "block of an installed PC wrong (signature required, online, then the local copy)"
}
# The fake GitHub: writes each gesture, answers like the real one; `x.pkg` arrives damaged when CASSE is set.
cat > "$d/faux.sh" <<'FAUX'
API=api ENVOI=envoi GARDE=3
refus() { echo "REFUSED: $*"; exit 2; }
appel() {
  g=GET; u=; f=; while [ $# -gt 0 ]; do case $1 in -X) g=$2; shift ;; -d|-H) shift ;; --data-binary) f=${2#@}; shift ;; *) u=$1 ;; esac; shift; done
  echo "$g $u" >> "$J"
  case "$g $u" in
    "POST api/releases") echo '{"id":7}' ;;
    POST*) s=$(sha256sum < "$f" | cut -c1-64); [ -n "${CASSE:-}" ] && [ "${u##*=}" = x.pkg ] && s=damaged; echo "{\"digest\":\"sha256:$s\"}" ;;
    "GET api/releases?per_page=100") echo '[{"id":1,"tag_name":"packages-1","draft":false},{"id":2,"tag_name":"packages-2","draft":false},{"id":3,"tag_name":"packages-3","draft":false},{"id":4,"tag_name":"packages-4","draft":false},{"id":9,"tag_name":"key-1","draft":false}]' ;;
  esac
}
FAUX
echo base > "$d/envoi/coquille.db"; echo paquet > "$d/envoi/x.pkg"
jouer() { { cat "$d/faux.sh"; for f in envoyer evincer; do awk "/^$f\\(\\) /,/^}/" "$1"; done; echo "$2"; } > "$d/j.sh"; : > "$d/journal"; J=$d/journal sh -eu "$d/j.sh" > /dev/null 2>&1; }
publication() {   # publication <depot-en-ligne.sh>
  jouer "$1" "envoyer $d/envoi" || echo "a good publication is refused"
  [ "$(tr '\n' ',' < "$d/journal")" = "POST api/releases,POST envoi/releases/7/assets?name=coquille.db,POST envoi/releases/7/assets?name=x.pkg,PATCH api/releases/7," ] || echo "files not all sent before the publication"
  CASSE=1 jouer "$1" "CASSE=1; envoyer $d/envoi" && echo "a damaged file is accepted"
  grep -q '^PATCH' "$d/journal" && echo "a damaged file is published"
  grep -q '^DELETE api/releases/7$' "$d/journal" || echo "a failed publication leaves its draft"
  jouer "$1" evincer
  [ "$(grep '^DELETE' "$d/journal" | tr '\n' ',')" = "DELETE api/releases/1,DELETE api/git/refs/tags/packages-1," ] || echo "eviction erases something else than the oldest packages"
}
# The address « latest » moves late: right after 100 s it is waited for, never right it is refused. No real second passes.
bascule() {   # bascule <depot-en-ligne.sh>
  for tour in 20 9999; do
    { echo 'refus() { exit 2; }; sleep() { :; }; curl() { echo x >> "$J"; [ "$(wc -l < "$J")" -gt "$TOUR" ] && echo new || echo old; }'
      echo 'DEPOT_EN_LIGNE=x'; grep '^BASCULE_ESSAIS=' "$1"; awk '/^basculee\(\) /,/^}/' "$1"; echo 'basculee; echo moved-3f8'; } > "$d/b.sh"
    echo new > "$d/coquille.db.tar.zst"; : > "$d/journal"
    dit=$(J=$d/journal TOUR=$tour DEPOT_PAQUETS=$d timeout 5 sh -eu "$d/b.sh" 2>/dev/null)
    case $tour in 20) has "$dit" moved-3f8 || echo "an address late by 100 s is accused" ;;
      *) ! has "$dit" moved-3f8 || echo "an address that never becomes right is accepted" ;; esac
  done
}
# The fake cargo: one library with its notice, one without a file (named), and when MANQUE is set one never downloaded.
cat > "$d/bin/cargo" <<'FAUX'
#!/bin/sh
echo 'coquille v0.1.0 (/x/coquille)|LicenseRef|'; echo; echo 'libre v1.0.0|MIT|https://libre'; echo 'nue v2.0.0 (proc-macro)|Zlib|https://nue (*)'
[ -z "${MANQUE:-}" ] || echo 'absente v3.0.0|MIT|https://absente'
FAUX
chmod +x "$d/bin/cargo"; echo 'Copyright of libre' > "$d/cargo/registry/src/x/libre-1.0.0/LICENSE-MIT"
notices() {   # notices <licences-tierces.sh> <PKGBUILD>
  CARGO_HOME=$d/cargo PATH="$d/bin:$PATH" sh "$1" "$d/THIRD" > /dev/null 2>&1 || echo "notices refused on a complete tree"
  n=$(cat "$d/THIRD" 2>/dev/null)
  has "$n" 'Copyright of libre' && has "$n" 'nue 2.0.0 (Zlib) https://nue' || echo "a library's notice is missing"
  MANQUE=1 CARGO_HOME=$d/cargo PATH="$d/bin:$PATH" sh "$1" "$d/THIRD" > /dev/null 2>&1 && echo "a library without its sources is accepted"
  awk '/^package\(\) /,/^}/' "$2" | grep -v '^[[:space:]]*#' | grep -qF 'licences-tierces.sh "$pkgdir/usr/share/licenses/' || echo "the package does not ship the notices"
}
v=$(bloc "$D"; publication "$E"; bascule "$E"; notices "$L" "$P")
grep -qF 'MadeWithSlint-logo' "$racine/README.md" || v="$v README.md: Slint's badge missing (its royalty-free licence asks for it)"
t=$d/t
sed 's/SigLevel = Required/SigLevel = Never/' "$D" > "$t"; [ -n "$(bloc "$t")" ] || a="$a [signature]"
sed 's/%bServer = file:\/\/%s/%b# %s/' "$D" > "$t"; [ -n "$(bloc "$t")" ] || a="$a [online alone]"
sed 's/%bServer = file:\/\/%s\\n. "$s" "${2:-$DEPOT_LOCAL}"/Server = file:\/\/%s\\n%b'"'"' "${2:-$DEPOT_LOCAL}" "$s"/' "$D" > "$t"; [ -n "$(bloc "$t")" ] || a="$a [copy first]"
sed 's/draft:true/draft:false/; s/^  for f in "$1"/  appel -X PATCH "$API\/releases\/$id" -d x > \/dev\/null\n&/' "$E" > "$t"; [ -n "$(publication "$t")" ] || a="$a [published before]"
sed 's/\[ "$d" = "sha256:/true || [ "$d" = "sha256:/' "$E" > "$t"; [ -n "$(publication "$t")" ] || a="$a [damaged]"
sed 's/startswith("packages-")/startswith("")/' "$E" > "$t"; [ -n "$(publication "$t")" ] || a="$a [foreign release]"
sed 's/^  \[ -n "$d" \] || .*/  [ -n "$d" ] || continue/' "$L" > "$t"; [ -n "$(notices "$t" "$P")" ] || a="$a [notice missing]"
sed '/licences-tierces/d' "$P" > "$t"; [ -n "$(notices "$L" "$t")" ] || a="$a [not shipped]"
sed 's/^BASCULE_ESSAIS=.*/BASCULE_ESSAIS=12/' "$E" > "$t"; [ -n "$(bascule "$t")" ] || a="$a [late address]"
sed 's/|| refus "the online database.*/|| return 0/' "$E" > "$t"; [ -n "$(bascule "$t")" ] || a="$a [never right]"
rm -rf "$d"
[ -z "$v" ] && ok "repository online: signed, whole or not published, backed by the local copy, notices shipped" || ko "repository online: $v"
[ -z "$a" ] && ok "repository online: guard seen red on its ten sabotages" || ko "repository online: guard BLIND:$a"
exit $rouge
