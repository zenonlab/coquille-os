#!/bin/sh
# ONE LAUNCH, EVERY LINE (operator, 18/12/2026: « every line of the list checked in one go; done = every line that does
# not need the real PC is green, or its red fixed, then everything checked once more »).
#   sh tests/banc/detacher.sh lancer --lignes     (banc.sh --lignes runs THIS script as the bench body, detached)
# Plays, in ONE go and in this order, the proofs tests/banc/a-faire.txt still asks of this PC: the bench pass (--vm,
# the tests assay CHOOSES), one sabotage per route 42 to 54, every hardware profile, the speed measures (forge test of
# a built crate, clean rebuild, cold static checks). Then ONE verdict per line of the list, keyed by its first words.
# 🛑 « Every line checked » means the tests THAT ARE NEEDED (operator 20/12/2026: « all the tests means all the tests
# that are needed »), never every test there is: 45 min a launch were spent replaying proofs already green.
#  - The full suite is assay's own automatism (C12, alone in the background queue): the launch READS its record,
#    NEVER waits for the queue to drain nor asks for it (that wait was the 45 min).
#  - A proof seen GREEN once is written to .git/banc/lignes-prouvees (key, tree, date; sabotage:<route> and
#    profil:<name> per item) and NEVER replayed: its line is done, its regression rides with the bench's own tests
#    (routes, guards, step budgets, mutation). The launch then orders its line retired from a-faire.txt.
#   LINE <key>: GREEN|RED|UNKNOWN <fact>        LINES: <g> green, <r> red, <u> unknown, <s> skipped
# Lines that need the real PC or the operator are SKIPPED by name (operator 18/12: « tu les ignores »), never judged.
# 🛑 Every verdict is READ from what the proof printed (bench lines, assay state), never assumed: a proof that did not
# run is UNKNOWN with the reason, never GREEN. Exit: 0 every judged line green, 1 a red, 3 an unknown and no red.
# 🛑 Plays a frozen copy (below): code is written in the working folder WHILE it runs; the fixes of its reds are
# committed together, then the launch is played once more.
# 🛑 EVERY line of a-faire.txt that is not the operator's has its verdict key here (`# ligne: <key> | <first words>`,
# guard 176: a line without a key, or a key whose line is gone, is RED). A new line ⇒ its row AND its verdict below.
# ligne: flaky-routes | FLAKY ROUTES FIRST
# ligne: replication | REPLICATION RE-PROVEN
# ligne: replay-round | REPLAY ROUND
# ligne: full-suite | Full suite green
# ligne: os-gaps | OS gaps decided
# ligne: rebuild-speed | SPEED: a full rebuild
# ligne: arch-on-e | The Arch installed on E:
# ligne: cold-bureau | COLD BUREAU
# ligne: every-setting | Every setting driven by a command
# ligne: os-gaps-13-15 | OS gaps 13 to 15
# ligne: bluetooth | 19-BLUETOOTH LEFT SETTINGS OPEN
# ligne: os-modifies-itself | The OS modifies ITSELF
# ligne: proof-only | PROOF ONLY
# ligne: hidden-target | A TARGET SCROLLED OUT
# ligne: coquille-split | SPLIT THE COQUILLE FILES
# ligne: core-cycle | CORE CYCLE CUT
# ligne: typical-day | ONE TYPICAL DAY
{
r=$(cd "$(dirname "$0")/../.." && pwd); cd "$r" || exit 2
# 🛑 The launch plays a FROZEN copy of the COMMITTED tree (the way a CI tests a commit; operator 18/12/2026: no valid
# reason to stop writing code during a check): the working folder stays free to edit. Same copy door as the
# background queue (copie-fond.sh, /dev/shm, `.git` linked to the real state). Uncommitted work is NOT checked.
if [ -z "${TOUT_VERIFIER_ARBRE:-}" ]; then
  commit=$(git rev-parse HEAD) && arbre=$(git rev-parse "$commit^{tree}") || { echo "ROUGE: no committed tree to check"; exit 2; }
  copie=$(ASSAY_TREE=$arbre sh tests/banc/assay/copie-fond.sh | tail -n 1)
  [ -f "$copie/tests/banc/tout-verifier.sh" ] || { echo "ROUGE: frozen copy of $arbre not made: $copie"; exit 2; }
  echo "frozen copy: $copie (tree $arbre)"
  TOUT_VERIFIER_ARBRE=$arbre TOUT_VERIFIER_COMMIT=$commit exec sh "$copie/tests/banc/tout-verifier.sh"
fi
. "$r/coquille/outils/lieux.sh"; etat=$(etat_git "$r")
out=${TOUT_VERIFIER_DIR:-/dev/shm/tout-verifier}; rm -rf "$out"; mkdir -p "$out"
verdicts=$out/verdicts
arbre=${TOUT_VERIFIER_ARBRE:?TOUT_VERIFIER_ARBRE missing}
# 🛑 A proof seen GREEN is never replayed (operator 20/12/2026): `deja <key>` prints the tree it was proven on.
prouvees=$etat/banc/lignes-prouvees; mkdir -p "${prouvees%/*}"; touch "$prouvees"
deja() { awk -v k="$1" '$1 == k { t = $2; f = 1 } END { if (f) print t; exit !f }' "$prouvees"; }
prouver() { deja "$1" > /dev/null || printf '%s %s %s\n' "$1" "$arbre" "$(date +%F)" >> "$prouvees"; }
a_jouer() { for k; do deja "$k" > /dev/null || return 0; done; return 1; }   # true while one key is still unproven
ligne() {
  # A proven key whose line and row were retired (ORDER below) says nothing more: its proof code stays behind a_jouer,
  # never replayed, and no ORDER asks the same retirement twice.
  if deja "$1" > /dev/null && ! grep -q "^# ligne: $1 |" "$0"; then return; fi
  if d=$(deja "$1"); then
    printf 'LINE %s: GREEN proven on %s, not replayed: retire its line\n' "$1" "$d" | tee -a "$verdicts"; return
  fi
  printf 'LINE %s: %s %s\n' "$1" "$2" "$3" | tee -a "$verdicts"
  [ "$2" = GREEN ] && prouver "$1"
}
ms() { date +%s%3N; }
# 🛑 The speed requirements of the lines, written ONCE here and nowhere else (an environment variable of the same name
# overrides one for a launch); a verdict reads these names, never a number (guard 179). Revising one = its cause and
# measure in the commit (assay C13: a requirement can be revised, never in silence).
: "${EXIGE_PORTE_PASSE_MS:=600000}" # door waits of the bench pass builds, added up (forge.conf budget-s 600)
: "${EXIGE_FORGE_TEST_MS:=9000}"     # forge test of a built crate, door wait taken off
: "${EXIGE_CONTROLES_FROID_MS:=9000}" # cold static checks (a commit of commun.sh under its 10 s)
: "${EXIGE_RECONSTRUCTION_S:=30}"    # clean rebuild of our crates, cargo's own time
: "${EXIGE_RECONSTRUCTION_JOBS:=7}"  # jobs that time assumes (critical path 23.8 s, 08/12); fewer = memory judged, not crates
: "${EXIGE_BUREAU_MS:=5000}"         # bureau step right after a cold VM boot
: "${EXIGE_TOUR_S:=25}"              # a bench pass on a warm VM
: "${EXIGE_PORTE_COPIE_MS:=500}"     # door wait of a bench copy beside a rank-1 build (a yield = a stop + a ledger write)
section() { echo "== $1 ($(date +%H:%M:%S))"; }

# --- 1. The bench pass (--vm): static, Rust, VM placement, touched routes, one hardware profile.
section "bench pass --vm"
# 🛑 A verdict is made ONLY of what THIS pass wrote (20/12/2026: 19-bluetooth judged RED on a journal line of days ago,
#    the full suite RED on an old « mixed », while neither ran in the pass). Like a CI run, never the history: the
#    route verdict is ASKED of assay by test AND tree (C30 `assay result`, a result of another tree never answers),
#    the full-suite record compared with its value here. Never a verdict grepped in a log.
full_avant=$(cat "$etat/assay/full" 2>/dev/null)
# 19/12: the door deadlock (4 h at vm:09-volume) is read here: every door wait of the pass, reported by admit.
ADMIT_WAIT_REPORT=$out/porte-banc; : > "$ADMIT_WAIT_REPORT"; chemin_vers_windows ADMIT_WAIT_REPORT
t0=$(ms); sh "$r/tests/banc.sh" --vm > "$out/banc.log" 2>&1; code_banc=$?; tour=$(( ($(ms) - t0) / 1000 ))
unset ADMIT_WAIT_REPORT
grep -E '^(BENCH|SLOW|LOAD|ROUGE|assay: |bureau done|== )' "$out/banc.log"
echo "bench pass: exit $code_banc in $tour s"

# --- 2. The full suite is NOT waited for (operator 20/12/2026): assay plays it alone in its background queue (C12);
# its record is read at the verdicts, as it stands then.

# --- 3. One sabotage per route 42 to 54: RED expected (the route sees its defect), code put back by the bench.
# A route already seen red is never sabotaged again (sabotage:<route> in lignes-prouvees).
touch "$out/sabotages" "$out/profils"
if a_jouer sabotages-42-54; then
  section "sabotages 42 to 54"
  for f in tests/vm/4[2-9]-*.sh tests/vm/5[0-4]-*.sh; do
    n=$(basename "$f" .sh)
    if d=$(deja "sabotage:$n"); then echo "sabotage $n: seen red on $d, not replayed"; echo "$n 1" >> "$out/sabotages"; continue; fi
    sh "$r/tests/banc.sh" --sabotage "$n" > "$out/sabotage-$n.log" 2>&1; c=$?
    echo "sabotage $n: exit $c"; echo "$n $c" >> "$out/sabotages"; [ "$c" -eq 1 ] && prouver "sabotage:$n"
  done
fi

# --- 4. Every hardware profile once; a profile already green is never replayed (profil:<name>).
if a_jouer hardware-matrix; then
  section "hardware profiles"
  grep -vE '^[[:space:]]*(#|$)' tests/vm/profils.txt | cut -d'|' -f1 | while read -r n; do
    if d=$(deja "profil:$n"); then echo "profile $n: green on $d, not replayed"; echo "$n 0" >> "$out/profils"; continue; fi
    sh "$r/tests/banc/assay/profil.sh" "$n" > "$out/profil-$n.log" 2>&1; c=$?
    echo "profile $n: exit $c $(grep -m1 -E 'ROUGE|green|vert|healthy' "$out/profil-$n.log" | cut -c1-160)"; echo "$n $c" >> "$out/profils"
    [ "$c" -eq 0 ] && prouver "profil:$n"
  done
fi

# --- 5. Speed measures.
section "speed"
. "$r/tests/banc/assay/commun.sh"   # compiler_coquille: the bench's ONE door to build (compiler.ps1 under WSL, forge natively)
# 🛑 A timed build NEVER counts its wait at the memory door (doc admit-attente-hors-porte.md, 19/12/2026: forge test
#    timed 202 s, of which ~1 min waiting for room): `ADMIT_WAIT_REPORT` names a file where admit writes `wait|done <id>
#    <unix ms>` (FROZEN format, admit_decide::wait_line); `porte_ms` adds the waits up, open ones up to now.
chrono_porte() ( ADMIT_WAIT_REPORT=$1; : > "$1"; chemin_vers_windows ADMIT_WAIT_REPORT; shift; compiler_coquille "$@" )
# 🛑 The build BEFORE the timed test is `test --no-run`, never `build --tests`: cargo test builds the same units with
#    other fingerprints (19/12: 10 crates rebuilt inside the timed `test`), so the timed step would compile.
c_bt=0 c_ft=0 ft=0 pt=0 c_vf=0 vf=0 cv=""; touch "$out/forge-test.log"
if a_jouer forge-test; then
compiler_coquille 'test --no-run -p coquille-settings' > "$out/build-tests.log" 2>&1; c_bt=$?
t0=$(ms); chrono_porte "$out/porte-test" 'test -p coquille-settings' > "$out/forge-test.log" 2>&1; c_ft=$?
pt=$(porte_ms "$out/porte-test"); ft=$(( $(ms) - t0 - pt ))
fi
pb=$(porte_ms "$out/porte-banc")
if [ "$pb" -le "$EXIGE_PORTE_PASSE_MS" ]; then ligne door-deadlock-gone GREEN "bench pass ended (exit $code_banc), its door waits $pb ms in all"
else ligne door-deadlock-gone RED "bench pass door waits $pb ms in all ($EXIGE_PORTE_PASSE_MS max)"; fi
echo "forge test of a built crate: exit $c_ft in $ft ms (door wait $pt ms taken off)"
froid=$out/memo-froid; mkdir -p "$froid"
# 🛑 A time is judged with NO foreign heavy work beside it (assay C13: LOAD, never SLOW). Paid 20/12, pass 1797771226:
#    9 799 ms for 9 000, measured while the fake PC installed beside it. charge.sh (the bench's ONE load-check) is read
#    before AND after; code 2 (door unreadable) excuses nothing: the time is then judged as is.
charge_vu() { sh tests/banc/assay/charge.sh 2>/dev/null || return 0; }
if a_jouer commit-commun; then
cv=$(charge_vu)
t0=$(ms); MEMO=$froid sh tests/verifier.sh > "$out/verifier-froid.log" 2>&1; c_vf=$?; vf=$(( $(ms) - t0 ))
cv=$(printf '%s\n%s\n' "$cv" "$(charge_vu)" | grep -v '^$' | sort -u | paste -sd, -)
echo "cold static checks (a commit of commun.sh): exit $c_vf in $vf ms"
fi

# --- 5b. Beside a foreign build (class 5, 19/12/2026): the probe holds the door's spare room at rank 1 and burns half
# the cores, like a dev build; ONE route replayed on unchanged code (`--again`, assay C1). A bench copy (rank 2) must
# make it yield (door wait measured), and a step over budget beside it must say LOAD, never SLOW.
c_sd=0 c_ch=0; touch "$out/sonde.log" "$out/charge.log"
if a_jouer clone-never-waits slow-under-load; then
section "beside a foreign build"
sh tests/banc/charge-sonde.sh demarrer > "$out/sonde.log" 2>&1; c_sd=$?; cat "$out/sonde.log"
fi
if [ "$c_sd" -eq 0 ] && a_jouer clone-never-waits slow-under-load; then
  sh "$r/tests/banc.sh" --vm --again vm:09-volume > "$out/charge.log" 2>&1; c_ch=$?
  sh tests/banc/charge-sonde.sh arreter
  grep -E '^(BENCH|SLOW|LOAD|ROUGE|again|assay: 09-volume|vm phases)' "$out/charge.log"
  echo "pass beside the probe: exit $c_ch"
fi

# --- 5c. Clean rebuild of OUR crates only: COQUILLE_RECONSTRUIRE asks compiler.sh to drop our fingerprints (third-party
# kept) once it HOLDS the restored zone (`chantier.sh oublier-notres`). 🛑 Never a marker written into the zone from
# here: 20/12/2026 (pass 1797802078) a fake `.racine` was wiped by a give-back + restore, 0.92 s, nothing measured.
# No « fingerprints dropped » line in the log = UNKNOWN, never a verdict on the crates. 🛑 LAST of the builds, the idle bench VM STOPPED first (19/12/2026, pass 1797693700:
# run beside the VM, vmmemWSL 8 GB, the door granted 1 job, « 2m 27s » judged the free memory, not the crates).
# The jobs forge granted are read and named: fewer than EXIGE_RECONSTRUCTION_JOBS = UNKNOWN, never a crate verdict.
c_cl=0 c_rb=0 fin="" jobs=0
if a_jouer rebuild-speed; then
section "clean rebuild"
sh "$r/vm_arreter.sh"
t0=$(ms); ( COQUILLE_RECONSTRUIRE=1; valeur_vers_windows COQUILLE_RECONSTRUIRE; chrono_porte "$out/porte-rebuild" 'build --tests --timings' ) > "$out/rebuild.log" 2>&1; c_rb=$?
pr=$(porte_ms "$out/porte-rebuild"); rb=$(( $(ms) - t0 - pr ))
fin=$(grep -m1 'Finished' "$out/rebuild.log")
jobs=$(sed -n 's/^forge: \([0-9]*\) job(s).*/\1/p' "$out/rebuild.log" | tail -1)
echo "clean rebuild: clean exit $c_cl, build exit $c_rb in $rb ms on ${jobs:-?} job(s); $fin"
fi

# --- 6. One verdict per line.
section "verdicts"
route() { assay result vm "$1" --tree "$arbre" 2>/dev/null | awk 'NR == 1 { print $1 }'; }
vu=$(route 19-bluetooth)
case $vu in green) ligne bluetooth GREEN "19-bluetooth green, no window left" ;; red) ligne bluetooth RED "19-bluetooth red" ;; *) ligne bluetooth UNKNOWN "19-bluetooth not played" ;; esac
b=$(sed -n 's/^bureau done (\([0-9]*\) ms.*/\1/p' "$out/banc.log" | tail -1)
# 🛑 Over budget beside foreign load = assay's own LOAD verdict (C13) read on its line, never RED (20/12/2026, pass
#    1797775559: bureau 11 736 ms judged RED while assay said « bureau budget … beside coquille build zone, fake PC disk »).
bl=$(grep -o 'bureau budget ([^)]*) beside [^;]*' "$out/banc.log" | tail -1)
if [ -z "$b" ]; then ligne cold-bureau UNKNOWN "bureau step not run (nothing new to place)"
elif [ "$b" -le "$EXIGE_BUREAU_MS" ]; then ligne cold-bureau GREEN "bureau $b ms"
elif [ -n "$bl" ]; then ligne cold-bureau UNKNOWN "$bl: not judged (assay LOAD)"
else ligne cold-bureau RED "bureau $b ms for $EXIGE_BUREAU_MS"; fi
if grep -q '^SLOW: profil' "$out/banc.log"; then ligne profile-budget RED "$(grep -m1 '^SLOW: profil' "$out/banc.log")"
elif grep -q '^== profil' "$out/banc.log"; then ligne profile-budget GREEN "profil step within 20000 ms"
else ligne profile-budget UNKNOWN "profil step not run in the pass"; fi
froide=$(grep -q '^== demarrer' "$out/banc.log" && echo "cold VM start (declared exception)" || echo "VM warm")
# 🛑 A time is judged on a GREEN pass only, its door waits taken off (20/12/2026: 107 s judged RED on a pass whose rust
#    step was killed and that waited at the door: the number said nothing about the bench's speed).
tour=$(( tour - $(porte_ms "$out/porte-banc") / 1000 ))
if [ "$code_banc" -ne 0 ]; then ligne replay-round UNKNOWN "bench pass not green (exit $code_banc): its time judges nothing"
elif [ "$tour" -le "$EXIGE_TOUR_S" ]; then ligne replay-round GREEN "bench pass $tour s, $froide"
elif grep -q '^== demarrer' "$out/banc.log"; then ligne replay-round UNKNOWN "bench pass $tour s, $froide: judged on a warm VM only"
else ligne replay-round RED "bench pass $tour s on a warm VM ($EXIGE_TOUR_S max)"; fi
full=$(cat "$etat/assay/full" 2>/dev/null); reste=$(grep -c . "$etat/assay/queued" 2>/dev/null || true)
case $full in "green $arbre"*) ligne full-suite GREEN "full suite green on $arbre" ;;
  *) if [ "$full" = "$full_avant" ]; then ligne full-suite UNKNOWN "full suite still played alone by assay's background queue, never waited for (last record: ${full:-none})"
     else ligne full-suite RED "full: ${full:-none}, queued left ${reste:-0}"; fi ;; esac
