#!/bin/sh
# COMPILE THE COQUILLE: SINGLE DOOR, identical from Windows and from the OS (operator, 01/12/2026: « work
# on both, from Windows and from the OS itself, everything must work the same »).
#   sh outils/compiler.sh '<commande cargo>'  (or its words one by one: forge appends them)      ex. 'build --tests -p coquille-settings', 'test -p coquille-settings'
# On the OS (native Linux): called DIRECTLY. Under Windows: compiler.ps1 only does its floors (R:, RAM of the
# PC) then calls THIS script in WSL's Arch. 🛑 Every compilation rule lives HERE, never copied into compiler.ps1
# (guard tests/statique/64-atelier-natif.sh).
# Variables: BIBLIOTHEQUES = backup folder of the libraries (empty = no backup; Windows:
# /mnt/d/coquille-bibliotheques). Codes: 5 workshop at the ceiling, 8 mold or GNU time missing, 9 zone not mounted, 10 counters,
# 11 no memory ceiling from the door, 12 cargo killed at that ceiling.
set -u
src=$(cd "$(dirname "$0")/.." && pwd)
cd "$src" || exit 9
. "$src/outils/lieux.sh"   # ZONE (under /run: one mount, seen from every mount namespace)
zone=$ZONE
# 🛑 A FROZEN COPY COMPILES FROM THE ONE STABLE FOLDER (19/12/2026, measured: pass 1797693700, rust step 85 s for 60,
#    « 53 crate(s) rebuilt » in 43 s). Every copy (copie-fond.sh, /dev/shm/arch-config-fond-<tree>) had its own folder,
#    so `chantier.sh racine` (below) saw a new tree each pass and dropped ALL our crates' fingerprints. A copy (marked
#    by miroir.sh's `.arbre-miroir`) is now mirrored into $ARBRE_COMPILE (lieux.sh) under ITS lock, incrementally:
#    only the files that changed are rewritten, stamped NOW (miroir.sh `tar -m`, so cargo never trusts an older
#    artifact), and the build runs from there, the lock held SHARED so no other copy rewrites it mid-build. One tree
#    path ⇒ the zone keeps our crates; cargo rebuilds only what changed. NEVER compile a copy from its own folder
#    again, NEVER `tar` without `-m` into that folder. Guard 180.
# 🛑 EVERY TREE, NOT ONLY FROZEN COPIES (20/12/2026, measured: `forge build --tests` from the working folder on the Windows
#    drive after a bench pass ⇒ « built last from /dev/shm/arch-config-compile/coquille, now from /mnt/c/…: our crates'
#    fingerprints dropped », every crate of ours rebuilt, 5 590 MB held, every other build waiting). The working folder,
#    a worktree, assay's mutant copy: their state is asked to git (`arbre_travail`, lieux.sh: tracked AND untracked,
#    uncommitted edits included) and mirrored into the same folder. The 18/12 rule stays whole: a file whose content
#    differs is rewritten stamped NOW, so cargo never trusts an artifact built from another content (mutant included);
#    `chantier.sh racine` below stays as the net for a folder git cannot read (compiled in place, said, rebuilt once).
racine=$(cd "$src/.." && pwd)
if [ "$racine" != "$ARBRE_COMPILE" ]; then
  if [ -f "$racine/.arbre-miroir" ]; then arbre=$(cat "$racine/.arbre-miroir")
  else arbre=$(arbre_travail "$racine" 2>/dev/null) || arbre=; fi
  case "$arbre" in
    *[!0-9a-f]*|'') echo "build tree: $racine has no tree git can read: compiled in place (our crates rebuilt once when the zone switches)" ;;
    *)
      exec 7> "$ARBRE_COMPILE.verrou"; flock -w "$ATTENTE_MAX_S" -x 7 || abandon_verrou "compile folder"
      env "BIBLIOTHEQUES=${BIBLIOTHEQUES-$BIBLIOTHEQUES_MACHINE}" sh "$src/outils/chantier.sh" arbre-chaud
      sh "$racine/tests/banc/miroir.sh" "$racine" "$arbre" "$ARBRE_COMPILE" > /dev/null \
        || { echo "REFUSED: stable compile folder $ARBRE_COMPILE not mirrored from $racine (tests/banc/miroir.sh)."; exit 9; }
      flock -w "$ATTENTE_MAX_S" -s 7 || abandon_verrou "compile folder"
      exec sh "$ARBRE_COMPILE/coquille/outils/compiler.sh" "$@" ;;
  esac
