# Build workshop of the coquille: ceiling (outils/chantier.json, read by compiler.sh) present and that only goes
# DOWN (above: split; raised ONCE on 02/12 with its reason written in chantier.json); workshop never
# on R: seen through drvfs (29/11, measured: dashboard change 25.6 s on R:, 3.6 s on tmpfs): Windows = ext4 disk file
# of R: loop-mounted with DIRECT ACCESS (02/12: incremental change 5.1-5.6 s, WSL cache 1.6 GB instead of 4.9),
# OS = native tmpfs; the place is read in outils/lieux.sh ALONE.
# couvre: coquille/outils coquille/Cargo.toml coquille/Cargo.lock coquille/crates/*/Cargo.toml forge.conf
# sabotage: a give-back without armer, without the build lock, or ignoring it, a raised ceiling, a CARGO_TARGET_DIR put back on /mnt/r, an eviction that keeps everything, direct access removed, eviction after cargo removed, an incremental eviction that keeps everything, build-script folders counted as versions, a changed crate graph that keeps the old generation ; a process per version folder back in the eviction ; a zone image created fully allocated ; a disk zone accepted on the OS ; cargo under WSL without the door's ceiling ; a build allowed without a ceiling ; a scope not named after forge ; makepkg outside the door; a hot copy that drops debug/incremental ; the zone restore outside the door's ceiling ; cargo given the whole ceiling after a restore ; a half-restored zone kept ; a half zone left after a failed restore ; a build from another tree that keeps our fingerprints ; the restore rule not asked again under the lock ; the ask before the lock ; the restore rule copied into monter
. "$(dirname "$0")/commun.sh"
km=$(memo_cle $(find "$racine/coquille/outils" -type f | sort) "$racine/forge.conf" 2>/dev/null)-$(git -c safe.directory='*' -C "$racine" rev-parse HEAD:coquille/outils/chantier.json 2>/dev/null)-$(grep -qi microsoft /proc/version 2>/dev/null && [ -d /mnt/r ] && echo wsl-r)
if memo_lire 12-chantier "$km" > /dev/null; then ok "chantier: kept verdict (same build tools, HEAD ceiling and system)"; exit $rouge; fi
plafond_de() { sed -n 's/.*"plafond_mio": *\([0-9]*\).*/\1/p' "$1"; }
monte() { [ -n "$2" ] && [ -n "$1" ] && [ "$1" -gt "$2" ]; }
# Sabotaged copy of chantier.sh that RUNS (lieux.sh and chantier.json beside it, as in the repo): a copy that cannot
# even start looks red for the wrong reason (05/12/2026: the sabotages below ran a copy dying on a missing lieux.sh).
# Prints nothing if the sed changed nothing. `lance` = run it, and fail if it did not end normally.
sabote() { s=$(mktemp -d); mkdir -p "$s/outils"; cp "$racine/coquille/outils/lieux.sh" "$racine/coquille/outils/chantier.json" "$s/outils/"
  sed "$1" "$racine/coquille/outils/chantier.sh" > "$s/outils/chantier.sh"
  grep -qvxFf "$racine/coquille/outils/chantier.sh" "$s/outils/chantier.sh" && echo "$s/outils/chantier.sh"; }
lance() { [ -n "$1" ] && f=$1 && shift && sh "$f" "$@" 2>/dev/null; }
p=$(plafond_de "$racine/coquille/outils/chantier.json")
t=$(mktemp); git -c safe.directory='*' -C "$racine" show HEAD:coquille/outils/chantier.json > "$t" 2>/dev/null; avant=$(plafond_de "$t"); rm -f "$t"
[ -n "$p" ] && ! monte "$p" "$avant" && ok "coquille: workshop ceiling $p MiB (only goes down)" \
  || ko "coquille: workshop ceiling missing or raised ($p, before ${avant:-none}): split, never raise"
monte 4000 3584 && ok "workshop ceiling guard seen red on a sabotage" || ko "workshop ceiling guard BLIND"
chantier_drvfs() { grep -nE 'CARGO_TARGET_DIR=/mnt/[a-z]/|cargo-target' "$1" | grep -v '^[0-9]*:[[:space:]]*#'; grep -q 'chantier.sh monter' "$1" || echo "chantier.sh monter absent"; }
c="$racine/coquille/outils/compiler.sh"
[ -z "$(chantier_drvfs "$c")" ] && ok "coquille: workshop in the tmpfs zone (chantier.sh), never on /mnt/r" \
  || ko "coquille: build workshop outside the tmpfs zone: $(chantier_drvfs "$c" | head -c 200)"
t=$(mktemp); sed 's|CARGO_TARGET_DIR=$zone|CARGO_TARGET_DIR=/mnt/r/cargo-target/coquille|' "$c" > "$t"
[ -n "$(chantier_drvfs "$t")" ] && ok "tmpfs workshop guard seen red on a sabotage" || ko "tmpfs workshop guard BLIND"; rm -f "$t"
# PC never starved (06/12/2026): under Windows, cargo runs in WSL under the ceiling the memory door counted
# (ADMIT_CEILING_MB, a systemd scope without swap); no ceiling = refused. ONE copy: sous_plafond_porte of lieux.sh,
# called by compiler.sh (cargo) and paquet.sh (makepkg).
lieux_c=$racine/coquille/outils/lieux.sh
admission() { s=$(grep -v '^[[:space:]]*#' "$1")
  printf '%s\n' "$s" | grep -qF "case \${ADMIT_CEILING_MB:-} in ''|*[!0-9]*)" && printf '%s\n' "$s" | grep -F 'ADMIT_CEILING_MB' | grep -qF 'return 11' || { echo "sous_plafond_porte no longer refuses a build without the door's ceiling"; return; }
  printf '%s\n' "$s" | grep -F 'systemd-run --scope' | grep -F -- '--property="MemoryMax=${ADMIT_CEILING_MB}M"' | grep -qF -- '--property=MemorySwapMax=0' || { echo "a heavy job no longer runs under the door's ceiling in WSL"; return; }
  # The scope named by forge (FORGE_WSL_SCOPE): the door reads its memory, never counts it twice (09/12/2026).
  printf '%s\n' "$s" | grep -qF '*) _spp_unite=$FORGE_WSL_SCOPE ;;' || { echo "sous_plafond_porte no longer names its scope after forge (FORGE_WSL_SCOPE): counted twice by the door"; return; }
  grep -v '^[[:space:]]*#' "${2:-$c}" | grep -qF 'sous_plafond_porte env "$@" /usr/bin/time -q -f %M -o "$pic" cargo $commande' || { echo "compiler.sh runs cargo outside sous_plafond_porte (or without its peak measured)"; return; }
  # The zone's restore (up to 3.6 GB from D:) is a heavy job: under the same ceiling, cargo gets what it left (09/12/2026).
  grep -v '^[[:space:]]*#' "${2:-$c}" | grep -qF 'sous_plafond_porte env "BIBLIOTHEQUES=${BIBLIOTHEQUES:-}" sh outils/chantier.sh monter' || { echo "compiler.sh restores the zone outside the door's ceiling"; return; }
  grep -v '^[[:space:]]*#' "${2:-$c}" | grep -qF 'ADMIT_CEILING_MB=$(( ADMIT_CEILING_MB > recharge ? ADMIT_CEILING_MB - recharge : 1 ))' || { echo "compiler.sh gives cargo the whole ceiling after a restore: build + restore pass what the door counted"; return; }
  grep -v '^[[:space:]]*#' "${3:-$racine/coquille/outils/paquet.sh}" | grep -qF 'sous_plafond_porte "$@" sh -c' || echo "paquet.sh runs makepkg outside sous_plafond_porte"; }
