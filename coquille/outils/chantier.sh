#!/bin/sh
# SINGLE DOOR of the coquille's compilation workshop, Linux side (called by outils/compiler.ps1, as root).
#   sh outils/chantier.sh monter    tmpfs zone mounted (size = ceiling), libraries restored from D: if empty
#   sh outils/chantier.sh garder    copy on D: rewritten ONLY if the fingerprint changed
#   sh outils/chantier.sh taille    MiB used
#   sh outils/chantier.sh fstab <uid> <gid>   /etc/fstab line of the native OS's zone (installer.sh): mounted at
#                                          startup for the user who builds (only root mounts; 06/12/2026, measured in
#                                          the bench VM: compiler.sh as the user, « mkdir /run/chantier-coquille:
#                                          Permission denied », code 9)
#   sh outils/chantier.sh evincer [zone]   stale versions of OUR crates removed (compiler.sh after EACH cargo;
#                                          `monter` only on a FRESH zone: 0.4 s per call measured on 02/12)
# 🛑 EVICTION (29/11/2026, measured: zone full, 3,489 MiB out of 3,584, `coquille` alone = 8 versions and 863 MiB):
#   cargo creates a folder `<profile>/build/<package>/<fingerprint>/` per version and NEVER removes one. For each
#   `coquille*` crate, we keep the 2 libraries (with and without the tests' `essais` option) and the 2 executables
#   (program, tests) MOST RECENT; the rest goes. A version wrongly dropped is recompiled (time), never wrong.
#   Third-party libraries never touched (their versions only change with Cargo.lock). Guard: 12-chantier.sh.
# 🛑 NEVER THE WORKSHOP FILES DIRECTLY ON R: (measured on 29/11/2026): WSL sees R: through drvfs,
#   slow for small reads. Same change of the dashboard: 25.6 s on R:, 3.6 s on tmpfs; empty 8.1 s against 2.3.
#   Since 02/12 (Windows): ONE ext4 disk file on R:, loop-mounted (outils/lieux.sh ZONE_IMAGE): the small
#   files stay in Linux, only big blocks cross drvfs; outside WSL's capped memory; survives
#   WSL shutdown. Incremental change of the socle 5.1 s (11.5 without incremental). On the OS: tmpfs (no WSL ceiling).
# 🛑 SIZE = CEILING (outils/chantier.json): the zone PHYSICALLY cannot exceed it; full ⇒ the compilation
#   fails (« No space left »), never the PC. WSL is itself capped (~/.wslconfig memory=10GB, swap=0).
# 🛑 The zone lives as long as the distribution lives: `instanceIdleTimeout` = 1 h in ~/.wslconfig (Microsoft doc
#   wsl-config, default 15 s). Shut down ⇒ empty zone ⇒ `monter` restores the libraries from D: (one zstd archive,
#   read in one block: drvfs is fast at sequential reads, slow with small files).
# 🛑 The copy on D: is rewritten ONLY if the fingerprint of the THIRD-PARTY libraries changes (see `entree_empreinte`):
#   no SSD wear at each change. `incremental` ON in Cargo.toml (02/12, 6 GB zone):
#   `debug/incremental` stays out of THIS copy (it changes at each change); the hot copy (`rendre`) carries it.
set -eu
ici=$(cd "$(dirname "$0")/.." && pwd)
. "$ici/outils/lieux.sh"
Z=$ZONE
# Folder of the copy on D:, Linux path given by compiler.ps1 (-Bibliotheques); empty = copy turned off.
D=${BIBLIOTHEQUES:-}
A=$D/chantier.tar.zst
# 🛑 HOT COPY (07/12/2026): `rendre` writes the WHOLE zone here (our crates, markers) before emptying it; `monter`
#    restores it first. Measured: an emptied zone made the next build redo our 43 crates + slint (47.9 s, bench rust
#    step RED over 60 s); hot copy written 4.3 s (464 MiB, nobody waits: idle timer), restored 2.2 s, then cargo
#    found 276 crates Fresh, 0 rebuilt (2.6 s). Cargo judges freshness itself (dates kept by tar): a stale copy only
#    costs the crates that changed, never a wrong result. SPACE: ONE file, replaced atomically (mv), at most the
#    zone's ceiling. `debug/incremental` INCLUDED since 08/12 (see rendre). DO NOT remove: guard 12.
H=$D/chaud.tar.zst
plafond=$(sed -n 's/.*"plafond_mio": *\([0-9]*\).*/\1/p' "$ici/outils/chantier.json")
[ -n "$plafond" ] || { echo "REFUSED: plafond_mio unreadable in outils/chantier.json"; exit 5; }