fi
# Unset ⇒ the machine's folder (lieux.sh); set empty ⇒ copies off. NEVER a default in a caller: guard 12.
BIBLIOTHEQUES=${BIBLIOTHEQUES-$BIBLIOTHEQUES_MACHINE}
drapeaux='CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_RUSTFLAGS=-C link-arg=-fuse-ld=mold'
commande=${*:-build --release}
command -v mold >/dev/null || { echo "REFUSED: mold missing (pacman -S mold)."; exit 8; }
[ -x /usr/bin/time ] || { echo "REFUSED: GNU time missing (pacman -S time): forge would measure one job's cost blind."; exit 8; }
# 🛑 THE BENCH VM STAYS ON WHEN THE DOOR SAYS IT FITS (07/12/2026). Every build reaches here through forge's memory
#    door, which counts the running VM (lancer_par_porte holds its place); when the build does NOT fit, forge's
#    make-room stops the idle VM first (forge.conf: « vm-idle-stop.sh bench short »). NEVER stop it here again
#    unconditionally: on 05/12 (before the door) it was the only defence, since then it only cost the next bench
#    the VM's restart (18 s of the 75 s replay round, measured 06/12). Guard 64.
# 🛑 THE PC IS NEVER STARVED (06/12/2026: 7 « virtual memory exhausted » events, PC frozen twice). Under Windows
#    this build was admitted by the memory door (admit, compiled into forge: compiler.ps1 -> forge -> here):
#    Windows counted its ceiling ADMIT_CEILING_MB against everything else BEFORE it started. Windows' own
#    ceiling cannot reach WSL's memory, so cargo runs here under the SAME number as a hard kernel ceiling
#    (systemd scope MemoryMax, no swap): the build can never take more than Windows counted. No number (called
#    from Windows outside forge) = REFUSED, code 11. NEVER the former guess « WSL may grow by all its MemFree »
#    (it refused a build with 10 GB of commit free, 06/12) and never a watcher (a look proves nothing).
#    Native OS: forge's door already holds this whole script in its scope. The ONE copy: sous_plafond_porte
#    (lieux.sh), also used by paquet.sh. Guard 12.
occupe() { df -Pm "$zone" 2>/dev/null | awk 'NR == 2 { print $3 }'; }   # tmpfs pages in use, instant (du walks every file)
# One report for forge (FORGE_REPORT, forge's `parse_report`), on success AND on a kill at the ceiling (code 12):
# forge grows the DISK by what it took there, never the jobs (forge_decide::grown_need). Guard 12.
rapporter() {
  [ -n "${FORGE_REPORT:-}" ] || return 0
  printf 'process-peak-mb %s\nram-disk-mb %s\nram-disk-free-mb %s\n' "$1" "$2" "$(df -Pm "$zone" | awk 'NR == 2 { print $4 }')" > "$FORGE_REPORT"
  [ -z "${3:-}" ] || printf 'rebuilt-units %s\n' "$3" >> "$FORGE_REPORT"
}
plafond_porte=${ADMIT_CEILING_MB:-}
# 🛑 RESTORED, THEN HELD, THEN ASKED AGAIN (20/12/2026, pass 1797799739): `rendre` may empty the zone between `monter`
#    (« full, nothing to restore ») and the shared lock below; cargo then rebuilt 82 crates from nothing. Once the lock
#    is held, `chantier.sh a-restaurer` (the restore rule, ONE copy) is asked again: due ⇒ lock dropped, restore
#    again, at most 3 rounds (each round ends by an event: rendre's lock released, never a delay). Guard 12.
tour=0
while :; do
tour=$((tour + 1))
case $plafond_porte in ''|*[!0-9]*) ;; *) ADMIT_CEILING_MB=$plafond_porte; export ADMIT_CEILING_MB ;; esac
avant=0; mountpoint -q "$zone" && avant=$(occupe)
# 🛑 THE ZONE'S RESTORE IS A HEAVY JOB TOO (09/12/2026): up to 3.6 GB of tmpfs written from D: before cargo. It runs
#    UNDER the ceiling the door gave this build (same scope name, FORGE_WSL_SCOPE: the door reads it while it
#    writes), and cargo then gets only what the restore LEFT of that ceiling: build + restore never pass the number
#    the door counted. NEVER `chantier.sh monter` bare again: it wrote GBs no door had admitted. Killed there = code
#    12 with its growth reported (forge grows the disk, starts again; chantier.sh drops the half-restored zone).
# 🛑 A CEILING THE RESTORE ALONE WOULD FILL IS SAID BEFORE THE RESTORE (23/12/2026: 3,906 MB given, 3,872 restored in
#    5.6 s, cargo killed at the 34 MB left): code 12 at once with the zone's known weight, forge asks more and starts
#    again. RESTE_MB = what cargo must still have: one measured job (721 MB) and its margin. Guard 12.
RESTE_MB=1024
poids=$(env "BIBLIOTHEQUES=${BIBLIOTHEQUES:-}" sh outils/chantier.sh poids-chaud)
case ${ADMIT_CEILING_MB:-} in ''|*[!0-9]*) ;; *)
  if [ "${poids:-0}" -gt 0 ] && [ "$ADMIT_CEILING_MB" -lt $((poids + RESTE_MB)) ]; then
    echo "ceiling $ADMIT_CEILING_MB MB too small for the zone to restore ($poids MiB) and cargo: asked again before any work"
    rapporter 0 "$poids"; echo "code=$CODE_PLAFOND"; exit "$CODE_PLAFOND"
  fi ;; esac