[ -z "$(admission "$lieux_c")" ] && ok "coquille: under Windows cargo and makepkg run only under the ceiling the memory door counted" || ko "coquille: $(admission "$lieux_c")"
t=$(mktemp); sed 's/--property="MemoryMax=${ADMIT_CEILING_MB}M" //' "$lieux_c" > "$t"
[ -n "$(admission "$t")" ] && ok "door ceiling guard seen red on the ceiling removed" || ko "door ceiling guard BLIND"
sed "s/(ADMIT_CEILING_MB): build only through compiler.ps1 or forge.\"; return 11/(ADMIT_CEILING_MB)\"/" "$lieux_c" > "$t"
[ -n "$(admission "$t")" ] && ok "door ceiling guard seen red on the refusal removed" || ko "door ceiling guard BLIND to a build without ceiling"
sed 's/\*) _spp_unite=\$FORGE_WSL_SCOPE ;;/*) ;;/' "$lieux_c" > "$t"
[ -n "$(admission "$t")" ] && ok "door ceiling guard seen red on a scope not named after forge" || ko "door ceiling guard BLIND to a scope the door cannot read"
sed 's/^sous_plafond_porte env "BIBLIOTHEQUES/env "BIBLIOTHEQUES/' "$c" > "$t"
[ -n "$(admission "$lieux_c" "$t")" ] && ok "door ceiling guard seen red on the zone restore outside the door" || ko "door ceiling guard BLIND to the zone restore"
sed 's/ADMIT_CEILING_MB - recharge/ADMIT_CEILING_MB/' "$c" > "$t"
[ -n "$(admission "$lieux_c" "$t")" ] && ok "door ceiling guard seen red on cargo given the whole ceiling after a restore" || ko "door ceiling guard BLIND to restore + build"
sed 's/sous_plafond_porte "\$@" sh -c/sh -c/' "$racine/coquille/outils/paquet.sh" > "$t"
[ -n "$(admission "$lieux_c" "$c" "$t")" ] && ok "door ceiling guard seen red on makepkg outside the door" || ko "door ceiling guard BLIND to makepkg outside the door"; rm -f "$t"
# forge cannot see inside WSL (08/12/2026: the zone's 2.6 GB of tmpfs read as « 2 531 MB a job », ONE job, 2 min 50 s):
# compiler.sh REPORTS its biggest rustc and the zone's growth, both keys of forge's parse_report, the growth by df
# (instant; du walks every file at every build).
rapport() { s=$(grep -v '^[[:space:]]*#' "$1")
  for k in process-peak-mb ram-disk-mb ram-disk-free-mb rebuilt-units; do printf '%s\n' "$s" | grep -F 'FORGE_REPORT' | grep -qF "$k" || { echo "compiler.sh no longer reports $k to forge"; return; }; done
  printf '%s\n' "$s" | grep -qE 'df -Pm "\$zone"' || echo "compiler.sh measures the zone's growth without df"; }
[ -z "$(rapport "$c")" ] && ok "coquille: compiler.sh reports one job's cost and its RAM disk to forge" || ko "coquille: $(rapport "$c")"
t=$(mktemp); sed 's/ram-disk-mb/disk/' "$c" > "$t"
[ -n "$(rapport "$t")" ] && ok "forge report guard seen red on a key renamed" || ko "forge report guard BLIND"
sed 's/df -Pm "\$zone"/du -sm "$zone"/' "$c" > "$t"
[ -n "$(rapport "$t")" ] && ok "forge report guard seen red on du" || ko "forge report guard BLIND to du"; rm -f "$t"
# 22/12/2026: 0 units to rebuild, and forge asked a whole compilation's 3.6 GB: compiler.sh COUNTS what cargo wrote,
# `refaites` EXECUTED on a small zone: a unit whose FILE is newer than the mark counts once, an old one never, in both of
# cargo's layouts (23/12/2026: cargo 1.100 moved its records, every build said 0); a zone with no record says nothing.
unites_dites() { l=$(grep '^refaites() {' "$1"); [ -n "$l" ] || { echo "refaites gone from compiler.sh"; return; }
  z=$(mktemp -d); mkdir -p "$z/debug/deps"; touch "$z/mark"; vide=$(zone=$z depart=$z/mark sh -c "$l"'; refaites')
  mkdir -p "$z/debug/.fingerprint/a-1" "$z/debug/.fingerprint/b-2" "$z/debug/build/c/3/fingerprint" "$z/debug/build/c/4/fingerprint"
  touch -d '1 hour ago' "$z/debug/build/c/3/fingerprint/x" "$z/debug/build/c/4/fingerprint/x"
  touch -d '1 hour ago' "$z/debug/.fingerprint/a-1/x" "$z/debug/.fingerprint/b-2/x"; touch -d '1 minute ago' "$z/mark"
  n0=$(zone=$z depart=$z/mark sh -c "$l"'; refaites'); touch "$z/debug/.fingerprint/a-1/x" "$z/debug/.fingerprint/a-1/y" "$z/debug/deps/lib"
  n1=$(zone=$z depart=$z/mark sh -c "$l"'; refaites')
  touch "$z/debug/build/c/3/fingerprint/x" "$z/debug/build/c/3/fingerprint/y"; n2=$(zone=$z depart=$z/mark sh -c "$l"'; refaites'); rm -rf "$z"
  [ "$n0/$n1/$n2/$vide" = 0/1/2/ ] || echo "compiler.sh counts $n0/$n1/$n2/$vide rebuilt units, expected 0/1/2/ (none said without a record)"
  avant "$1" 'depart=[$][(]mktemp[)]' 'unites=[$][(]refaites[)]' || echo "compiler.sh counts its units without a mark laid before cargo"; }