# Fingerprint folders to drop under a package folder (one per line), the most recent kept per kind. PURE on
# the tree: deletes nothing (12-chantier.sh replays it on a fake tree).
# Kind = name of cargo's fingerprint (`lib-x`, `test-lib-x`, `bin-x`, `test-integration-test-y`…): ONE copy per
# kind (the most recent), TWO for `lib-` (two legitimate recipes: dependency of the tests, and VM program with
# counters). Measured on 01/12: 2 test executables of ~53 MB kept per crate, one stale (17 crates ≈ 0.9 GB).
# 🛑 Three `find` and one awk for the WHOLE zone, never a process per folder (05/12/2026: ls + grep + head per version
# and per cache, ~1 000 processes, 0.83 s after EVERY cargo, twice per bench rust step). Same decisions as before,
# proven against the old functions on the real zone and on 12-chantier.sh's trees.
# versions <package folder>... : "<mtime> <key> <version folder>/" per version; key = first fingerprint entry (byte
# order, like ls under C.UTF-8) that is not dep-/output-/invoked/.json, « autre » if none.
versions() {
  { find "$@" -mindepth 1 -maxdepth 1 -type d ! -name '.*' -printf 'V %T@ %p/\n' 2>/dev/null
    find "$@" -mindepth 3 -maxdepth 3 -path '*/fingerprint/*' -printf 'F %h %f\n' 2>/dev/null; } \
  | LC_ALL=C awk '$1 == "F" { if ($3 ~ /^(dep-|output-|invoked)|\.json$/) next; d = $2; sub(/fingerprint$/, "", d)
                    if (!(d in k) || $3 < k[d]) k[d] = $3; next }
                  { m[$3] = $2 } END { for (d in m) print m[d], ((d in k) ? k[d] : "autre"), d }'
}
# a_jeter <package folder>... : newest first (ties by name, like ls -t); a sort is counted PER PACKAGE.
a_jeter() {
  versions "$@" | LC_ALL=C sort -k1,1gr -k3,3 | awk '{ p = $3; sub(/[^\/]*\/$/, "", p); print p "|" $2, $3 }' \
  | awk '{ n[$1]++; g = ($1 ~ /\|lib-/) ? 2 : 1 } n[$1] > g { print $2 }'
}

# Incremental caches to drop under <profile> (one per line). PURE on the tree, like a_jeter. 🛑 rustc writes one
# `incremental/<crate>-<hash>/` per build recipe and cargo NEVER removes the old ones (measured 05/12/2026: 200 folders,
# 3 257 of the zone's 5 585 Mio, 7 for coquille_settings alone ⇒ « No space left » on every socle change). For each
# `coquille*` crate we keep as many folders, newest first, as a_jeter keeps versions of its package; a cache dropped
# wrongly only costs one non-incremental rebuild of that crate, never a wrong result. Guard: 12-chantier.sh.
inc_a_jeter() {
  { versions "$1"/build/coquille*/ | versions_compilees
    find "$1"/incremental -mindepth 1 -maxdepth 1 -type d -name 'coquille*-*' -printf '%T@ %p/\n' 2>/dev/null \
      | LC_ALL=C sort -k1,1gr -k2,2 | awk '{ c = $2; sub(/\/$/, "", c); sub(/.*\//, "", c); sub(/-[^-]*$/, "", c)
                                           p = c; gsub(/_/, "-", p); print "I", c, p, $2 }'; } \
  | awk '$1 == "C" { v[$2] = $3; next } { n[$2]++ } n[$2] > v[$3] + 0 { print $4 }'
}

# Versions of each package that rustc COMPILED with incremental (lib, bin, tests), from `versions` lines on stdin:
# "C <package> <count>". 🛑 The build script's two folders (`build-script-…` compiled, `run-build-script-…` its output)
# are NOT versions of the crate: counted, they kept two dead caches per crate (measured 05/12/2026: i18n_build.rs in 14
# crates ⇒ 4 folders counted, 2 alive). A version without a fingerprint (« autre ») is not compiled either.
versions_compilees() {
  awk '{ p = $3; sub(/\/[^\/]*\/$/, "", p); sub(/.*\//, "", p); print p, $2 }' \
  | grep -vE ' (build-script-|run-build-script-)' \
  | awk '{ s[$1] } $2 != "autre" { n[$1]++ } END { for (p in s) print "C", p, n[p] + 0 }'
}