sous_plafond_porte env "BIBLIOTHEQUES=${BIBLIOTHEQUES:-}" sh outils/chantier.sh monter
code=$?
recharge=$(( $(occupe || echo 0) - avant )); [ "$recharge" -gt 0 ] || recharge=0
# 🛑 A FAILED RESTORE GIVES ITS MEMORY BACK AT ONCE (20/12/2026): killed at the ceiling, its half zone is garbage no
#    lease declares; left for « the next build », it held 4 GB while that build waited for the room. Measured first
#    (forge grows the disk by it), dropped next. Guard 12.
[ "$code" -eq 0 ] || sh outils/chantier.sh demi || true
[ "$code" -ne "$CODE_PLAFOND" ] || { rapporter 0 "$recharge"; echo "code=$CODE_PLAFOND"; exit "$CODE_PLAFOND"; }
[ "$code" -ne 11 ] || exit 11
[ "$code" -ne 3 ] || exit 3   # the restore gave up waiting for the zone lock (abandon_verrou): UNKNOWN, never REFUSED
[ "$code" -eq 0 ] || { echo "REFUSED: build zone not ready (outils/chantier.sh monter, its reason above)."; exit 9; }
case ${ADMIT_CEILING_MB:-} in ''|*[!0-9]*) ;; *) ADMIT_CEILING_MB=$(( ADMIT_CEILING_MB > recharge ? ADMIT_CEILING_MB - recharge : 1 )); export ADMIT_CEILING_MB ;; esac
# 🛑 Zone held SHARED for the whole build: `chantier.sh rendre` (idle give-back) never empties it under a build. Guard 12.
exec 8> "$zone/.verrou"
# 🛑 ONE tree's freshness at a time (18/12/2026: the bench's mutant copy judged against the working files, a mutant
#    never compiled): a build from another tree than the zone's last one switches it under the EXCLUSIVE lock, then
#    holds it shared. chantier.sh racine re-reads under that lock (two trees at once take turns). Guard 12.
if [ "$(cat "$zone/.racine" 2>/dev/null)" != "$src" ]; then flock -w "$ATTENTE_MAX_S" -x 8 || abandon_verrou zone; sh outils/chantier.sh racine "$zone" "$src"; fi
flock -w "$ATTENTE_MAX_S" -s 8 || abandon_verrou zone
if [ "$tour" -lt 3 ] && env "BIBLIOTHEQUES=${BIBLIOTHEQUES:-}" sh outils/chantier.sh a-restaurer; then
  echo "build zone given back between its restore and this build: restored again (round $tour)"; exec 8>&-; continue