# 23/12/2026: what a build writes to the zone is what the kernel charged to it, `ecrit_mb` EXECUTED: charged pages when
# the scope says them, the zone's growth otherwise; the restore counted when stopped at the ceiling, never on a success.
ecrit_dit() { l=$(grep '^ecrit_mb() {' "$1"); [ -n "$l" ] || { echo "ecrit_mb gone from compiler.sh"; return; }
  e=$(sh -c "$l"'; recharge=10 avant=500 apres=510 code=12 PLAFOND_SHMEM_MB=300; ecrit_mb; code=0; ecrit_mb; PLAFOND_SHMEM_MB=; ecrit_mb; apres=540; ecrit_mb; code=12; ecrit_mb' | tr '\n' ' ')
  [ "$e" = "310 300 0 30 40 " ] && grep -q '^[^#]*rapporter "$pic_mb" "$(ecrit_mb)"' "$1" || echo "compiler.sh reports a disk of « $e », expected « 310 300 0 30 40 »"; }
d=$(ecrit_dit "$c"); [ -z "$d" ] && ok "coquille: compiler.sh reports the RAM disk pages charged to its build" || ko "coquille: $d"
t=$(mktemp); sed 's/if \[ -n "\${PLAFOND_SHMEM_MB:-}" \]/if false/' "$c" > "$t"
[ -n "$(ecrit_dit "$t")" ] && ok "written disk guard seen red on the zone's growth alone" || ko "written disk guard BLIND"
sed 's/; \[ "\$code" -ne 0 \] || r=0;/;/' "$c" > "$t"
[ -n "$(ecrit_dit "$t")" ] && ok "written disk guard seen red on a restore counted as written" || ko "written disk guard BLIND to a counted restore"; rm -f "$t"
d=$(unites_dites "$c"); [ -z "$d" ] && ok "coquille: compiler.sh says how many units it rebuilt" || ko "coquille: $d"
t=$(mktemp); sed 's/ -newer "\$depart"//' "$c" > "$t"
unites_dites "$t" | grep -q 'expected 0/1' && ok "rebuilt units guard seen red on a count of every unit" || ko "rebuilt units guard BLIND"
sed "s| -o -path '[*]/build/[*]/[*]/fingerprint/[*]'||" "$c" > "$t"
unites_dites "$t" | grep -q 'expected 0/1' && ok "rebuilt units guard seen red on cargo's new layout unread" || ko "rebuilt units guard BLIND to cargo's new layout"; rm -f "$t"
# Zone on a disk file (Windows): direct access (otherwise double cache), no lazy initialisation (otherwise ext4
# fills R: with zeros in the background), and the place comes from lieux.sh (OS: empty = tmpfs).
zone_image() { s=$(grep -v '^[[:space:]]*#' "$1")
  for m in 'losetup --direct-io=on' 'lazy_itable_init=0' 'outils/lieux.sh' 'creux "$ZONE_IMAGE"; truncate' 'if trop_alloue; then'; do has "$s" "$m" || echo "missing « $m »"; done
  # 🛑 NEVER on R: (06/12/2026: RamDyn keeps freed RAM, outside any hard ceiling: PC crashed twice). Both branches tmpfs.
  [ "$(grep -c '^  ZONE_IMAGE=$' "$2")" -ge 2 ] && ! grep -q '^[^#]*ZONE_IMAGE=[^ ]*/mnt/' "$2" || echo "lieux.sh: workshop zone outside WSL's hard memory ceiling (ZONE_IMAGE must be empty = tmpfs on Windows AND on the OS, never on /mnt)"; }
ch="$racine/coquille/outils/chantier.sh"; li="$racine/coquille/outils/lieux.sh"
[ -z "$(zone_image "$ch" "$li")" ] && ok "coquille: zone in tmpfs under WSL's hard ceiling (never R:), image code kept sparse and direct" \
  || ko "coquille: workshop zone: $(zone_image "$ch" "$li" | tr '\n' ' ')"
t=$(mktemp); sed 's|^  ZONE_IMAGE=$|  ZONE_IMAGE=/mnt/r/chantier-coquille.ext4|' "$li" > "$t"
[ -n "$(zone_image "$ch" "$t")" ] && ok "zone guard seen red on the zone put back on R:" || ko "zone guard BLIND to the zone on R: (RAM never given back)"; rm -f "$t"
# A restore killed at the ceiling leaves truncated files cargo takes for fresh: marked, dropped at the next mount.
demi() { s=$(grep -v '^[[:space:]]*#' "$1")
  for m in ': > "$Z/.restauration"' 'rm -f "$Z/.restauration"' '[ -f "$Z/.restauration" ] || return 0' '  jeter_demi || exit 9' '! -name .verrou ! -name .restauration -exec rm -rf {} +'; do printf '%s\n' "$s" | grep -qF -- "$m" || echo "missing « $m »"; done; }
[ -z "$(demi "$ch")" ] && ok "coquille: a half-restored zone is dropped, never built on" || ko "coquille: half restore: $(demi "$ch" | tr '\n' ' ')"
t=$(mktemp); sed '/! -name .verrou ! -name .restauration -exec rm -rf/d' "$ch" > "$t"
[ -n "$(demi "$t")" ] && ok "half restore guard seen red on the drop removed" || ko "half restore guard BLIND"; rm -f "$t"
# 20/12: a restore killed at the ceiling held 4 GB unleased while the retried build waited for that room: compiler.sh
# drops the half zone the moment its monter fails, measured first (forge's report), never left for « the next build ».
demi_tot() { awk '!/^[[:space:]]*#/ && index($0, "recharge=$(( $(occupe") { r = NR }
  !/^[[:space:]]*#/ && index($0, "[ \"$code\" -eq 0 ] || sh outils/chantier.sh demi") { d = NR }
  !/^[[:space:]]*#/ && index($0, "-ne \"$CODE_PLAFOND\" ]") { p = NR }
  END { if (!(r && d && p && r < d && d < p)) print "compiler.sh does not drop a half-restored zone right after a failed monter (measured first, before any exit)" }' "$1"
  grep -q '^demi)' "$ch" || echo "chantier.sh has no demi command"; }