ok=$(awk '$2 == 1' "$out/sabotages" | wc -l); tous=$(wc -l < "$out/sabotages")
aveugles=$(awk '$2 != 1 { printf "%s(%s) ", $1, $2 }' "$out/sabotages")
[ "$ok" -eq "$tous" ] && ligne sabotages-42-54 GREEN "$ok of $tous seen red" || ligne sabotages-42-54 RED "$ok of $tous red; not red: $aveugles"
pv=$(awk '$2 == 0' "$out/profils" | wc -l); pt=$(wc -l < "$out/profils")
pr=$(awk '$2 != 0 { printf "%s(%s) ", $1, $2 }' "$out/profils")
[ "$pv" -eq "$pt" ] && ligne hardware-matrix GREEN "$pv of $pt profiles green" || ligne hardware-matrix RED "$pv of $pt green; others: $pr"
# 🛑 The line times a TEST of a built crate: a timed run that compiled measured a build (20/12/2026: 15 s judged RED
#    while the build before had not finished), so it says so, UNKNOWN, with the build's exit and the crates compiled.
nc=$(grep -c '^ *Compiling ' "$out/forge-test.log" 2>/dev/null); nc=${nc:-0}
if [ "$c_ft" -ne 0 ]; then ligne forge-test RED "exit $c_ft in $ft ms: $(grep -m1 -E 'error|FAILED|panicked' "$out/forge-test.log")"
elif [ "$nc" -gt 0 ]; then ligne forge-test UNKNOWN "$nc crate(s) compiled inside the timed test (build before: exit $c_bt): a build timed, not a test"
elif [ "$ft" -le "$EXIGE_FORGE_TEST_MS" ]; then ligne forge-test GREEN "$ft ms"
else ligne forge-test RED "exit 0 in $ft ms ($EXIGE_FORGE_TEST_MS max), nothing compiled"; fi
if [ "$c_vf" -eq 0 ] && [ "$vf" -le "$EXIGE_CONTROLES_FROID_MS" ]; then ligne commit-commun GREEN "cold checks $vf ms"
elif [ "$c_vf" -eq 0 ] && [ -n "$cv" ]; then ligne commit-commun UNKNOWN "cold checks $vf ms beside foreign load ($cv): not judged"
else ligne commit-commun RED "cold checks exit $c_vf in $vf ms ($EXIGE_CONTROLES_FROID_MS max)"; fi
# cargo writes « in 42.10s » or « in 1m 33s »: both read as whole seconds (19/12: the minute form read as nothing).
s=$(echo "$fin" | sed -n 's/.* in \([0-9]*m \)\{0,1\}\([0-9]*\)\(\.[0-9]*\)\{0,1\}s.*/\1 \2/p' | awk 'NF{m=0; if ($1 ~ /m$/) {m=$1+0; $1=""}; print m*60+$NF}')
# 🛑 Fewer jobs than assumed judges the free memory, whether the build ended OR forge's budget cut it (code 6): 20/12,
# pass 1797799739, 1 job cut at 600 s was read RED before the jobs were looked at. Any other failure stays RED.
if [ "$c_cl" -eq 0 ] && { [ "$c_rb" -eq 0 ] || [ "$c_rb" -eq 6 ]; } && [ "${jobs:-0}" -lt "$EXIGE_RECONSTRUCTION_JOBS" ]; then ligne rebuild-speed UNKNOWN "${jobs:-no} job(s) granted by the memory door ($EXIGE_RECONSTRUCTION_JOBS assumed), build exit $c_rb: free memory judged, not the crates; $fin"
elif [ "$c_rb" -eq 0 ] && ! grep -q "clean rebuild asked: our crates' fingerprints dropped" "$out/rebuild.log"; then ligne rebuild-speed UNKNOWN "our crates were never dropped (no « fingerprints dropped » line): a build of nothing, not a rebuild; $fin"
elif [ "$c_cl" -ne 0 ] || [ "$c_rb" -ne 0 ] || [ -z "$s" ]; then ligne rebuild-speed RED "clean exit $c_cl, build exit $c_rb, « $fin »"
elif [ "$s" -le "$EXIGE_RECONSTRUCTION_S" ]; then ligne rebuild-speed GREEN "$fin"; else ligne rebuild-speed RED "$fin ($EXIGE_RECONSTRUCTION_S s max)"; fi
fl=$(grep -c . "$etat/assay/flaky" 2>/dev/null || true)
ligne flaky-routes "$( [ "${fl:-0}" -eq 0 ] && echo UNKNOWN || echo RED)" "flaky list ${fl:-0}; 10 green passes in a row = 10 launches, this is one"
grep -q '^background-copy' assay.conf && ligne frozen-queue GREEN "background-copy wired" || ligne frozen-queue RED "background-copy missing from assay.conf"
if [ "$c_sd" -ne 0 ]; then
  for k in clone-never-waits slow-under-load; do ligne "$k" UNKNOWN "probe not started: $(tail -n 1 "$out/sonde.log")"; done