fi
break
done
# 🛑 « The zone IS the hot copy » ends HERE, the zone held: graphe, oublier-notres, cargo and evincer write it below, and a
#    give-back that still saw the marker would keep a stale ~1 GB copy on D: (chantier.sh COPIE_A_JOUR). Guard 182.
# 🛑 And comes BACK at the end when this build rebuilt NOTHING (25/12/2026: a bench that only read the zone back had its
#    1.2 GB copy rewritten on the SSD at each pass, 12 s beside the routes). The mark that counts the rebuilt units is
#    laid BEFORE the marker goes: whatever another build writes from here on is counted.
depart=$(mktemp); copie=; [ ! -e "$zone/.copie-a-jour" ] || copie=1
rm -f "$zone/.copie-a-jour"
# Clean rebuild of OUR crates (tout-verifier, rebuild-speed): asked by the caller, done HERE once the zone is held and
# restored, never by a marker written into the zone (a give-back + restore wiped it on 20/12/2026). Guard 179.
if [ -n "${COQUILLE_RECONSTRUIRE:-}" ]; then flock -w "$ATTENTE_MAX_S" -x 8 || abandon_verrou zone; sh outils/chantier.sh oublier-notres "$zone"; flock -w "$ATTENTE_MAX_S" -s 8 || abandon_verrou zone; fi
# 🛑 LEASED AS SOON AS IT IS HELD (19/12/2026): `monter` may have just loaded GBs; a build refused below (code 10), cut
#    by forge or killed in cargo would leave them in RAM, counted by no door, until some later build re-leased them.
#    Declared NOW (a give-back asked during this build gets code 3 from rendre: the lease is kept), declared again after
#    cargo with the grown size. NEVER only at the end. Guard 12.
env "BIBLIOTHEQUES=${BIBLIOTHEQUES:-}" sh outils/chantier.sh armer
set -- "CARGO_TARGET_DIR=$zone" "TMPDIR=$zone/tmp" "$drapeaux" "LLVM_PROFILE_FILE=$zone/tmp/rebut-tests.profraw"
case "$commande" in
  *--release*|*--profile*) ;;
  *) set -- "$@" "RUSTC_WRAPPER=$src/outils/rustc-couverture.sh"
     sh outils/couverture-zone.sh "$zone" || { echo "REFUSED: coverage counters guard (outils/couverture-zone.sh)."; rm -f "$depart"; exit 10; } ;;