[ -z "$(demi_tot "$c")" ] && ok "coquille: a failed restore gives its memory back at once" || ko "coquille: $(demi_tot "$c")"
t=$(mktemp); sed '/sh outils\/chantier.sh demi/d' "$c" > "$t"
[ -n "$(demi_tot "$t")" ] && ok "half restore guard seen red on compiler.sh keeping the half zone" || ko "half restore guard BLIND to a half zone left unleased"; rm -f "$t"
# 23/12 (pass 1797994906): 3 906 MB given, 3 872 restored, cargo killed at the 34 left. compiler.sh says so BEFORE the
# restore. Its block EXECUTED with a stand-in chantier.sh: too small = code 12 and the weight reported, enough = goes on.
serre() { d=$(mktemp -d); mkdir "$d/outils"; echo 'echo 3872' > "$d/outils/chantier.sh"
  bloc=$(sed -n '/^RESTE_MB=/,/^sous_plafond_porte env/p' "$1" | sed '$d')
  (cd "$d" && ADMIT_CEILING_MB=$2 CODE_PLAFOND=12 sh -c "rapporter() { echo \"disk \$2\"; }
$bloc
echo went-on-7c2" | grep -o -e '^disk 3872' -e '^went-on-7c2'); rm -rf "$d"; }
[ "$(serre "$c" 3906)" = "disk 3872" ] && [ "$(serre "$c" 13438)" = went-on-7c2 ] && ok "coquille: a ceiling the restore alone would fill is said before the restore" \
  || ko "coquille: small ceiling « $(serre "$c" 3906) », big one « $(serre "$c" 13438) » (want « disk 3872 », « went-on-7c2 »)"
t=$(mktemp); sed 's/^RESTE_MB=.*/RESTE_MB=0/' "$c" > "$t"
[ "$(serre "$t" 3906)" = "disk 3872" ] && ko "small ceiling guard BLIND" || ok "small ceiling guard seen red when cargo's room is not counted"; rm -f "$t"
# 20/12 (pass 1797799739): rendre emptied the zone between monter (« full ») and the build's shared lock: 82 crates
# rebuilt. compiler.sh asks the restore rule AGAIN once it holds the lock, inside its loop; the rule has ONE copy.
reprise() { awk '!/^[[:space:]]*#/ && /^while :; do$/ { w = NR }
  !/^[[:space:]]*#/ && /^flock -w "\$ATTENTE_MAX_S" -s 8 \|\| abandon_verrou zone$/ { f = NR }
  !/^[[:space:]]*#/ && index($0, "sh outils/chantier.sh a-restaurer") && index($0, "if ") { a = NR }
  !/^[[:space:]]*#/ && index($0, "exec 8>&-; continue") { c = NR }
  END { if (!(w && f && a && c && w < f && f < a && a <= c)) print "compiler.sh does not ask the restore rule again once it holds the zone (emptied between restore and build)" }' "$1"
  n=$(grep -v '^[[:space:]]*#' "$2" | grep -cF '! -d "$Z/debug"'); [ "$n" -eq 1 ] || echo "chantier.sh restore rule written $n times (restauration_due, one copy)"
  grep -q '^a-restaurer)' "$2" || echo "chantier.sh has no a-restaurer command"; }
[ -z "$(reprise "$c" "$ch")" ] && ok "coquille: a zone emptied between its restore and the build is restored again" || ko "coquille: $(reprise "$c" "$ch" | tr '\n' ' ')"
t=$(mktemp); sed '/sh outils\/chantier.sh a-restaurer/d' "$c" > "$t"
[ -n "$(reprise "$t" "$ch")" ] && ok "restore-again guard seen red on the second ask removed" || ko "restore-again guard BLIND"; rm -f "$t"
t=$(mktemp); sed 's/^flock -w "$ATTENTE_MAX_S" -s 8 || abandon_verrou zone$/: no lock/' "$c" > "$t"
[ -n "$(reprise "$t" "$ch")" ] && ok "restore-again guard seen red on the ask before the lock" || ko "restore-again guard BLIND to an ask outside the lock"; rm -f "$t"
t=$(mktemp); sed 's/  if restauration_due && \[ -f "\$H" \]; then/  if [ ! -d "$Z\/debug" ] \&\& [ -f "$H" ]; then/' "$ch" > "$t"
[ -n "$(reprise "$c" "$t")" ] && ok "restore-again guard seen red on the rule copied into monter" || ko "restore-again guard BLIND to a copied restore rule"; rm -f "$t"
t=$(mktemp); sed 's/losetup --direct-io=on/losetup/' "$ch" > "$t"
[ -n "$(zone_image "$t" "$li")" ] && ok "zone guard seen red on direct access removed" || ko "zone guard BLIND"; rm -f "$t"
t=$(mktemp); sed 's/creux "$ZONE_IMAGE"; truncate/truncate/' "$ch" > "$t"
[ -n "$(zone_image "$t" "$li")" ] && ok "zone guard seen red on a fully allocated image (06/12: 6 GiB of RAM for 3.4 used)" || ko "zone guard BLIND to a non-sparse image"; rm -f "$t"
# Sparse flag set WITHOUT any Windows PATH, as in a systemd-run unit (06/12: bare fsutil.exe not found, zone wiped).
# Run for real on a file of R:; sabotage = the bare name, must fail the same way. Windows only (R: present).
creuse_sans_path() { env -i PATH=/usr/bin:/bin sh -c ". '$1'; f=\${ZONE_IMAGE%/*}/tmp/creux-garde.\$\$; mkdir -p \${f%/*}; image_creuse \$f; c=\$?; rm -f \$f; exit \$c" > /dev/null 2>&1; }
if grep -q '^  ZONE_IMAGE=/mnt/r/' "$li" && grep -qi microsoft /proc/version 2>/dev/null && [ -d /mnt/r ]; then
  creuse_sans_path "$li" && ok "zone image made sparse with no Windows PATH (systemd-run)" || ko "zone image: image_creuse fails without a Windows PATH (lieux.sh: Windows tools by absolute path)"
  t=$(mktemp); sed 's|"$SYSTEM32/fsutil.exe"|fsutil.exe|' "$li" > "$t"
  creuse_sans_path "$t" && ko "sparse guard BLIND to a bare fsutil.exe" || ok "sparse guard seen red on a bare fsutil.exe"; rm -f "$t"
fi
# Eviction of stale versions (29/11/2026: zone FULL, no eviction, up to 10 versions per crate): on a
# fake tree with cargo FINGERPRINTS (01/12: kind read in `fingerprint/`), the oldest go: 2 `lib-`,
# 1 of each other kind (test executable, integration test, without fingerprint) kept, the recent ones stay.
t=$(mktemp -d); p="$t/debug/build/coquille-x"; n=0
fabrique() { n=$((n+1)); mkdir -p "$p/$1$n/out" "$p/$1$n/fingerprint"; case $1 in r) k=lib-x ;; e) k=test-lib-x ;; i) k=test-integration-test-y ;; *) k= ;; esac
  [ -n "$k" ] && : > "$p/$1$n/fingerprint/$k" && : > "$p/$1$n/fingerprint/dep-$k" && : > "$p/$1$n/fingerprint/$k.json"; touch -d "@$((1700000000 + n))" "$p/$1$n"; }