else
  # The copy's door wait: « door N ms » of its clone parts (vm_instantane.sh), named with its route by lancer.sh.
  # The copy's door wait = what the door says it waited (`waited N ms` of its clone parts, admit's report), never the
  # time to start admit and wsl.exe (20/12/2026: « door 767 ms » judged red with nothing to wait for).
  porte=$(grep '09-volume' "$out/charge.log" | sed -n 's/.*, waited \([0-9]*\) ms).*/\1/p' | tail -1)
  v09=$(grep -h 'assay: 09-volume ' "$out/charge.log" | tail -1 | awk '{print $3}')
  if [ -z "$porte" ] || [ -z "$v09" ]; then ligne clone-never-waits UNKNOWN "09-volume not judged beside the probe (door « $porte », verdict « $v09 »)"
  elif [ "$porte" -le "$EXIGE_PORTE_COPIE_MS" ] && [ "$v09" = green ]; then ligne clone-never-waits GREEN "09-volume green, its copy waited $porte ms at the door beside a rank-1 build (door's own report)"
  else ligne clone-never-waits RED "09-volume $v09, its copy waited $porte ms at the door ($EXIGE_PORTE_COPIE_MS max)"; fi
  if grep -q '^SLOW: ' "$out/charge.log"; then ligne slow-under-load RED "$(grep -m1 '^SLOW: ' "$out/charge.log")"
  elif grep -q '^LOAD: ' "$out/charge.log" && [ "$c_ch" -eq 3 ]; then ligne slow-under-load GREEN "$(grep -m1 '^LOAD: ' "$out/charge.log" | cut -c1-160); bench UNKNOWN"
  else ligne slow-under-load UNKNOWN "no step overran beside the probe (exit $c_ch): nothing to excuse"; fi