esac
# A changed crate graph drops the old generation BEFORE cargo (otherwise both live at once: zone full, 05/12/2026).
sh outils/chantier.sh graphe "$zone"
# 🛑 forge cannot see inside WSL: it counted the zone's tmpfs (2.6 GB on a full rebuild) as « 2 531 MB a job » and
#    built on ONE job (08/12/2026: 2 min 50 s). This script REPORTS what only it sees (FORGE_REPORT, forge's
#    `parse_report`): the biggest rustc (GNU time %M = the largest waited descendant, KiB) and the zone's growth
#    under this build (tmpfs pages charged to the build's own ceiling). Guard 12.
# 🛑 `rebuilt-units` = the units cargo wrote under this build (a FILE of its `.fingerprint` folder newer than the mark
#    laid before cargo; forge's own rule, `forge_os::rebuilt_units`), in EITHER of cargo's layouts: `.fingerprint/<unit>`
#    or, since cargo 1.100, `build/<package>/<hash>/fingerprint` (23/12/2026: only the first was read, every build said
#    « nothing », the need was never measured: 1 job on 12 cores). No record at all = said by nobody, NEVER 0. 0 lets the next build with nothing to do ask
#    what it takes, not a whole compilation: 22/12/2026, 0 units to rebuild asked 3.6 GB, this zone was written out and
#    read back twice in one bench (53 s for a 20 s step). Only after a success. Guard 12.
pic=$(mktemp)
# What this build put on the zone's RAM disk, UNDER ITS CEILING: its restore plus the pages the kernel charged to cargo
# (PLAFOND_SHMEM_MB, lieux.sh); where no scope says it (native: the zone's own growth). NEVER the growth alone.
# A SUCCESS leaves the restore out: the zone is full now, the next build does not load it again (23/12/2026: « 4 218 MB
# written » for 680 of cargo, the next build would have set aside every free page and kept ONE job). Guard 12.
ecrit_mb() { r=$recharge; [ "$code" -ne 0 ] || r=0; if [ -n "${PLAFOND_SHMEM_MB:-}" ]; then echo $((r + PLAFOND_SHMEM_MB)); else e=$((apres - avant - recharge + r)); echo $((e > 0 ? e : 0)); fi; }
refaites() { find "$zone" \( -path '*/.fingerprint/*' -o -path '*/build/*/*/fingerprint/*' \) -type f \( -newer "$depart" -printf 'N %h\n' -o -printf 'O %h\n' \) 2>/dev/null | awk '/^N/ && !vu[$0]++ { n++ } END { if (NR) print n + 0 }'; }
# shellcheck disable=SC2086 # the cargo command is split into words, on purpose (like $Commande.Split(' ') of compiler.ps1)
PLAFOND_SURVEILLE=1   # a build starved under its ceiling is stopped and started again with more room (lieux.sh)
sous_plafond_porte env "$@" /usr/bin/time -q -f %M -o "$pic" cargo $commande
code=$?
apres=$(occupe)
# A build killed at its ceiling may leave no peak (time killed with it): 0, never an arithmetic error.
pic_kib=$(tail -n 1 "$pic" 2>/dev/null); case $pic_kib in ''|*[!0-9]*) pic_kib=0 ;; esac
pic_mb=$(( (pic_kib + 1023) / 1024 ))
unites=; [ "$code" -ne 0 ] || unites=$(refaites)
rm -f "$pic" "$depart"
# Asked by the bench's rust step: the programme leaves the zone while the zone is still HELD (lieux.sh, garder_programme).
if [ "$code" -eq 0 ] && [ -n "${COQUILLE_GARDER:-}" ]; then garder_programme "$zone"; fi
sh outils/chantier.sh evincer
# 🛑 `ram-disk-free-mb` = the room the zone has left AFTER eviction (tmpfs size minus pages held): the most the next
#    build can write there. forge bounds the next admission's disk by it (forge_decide::bounded_by_disk): without it
#    a `cargo test` right after a full build asked the 2 644 MB biggest growth again for a zone with 2 543 MB left
#    (09/12/2026). `ram-disk-mb` counts the restore too: it lived under the same ceiling. Guard 12.
if [ "$code" -eq 0 ] || [ "$code" -eq "$CODE_PLAFOND" ]; then rapporter "$pic_mb" "$(ecrit_mb)" "$unites"; fi
plafond=$(sed -n 's/.*"plafond_mio"[^0-9]*\([0-9]*\).*/\1/p' outils/chantier.json)
taille=$(sh outils/chantier.sh taille)
echo "build zone: $taille MiB (ceiling $plafond)"
[ "$code" -eq 0 ] && [ "$taille" -ge "$plafond" ] && { echo "REFUSED: build zone $taille MiB at its ceiling $plafond (outils/chantier.json)."; code=5; }
[ "$code" -eq 0 ] && [ -n "${BIBLIOTHEQUES:-}" ] && env "$drapeaux" "BIBLIOTHEQUES=$BIBLIOTHEQUES" sh outils/chantier.sh garder
# The marker again: it was there, cargo rebuilt 0 unit, and nobody else holds the zone (EXCLUSIVE, taken without waiting:
# another build may be writing it). Any doubt = no marker: a copy too many, never a stale one. Guard 182.
if [ -n "$copie" ] && [ "$code" -eq 0 ] && [ "$unites" = 0 ] && flock -n -x 8; then : > "$zone/.copie-a-jour"; fi
env "BIBLIOTHEQUES=${BIBLIOTHEQUES:-}" sh outils/chantier.sh armer   # the zone leased at the memory door (bail_porte): given back, hot copy on D: first, only when a request needs the room
echo "code=$code"
exit "$code"