for k in r r r r e e e i i a a; do fabrique $k; done
jetes=$(sh "$racine/coquille/outils/chantier.sh" a-jeter "$p" | xargs -n1 basename | sort | tr '\n' ' ')
[ "$jetes" = "a10 e5 e6 i8 r1 r2 " ] && ok "coquille: workshop eviction (one version per kind, two libraries; old ones dropped)" \
  || ko "coquille: workshop eviction wrong (dropped: « $jetes », expected a10 e5 e6 i8 r1 r2)"
zone=$t; { flock -n -s 8 && sh "$racine/coquille/outils/chantier.sh" evincer "$t" >/dev/null; } 8>"$zone/.verrou"   # its caller holds the zone (needs-lock)
[ ! -d "$p/r1" ] && [ ! -d "$p/e6" ] && [ -d "$p/r4" ] && [ -d "$p/e7" ] && [ -d "$p/i9" ] && ok "coquille: evicting REALLY removes (measured on the tree)" || ko "coquille: evicting removed nothing"
S=$(sabote 's/n\[\$1\] > g {/n[$1] > 99 {/')
r=$(lance "$S" a-jeter "$p") && [ "$(echo "$r" | grep -c .)" -lt 3 ] && ok "eviction guard seen red on a sabotage" || ko "eviction guard BLIND"
rm -rf "$t"
# Incremental caches (05/12/2026: 200 folders, 3 257 of 5 585 Mio, zone full on every socle change): as many kept per
# crate as COMPILED versions of its package (the build script's two folders are not versions), newest first; a crate
# whose package is gone keeps none.
t=$(mktemp -d); n=0
for v in v1:lib-coquille_x v2:lib-coquille_x b1:build-script-build-script-i18n_build r1:run-build-script-build-script-i18n_build; do
  mkdir -p "$t/debug/build/coquille-x/${v%%:*}/fingerprint"; : > "$t/debug/build/coquille-x/${v%%:*}/fingerprint/${v#*:}"
done
for c in coquille_x coquille_x coquille_x coquille_x coquille_y; do n=$((n+1)); mkdir -p "$t/debug/incremental/$c-h$n"; touch -d "@$((1700000000 + n))" "$t/debug/incremental/$c-h$n"; done
jetes=$(sh "$racine/coquille/outils/chantier.sh" inc-a-jeter "$t/debug" | xargs -n1 basename | sort | tr '\n' ' ')
[ "$jetes" = "coquille_x-h1 coquille_x-h2 coquille_y-h5 " ] && ok "coquille: stale incremental caches dropped (as many as versions kept)" \
  || ko "coquille: eviction of incremental caches wrong (dropped: « $jetes », expected coquille_x-h1 coquille_x-h2 coquille_y-h5)"
zone=$t; { flock -n -s 8 && sh "$racine/coquille/outils/chantier.sh" evincer "$t" >/dev/null; } 8>"$zone/.verrou"   # its caller holds the zone (needs-lock)
[ ! -d "$t/debug/incremental/coquille_x-h1" ] && [ -d "$t/debug/incremental/coquille_x-h4" ] && ok "coquille: evicting REALLY removes the incremental caches" || ko "coquille: evicting keeps the stale incremental caches"
mkdir -p "$t/debug/incremental/coquille_x-h1" "$t/debug/incremental/coquille_x-h2" "$t/debug/incremental/coquille_y-h5"
S=$(sabote 's/n\[\$2\] > v\[\$3\] + 0 { print \$4 }/n[$2] > 99 { print $4 }/')
r=$(lance "$S" inc-a-jeter "$t/debug") && [ -z "$r" ] && ok "incremental caches guard seen red on a sabotage" || ko "incremental caches guard BLIND"
S=$(sabote "s/grep -vE ' (build-script-|run-build-script-)'/cat/")
r=$(lance "$S" inc-a-jeter "$t/debug") && [ "$(echo "$r" | grep -c .)" -lt 3 ] && ok "version count guard seen red on a sabotage (build scripts counted)" || ko "version count guard BLIND"
rm -rf "$t"
# Comment-only change of a Cargo.toml = same graph (05/12/2026: translated comments dropped every compiled crate).
w=$(mktemp -d); mkdir -p "$w/crates/a"; printf '[workspace]\n' > "$w/Cargo.toml"; : > "$w/Cargo.lock"
empreinte_de() { printf "$1" > "$w/crates/a/Cargo.toml"; sh "${2:-$racine/coquille/outils/chantier.sh}" graphe-empreinte "$w" 2>/dev/null; }
g1=$(empreinte_de '[package]\nname = "a"\n'); g2=$(empreinte_de '# comment\n\n[package]\n  # indented\nname = "a"\n'); g3=$(empreinte_de '[package]\nname = "b"\n')
[ -n "$g1" ] && [ "$g1" = "$g2" ] && [ "$g1" != "$g3" ] && ok "coquille: a comment in a Cargo.toml leaves the crate graph unchanged, a real change does not" \
  || ko "coquille: crate graph fingerprint wrong (bare $g1, commented $g2, changed $g3)"
