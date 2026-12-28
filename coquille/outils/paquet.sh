#!/bin/sh
# The idle bench VM gives its memory back before makepkg compiles (same door as compiler.sh, guard 64).
[ -f "$(dirname "$0")/../../tests/banc/vm-idle-stop.sh" ] && sh "$(dirname "$0")/../../tests/banc/vm-idle-stop.sh"
# Builds a pacman package of the OS FROM THE REPOSITORY (local PKGBUILD, makepkg, no AUR). To run in WSL's Arch
# (root or user): sh coquille/outils/paquet.sh [release|apercu|outils]
#   release/apercu: the coquille (PKGBUILD of coquille/) ; outils: zenonlab-outils (outils/zenonlab-outils/PKGBUILD:
#   forge, stack, assay, admit from their PUBLISHED repositories, 20/12/2026, doc coquille-depot-paquets.md).
# Output: /mnt/r/paquets/<name>-<version>-x86_64.pkg.tar.zst (path written on the last line).
# 🛑 Everything written goes to RAM (/dev/shm for the build, R: for the packages); NEVER into the repository nor onto
#   an SSD (the hooks refuse it). Ceiling: the last 3 packages kept (going back = pacman -U of the previous one),
#   the oldest deleted here; R: is emptied at reboot.
# ⚠️ makepkg refuses root: under root, it runs as user uid 1000. `-d`: the RUN-TIME dependencies
#   (papirus, inter-font...) concern the installing machine, not WSL's Arch that builds.
# ⚠️ Build in /run or /dev/shm (tmpfs = WSL's RAM), NOT on R:: makepkg does chmods that R:'s drvfs mount
#   refuses to the user (« Operation not permitted », seen on 28/11). Ceiling: ONE build folder and ONE
#   cargo target, rewritten in place (incremental cache); /dev/shm is emptied when WSL stops.
set -eu
ici=$(cd "$(dirname "$0")/.." && pwd)
. "$ici/outils/lieux.sh"
mkdir -p "$PAQUETS"
u=$(id -nu 1000)
# Profile: `release` by default; `apercu` (1st argument) = bench VM only, version suffixed so that such a
# package is never mistaken for the real one (Cargo.toml, [profile.apercu]); `outils` = the tools package.
profil=${1:-release}
case $profil in release) suffixe= ;; apercu) suffixe=.apercu ;; outils) suffixe= ;; *) echo "ERROR: unknown profile « $profil » (release, apercu or outils)"; exit 1 ;; esac
n=$(git -c safe.directory='*' -C "$ici" rev-list --count HEAD)
[ -n "$n" ] || { echo "ERROR: commit count unreadable"; exit 1; }
if [ "$profil" = outils ]; then
  nom=zenonlab-outils; pk=$(cd "$ici/.." && pwd)/outils/zenonlab-outils; M=/dev/shm/outils-paquet
  mkdir -p "$M"
  # Sources = the PUBLISHED repositories, cloned fresh (never a developer's folder: the package ships what anyone can
  # read). admit at the revision forge pins (Cargo.toml `rev`): one ledger format on the machine, never the newest
  # beside an older library. The cargo targets stay ($M/cible): an unchanged crate is not rebuilt.
  rm -rf "$M/src"; mkdir -p "$M/src"
  git clone -q --depth 1 https://github.com/zenonlab/forge "$M/src/forge"
  git clone -q --depth 1 https://github.com/zenonlab/assay "$M/src/assay"
  ra=$(sed -n 's/^admit = .*rev = "\([0-9a-f]*\)".*/\1/p' "$M/src/forge/Cargo.toml")
  [ -n "$ra" ] || { echo "ERROR: forge's Cargo.toml pins no admit rev"; exit 1; }
  git init -q "$M/src/admit" && git -C "$M/src/admit" fetch -q --depth 1 https://github.com/zenonlab/admit "$ra" && git -C "$M/src/admit" checkout -q FETCH_HEAD
  rf=$(git -C "$M/src/forge" rev-parse HEAD); rs=$(git -C "$M/src/assay" rev-parse HEAD)
  # Version = commits of this repository (packaging changes) + the newest commit time of forge and assay (a tool
  # published later = a higher version; admit only moves with forge's pin). Same `.rN` form as the coquille.
  e=$(for d in forge assay; do git -C "$M/src/$d" log -1 --format=%ct; done | sort -n | tail -1)
  [ -n "$e" ] || { echo "ERROR: tool commit times unreadable"; exit 1; }
  sed -e "s/^pkgver=.*/pkgver=0.r$n.$e/" -e "s/^_forge=.*/_forge=$rf/" -e "s/^_assay=.*/_assay=$rs/" -e "s/^_admit=.*/_admit=$ra/" "$pk/PKGBUILD" > "$M/PKGBUILD"
  export OUTILS_FORGE="$M/src/forge" OUTILS_ASSAY="$M/src/assay" OUTILS_ADMIT="$M/src/admit" OUTILS_DEPOT="$(cd "$ici/.." && pwd)"