fi
# --- The fake PC chain (class 6, 19/12/2026, operator: « fais passer par la porte »): Windows' admin door, its own
# trial VM and disk, every heavy part through the memory door. 🛑 Played AFTER every other step, never beside them
# (20/12/2026, launch 1797784260: started first, its installation asked 10 548 MB while the bench pass and its VM held
# the room at the same rank; it waited the door's wait-limit (600 s) and gave up, the chain never played and two
# lines stayed UNKNOWN). Two heavy jobs of ONE launch that cannot fit together are SEQUENCED by the launch, never left
# to race at the door; and no timed line of this launch runs beside it any more. Guard 176.
c_fpc=0; touch "$out/faux-pc.log"
if a_jouer memory-door-real-arch smart-memory-door; then
section "fake PC chain (admin door, after the bench)"
sh "$r/tests/banc/faux-pc-porte.sh" "${TOUT_VERIFIER_COMMIT:?TOUT_VERIFIER_COMMIT missing}" > "$out/faux-pc.log" 2>&1; c_fpc=$?
grep -aE '^(fake PC|lease|BANC-OS|chain|FAKE PC|LEASE|REFUSED)' "$out/faux-pc.log" | cut -c1-200
fi
pas=$(grep -a '^fake PC: .*not played\|^fake PC: .*not \(made\|moved\|at\)' "$out/faux-pc.log" | tail -n 1)
porte_os='^BANC-OS \(vert \|ROUGE\) \(memory door of this system\|a job admitted by this system\|forge-evict-idle.timer\|one pass of forge-evict-idle\)'
pv=$(grep -ac "$porte_os" "$out/faux-pc.log"); pr=$(grep -a "$porte_os" "$out/faux-pc.log" | grep -a 'BANC-OS ROUGE' | head -n 1)
if [ -n "$pr" ]; then ligne memory-door-real-arch RED "$pr"
elif [ "$pv" -eq 4 ]; then ligne memory-door-real-arch GREEN "door answers, a job admitted, evict-idle timer active, one pass 0 (fake PC, chain code $c_fpc)"
else ligne memory-door-real-arch UNKNOWN "${pas:-door lines of the fake PC bench: $pv of 4 (chain code $c_fpc)}"; fi
bl=$(grep -a '^lease: ' "$out/faux-pc.log" | tail -n 1)
case $bl in
  "lease: probe released"*) ligne smart-memory-door GREEN "${bl#lease: } (chain code $c_fpc)" ;;
  "lease: ROUGE"*) ligne smart-memory-door RED "${bl#lease: ROUGE }" ;;
  *) ligne smart-memory-door UNKNOWN "${bl:-${pas:-no lease check (chain code $c_fpc)}}" ;;