S=$(sabote 's/| grep -v -e .*| sha256sum/| sha256sum/')
[ -n "$S" ] && [ "$(empreinte_de '[package]\nname = "a"\n' "$S")" != "$(empreinte_de '# comment\n[package]\nname = "a"\n' "$S")" ] \
  && ok "comment guard of the crate graph seen red on a sabotage" || ko "comment guard of the crate graph BLIND"
rm -rf "$w"
# Changed crate graph (05/12/2026: one dependency added ⇒ a whole new generation beside the old one, zone full in the
# middle of cargo): `graphe` drops OUR crates' artifacts before cargo, third-party ones kept; unchanged graph = nothing.
t=$(mktemp -d); ch="$racine/coquille/outils/chantier.sh"
nos_dossiers() { mkdir -p "$t/debug/build/coquille-z/h" "$t/debug/.fingerprint/coquille-z-h" "$t/debug/incremental/coquille_z-h" "$t/debug/build/slint-1/h"; }
nos_dossiers; echo ancien > "$t/.graphe"; sh "$ch" graphe "$t" >/dev/null
[ ! -d "$t/debug/build/coquille-z" ] && [ ! -d "$t/debug/incremental/coquille_z-h" ] && [ ! -d "$t/debug/.fingerprint/coquille-z-h" ] && [ -d "$t/debug/build/slint-1/h" ] \
  && ok "coquille: crate graph changed ⇒ old generation removed BEFORE cargo (third parties kept)" || ko "coquille: graph changed, old generation kept (zone full in the middle of a build)"
nos_dossiers; sh "$ch" graphe "$t" >/dev/null
[ -d "$t/debug/build/coquille-z/h" ] && ok "coquille: graph unchanged ⇒ nothing removed" || ko "coquille: graph unchanged and yet everything removed"
grep -q 'chantier.sh graphe' "$racine/coquille/outils/compiler.sh" && ok "coquille: compiler.sh calls graphe before cargo" || ko "coquille: compiler.sh no longer calls graphe before cargo"
S=$(sabote 's|rm -rf "$profil"build/coquille\*|: |'); echo ancien > "$t/.graphe"
lance "$S" graphe "$t" >/dev/null && [ -d "$t/debug/build/coquille-z/h" ] && ok "graph guard seen red on a sabotage" || ko "graph guard BLIND"
# ONE tree's freshness at a time (18/12/2026: our sources are absolute in cargo's fingerprints, the mutant copy was
# judged against the working files, a mutant never compiled): a build from another tree drops OUR fingerprints only.
empreintes() { mkdir -p "$t/debug/build/coquille-z/h/fingerprint" "$t/debug/build/coquille-z/h/out" "$t/debug/build/slint-1/h/fingerprint"; }
empreintes; echo /arbre/a > "$t/.racine"; sh "$ch" racine "$t" /arbre/b >/dev/null
[ ! -d "$t/debug/build/coquille-z/h/fingerprint" ] && [ -d "$t/debug/build/coquille-z/h/out" ] && [ -d "$t/debug/build/slint-1/h/fingerprint" ] && [ "$(cat "$t/.racine")" = /arbre/b ] \
  && ok "coquille: a build from another tree drops our crates' fingerprints (outputs and third parties kept)" || ko "coquille: a build from another tree trusts the other tree's fingerprints (mutant never compiled)"
empreintes; sh "$ch" racine "$t" /arbre/b >/dev/null
[ -d "$t/debug/build/coquille-z/h/fingerprint" ] && ok "coquille: same tree ⇒ fingerprints kept" || ko "coquille: same tree and yet fingerprints dropped (every build rebuilds ours)"
rm -f "$t/.racine"; sh "$ch" racine "$t" /arbre/b >/dev/null
[ ! -d "$t/debug/build/coquille-z/h/fingerprint" ] && ok "coquille: builder unknown ⇒ fingerprints dropped" || ko "coquille: a zone of unknown builder trusted"
avant "$racine/coquille/outils/compiler.sh" 'chantier[.]sh racine ' 'cargo [$]commande' \
  && ok "coquille: compiler.sh switches the zone's tree before cargo (under its lock: assay locks, guard 185)" || ko "coquille: compiler.sh no longer switches the zone's tree before cargo"
S=$(sabote 's|rm -rf "$profil"build/coquille\*/\*/fingerprint|: |'); empreintes; echo /arbre/a > "$t/.racine"
lance "$S" racine "$t" /arbre/b >/dev/null; [ -d "$t/debug/build/coquille-z/h/fingerprint" ] && ok "tree guard seen red on a sabotage" || ko "tree guard BLIND"
rm -rf "$t"
# D: archive = THIRD-PARTY libraries only (30/11/2026: 707 MB rewritten at each added crate, 72 % of it our
# crates that recompile anyway). Fake tree: a third party kept, our products never.
ch="$racine/coquille/outils/chantier.sh"; t=$(mktemp -d)
mkdir -p "$t/debug/build/slint-1/h/out" "$t/debug/build/coquille-foundation/h/out" "$t/debug/incremental/x"
: > "$t/debug/build/slint-1/h/out/libslint.rlib"; : > "$t/debug/build/coquille-foundation/h/out/libcoquille_foundation.rlib"; : > "$t/debug/coquille"
nos() { sh "$1" membres "$t" | grep -E 'coquille|incremental'; }
m=$(sh "$ch" membres "$t")
[ -z "$(nos "$ch")" ] && echo "$m" | grep -q libslint.rlib && ok "coquille: D: archive = third-party libraries only (none of our crates)" \
  || ko "coquille: D: archive wrong: $(echo "$m" | tr '\n' ' ' | head -c 200)"