else
  nom=coquille; pk=$ici; M=/dev/shm/coquille-paquet
  # 🛑 Libraries kept on D: (chantier.sh paquet-monter/paquet-garder, guard 226): compiled in /run, never in /dev/shm, which
  #    logind empties while they are copied. The target goes away with this script, whatever its end: no undeclared RAM.
  if [ "$(id -u)" = 0 ] && [ -n "$BIBLIOTHEQUES_MACHINE" ]; then
    M=/run/coquille-paquet; copie=$BIBLIOTHEQUES_MACHINE; rm -rf "$M/cible"
    trap 's=$?; set +e; rm -rf "$M/cible" "$M/build"; exit $s' EXIT
  fi
  mkdir -p "$M"
  # Version = Cargo.toml + number of commits, written into a COPY of the PKGBUILD (never into the tracked file).
  v=$(sed -n 's/^version = "\(.*\)"/\1/p' "$ici/Cargo.toml" | head -1)
  [ -n "$v" ] || { echo "ERROR: version unreadable (Cargo.toml)"; exit 1; }
  sed "s/^pkgver=.*/pkgver=$v.r$n$suffixe/" "$ici/PKGBUILD" > "$M/PKGBUILD"
fi
if [ "$(id -u)" = 0 ]; then chown -R "$u" "$M"; fi
# The `install=` script MUST sit beside the PKGBUILD read by makepkg (30/11: « install file does not exist »).
i=$(sed -n 's/^install=//p' "$pk/PKGBUILD")
[ -z "$i" ] || cp "$pk/$i" "$M/$i"
# makepkg requires the PKGBUILD in the current folder: we build from $M, the sources come from COQUILLE_DEPOT.
# 🛑 Under the ceiling forge's memory door counted (sous_plafond_porte, lieux.sh): a release build with LTO holds GBs,
#    outside it WSL took what Windows never counted (07/12/2026, heavy-door gate of assay). makepkg refuses root.
if [ "$(id -u)" = 0 ]; then set -- runuser -u "$u" --; else set --; fi
# The package lands in $PAQUETS written by $u: under root on a native system it is root's cache, which $u cannot enter
# (CI run 50850211444: makepkg « Failed to create the directory $PKGDEST »). Named BEFORE the build, never mid-way.
"$@" test -w "$PAQUETS" || { echo "ROUGE: $PAQUETS is not writable by $u, who builds the package"; exit 1; }
# The cores of this build are tokens in a fifo made by forge for its own account (mode 600): makepkg's account could not
# open it, cargo then took EVERY core, uncounted (seen on 23/12/2026: « failed to connect to jobserver »).
jetons=$(printf '%s' "${CARGO_MAKEFLAGS:-}" | sed -n 's/.*fifo:\([^ ]*\).*/\1/p')
if [ "$(id -u)" = 0 ] && [ -p "$jetons" ]; then chown "$u" "$jetons"; fi
avant=':;'
[ -z "${copie:-}" ] || avant="BIBLIOTHEQUES=$copie sh '$ici/outils/chantier.sh' paquet-monter $M/cible $profil;"
PLAFOND_SURVEILLE=1
sous_plafond_porte "$@" sh -c \
  "mkdir -p $M/build $M/tmp $M/cible && { $avant } && cd $M && COQUILLE_PROFIL=$profil COQUILLE_DEPOT='$ici' OUTILS_FORGE='${OUTILS_FORGE:-}' OUTILS_ASSAY='${OUTILS_ASSAY:-}' OUTILS_ADMIT='${OUTILS_ADMIT:-}' OUTILS_DEPOT='${OUTILS_DEPOT:-}' BUILDDIR=$M/build SRCDEST=$M/build PKGDEST=$PAQUETS TMPDIR=$M/tmp CARGO_TARGET_DIR=$M/cible makepkg -f -d --noconfirm"
[ -z "${copie:-}" ] || BIBLIOTHEQUES=$copie sh "$ici/outils/chantier.sh" paquet-garder "$M/cible" "$profil"
# Ceiling: the last 3 packages kept PER NAME (`<name>-<digit>`: coquille never matches zenonlab-outils).
ls -t "$PAQUETS"/$nom-[0-9]*.pkg.tar.zst | tail -n +4 | xargs -r rm -f
ls -t "$PAQUETS"/$nom-[0-9]*.pkg.tar.zst | head -1