# Fingerprint of the crate GRAPH (every Cargo.toml + Cargo.lock). PURE on the tree. 🛑 A changed manifest (a dependency
# or a feature added) changes the hash of every crate above it: cargo then builds a WHOLE new generation of our crates
# beside the old one, and the old one is only evicted AFTER cargo ⇒ « No space left » in the middle of the build
# (measured 05/12/2026: 4 452 ⇒ 5 943 Mio, zone of 5 960, one coquille-i18n line added to crates/pw). So BEFORE cargo,
# a changed graph drops our crates' artifacts (third-party libraries untouched): the build that follows would have
# rebuilt them anyway. Guard: 12-chantier.sh.
# Crate graph fingerprint of a workspace (default: this one). 🛑 Comment and blank lines are NOT the graph: hashing
# them dropped all our compiled crates for a translated comment (05/12/2026; cargo itself ignores them). Guard 12.
graphe() {
  cat "${1:-$ici}/Cargo.toml" "${1:-$ici}/Cargo.lock" "${1:-$ici}"/crates/*/Cargo.toml \
    | grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' | sha256sum | cut -c1-16
}

# 🛑 The D: archive carries ONLY the THIRD-PARTY libraries (30/11/2026, measured: our crates = 1,980 of the workshop's
#    2,737 MiB, 707 MB archive rewritten at each added crate). Our `coquille*` crates recompile in seconds and
#    change at each change: keeping them rewrote the SSD for nothing. If you add a folder of OUR products to the
#    workshop, you MUST add it here (guard 12-chantier.sh: no coquille member in the archive).
EXCLUS="--exclude=debug/build/coquille* --exclude=debug/deps/*coquille* --exclude=debug/.fingerprint/coquille*
  --exclude=debug/coquille --exclude=debug/coquille.d --exclude=debug/incremental"
# archiver <folder> [cargo profile folder, debug by default]
archiver() { tar -C "$1" $(printf '%s ' "$EXCLUS" | sed "s#=debug/#=${2:-debug}/#g") -cf - "${2:-debug}"; }

# What decides the third-party libraries, and NOTHING else (PURE on the given folder): third-party packages of Cargo.lock
# (blocks with `source`), dependency and profile lines of the Cargo.toml files OUTSIDE our crates (sorted, without duplicate:
# one more crate pulling `slint` like the others changes nothing), rustc, flags.
entree_empreinte() {
  awk 'BEGIN { RS = "" } /\nsource = / { print }' "$1/Cargo.lock"
  for f in "$1/Cargo.toml" "$1"/crates/*/Cargo.toml; do
    awk '/^\[/ { s = $0; next } s ~ /dependencies|profile/ && NF && $0 !~ /^coquille/ { print s " " $0 }' "$f"
  done | sort -u
}
empreinte() {
  { entree_empreinte "$ici"; rustc -vV; echo "${CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_RUSTFLAGS:-}"; } \
    | sha256sum | cut -d' ' -f1
}
# The package's libraries depend on makepkg's own flags too, and on the PKGBUILD's.
empreinte_paquet() {
  { entree_empreinte "$ici"; rustc -vV; cat /etc/makepkg.conf /etc/makepkg.conf.d/*.conf 2>/dev/null; grep RUSTFLAGS "$ici/PKGBUILD"; } \
    | sha256sum | cut -d' ' -f1
}

# 🛑 ORPHAN LOOP (measured on 02/12/2026): a file of R: deleted while a loop holds it keeps its space
#    on NTFS as long as the loop lives (`losetup -a`: « (deleted) »; 6 GB lost twice, 1 GB replayed then given back at
#    detachment). Every NON-mounted loop on a file of the image's folder is detached BEFORE mounting, deleting or
#    recreating the image. DO NOT remove (guard 88).
# 🛑 SPARSE IMAGE (measured on 06/12/2026): R: is a RAM disk (RamDyn) that commits EVERY allocated byte of its files.
#    `truncate` through drvfs allocates the whole file (6,144 MiB committed for 3,436 used: compilations cut by the
#    commit floor of compiler.ps1, code 7, three times in a row). Flagged sparse by Windows BEFORE it gets its size, the
#    same image costs what ext4 writes (2 GiB formatted = 98 MiB). drvfs refuses hole punching (fallocate -p:
#    « keep size mode is unsupported »), so blocks freed by ext4 never come back: `trop_alloue` redoes the image once
#    its allocation exceeds what the zone uses by `ECART_MIO` (libraries come back from D:, incremental cache lost
#    once). Linux reads the allocation itself (`stat %b` over drvfs = 0 on a fresh sparse file). DO NOT remove (guard 12).
ECART_MIO=2048
# 🛑 Not sparse ⇒ REFUSED, never allocated whole (06/12/2026: fsutil.exe not found under systemd-run, the image got
#    6 GiB of R:'s RAM, then `trop_alloue` redid it at every mount: our crates rebuilt from zero, 87 s). Guard 12.
creux() { image_creuse "$1" || { rm -f "$1"; echo "REFUSED: zone image cannot be made sparse (lieux.sh image_creuse): never allocated whole on R: (RAM)"; exit 9; }; }
alloue_mio() { echo $(( $(stat -c %b "$1") * 512 / 1048576 )); }
trop_alloue() { [ "$(alloue_mio "$ZONE_IMAGE")" -gt $(( $(df -m --output=used "$Z" | tail -1) + ECART_MIO )) ]; }

liberer_boucles() {
  losetup -l -n -O NAME,BACK-FILE | while read -r _b _f; do
    case "$_f" in "${ZONE_IMAGE%/*}"/*) findmnt -n -S "$_b" > /dev/null || losetup -d "$_b";; esac
  done
}

# 🛑 A HALF-RESTORED ZONE IS DROPPED AT ONCE (20/12/2026): `.restauration` still there = a restore was killed (at the
#    build's ceiling): its GBs are garbage that no lease declares. Dropped by `monter` (next build) AND by compiler.sh
#    the moment its `monter` fails: paid on 20/12, 4,025 MB of half-restored zone held in WSL with no lease while the
#    retried build waited 39 min for the very room it took. Under the EXCLUSIVE lock taken without waiting (a running
#    build holds it shared: kept, code 1). ONE copy, here. Guard 12.
jeter_demi() {
  [ -f "$Z/.restauration" ] || return 0
  exec 7> "$Z/.verrou"
  flock -n 7 || { echo "REFUSED: half-restored zone held by a running build: build again once it ends"; return 1; }
  find "$Z" -mindepth 1 -maxdepth 1 ! -name .verrou ! -name .restauration -exec rm -rf {} +
  rm -f "$Z/.restauration"; exec 7>&-
  mkdir -p "$Z/tmp"
  echo "half-restored zone dropped (a restore was killed): its memory given back"
}
# 🛑 « Does `monter` restore? » is decided HERE ONLY (zone without artifacts and a D: copy present): `monter` acts on
#    it and compiler.sh asks it again once it HOLDS the zone (`a-restaurer`). Paid on 20/12/2026 (pass 1797799739):
#    `rendre` (a probe asked the room) emptied the zone AFTER `monter` saw it full and BEFORE the build took its shared
#    lock; cargo rebuilt 82 crates, third-party ones included (56 s, rust step RED). Guard 12.
restauration_due() { [ -n "$D" ] && [ ! -d "$Z/debug" ] && { [ -f "$H" ] || [ -f "$A" ]; }; }
# Our crates' fingerprints dropped (third-party and incremental kept): ONE copy, for a tree switch (racine) and a clean
# rebuild (oublier-notres).
oublier_notres() {   # needs-lock: zone exclusive
  for profil in "$1"/*/; do
    rm -rf "$profil"build/coquille*/*/fingerprint "$profil".fingerprint/coquille*
  done
}
# 🛑 SSD (20/12/2026): every give-back rewrote the ~1 GB hot copy on D:, even when no build had touched the zone since it
#    was restored from that very copy (three give-backs in one evening). `$Z/.copie-a-jour` = « the zone IS the hot
#    copy »: written by `monter` right after restoring $H, removed by EVERY writer of the zone before it writes (racine
#    here, compiler.sh right after its lock loop: graphe, oublier-notres, cargo, evincer), emptied with the zone. NO CLOCK:
#    dates compared between WSL's clock and the D: file's (Windows) can drift. Proven on every interleaving by
#    tests/outils/zone-modele.py (guard 182).
COPIE_A_JOUR=.copie-a-jour
# 🛑 THE HOT COPY CARRIES THE SOURCES IT WAS BUILT FROM (23/12/2026, pass 1797994906: WSL restarted, zone restored in
#    5.6 s, then EVERY crate of ours and slint rebuilt, rust step cut at 60 s). cargo judges by dates, and the compile
#    folder ($ARBRE_COMPILE, in memory) had left with WSL: copied anew, every source was dated NOW. The folder is saved
#    beside the zone with its dates, put back before the mirror, and only a file whose content changed is stamped now.
#    🛑 Never a tree older than the zone it is paired with (an artifact built from another content would look fresh):
#    the old one is dropped FIRST, the new one written BEFORE the zone's copy; it is put back ONLY when the zone itself
#    is about to be restored. Being rewritten by a build at this instant (its lock taken) = no copy: time, never a
#    wrong build. `--format=posix`: dates kept to the nanosecond, a whole second would hide a change. Guard 180.
ARBRE_CHAUD=$D/arbre.tar.zst
garder_arbre() {
  [ -n "$D" ] || return 0
  rm -f "$ARBRE_CHAUD"
  [ -f "$ARBRE_COMPILE/.arbre-miroir" ] || return 0
  exec 6> "$ARBRE_COMPILE.verrou"
  if flock -n -s 6; then
    tar -cf - --format=posix -C "$ARBRE_COMPILE" . | zstd -1 -T0 -q > "$ARBRE_CHAUD.tmp" && mv -f "$ARBRE_CHAUD.tmp" "$ARBRE_CHAUD"
  fi
  exec 6>&-
}
case "${1:-}" in
a-restaurer)   # needs-lock: zone shared   (exit 0 when `monter` would restore the zone)
  restauration_due
  ;;
arbre-garder)   # the compile folder saved beside the hot copy (`rendre` does it itself)
  garder_arbre
  ;;
arbre-chaud)   # needs-lock: compile-folder exclusive   (compiler.sh, before it mirrors the sources)
  if [ ! -e "$ARBRE_COMPILE/.arbre-miroir" ] && restauration_due && [ -f "$H" ] && [ -f "$ARBRE_CHAUD" ]; then
    rm -rf "$ARBRE_COMPILE" "$ARBRE_COMPILE.chaud"; mkdir -p "$ARBRE_COMPILE.chaud"
    zstd -dcq "$ARBRE_CHAUD" | tar -x -C "$ARBRE_COMPILE.chaud" && mv -T "$ARBRE_COMPILE.chaud" "$ARBRE_COMPILE" \
      && echo "sources of the hot zone put back with their dates" || rm -rf "$ARBRE_COMPILE.chaud"
  fi
  ;;
poids-chaud)   # MiB `monter` would write now; nothing to restore = 0
  if restauration_due && [ -f "$H" ]; then cat "$H.mio" 2> /dev/null || echo 0; else echo 0; fi
  ;;
monter)
  frais=0
  # 🛑 GHOST ZONE (measured 2026-12-05): R: removed then put back (disque-ram retirer/remettre) leaves the zone mounted
  #    on a loop whose image no longer exists on the new R:: reads still come from the cache, the next write fails far
  #    from its cause. Image file gone while the zone is mounted ⇒ unmounted, loops freed, then mounted fresh below
  #    (libraries come back from D:). Guard 88.
  if [ -n "$ZONE_IMAGE" ] && mountpoint -q "$Z" && ! [ -f "$ZONE_IMAGE" ]; then
    umount -l "$Z"; liberer_boucles; echo "ghost zone dropped (image gone from R:): mounted again"
  fi
  if ! mountpoint -q "$Z" && [ -n "$ZONE_IMAGE" ]; then
    frais=1
    # 🛑 ZONE ON A DISK FILE (Windows, 02/12/2026): ext4 in a file of R:, loop-mounted. Size of the file
    #    = ceiling: the zone PHYSICALLY cannot exceed it. Survives WSL shutdown (the incremental cache too).
    #    Disposable cache: different size or mount refused ⇒ redone (the libraries come back from D:).
    #    lazy_itable_init=0: otherwise ext4lazyinit writes zeros in the background, hence fills R: (RAM) for nothing.
    mkdir -p "$Z"; liberer_boucles
    neuve() { liberer_boucles; rm -f "$ZONE_IMAGE"; creux "$ZONE_IMAGE"; truncate -s "${plafond}M" "$ZONE_IMAGE"
      mkfs.ext4 -q -F -m 0 -E lazy_itable_init=0,lazy_journal_init=0,nodiscard "$ZONE_IMAGE"; echo "new zone: $ZONE_IMAGE"; }
    [ -f "$ZONE_IMAGE" ] && [ "$(stat -c %s "$ZONE_IMAGE")" -eq $((plafond * 1048576)) ] || neuve
    mount -o loop,noatime "$ZONE_IMAGE" "$Z" 2>/dev/null || { neuve; mount -o loop,noatime "$ZONE_IMAGE" "$Z"; }
    # 🛑 DIRECT ACCESS of the loop (measured on 02/12): without it, WSL caches TWICE (files of the zone + blocks of the
    #    disk file): 4.9 GB of cache against 1.6; change 5.1 s against 5.6 (noise). DO NOT remove it.
    losetup --direct-io=on "$(findmnt -n -o SOURCE "$Z")"
    echo "zone mounted: $Z on $ZONE_IMAGE (${plafond} MiB at most, direct access)"
  elif ! mountpoint -q "$Z"; then
    [ "$(id -u)" = 0 ] || { echo "REFUSED: zone $Z not mounted and only root mounts it: its line goes in /etc/fstab (sh outils/chantier.sh fstab <uid> <gid>, written by installer.sh)"; exit 9; }
    frais=1
    mkdir -p "$Z"
    mount -t tmpfs -o "size=${plafond}m,mode=0755" tmpfs "$Z"
    echo "zone mounted: $Z (${plafond} MiB at most)"
  elif [ -n "$ZONE_IMAGE" ]; then
    [ "$(stat -c %s "$ZONE_IMAGE")" -eq $((plafond * 1048576)) ] || { umount "$Z"; exec sh "$0" monter; }
    # Allocation grown past the use (freed blocks never given back, see `creux`): image redone, mounted fresh.
    if trop_alloue; then
      echo "zone image: $(alloue_mio "$ZONE_IMAGE") MiB allocated for $(df -m --output=used "$Z" | tail -1) used: redone sparse"
      umount "$Z"; liberer_boucles; rm -f "$ZONE_IMAGE"; exec sh "$0" monter
    fi
  else
    # Ceiling changed since mounting: the zone follows (remount destroys nothing; refused if already fuller). Only
    # when the size differs: the user who builds on the OS cannot remount (06/12/2026, measured in the bench VM).
    # 🛑 On the OS the zone lives in RAM (tmpfs), NEVER on a disk (operator: builds never on an SSD). A disk folder
    #    mounted there (a machine too small to hold the zone in RAM: the 2 GB bench VM, 06/12/2026) is REFUSED by
    #    name, never built on: before, `remount,size=` failed on it with a misleading size message. Guard 12.
    fs=$(findmnt -n -o FSTYPE "$Z")
    [ "$fs" = tmpfs ] || { echo "REFUSED: zone $Z is on $fs, not in RAM: builds never live on a disk; this machine builds the coquille only with a tmpfs zone (chantier.sh fstab), so with the RAM to hold it (3.2 GB measured)"; exit 9; }
    if [ "$(df -m --output=size "$Z" | tail -1 | tr -d ' ')" -ne "$plafond" ]; then
      [ "$(id -u)" = 0 ] || { echo "REFUSED: zone $Z is not ${plafond} MiB (chantier.json): root remounts it (sudo sh outils/chantier.sh monter) and rewrites its /etc/fstab line (chantier.sh fstab)"; exit 9; }
      mount -o "remount,size=${plafond}m" "$Z"
    fi
  fi
  mkdir -p "$Z/tmp"
  # 🛑 Zone ALREADY mounted: only compiler.sh writes there and it evicts after each cargo ⇒ evicting here = 0.4 s for nothing
  # (02/12, empty compilation 4.8 s). Freshly mounted zone (image kept on R: from a previous session): evicted.
  [ $frais = 0 ] || sh "$0" evincer "$Z"
  # 🛑 A HALF RESTORE IS NEVER BUILT ON (09/12/2026): the restore runs under the build's memory ceiling (compiler.sh)
  #    and a kill there leaves truncated files whose dates say « fresh » to cargo. `.restauration` is written before
  #    the restore and removed after it: still there = the zone's content dropped (under the EXCLUSIVE lock, never
  #    under a build), then restored again. Guard 12.
  jeter_demi || exit 9
  # ⚠️ Both messages stay written out: guard 19 elects the bench's fresh-zone budget on « libraries restored ».
  # 🛑 THE RESTORE HOLDS THE ZONE EXCLUSIVE (20/12/2026, found by tests/outils/zone-modele.py): unlocked, a give-back
  #    (`rendre`) could empty the zone while tar was still writing it: a half zone WITH `debug`, never restored again,
  #    whose truncated files look « fresh » to cargo. The caller holds no lock here (compiler.sh opens fd 8 after
  #    monter); a running build holds it shared and the restore waits for its end (finite: forge's budget), then asks
  #    again whether it is still due. Guard 182.
  restaurer() {
    exec 9> "$Z/.verrou"; flock -w "$ATTENTE_MAX_S" -x 9 || abandon_verrou zone
    restauration_due || { exec 9>&-; echo "zone restored meanwhile by another build: nothing to restore"; return 1; }
    : > "$Z/.restauration"; s=$(date +%s%N)
    zstd -dcq "$1" | tar -x -C "$Z" || { echo "REFUSED: restore of $1 failed: the zone is dropped at the next build"; exit 9; }
    rm -f "$Z/.restauration"
    [ "$1" != "$H" ] || : > "$Z/$COPIE_A_JOUR"
    exec 9>&-
  }
  if restauration_due && [ -f "$H" ]; then
    restaurer "$H" &&
    echo "hot zone restored from D: in $(( ($(date +%s%N) - s) / 1000000 )) ms"
  elif restauration_due; then
    restaurer "$A" &&
    echo "libraries restored from D: in $(( ($(date +%s%N) - s) / 1000000 )) ms"
  fi
  exit 0   # « restored meanwhile by another build » (restaurer returned 1) is a ready zone, never a failed monter
  ;;
garder)   # needs-lock: zone shared
  [ -n "$D" ] || { echo "D: copy off"; exit 0; }
  e=$(empreinte)
  if [ -f "$D/.empreinte" ] && [ "$(cat "$D/.empreinte")" = "$e" ]; then echo "D: copy up to date"; exit 0; fi
  mkdir -p "$D"
  s=$(date +%s%N)
  archiver "$Z" | zstd -1 -T0 -q > "$A.tmp"
  mv -f "$A.tmp" "$A"
  echo "$e" > "$D/.empreinte"
  echo "D: copy rewritten (fingerprint changed): $(( $(stat -c %s "$A") / 1048576 )) MiB in $(( ($(date +%s%N) - s) / 1000000 )) ms"
  ;;
# THE INSTALLED PACKAGE'S LIBRARIES (28/12/2026): paquet.sh compiled in /dev/shm under uid 1000, which systemd-logind
# empties ~10 s after that account's last process: every package build redid every library (3 min 53). Same copy on D: as
# the zone's (third-party only, one file per profile, rewritten only if the fingerprint changes); nothing stays in RAM.
paquet-monter)   # paquet-monter <target folder> <profile>: libraries put back, only those of THIS fingerprint
  a=$D/paquet-$3.tar.zst
  if [ -z "$D" ] || [ ! -f "$a" ]; then echo "package libraries: no copy, compiled"; exit 0; fi
  # A copy of another fingerprint is left alone: restored, its dead versions would be copied again for ever.
  [ "$(cat "$a.empreinte" 2>/dev/null || true)" = "$(empreinte_paquet)" ] || { echo "package libraries: changed since the copy, compiled"; exit 0; }
  s=$(date +%s%N); mkdir -p "$2"
  # Half restored = dropped: a truncated library dated « fresh » would be trusted by cargo.
  zstd -dqc "$a" | tar -x -C "$2" && [ -d "$2/$3" ] || { rm -rf "${2:?}/$3"; echo "package libraries: copy unreadable, compiled"; exit 0; }
  echo "package libraries restored from D: in $(( ($(date +%s%N) - s) / 1000000 )) ms"
  ;;
paquet-garder)   # paquet-garder <target folder> <profile>: the copy, after a finished build
  [ -n "$D" ] || { echo "D: copy off"; exit 0; }
  a=$D/paquet-$3.tar.zst; e=$(empreinte_paquet)
  if [ -f "$a" ] && [ "$(cat "$a.empreinte" 2>/dev/null || true)" = "$e" ]; then echo "package libraries: copy up to date"; exit 0; fi
  mkdir -p "$D"; s=$(date +%s%N)
  # The mark goes first and comes back last: a copy cut in the middle is never believed.
  rm -f "$a.empreinte"; archiver "$2" "$3" | zstd -1 -T0 -q > "$a.tmp"; mv -f "$a.tmp" "$a"; echo "$e" > "$a.empreinte"
  echo "package libraries copied to D: $(( $(stat -c %s "$a") / 1048576 )) MiB in $(( ($(date +%s%N) - s) / 1000000 )) ms"
  ;;
taille)
  du -sm "$Z" | cut -f1
  ;;
# 🛑 IDLE ZONE GIVEN BACK (07/12/2026, operator: « the build zone is given back when no build runs »). Measured: a
#    mounted zone holds its tmpfs pages in WSL (vmmemWSL) for as long as WSL lives (1 h idle), plus the page cache of
#    what was read to fill it; emptied + host cache dropped: vmmemWSL 1,663 ⇒ 877 MB within seconds.
#    🛑 REVISED 18/12/2026 (operator: « if there is memory it stays; if not, that is automatic »): NO TIMER. `armer`
#    (called by compiler.sh after EVERY build, success or not) declares the zone to the memory door as a LEASE of its
#    size (bail_porte, lieux.sh: `admit hold --stops-when-idle`, ONE unit `chantier-bail`, replaced by each build).
#    The zone stays hot while the machine has room; the door runs `rendre` only when a request WAITS for room. Never
#    put back a fixed delay (the 10-min timer emptied a zone nobody needed back, then paid ~6 s to restore it). Known,
#    declared: a coquille build that itself waits for room may release its own zone (hot copy on D:, restored by
#    `monter` under the build's ceiling): time, never a wrong build.
#    `rendre` empties the zone's CONTENT (tmpfs gives the pages back at once, no root needed: works for the user who
#    builds on the OS), keeps the lock file, then drops the host cache (rendre_memoire_hote, lieux.sh). 🛑 NEVER empty
#    while a build runs: compiler.sh holds `$Z/.verrou` shared for the whole build, `rendre` takes it exclusive
#    WITHOUT waiting and, if taken, exits 3: admit then KEEPS the lease and declines the ask (the build that holds it
#    declares the lease again when it ends). Guard 12.
demi)   # drop a half-restored zone now (compiler.sh, its monter failed): never left unleased
  jeter_demi
  ;;
armer)
  u=; [ "$(id -u)" = 0 ] || u=--user
  systemctl $u stop chantier-rendre.timer 2> /dev/null || true   # the timer of before 18/12, if still armed
  systemctl $u stop chantier-rendre.service 2> /dev/null || true
  mountpoint -q "$Z" || { echo "build zone not mounted: no lease to declare"; exit 0; }
  mo=$(du -sm "$Z" | cut -f1)
  bail_porte chantier-bail "coquille build zone" "$mo" env "BIBLIOTHEQUES=$D" sh "$ici/outils/chantier.sh" rendre \
    && echo "build zone: $mo MiB leased at the memory door (given back only when a request needs the room)"
  ;;
rendre)
  mountpoint -q "$Z" || { echo "build zone not mounted: nothing to give back"; exit 0; }
  exec 8> "$Z/.verrou"
  flock -n -x 8 || { echo "build zone kept: a build holds it (its end declares the lease again)"; exit 3; }
  avant=$(du -sm "$Z" | cut -f1)
  if [ -n "$D" ] && [ -d "$Z/debug" ] && [ -f "$Z/.restauration" ]; then
    echo "hot copy on D: kept: the zone is only half restored (never copied over a whole one)"
  elif [ -n "$D" ] && [ -d "$Z/debug" ] && [ -f "$Z/$COPIE_A_JOUR" ] && [ -f "$H" ]; then
    echo "hot copy on D: up to date (the zone was restored from it and nothing wrote it since): not rewritten"
    [ -f "$D/programme.zst.d" ] || garder_programme_chaud "$Z" "$D"
  elif [ -n "$D" ] && [ -d "$Z/debug" ]; then
    mkdir -p "$D"; s=$(date +%s%N)
    # shellcheck disable=SC2046 # the zone's top entries, one word each (cargo's names have no space)
    # 🛑 `debug/incremental` INCLUDED (08/12/2026): excluded, a socle change after a give-back rebuilt our 17 crates
    #    cold, 26.4 s (bench rust step RED, 39.0 s for 20); with it 10.5 s. Cost measured: 578 MiB ⇒ 236 MiB zstd -1
    #    in 0.7 s, evicted to the kept versions before (evincer). NEVER exclude it again: guard 12.
    garder_arbre
    (cd "$Z" && tar -cf - --format=posix $(ls -A | grep -vx -e tmp -e .verrou)) | zstd -1 -T0 -q > "$H.tmp"
    mv -f "$H.tmp" "$H"; echo "$avant" > "$H.mio"
    garder_programme_chaud "$Z" "$D"
    echo "hot copy on D: $(( $(stat -c %s "$H") / 1048576 )) MiB in $(( ($(date +%s%N) - s) / 1000000 )) ms"
  fi
  find "$Z" -mindepth 1 -maxdepth 1 ! -name .verrou -exec rm -rf {} +
  rendre_memoire_hote
  echo "build zone given back: $avant MiB ⇒ $(du -sm "$Z" | cut -f1) MiB"
  ;;
fstab)   # fstab <uid> <gid>: SAME size as `monter` (chantier.json), owned by the user who builds
  case "${2:-}${3:-}" in ''|*[!0-9]*) echo "usage: chantier.sh fstab <uid> <gid>"; exit 2;; esac
  printf 'tmpfs %s tmpfs size=%sm,uid=%s,gid=%s,mode=0755,noatime,nofail 0 0\n' "$Z" "$plafond" "$2" "$3"
  ;;
graphe)   # needs-lock: zone shared   graphe [zone]: changed crate graph since the last build ⇒ our crates' artifacts dropped BEFORE cargo
  zone=${2:-$Z}
  g=$(graphe)
  if [ -f "$zone/.graphe" ] && [ "$(cat "$zone/.graphe")" != "$g" ]; then
    avant=$(du -sm "$zone" | cut -f1)
    for profil in "$zone"/*/; do
      rm -rf "$profil"build/coquille* "$profil".fingerprint/coquille* "$profil"incremental/coquille*
    done
    echo "build zone: crate graph changed, old generation removed ($avant ⇒ $(du -sm "$zone" | cut -f1) MiB)"
  fi
  echo "$g" > "$zone/.graphe"
  ;;
racine)   # racine <zone> <workspace>: our crates' freshness follows ONE tree   # needs-lock: zone exclusive
  # 🛑 MEASURED 18/12/2026 (sabotage 1797559367): our crates' sources sit OUTSIDE their package (`path =
  #    "../../src/x.rs"`), so cargo writes them ABSOLUTE in its fingerprints (`strings dep-test-lib-coquille_i18n` =
  #    /…/arch-config/coquille/src/i18n.rs) while their artifact hash ignores the tree's place: the bench's mutant
  #    copy (.git/assay/mutants) and the working tree share every artifact. A mutant of i18n.rs was judged « fresh »
  #    against the WORKING file, never compiled, called green; the other way, a working build could trust an artifact
  #    of the copy. A build from another tree drops OUR crates' fingerprints (third-party ones kept, incremental kept):
  #    cargo rebuilds ours once per switch. NEVER share them across trees again. Guard 12.
  #    No `.racine` = builder unknown (a zone from before this rule): dropped too; a zone fresh from the library copy
  #    has none of ours, nothing to drop. The hot copy (rendre) carries `.racine` with the artifacts it describes.
  zone=${2:-$Z}; arbre=${3:?usage: chantier.sh racine <zone> <workspace>}
  # ⚠️ `|| true` REQUIRED: this script runs under `set -e`, and a missing `.racine` made the assignment fail, so the
  #    script left with code 1 BEFORE dropping anything: an unknown builder was trusted (measured 18/12, guard 12).
  avant=$(cat "$zone/.racine" 2>/dev/null || true)
  if [ "$avant" != "$arbre" ]; then
    rm -f "$zone/$COPIE_A_JOUR"   # a writer of the zone drops « the zone IS the hot copy » before it writes (guard 182)
    oublier_notres "$zone"
    echo "build zone: built last from ${avant:-an unknown tree}, now from $arbre: our crates' fingerprints dropped"
  fi
  echo "$arbre" > "$zone/.racine"
  ;;
oublier-notres)   # needs-lock: zone exclusive   (a clean rebuild of OUR crates, zone restored)
  # 🛑 Asked by compiler.sh (COQUILLE_RECONSTRUIRE) once the zone is HELD, never by a marker written into the zone from
  #    outside: on 20/12/2026 (pass 1797802078) the clean rebuild wrote a fake `.racine`, the zone was given back and
  #    restored over it, nothing was rebuilt (0.92 s) and the speed line measured nothing. Guard 179.
  oublier_notres "${2:?usage: chantier.sh oublier-notres <zone>}"
  echo "build zone: clean rebuild asked: our crates' fingerprints dropped"
  ;;
