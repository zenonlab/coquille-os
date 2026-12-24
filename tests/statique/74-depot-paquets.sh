#!/bin/sh
# SIGNED PACKAGE REPOSITORY (02/12/2026): the coquille installs from a pacman repository whose database and each package
# are signed by the project's key (outils/depot-paquets.sh). This check refuses: an installation by a placed file
# (-U, no signature checked), a repository read without SigLevel = Required, a key added to the HOST's keyring instead
# of the target's, a pacman that reads the HOST's keyring (pacstrap keeps the conf's GPGDir: « key is
# unknown » then waiting for a key server, measured on 02/12 on a fake PC), an unsigned database (repo-add without
# --sign), a secret key outside the throwaway keyring, and a SECRET key in the public file tracked by git.
# SERVED LOCALLY (Théo, 02/12: « it is private »): repository on a DURABLE disk (never R:, emptied at shutdown);
# installed system: pacman reads the LOCAL COPY (an absent file:// makes EVERY pacman -Syu fail, measured 02/12 in the VM),
# refreshed from D: mounted READ-ONLY; [coquille] block written by `depot-paquets.sh conf` ONLY; paths of the
# service = ceux de lieux.sh.
# couvre: outils/installer.sh outils/depot-paquets.sh outils/coquille-depot.asc outils/installer-pret.sh coquille/outils/lieux.sh coquille/coquille-depot.service coquille/depot-local.sh coquille/PKGBUILD vm_theme.sh vm_copier_theme.sh outils/essai-disque.sh
# sabotage: SigLevel relaxed ; unsigned database ; secret key published ; host's keyring ; pacman on D: ; D: writable ; service path ; repository on R: ; block copied ; VM through -U ; stale package ; bench refuses a stale package ; installation skips the freshness
. "$(dirname "$0")/commun.sh"
sans_comm() { grep -v '^[[:space:]]*#' "$1"; }
juger() {   # juger <installer.sh> <depot-paquets.sh> <coquille-depot.asc> <lieux.sh> <coquille-depot.service> <vm_theme.sh>
  i=$(sans_comm "$1"); d=$(sans_comm "$2")
  echo "$i" | grep -qE 'pacstrap[^|]*-U' && echo "installer.sh: package placed by -U (no signature checked)"
  has "$d" "printf '\n[coquille]\nSigLevel = Required\n" || echo "depot-paquets.sh: repository block without SigLevel = Required"
  has "$d" '"${2:-$DEPOT_LOCAL}"' || echo "depot-paquets.sh: installed system's pacman outside the local copy (D: missing = updates blocked)"
  for f in "$1" "$6"; do sans_comm "$f" | grep -qF '[coquille]' && echo "$(basename "$f"): [coquille] block copied (only depot-paquets.sh conf writes it)"; done
  sans_comm "$6" | grep -qF 'pacman -U' && echo "vm_theme.sh: coquille placed by pacman -U (VM outside the installed system's signed route)"
  has "$i" 'depot-paquets.sh" conf "$d_paquets" >> "$conf_coquille"' || echo "installer.sh: pacstrap without the block of depot-paquets.sh conf"
  has "$i" 'depot-paquets.sh" conf ${cle:+en-ligne} >> "$m/etc/pacman.conf"' || echo "installer.sh: installed system without the local repository"
  has "$i" 'depot-local.sh" "$d_paquets" "$m$DEPOT_LOCAL"' || echo "installer.sh: initial local copy missing"
  echo "$i" | grep -qE "PARTUUID=%s %s ntfs3 ro,nofail," || echo "installer.sh: D: not mounted read-only (ro,nofail)"
  has "$i" 'pacman-key --gpgdir "$m/etc/pacman.d/gnupg" --add' || echo "installer.sh: repository key outside the target's keyring"
  has "$i" 'awk -v g="$m/etc/pacman.d/gnupg/"' || echo "installer.sh: coquille step's pacman on the host's keyring (GPGDir)"
  has "$i" 'depot-paquets.sh" verifier' || echo "installer.sh: repository not checked before writing"
  echo "$d" | grep -qE 'repo-add[^#]*--sign' || echo "depot-paquets.sh: repository database not signed"
  echo "$d" | grep -qE 'jetable;[^#]*--import "\$sec"' || echo "depot-paquets.sh: secret key imported outside the throwaway keyring"
  grep -q 'PRIVATE KEY' "$3" && echo "coquille-depot.asc: SECRET key in the public file"
  grep -q 'PUBLIC KEY' "$3" || echo "coquille-depot.asc: public key missing"
  sans_comm "$4" | grep -E '^[[:space:]]*DEPOT_PAQUETS=' | grep -q '/mnt/r' && echo "lieux.sh: repository on R: (emptied at shutdown)"
  # Service paths = those of lieux.sh (read in a subshell: no variable of the check overwritten).
  attendu=$(sh -c '. "$1"; echo "ExecStart=/usr/lib/coquille/depot-local.sh $MONTAGE_PAQUETS/$DEPOT_NOM $DEPOT_LOCAL"' x "$4")
  grep -qxF "$attendu" "$5" || echo "coquille-depot.service: paths different from lieux.sh (expected « $attendu »)"
}
# STALE PACKAGE (16/12/2026): `perime` EXECUTED on a fake tree: package r2 = stale (coquille/ changed), r3 = up to date
# though an outils/ file the package does NOT take changed, then stale once outils/livre.sh (taken) changes.
perime_juge() {
  f=$(mktemp -d); g="git -c user.name=t -c user.email=t@t -C $f/r"
  mkdir -p "$f/r/coquille" "$f/p"; git init -q "$f/r"
  printf 'install ../outils/livre.sh x\n' > "$f/r/coquille/PKGBUILD"; mkdir -p "$f/r/outils"
  for i in 1 2 3; do echo "$i" > "$f/r/coquille/x"; $g add -A; $g commit -qm "c$i"; done
  echo 4 > "$f/r/outils/autre.sh"; $g add -A; $g commit -qm c4
  awk '/^perime\(\) \{/,/^\}/' "$1" > "$f/fn"; . "$f/fn" 2>/dev/null
  : > "$f/p/coquille-0.1.0.r2-1-x86_64.pkg.tar.zst"
  [ "$(perime "$f/p" "$f/r" coquille coquille 2>/dev/null)" = coquille/x ] || echo "depot-paquets.sh: a package older than coquille/ is not called stale"
  : > "$f/p/coquille-0.1.0.r3-1-x86_64.pkg.tar.zst"
  [ -z "$(perime "$f/p" "$f/r" coquille coquille 2>/dev/null)" ] || echo "depot-paquets.sh: an up-to-date package is called stale"
  echo 5 > "$f/r/outils/livre.sh"; $g add -A; $g commit -qm c5
  [ "$(perime "$f/p" "$f/r" coquille coquille 2>/dev/null)" = outils/livre.sh ] || echo "depot-paquets.sh: a changed outils/ file the package takes is not seen (or an untaken one is)"
  # The TOOLS package (20/12/2026): its folder and each `$OUTILS_DEPOT/<file>` its PKGBUILD takes, never a neighbour.
  mkdir -p "$f/r/outils/zenonlab-outils"; printf 'install "$OUTILS_DEPOT/outils/pose.sh" x\n' > "$f/r/outils/zenonlab-outils/PKGBUILD"
  echo 1 > "$f/r/outils/pose.sh"; $g add -A; $g commit -qm c6
  : > "$f/p/zenonlab-outils-0.r6.100-1-x86_64.pkg.tar.zst"
  echo 2 > "$f/r/outils/autre.sh"; $g add -A; $g commit -qm c7
  [ -z "$(perime "$f/p" "$f/r" zenonlab-outils outils/zenonlab-outils 2>/dev/null)" ] || echo "depot-paquets.sh: the tools package is called stale by a file it does not take"
  echo 3 > "$f/r/outils/pose.sh"; $g add -A; $g commit -qm c8
  [ "$(perime "$f/p" "$f/r" zenonlab-outils outils/zenonlab-outils 2>/dev/null)" = outils/pose.sh ] || echo "depot-paquets.sh: a changed file the tools package takes (\$OUTILS_DEPOT/…) is not seen"
  grep -qF 'v=$(perime "$DEPOT_PAQUETS" "$depot" coquille coquille)' "$1" || echo "depot-paquets.sh: verifier does not refuse a stale package"
  grep -qF 'perime "$DEPOT_PAQUETS" "$depot" zenonlab-outils outils/zenonlab-outils; outils_perime "$DEPOT_PAQUETS"' "$1" || echo "depot-paquets.sh: verifier does not refuse a stale tools package (packaging or published tools)"
  rm -rf "$f"
}
# FRESHNESS WHERE THE PACKAGE'S CODE RUNS (17/12/2026, pass 1797523600: the bench VM refused a stale package it may never
# build, bureau red on every change to a shipped file): the bench asks `verifier signatures`; every real installation
# the plain `verifier` (from the install USB key, where neither history nor network exists, it was judged when the key was
# MADE: `${cle:+signatures}` alone); depot-paquets.sh skips the freshness for `signatures` ONLY.
fraicheur() {   # fraicheur <depot-paquets.sh> <vm_copier_theme.sh> <installation scripts…>
  sans_comm "$1" | grep -qF 'if [ "${2:-}" != signatures ] && git' || echo "depot-paquets.sh: freshness not tied to the plain verifier"
  sans_comm "$2" | grep -qF 'depot-paquets.sh" verifier signatures)' || echo "vm_copier_theme.sh: the bench refuses a stale package it may never build"
  shift 2; for f in "$@"; do sans_comm "$f" | grep -qF 'verifier signatures' && echo "$(basename "$f"): a real installation skips the package freshness"; done
}
C="$racine/vm_copier_theme.sh"; E1="$racine/outils/installer.sh"; E2="$racine/outils/installer-pret.sh"; E3="$racine/outils/essai-disque.sh"
I="$racine/outils/installer.sh"; D="$racine/outils/depot-paquets.sh"; P="$racine/outils/coquille-depot.asc"
L="$racine/coquille/outils/lieux.sh"; S="$racine/coquille/coquille-depot.service"; V="$racine/vm_theme.sh"
d=$(juger "$I" "$D" "$P" "$L" "$S" "$V"; perime_juge "$D"; fraicheur "$D" "$C" "$E1" "$E2" "$E3")
a=""; t=$(mktemp)
sed 's/SigLevel = Required/SigLevel = Optional/' "$D" > "$t"; [ -n "$(juger "$I" "$t" "$P" "$L" "$S" "$V")" ] || a="$a [SigLevel]"
sed 's/repo-add -q --sign --key "$f"/repo-add -q/' "$D" > "$t"; [ -n "$(juger "$I" "$t" "$P" "$L" "$S" "$V")" ] || a="$a [base]"
sed 's|awk -v g="$m/etc/pacman.d/gnupg/"|awk -v g="/etc/pacman.d/gnupg/"|' "$I" > "$t"; [ -n "$(juger "$t" "$D" "$P" "$L" "$S" "$V")" ] || a="$a [trousseau]"
{ cat "$P"; echo '-----BEGIN PGP PRIVATE KEY BLOCK-----'; } > "$t"; [ -n "$(juger "$I" "$D" "$t" "$L" "$S" "$V")" ] || a="$a [secret]"
sed 's/"${2:-$DEPOT_LOCAL}"/"${2:-$MONTAGE_PAQUETS\/$DEPOT_NOM}"/' "$D" > "$t"; [ -n "$(juger "$I" "$t" "$P" "$L" "$S" "$V")" ] || a="$a [pacman on D:]"
sed 's/ntfs3 ro,nofail,/ntfs3 rw,nofail,/' "$I" > "$t"; [ -n "$(juger "$t" "$D" "$P" "$L" "$S" "$V")" ] || a="$a [D: writable]"
sed 's|/var/lib/coquille/depot$|/var/lib/coquille/autre|' "$S" > "$t"; [ -n "$(juger "$I" "$D" "$P" "$L" "$t" "$V")" ] || a="$a [service path]"
sed 's|DEPOT_PAQUETS=/mnt/d/|DEPOT_PAQUETS=/mnt/r/|' "$L" > "$t"; [ -n "$(juger "$I" "$D" "$P" "$t" "$S" "$V")" ] || a="$a [repository on R:]"
{ cat "$V"; printf "printf '[coquille]\\\\nServer = file:///x\\\\n' >> /etc/pacman.conf\n"; } > "$t"; [ -n "$(juger "$I" "$D" "$P" "$L" "$S" "$t")" ] || a="$a [block copied]"
sed 's/pacman -S --needed --noconfirm $orphelins coquille/pacman -U --noconfirm $orphelins "$pkg"/' "$V" > "$t"; [ -n "$(juger "$I" "$D" "$P" "$L" "$S" "$t")" ] || a="$a [VM through -U]"
sed 's/diff --name-only "$c" HEAD -- "$4"/diff --name-only HEAD HEAD -- "$4"/' "$D" > "$t"; [ -n "$(perime_juge "$t")" ] || a="$a [stale package]"
sed 's/verifier signatures)/verifier)/' "$C" > "$t"; [ -n "$(fraicheur "$D" "$t" "$E1" "$E2" "$E3")" ] || a="$a [bench refuses stale]"
sed 's/verifier ${cle:+signatures})/verifier signatures)/' "$E1" > "$t"; [ -n "$(fraicheur "$D" "$C" "$t" "$E2" "$E3")" ] || a="$a [installation skips freshness]"
rm -f "$t"
[ -z "$d" ] && ok "package repository: signed, checked, served locally (copy read by pacman, D: read-only)" || ko "package repository: $d"
[ -z "$a" ] && ok "signed repository guard seen red on its thirteen sabotages" || ko "signed repository guard BLIND:$a"
exit $rouge
