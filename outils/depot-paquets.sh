#!/bin/sh
# SIGNED PACMAN REPOSITORY of the coquille (02/12/2026: « like a distribution »): the coquille package served by a
# pacman repository whose database AND each package are signed by the project's key; the installer (pacstrap) and the
# installed system (pacman -Syu) read it with SigLevel = Required. A new PC installs without compiling anything.
# Usage (WSL's Arch or the OS, root or user):
#   sh outils/depot-paquets.sh cle        creates the project's key ONCE (refusal if it exists); public one in
#                                         outils/coquille-depot.asc (tracked by git), secret one in $CLE_DEPOT
#   sh outils/depot-paquets.sh publier [name]   latest package <name> (coquille by default, or zenonlab-outils) of
#                                         $PAQUETS signed and added to the repository $DEPOT_PAQUETS (3 kept per name)
#   sh outils/depot-paquets.sh verifier   database + packages of the repository checked against outils/coquille-depot.asc,
#                                         the newest coquille as recent as the code it ships, and the newest tools
#                                         package (zenonlab-outils) as recent as its packaging AND the published tools;
#                                         last line = folder of the repository (code 0) or named REFUSAL (code 2)
#   sh outils/depot-paquets.sh verifier signatures   the same WITHOUT the freshness: the BENCH VM only (see verifier)
#   sh outils/depot-paquets.sh conf [d]   [coquille] block of pacman.conf (folder d, default: local copy of the installed
#                                         system; `en-ligne`: the online repository first, then that copy)
# 🛑 The SECRET key ONLY lives in $CLE_DEPOT (secrets folder, machine to machine); it is only imported into
#    a THROWAWAY keyring in memory (/dev/shm or $TMPDIR) for the time of signing, then erased. Never in the git repository.
# 🛑 The fingerprint is written nowhere: it is READ in coquille-depot.asc (one single source).
# Lieux ($PAQUETS, $DEPOT_PAQUETS, cle_depot) : coquille/outils/lieux.sh. Garde : tests/statique/74-depot-paquets.sh.
set -eu
ici=$(cd "$(dirname "$0")" && pwd); depot=$(cd "$ici/.." && pwd)
. "$depot/coquille/outils/lieux.sh"
pub="$ici/coquille-depot.asc"; base="$DEPOT_PAQUETS/coquille.db.tar.zst"
# Folder of the SECRET key read ONLY by `cle` and `publier` (under Windows, cle_depot starts cmd.exe: useless for
# `verifier` and `conf`, and « wslpath: » empty in a systemd unit, measured on 02/12).
secrete() { CLE_DEPOT=${CLE_DEPOT:-$(cle_depot)}; sec="$CLE_DEPOT/cle-secrete.asc"; }
refus() { echo "REFUSED: $*"; exit 2; }
# STALE PACKAGE (16/12/2026, fake PC: package r678 published 12/12 00:02 installed on 16/12; GRUB's signer fix and four
# days of coquille were missing, two BANC-OS reds). `perime <folder of packages> <git tree> <name> <PKGBUILD folder>`
# prints what changed in the PKGBUILD's folder and the files it takes from the repository (`../outils/x`,
# `$OUTILS_DEPOT/x`: all the package ships) since the commit of the NEWEST package <name> (rN = N-th commit,
# coquille/outils/paquet.sh); empty = up to date. 🛑 `verifier` refuses a stale package: an installation ships the code
# of its tree, never an older one in silence. Guard 74 (fake tree, sabotage).
perime() {
  n=$(ls "$1"/"$3"-[0-9]*.pkg.tar.zst 2>/dev/null | sed -n 's/.*\.r\([0-9][0-9]*\)[^/]*-[0-9]*-[^-]*\.pkg\.tar\.zst$/\1/p' | sort -n | tail -1)
  [ -n "$n" ] || { echo "no $3 package numbered .rN"; return; }
  c=$(git -c safe.directory='*' -C "$2" rev-list --reverse HEAD | sed -n "${n}p")
  [ -n "$c" ] || { echo "no commit $n in this tree"; return; }
  # What it ships: its folder and the repository files its PKGBUILD takes, read in the tree, never a list.
  # shellcheck disable=SC2046 # one path per word
  git -c safe.directory='*' -C "$2" diff --name-only "$c" HEAD -- "$4" \
    $( { grep -o '\.\./outils/[A-Za-z0-9_.-]*' "$2/$4/PKGBUILD" | sed 's#^\.\./##'
         grep -o '\$OUTILS_DEPOT/[A-Za-z0-9_./-]*' "$2/$4/PKGBUILD" | sed 's#^\$OUTILS_DEPOT/##'; } 2>/dev/null | sort -u) | head -3
}
# TOOLS PACKAGE BEHIND THE PUBLISHED TOOLS (20/12/2026): its binaries come from github.com/zenonlab, not from this tree.
# `outils_perime <folder of packages>` prints each tool whose published HEAD is not the revision the newest
# zenonlab-outils ships (usr/share/zenonlab/revisions, read in the package); empty = up to date. A repository that
# cannot be asked = named, never « up to date ». admit moves with forge's pin, so forge's HEAD covers it.
outils_perime() {
  p=$(ls "$1"/zenonlab-outils-[0-9]*.pkg.tar.zst 2>/dev/null | sort -V | tail -1)
  [ -n "$p" ] || { echo "no zenonlab-outils package"; return; }
  r=$(bsdtar -xOf "$p" usr/share/zenonlab/revisions 2>/dev/null) || { echo "revisions unreadable in $(basename "$p")"; return; }
  for t in forge assay; do
    h=$(git ls-remote "https://github.com/zenonlab/$t" HEAD 2>/dev/null | cut -f1)
    [ -n "$h" ] || { echo "github.com/zenonlab/$t not answering"; continue; }
    echo "$r" | grep -qx "$t $h" || echo "$t ${h%"${h#???????}"} published"
  done
}
empreinte() { gpg --show-keys --with-colons "$pub" 2>/dev/null | awk -F: '$1=="fpr"{print $10; exit}'; }
jetable() {   # keyring in memory, erased on exit (gpg-agent included)
  G=$(mktemp -d "${XDG_RUNTIME_DIR:-/dev/shm}/coquille-gpg.XXXXXX"); export GNUPGHOME="$G"; chmod 700 "$G"
  trap 's=$?; set +e; gpgconf --homedir "$G" --kill all 2>/dev/null; rm -rf "$G"; exit $s' EXIT   # set +e first: guard 125
}
case "${1:-}" in
cle)
  secrete
  [ -f "$pub" ] && refus "the project's key already exists ($pub): one single key, otherwise every installed PC stops trusting"
  mkdir -p "$CLE_DEPOT"; jetable
  gpg --batch --passphrase '' --quick-gen-key 'Coquille (depot de paquets)' ed25519 sign never 2>/dev/null
  gpg --armor --export > "$pub"
  ( umask 077; gpg --armor --export-secret-keys > "$sec" )
  echo "key created: $(empreinte) (public $pub, secret $sec)" ;;