graphe-empreinte)   # graphe-empreinte <workspace> : crate graph fingerprint (read by 12-chantier.sh, writes nothing)
  graphe "$2"
  ;;
inc-a-jeter)   # inc-a-jeter <profile> : incremental caches to drop (read by 12-chantier.sh, writes nothing)
  inc_a_jeter "$2"
  ;;
a-jeter)
  a_jeter "$2"
  ;;
membres)   # membres <zone> : what the archive would contain (read by 12-chantier.sh, writes nothing)
  archiver "$2" | tar -t
  ;;
entree-empreinte)   # entree-empreinte <folder> : text hashed by the fingerprint (read by 12-chantier.sh)
  entree_empreinte "$2"
  ;;
evincer)   # needs-lock: zone shared
  zone=${2:-$Z}
  avant=$(du -sm "$zone" | cut -f1)
  # Versions first, THEN the caches: a cache is kept per version that SURVIVED (counted after the first removal).
  a_jeter "$zone"/*/build/coquille*/ | while read -r d; do rm -rf "$d"; done
  for profil in "$zone"/*/; do
    [ -d "$profil/incremental" ] || continue
    inc_a_jeter "$profil" | while read -r d; do rm -rf "$d"; done
  done
  apres=$(du -sm "$zone" | cut -f1)
  [ "$avant" -gt "$apres" ] && echo "build zone: $((avant - apres)) MiB of stale versions removed ($avant ⇒ $apres MiB)"
  true
  ;;
*)
  echo "usage: chantier.sh monter|garder|paquet-monter|paquet-garder|taille|armer|rendre|evincer|graphe|racine|graphe-empreinte"; exit 2
  ;;
esac