esac
ligne replication UNKNOWN "a Claude Code session inside the bench VM has no launcher yet"
for k in os-gaps os-gaps-13-15 every-setting proof-only; do ligne "$k" "$(case $full in "green $arbre"*) echo GREEN ;; *) echo UNKNOWN ;; esac)" "judged by the full suite on this tree (routes + preuves.txt), never waited for"; done
ligne hidden-target UNKNOWN "no VM route activates by name an entry scrolled out of its list yet"
# Read from .assay-gates: a ceiling left on a coquille file = the split is not done (the routes prove it once none is).
plafonds=$(grep -c '^file-size coquille/' .assay-gates || true)
ligne coquille-split "$([ "$plafonds" = 0 ] && echo GREEN || echo RED)" "$plafonds coquille file(s) still above 800 lines (.assay-gates ceilings)"
for k in arch-on-e os-modifies-itself desktop-memory; do echo "LINE $k: SKIPPED real PC" >> "$verdicts"; done
coeur=0; for k in core piece bridge bus; do [ -f "coquille/crates/$k/Cargo.toml" ] && coeur=$((coeur + 1)); done
ligne core-cycle "$([ "$coeur" = 4 ] && echo GREEN || echo RED)" "$coeur of 4 core parts in their own crate"
echo "LINE typical-day: SKIPPED judged by eye in the VM, never by this launch" >> "$verdicts"
g=$(grep -c ': GREEN ' "$verdicts"); rr=$(grep -c ': RED ' "$verdicts"); u=$(grep -c ': UNKNOWN ' "$verdicts"); sk=$(grep -c ': SKIPPED ' "$verdicts")
echo "LINES: $g green, $rr red, $u unknown, $sk skipped"
dones=$(grep -o '^LINE [a-z0-9-]*: GREEN' "$verdicts" | cut -d' ' -f2 | tr -d : | sort -u | paste -sd' ' -)
[ -n "$dones" ] && echo "ORDER: retire the proven lines from tests/banc/a-faire.txt (never replayed again): $dones"
[ "$rr" -gt 0 ] && exit 1; [ "$u" -gt 0 ] && exit 3; exit 0
}