publier)
  # The repository's packages, a CLOSED list: the coquille and the tools (one name per PKGBUILD of this tree).
  nom=${2:-coquille}
  case $nom in coquille|zenonlab-outils) ;; *) refus "unknown package « $nom » (coquille or zenonlab-outils)" ;; esac
  secrete
  [ -f "$pub" ] && [ -f "$sec" ] || refus "project key missing (sh outils/depot-paquets.sh cle)"
  pkg=$(ls -t "$PAQUETS"/"$nom"-[0-9]*.pkg.tar.zst 2>/dev/null | head -1)
  [ -n "$pkg" ] || refus "no $nom package in $PAQUETS (coquille/outils/compiler.ps1 -Paquet)"
  mkdir -p "$DEPOT_PAQUETS"; jetable; gpg --batch --import "$sec" 2>/dev/null; f=$(empreinte)
  cp "$pkg" "$DEPOT_PAQUETS/"; p="$DEPOT_PAQUETS/$(basename "$pkg")"
  gpg --batch --yes --local-user "$f" --detach-sign --no-armor "$p"
  repo-add -q --sign --key "$f" "$base" "$p"
  # Ceiling (space is declared): the last 3 packages kept PER NAME, the oldest erased (repo-add keeps one entry per name).
  ls -t "$DEPOT_PAQUETS"/"$nom"-[0-9]*.pkg.tar.zst | tail -n +4 | while read -r v; do rm -f "$v" "$v.sig"; done
  echo "published: $(basename "$p") in $DEPOT_PAQUETS" ;;