mkdir -p "$t/x/outils"; cp "$racine/coquille/outils/chantier.json" "$racine/coquille/outils/lieux.sh" "$t/x/outils/"
sed 's/^EXCLUS=.*/EXCLUS="" ; : "/' "$ch" > "$t/x/outils/sab.sh"
[ -n "$(nos "$t/x/outils/sab.sh")" ] && ok "archive guard seen red on an archive that keeps our crates" || ko "archive guard BLIND"
# Fingerprint: one more crate (pulling the same third parties) does not change it; a third-party version changes it.
d="$t/d"; mkdir -p "$d/crates/a"
printf '[[package]]\nname = "coquille-a"\nversion = "0.1.0"\n\n[[package]]\nname = "slint"\nversion = "1.19.0"\nsource = "registry+x"\n' > "$d/Cargo.lock"
printf '[workspace.dependencies]\nslint = "1.19"\ncoquille-a = { path = "crates/a" }\n[profile.dev]\ndebug = 1\n' > "$d/Cargo.toml"
printf '[package]\nname = "coquille-a"\n[dependencies]\nslint.workspace = true\ncoquille-a.workspace = true\n' > "$d/crates/a/Cargo.toml"
e1=$(sh "$ch" entree-empreinte "$d")
mkdir -p "$d/crates/b"; sed 's/coquille-a/coquille-b/g' "$d/crates/a/Cargo.toml" > "$d/crates/b/Cargo.toml"
printf '\n[[package]]\nname = "coquille-b"\nversion = "0.1.0"\n' >> "$d/Cargo.lock"
e2=$(sh "$ch" entree-empreinte "$d")
sed -i 's/1.19.0/1.19.1/' "$d/Cargo.lock"; e3=$(sh "$ch" entree-empreinte "$d")
[ "$e1" = "$e2" ] && [ "$e2" != "$e3" ] && ok "coquille: D: fingerprint insensitive to our crates, sensitive to third parties" \
  || ko "coquille: D: fingerprint wrong (crate added: $([ "$e1" = "$e2" ] && echo stable || echo CHANGES), third party: $([ "$e2" != "$e3" ] && echo changes || echo STABLE))"
rm -rf "$t"
# Eviction AFTER each cargo (02/12: the only one in steady state, `monter` no longer evicts an already mounted zone).
apres_cargo() { awk '/cargo \$commande/ {c = 1} c && /chantier[.]sh evincer/ {t = 1} END {exit !t}' "$1"; }
cs="$racine/coquille/outils/compiler.sh"
apres_cargo "$cs" && ok "coquille: compiler.sh evicts the workshop after each cargo" || ko "coquille: compiler.sh no longer evicts after cargo (zone that swells)"
t=$(mktemp); grep -v 'chantier[.]sh evincer' "$cs" > "$t"
apres_cargo "$t" && ko "eviction-after-cargo guard BLIND" || ok "eviction-after-cargo guard seen red without it"
rm -f "$t"
# Eviction runs after EVERY cargo: a process per folder (ls | grep | head in a loop, 05/12/2026: 0.83 s per build, 0.12
# after) is RED. Same rule as the static guards: one find/awk over the tree, never a loop of processes per entry.
par_dossier() { sed -n '/^versions()/,/^versions_compilees()/p' "$1" | grep -v '^[[:space:]]*#' | grep -nE 'for [a-z]+ in \$\((ls|find)|while read'; }
[ -z "$(par_dossier "$racine/coquille/outils/chantier.sh")" ] && ok "eviction: one pass over the zone, no process per folder" \
  || ko "eviction: process per folder back ($(par_dossier "$racine/coquille/outils/chantier.sh" | head -2 | tr '\n' ' '))"
t=$(mktemp); sed 's#^a_jeter() {#a_jeter() { for d in $(ls -1td "$1"/*/); do :; done#' "$racine/coquille/outils/chantier.sh" > "$t"
[ -n "$(par_dossier "$t")" ] && ok "eviction guard seen red on a loop of ls" || ko "eviction guard BLIND (loop of ls)"; rm -f "$t"
# OS: a zone mounted on a DISK (a machine too small to hold it in RAM, 2 GB VM, 06/12/2026) is REFUSED by name, never
# built on (operator: builds never on an SSD); it must be judged BEFORE the size remount, which fails on it.
zone_en_ram() { awk '/^  else$/ {e = 1} e && /\[ "\$fs" = tmpfs \] \|\|.*exit 9/ {r = 1} e && /output=size/ {exit !r} END {exit !r}' "$1"; }
zone_en_ram "$racine/coquille/outils/chantier.sh" && ok "zone: on the OS a zone outside RAM is refused by name (never built on a disk)" \
  || ko "zone: a zone on a disk would be built on, or met the size remount first: refuse a non-tmpfs zone by name"
t=$(mktemp); sed '/\[ "\$fs" = tmpfs \] ||/d' "$racine/coquille/outils/chantier.sh" > "$t"
zone_en_ram "$t" && ko "disk zone guard BLIND" || ok "disk zone guard seen red on a sabotage"; rm -f "$t"
# IDLE GIVE-BACK (07/12/2026, operator: the zone is given back when no build runs; measured vmmemWSL 1,663 ⇒ 877 MB),
# REVISED 18/12/2026 (operator: « if there is memory it stays; if not, that is automatic »): compiler.sh holds the zone
# SHARED before cargo and declares it after as a LEASE at the memory door (`armer` ⇒ bail_porte ⇒ `admit hold
# --stops-when-idle`); `rendre` empties ONLY under the exclusive lock taken without waiting, and exits NON-ZERO when a
# build holds it (admit keeps the lease). 🛑 NO timer: `rendre_apres_s`, `--on-active` or `chantier-rendre` armed = RED.
# 19/12/2026: also leased BEFORE cargo, once the zone is held (a build killed or refused after `monter` left GBs unleased).
rend_garde() { awk '/flock -w "[$]ATTENTE_MAX_S" -s 8/ {l = 1} l && !c && /chantier[.]sh armer/ {t = 1} /cargo \$commande/ {c = l} c && /chantier[.]sh armer/ {a = 1} END {exit !(t && c && a)}' "$1"; }
rend_verrou() { sed -n '/^rendre)$/,/;;$/p' "$1" | awk '/flock -n -x/ {l = ($0 ~ /exit [1-9]/)} /rm -rf/ {exit !l} END {exit !l}'; }
bail_arme() { sed -n '/^armer)$/,/;;$/p' "$1" | grep -v '^[[:space:]]*#' | grep -q '^[[:space:]]*bail_porte ' \
  && ! grep -v '^[[:space:]]*#' "$1" | grep -q -e '--on-active' -e 'unit=chantier-rendre' \
  && ! grep -q 'rendre_apres_s' "$2" \
  && sed -n '/^bail_porte() {$/,/^}$/p' "$3" | grep -q 'hold --name .*--stops-when-idle'; }
