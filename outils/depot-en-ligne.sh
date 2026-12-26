#!/bin/sh
# THE SIGNED REPOSITORY ONLINE (operator, 24/12/2026: « put it online, but it must take nothing on a server »): the files
# of $DEPOT_PAQUETS on a GitHub release of zenonlab/coquille-os. No program of ours serves them: no server, no memory,
# no disk to pay. A PC installed from the key reads $DEPOT_EN_LIGNE (lieux.sh) FIRST, its local copy when the network or
# GitHub does not answer (`depot-paquets.sh conf en-ligne`).
#   sh outils/depot-en-ligne.sh publier    packages made fresh (paquet-frais.sh), sent, then read back as a user's PC
#   sh outils/depot-en-ligne.sh verifier   only the reading: pacman, signatures required, throwaway keyring and database
# 🛑 One release per publication, sent as a DRAFT then published whole: pacman reads `releases/latest/download`, so it
#    sees the old repository or the new one, never a half-sent one. Never replace a file of a published release.
# 🛑 « latest » BELONGS to the packages: any other release of this repository (a key image…) is created with
#    make_latest=false, or every installed PC loses its updates.
# 🛑 Trust comes from OUR signature (SigLevel = Required), never from GitHub. The secret key never comes here.
# Space (declared): $GARDE releases kept, the oldest erased; each carries the packages of the three last versions.
# Token: the secrets file beside the repository key, sent by curl from a file descriptor (never an argument). Guard 218.
set -eu
ici=$(cd "$(dirname "$0")" && pwd); depot=$(cd "$ici/.." && pwd)
. "$depot/coquille/outils/lieux.sh"
GARDE=3
API=https://api.github.com/repos/zenonlab/coquille-os
ENVOI=https://uploads.github.com/repos/zenonlab/coquille-os
refus() { echo "REFUSED: $*"; exit 2; }
appel() { curl -fsSL --max-time 300 -H @/dev/fd/3 -H 'Accept: application/vnd.github+json' "$@" 3<<EOF
Authorization: Bearer $COQUILLE_OS_ZENONLAB_PAT
EOF
}
# rassembler <folder>: the files under the names pacman asks for (repo-add's coquille.db is a link, a release has none).
rassembler() {
  for b in db files; do
    cp "$DEPOT_PAQUETS/coquille.$b.tar.zst" "$1/coquille.$b"; cp "$DEPOT_PAQUETS/coquille.$b.tar.zst.sig" "$1/coquille.$b.sig"
  done
  for p in "$DEPOT_PAQUETS"/*.pkg.tar.zst; do cp "$p" "$p.sig" "$1/"; done
}
# personnel <folder>: what a package must never carry online, the build machine's folders and account (guard 73 judges
# the recipe, this judges the packages themselves).
personnel() {
  for p in "$1"/*.pkg.tar.zst; do
    x=$(mktemp -d "$1.x.XXXXXX"); bsdtar -xf "$p" -C "$x"
    grep -raoiE "/(home|users)/[a-z0-9_.-]+/(\.cargo|desktop|\.claude)|/mnt/[a-z]/users/[a-z0-9_.-]+" "$x" | sed "s#^$x/##" | sort -u | head -n 3
    rm -rf "$x"
  done
}
# envoyer <folder>: draft, every file, sizes and sums compared with GitHub's own, then published in one gesture.
envoyer() {
  tag=packages-$(date -u +%Y%m%d-%H%M%S)
  texte='Signed pacman repository of coquille OS. Installed systems read it by themselves: nothing to download by hand.

[![Made with Slint](https://raw.githubusercontent.com/slint-ui/slint/master/logo/MadeWithSlint-logo-whitebg.png)](https://slint.dev)

The licences of the libraries inside are shipped in the package: /usr/share/licenses/coquille/THIRD-PARTY.'
  id=$(appel -X POST "$API/releases" -d "$(jq -nc --arg t "$tag" --arg b "$texte" '{tag_name:$t,target_commitish:"main",name:$t,body:$b,draft:true}')" | jq -r '.id // empty')
  [ -n "$id" ] || refus "GitHub created no release"
  for f in "$1"/*; do
    n=$(basename "$f")
    d=$(appel -X POST "$ENVOI/releases/$id/assets?name=$n" -H 'Content-Type: application/octet-stream' --data-binary "@$f" | jq -r '.digest // empty') || d=
    [ "$d" = "sha256:$(sha256sum < "$f" | cut -c1-64)" ] \
      || { appel -X DELETE "$API/releases/$id" > /dev/null || true; refus "$n not received whole: draft erased, the published repository is unchanged"; }
  done
  appel -X PATCH "$API/releases/$id" -d '{"draft":false,"make_latest":"true"}' > /dev/null || refus "release $tag sent but not published"
  echo "online: $tag, $(ls "$1" | wc -l) files"
}
# evincer: only the releases this script names (`packages-…`), beyond the $GARDE newest.
evincer() {
  appel "$API/releases?per_page=100" | jq -r '.[] | select(.draft | not) | select(.tag_name | startswith("packages-")) | "\(.tag_name) \(.id)"' \
    | sort -r | tail -n +$((GARDE + 1)) | while read -r t i; do
      appel -X DELETE "$API/releases/$i" > /dev/null; appel -X DELETE "$API/git/refs/tags/$t" > /dev/null; echo "erased: $t"; done
}
# basculee: just after a publication GitHub may still name the previous release (its « latest » address answers from a
# cache: measured 25/12/2026, between 60 and 100 s): THIS machine's database is waited for, bounded, never accused before.
BASCULE_ESSAIS=60
basculee() {
  n=0; until [ "$(curl -fsSL --max-time 30 "$DEPOT_EN_LIGNE/coquille.db" 2>/dev/null | sha256sum)" = "$(sha256sum < "$DEPOT_PAQUETS/coquille.db.tar.zst")" ]; do
    n=$((n + 1)); [ "$n" -le "$BASCULE_ESSAIS" ] || refus "the online database is not this machine's (outils/depot-en-ligne.sh publier)"
    sleep 5   # DECLARED time: distant (GitHub sends no event when « latest » moves)
  done
}
# client: a user's PC, for real: pacman with the installed system's own block, the public key alone, nothing kept.
client() {
  c=$(mktemp -d /var/tmp/coquille-client.XXXXXX); chmod 755 "$c"; mkdir "$c/db" "$c/cache" "$c/repli"
  fpr=$(gpg --show-keys --with-colons "$ici/coquille-depot.asc" 2>/dev/null | awk -F: '$1=="fpr"{print $10; exit}')
  { pacman-key --gpgdir "$c/gnupg" --init && pacman-key --gpgdir "$c/gnupg" --add "$ici/coquille-depot.asc" \
      && pacman-key --gpgdir "$c/gnupg" --lsign-key "$fpr"; } > "$c/cles.log" 2>&1 || refus "public key not accepted: $(tail -n 1 "$c/cles.log")"
  bloc=$(sh "$ici/depot-paquets.sh" conf en-ligne)
  tete() { printf '%s\n' '[options]' 'Architecture = auto' "GPGDir = $c/gnupg" "DBPath = $c/db" "CacheDir = $1"; }
  # 1. The online address ALONE (no local copy to hide behind).
  { tete "$c/cache"; echo "$bloc" | grep -v '^Server = file:'; } > "$c/enligne.conf"
  basculee
  LC_ALL=C pacman --config "$c/enligne.conf" -Syy > "$c/1.log" 2>&1 || refus "online repository not readable: $(tail -n 2 "$c/1.log" | tr '\n' ' ')"
  LC_ALL=C pacman --config "$c/enligne.conf" -Swdd --noconfirm coquille zenonlab-outils > "$c/2.log" 2>&1 \
    || refus "online packages not accepted: $(tail -n 2 "$c/2.log" | tr '\n' ' ')"
  # The files' own sums: what a user receives IS what this machine signed.
  for p in "$c"/cache/*.pkg.tar.zst; do
    [ "$(sha256sum < "$p")" = "$(sha256sum < "$DEPOT_PAQUETS/$(basename "$p")")" ] || refus "$(basename "$p") online differs from the local repository"
    echo "received and accepted: $(basename "$p")"
  done
  # 2. GitHub out of reach: the local copy answers, updates are never blocked.
  rassembler "$c/repli"
  { tete "$c/cache"; echo "$bloc" | sed -e 's#^Server = https://.*#Server = https://coquille.invalid/x#' -e "s#^Server = file://.*#Server = file://$c/repli#"; } > "$c/coupe.conf"
  rm -rf "$c/db"; mkdir "$c/db"
  LC_ALL=C pacman --config "$c/coupe.conf" -Syy > "$c/3.log" 2>&1 || refus "GitHub out of reach blocks pacman: $(tail -n 2 "$c/3.log" | tr '\n' ' ')"
  echo "address out of reach: the local copy answers"
}
t=; c=; trap 's=$?; set +e; [ -z "$c" ] || { gpgconf --homedir "$c/gnupg" --kill all 2>/dev/null; rm -rf "$c"; }; [ -z "$t" ] || rm -rf "$t"; exit $s' EXIT
case ${1:-} in
publier)
  sh "$ici/paquet-frais.sh" || refus "packages not fresh"
  s=$(dirname "$(cle_depot)")/github-zenonlab-coquille-os.env
  [ -r "$s" ] || refus "secrets file missing ($s)"
  . "$s"; [ -n "${COQUILLE_OS_ZENONLAB_PAT:-}" ] || refus "COQUILLE_OS_ZENONLAB_PAT missing in the secrets file"
  t=$(mktemp -d); mkdir "$t/envoi"; rassembler "$t/envoi"
  v=$(personnel "$t/envoi"); [ -z "$v" ] || refus "a package carries the build machine's folders: $v"
  if [ "$(curl -fsSL --max-time 30 "$DEPOT_EN_LIGNE/coquille.db" 2>/dev/null | sha256sum)" = "$(sha256sum < "$t/envoi/coquille.db")" ]; then
    echo "online: nothing new"
  else envoyer "$t/envoi"; evincer; fi
  client ;;
verifier) client ;;
*) refus "usage: depot-en-ligne.sh publier|verifier" ;;
esac