verifier)
  # 🛑 `signatures` = the BENCH VM only (vm_copier_theme.sh): there the program and the packaging are placed FROM THE
  #    TREE (vm_coquille.sh, vm_emballage.sh), the package's own code never runs, and the bench may NEVER build a
  #    package (145 s, guard 19). Freshness there made every change to a shipped file a red bureau step (17/12, pass
  #    1797523600: lieux.sh changed). A REAL installation (installer.sh, installer-pret.sh, essai-disque.sh) keeps the
  #    plain `verifier`: it ships the package's code. Guard 74.
  case ${2:-} in ''|signatures) ;; *) refus "usage: depot-paquets.sh verifier [signatures]" ;; esac
  [ -f "$pub" ] || refus "project public key missing ($pub)"
  [ -f "$base" ] && [ -f "$base.sig" ] || refus "repository missing or database not signed ($base): sh outils/depot-paquets.sh publier"
  jetable; gpg --batch --import "$pub" 2>/dev/null
  gpg --batch --verify "$base.sig" "$base" 2>/dev/null || refus "invalid signature of the repository database"
  n=0; for p in "$DEPOT_PAQUETS"/*.pkg.tar.zst; do
    [ -f "$p" ] || continue
    gpg --batch --verify "$p.sig" "$p" 2>/dev/null || refus "invalid signature: $(basename "$p")"; n=$((n + 1)); done
  [ "$n" -gt 0 ] || refus "no package in the repository"
  if [ "${2:-}" != signatures ] && git -c safe.directory='*' -C "$depot" rev-parse -q --verify HEAD >/dev/null 2>&1; then
    v=$(perime "$DEPOT_PAQUETS" "$depot" coquille coquille)
    [ -z "$v" ] || refus "the newest package is older than the code it ships ($(echo "$v" | tr '\n' ' ')): compiler.ps1 -Paquet, then sh outils/depot-paquets.sh publier"
    if ls "$DEPOT_PAQUETS"/zenonlab-outils-[0-9]*.pkg.tar.zst > /dev/null 2>&1; then
      v=$(perime "$DEPOT_PAQUETS" "$depot" zenonlab-outils outils/zenonlab-outils; outils_perime "$DEPOT_PAQUETS")
    else v="no tools package"; fi
    [ -z "$v" ] || refus "the newest tools package is older than what it ships ($(echo "$v" | tr '\n' ' ')): compiler.ps1 -Paquet -Profil outils, then sh outils/depot-paquets.sh publier zenonlab-outils"
  fi
  echo "repository checked: $n package(s), key $(empreinte)"; echo "$DEPOT_PAQUETS" ;;
conf)
  # ONLY writing of the repository's pacman block (installer: pacstrap AND installed system; bench VM). Without an argument:
  # the LOCAL COPY of the installed system ($DEPOT_LOCAL, refreshed from D: by coquille/depot-local.sh).
  # 🛑 SigLevel = Required: database AND packages must be signed (altered package = refused by pacman). Guard 74.
  # `conf en-ligne` (24/12/2026): the PC of ANOTHER person, installed from the key: no D: ever refreshes its copy. The
  #    online repository is asked first ($DEPOT_EN_LIGNE, outils/depot-en-ligne.sh), the copy answers when it cannot
  #    (pacman tries the servers in order): GitHub out of reach never blocks an update. The operator's own PC keeps the
  #    copy alone, refreshed from D:. Guards 74 and 218.
  s=; [ "${2:-}" != en-ligne ] || { s="Server = $DEPOT_EN_LIGNE\n"; shift; }
  printf '\n[coquille]\nSigLevel = Required\n%bServer = file://%s\n' "$s" "${2:-$DEPOT_LOCAL}" ;;
*) refus "usage: depot-paquets.sh cle|publier|verifier|conf [en-ligne|folder]" ;;
esac