cj=$racine/coquille/outils/chantier.json; cl=$racine/coquille/outils/lieux.sh; cc=$racine/coquille/outils/chantier.sh
rend_garde "$cs" && rend_verrou "$cc" && bail_arme "$cc" "$cj" "$cl" \
  && ok "zone: leased at the memory door after each build, given back only when a request needs the room, never under a build" \
  || ko "zone: give-back broken (compiler.sh lock+armer, armer ⇒ bail_porte (admit hold --stops-when-idle), rendre under flock -n -x exiting non-zero when kept, no timer)"
t=$(mktemp); grep -v 'chantier[.]sh armer' "$cs" > "$t"
rend_garde "$t" && ko "give-back guard BLIND (armer removed)" || ok "give-back guard seen red without armer"
awk '/flock -w "[$]ATTENTE_MAX_S" -s 8/ {l = 1} l && !c && /chantier[.]sh armer/ {next} /cargo \$commande/ {c = 1} {print}' "$cs" > "$t"
rend_garde "$t" && ko "give-back guard BLIND (lease only at the end)" || ok "give-back guard seen red when the zone is leased only after cargo"
sed 's/flock -w "$ATTENTE_MAX_S" -s 8 || abandon_verrou zone//' "$cs" > "$t"
rend_garde "$t" && ko "give-back guard BLIND (build lock removed)" || ok "give-back guard seen red without the build lock"
sed 's/flock -n -x 8 ||/true ||/' "$cc" > "$t"
rend_verrou "$t" && ko "give-back guard BLIND (rendre without lock)" || ok "give-back guard seen red when rendre ignores the lock"
sed '/flock -n -x 8 ||/s/exit 3/exit 0/' "$cc" > "$t"
rend_verrou "$t" && ko "give-back guard BLIND (kept zone said released)" || ok "give-back guard seen red when a kept zone exits 0 (lease dropped)"
sed 's/^  bail_porte chantier-bail/  systemd-run -q --unit=chantier-rendre --on-active=600s/' "$cc" > "$t"
bail_arme "$t" "$cj" "$cl" && ko "give-back guard BLIND (timer put back)" || ok "give-back guard seen red on a timer put back"
t2=$(mktemp); printf '{ "rendre_apres_s": 600 }\n' > "$t2"
bail_arme "$cc" "$t2" "$cl" && ko "give-back guard BLIND (delay key put back)" || ok "give-back guard seen red on rendre_apres_s put back"
sed 's/ --stops-when-idle//' "$cl" > "$t2"
bail_arme "$cc" "$cj" "$t2" && ko "give-back guard BLIND (lease never released)" || ok "give-back guard seen red on a lease the door cannot release"
rm -f "$t" "$t2"
# HOT COPY (07/12/2026, measured: emptied zone = 47.9 s of rebuild, hot copy = 2.2 s restore + 2.6 s all Fresh):
# `rendre` writes the whole zone to D: BEFORE emptying it, `monter` restores it BEFORE the libraries' copy, and the
# lease's release receives the D: folder (compiler.sh ⇒ armer ⇒ bail_porte): without it, rendre runs with no D: in silence.
# 08/12: the hot copy CARRIES `debug/incremental` (excluded: socle change after a give-back 26.4 s cold, 10.5 s with it).
chaud() { sed -n '/^rendre)$/,/;;$/p' "$1" | grep -v '^[[:space:]]*#' | grep -q 'exclude=debug/incremental' && return 1
  sed -n '/^rendre)$/,/;;$/p' "$1" | awk '/> "\$H[.]tmp"/ {a = 1} /rm -rf/ {exit !a} END {exit !a}' \
  && sed -n '/^monter)$/,/;;$/p' "$1" | awk '/-f "\$H"/ {h = 1} /-f "\$A"/ {exit !h} END {exit !h}' \
  && grep -q 'bail_porte .*env "BIBLIOTHEQUES=\$D".*rendre' "$1" && grep -q 'BIBLIOTHEQUES=.*chantier[.]sh armer' "$2"; }
c=$racine/coquille/outils/chantier.sh
chaud "$c" "$cs" && ok "zone: hot copy on D: at give-back, restored first at mount" || ko "zone: hot copy broken (rendre ⇒ \$H before rm, monter \$H before \$A, armer gets BIBLIOTHEQUES)"
t=$(mktemp); grep -v '> "\$H[.]tmp"' "$c" > "$t"
chaud "$t" "$cs" && ko "hot copy guard BLIND (copy removed)" || ok "hot copy guard seen red without the copy"
sed 's/env "BIBLIOTHEQUES=\$D" sh/sh/' "$c" > "$t"
chaud "$t" "$cs" && ko "hot copy guard BLIND (timer without D:)" || ok "hot copy guard seen red when the timer loses D:"
sed 's/tar -cf - --format=posix \$(ls -A/tar -cf - --exclude=debug\/incremental $(ls -A/' "$c" > "$t"
chaud "$t" "$cs" && ko "hot copy guard BLIND (incremental excluded)" || ok "hot copy guard seen red when it drops the incremental cache"; rm -f "$t"
# The copies' folder has ONE source, lieux.sh (both systems); compiler.sh falls back on it; no caller holds a default
# (07/12/2026: only compiler.ps1 knew it, a forge build run alone rebuilt everything, 1 min 15).
dossier_bib() { [ "$(grep -c '^ *BIBLIOTHEQUES_MACHINE=' "$1")" -eq 2 ] && grep -q 'BIBLIOTHEQUES=\${BIBLIOTHEQUES-\$BIBLIOTHEQUES_MACHINE}' "$2" \
  && ! grep -v '^\s*#' "$3" | grep -q 'coquille-bibliotheques'; }
ps=$racine/coquille/outils/compiler.ps1; l=$racine/coquille/outils/lieux.sh
dossier_bib "$l" "$cs" "$ps" && ok "zone: the D: copies' folder comes from lieux.sh only" || ko "zone: D: copies' folder not from lieux.sh alone (lieux.sh twice, compiler.sh fallback, no default in compiler.ps1)"
t=$(mktemp); sed "s/\[string\]\$Bibliotheques,/[string]\$Bibliotheques = 'D:\\\\coquille-bibliotheques',/" "$ps" > "$t"
dossier_bib "$l" "$cs" "$t" && ko "copies' folder guard BLIND (default back in compiler.ps1)" || ok "copies' folder guard seen red on a default in compiler.ps1"; rm -f "$t"
[ "$rouge" = 0 ] && memo_garder 12-chantier "$km" vert
exit $rouge
