# FAST and SOBER bench (29/11/2026, operator: « we cannot wait », « there are things you cannot do
# at the same time because of memory »):
# 1. assay keeps in the foreground what fits in the budget (background reds first, then the change, the shortest
#    first) and puts EVERYTHING else in the background queue (C4, C5); these are the rules of the original queue
#    script, proven on 20,000 cases by assay's oracles (crates/assay/src/old_bench.rs, C20, 20/12/2026);
# 2. the bench (tests/banc/assay/parcours.sh) plays lancer.sh ONLY on the foreground chosen by assay ({tests}, C4): no full bench in the foreground;
# 3. the VM fits in 2 GB and gives its free pages back to the PC (free-page-reporting balloon, vm_demarrer.sh).
# couvre: assay.conf tests/banc/assay/copie-fond.sh tests/banc/assay/parcours.sh tests/banc/assay/bureau.sh vm_demarrer.sh coquille/outils/lieux.sh vm_coquille.sh vm_run.sh tests/vm/lancer.sh tests/vm/commun.sh
# sabotage: an age reading without a ceiling, banc.sh that plays the whole selection ($sel), a 4 GB VM without balloon, a QEMU that inherits the lock,
#   a download of the packages cut at 60 s, a ceiling of 0 (= none),
#   a programme placed without the VM's lock (coquille restarted in the middle of a background route),
#   an assay.conf without `background-copy` (the queue would play the live folder and stop at every edit)
. "$(dirname "$0")/commun.sh"
k=$(memo_cle "$racine/assay.conf" "$racine/tests/banc/assay/copie-fond.sh" "$racine/tests/banc/assay/parcours.sh" "$racine/tests/banc/assay/bureau.sh" "$racine/tests/vm/lancer.sh" "$racine/vm_coquille.sh" "$racine/vm_demarrer.sh" "$racine/vm_run.sh" "$racine/coquille/outils/lieux.sh" "$racine/tests/vm/commun.sh")
if memo_lire 26-file-banc "$k" > /dev/null; then ok "file-banc: kept verdict (same queue and VM scripts)"; exit $rouge; fi
t=$(mktemp -d)
# 2 and 3: shape guards, each replayed on its sabotage
joue_tout() { grep -v '^[[:space:]]*#' "$1" | grep 'vm/lancer.sh' | grep -v '"\$@"'
  grep -q '^run sh tests/banc/assay/parcours.sh {tests}$' "$racine/assay.conf" || echo "assay.conf: the vm step does not play the bounded selection ({tests})"; }
vm_lourde() { grep -q '^VM_GUEST_MB=2048$' "$1" && grep -q -- '-m [$]{VM_GUEST_MB}M ' "$1" && grep -q 'free-page-reporting=on' "$1" || echo "VM without 2 GB or without balloon"
  # Own unit = lancer_par_porte (lieux.sh, 07/12/2026: its systemd-run --unit is judged by guard 98).
  grep -v '^[[:space:]]*#' "$1" | grep -Eq '^ *lancer_par_porte (arch-apercu|"\$_q_u") ' || echo "QEMU child of the caller (killed with banc-fond.service, 30/11; inherited lock, 29/11)"
  grep -v '^[[:space:]]*#' "$1" | grep -q -- '-daemonize' && echo "QEMU daemonised outside its systemd unit"; }
[ -z "$(joue_tout "$racine/tests/banc/assay/parcours.sh")" ] && ok "the bench plays only the bounded foreground" || ko "the bench plays routes over budget: $(joue_tout "$racine/tests/banc/assay/parcours.sh")"
[ -z "$(vm_lourde "$racine/coquille/outils/lieux.sh")" ] && ok "2 GB VM that gives its free pages back (vm_qemu, the one QEMU command)" || ko "lieux.sh vm_qemu: $(vm_lourde "$racine/coquille/outils/lieux.sh")"
sed 's|lancer.sh "$@"|lancer.sh tests/vm/*.sh|' "$racine/tests/banc/assay/parcours.sh" > "$t/banc.sh"
sed 's/^VM_GUEST_MB=2048$/VM_GUEST_MB=4096/' "$racine/coquille/outils/lieux.sh" > "$t/vm.sh"
sed 's/^ *lancer_par_porte "\$_q_u" .*\\$/  \\/' "$racine/coquille/outils/lieux.sh" > "$t/vm-herite.sh"
[ -n "$(vm_lourde "$t/vm-herite.sh")" ] && ok "guard seen red on a QEMU child of the caller" || ko "guard BLIND (QEMU child of the caller)"
[ -n "$(joue_tout "$t/banc.sh")" ] && [ -n "$(vm_lourde "$t/vm.sh")" ] && ok "guards seen red on their sabotages" || ko "guard BLIND (full bench or heavy VM)"
sans_verrou() { grep -v '^[[:space:]]*#' "$1" | grep -Eq 'flock( -w ([0-9]+|"\$ATTENTE_MAX_S"))? 9' && grep -q 'exec 9>"$VERROU_VM"' "$1" || echo x; }
[ -z "$(sans_verrou "$racine/vm_coquille.sh")" ] && ok "vm_coquille.sh waits for the VM's lock before restarting the coquille" \
  || ko "vm_coquille.sh restarts the coquille without the VM's lock (background routes broken, 29/11)"
sed '/flock .*9/d' "$racine/vm_coquille.sh" > "$t/pose.sh"
[ -n "$(sans_verrou "$t/pose.sh")" ] && ok "guard seen red on a placement without the lock" || ko "guard BLIND (placement without the lock)"
# One-off measures (vm_run.sh): same lock (01/12: measuring greetd started in the middle of the background queue, 2 Wi-Fi reds).
[ -z "$(sans_verrou "$racine/vm_run.sh")" ] && ok "vm_run.sh waits for the VM's lock (no measure during a route)" \
  || ko "vm_run.sh plays in the VM without the lock (measure during a background route, 01/12)"
sed '/flock -w 60 9/d' "$racine/vm_run.sh" > "$t/mesure.sh"
# vm_run.sh and bureau.sh are EXECUTED in a false root (VM, git and `timeout` replaced): the ceiling really given is read.
f=$t/racine; mkdir -p "$f/coquille/outils" "$f/tests/banc/assay" "$f/bin" "$f/etat"
cp "$racine/coquille/outils/lieux.sh" "$f/coquille/outils/"; cp "$racine/assay.conf" "$f/"; : > "$f/mesure"
echo 'echo played-7c2' > "$f/vm_ssh.sh"
printf '#!/bin/sh\necho "ceiling-$1"; shift; exec "$@"\n' > "$f/bin/timeout"; chmod +x "$f/bin/timeout"
recu() { cp "$1" "$f/vm_run.sh"; PATH="$f/bin:$PATH" VERROU_VM="$f/verrou" sh "$f/vm_run.sh" "$f/mesure" ${2-} 2>&1 | tr '\n' ' '; }
plafond() { [ "$(recu "$1")" = "ceiling-60 played-7c2 " ] && [ "$(recu "$1" 600)" = "ceiling-600 played-7c2 " ] || echo "ceiling not given"
  ! has "$(recu "$1" 0)" played-7c2 || echo "ceiling 0 accepted (none at all)"; }
[ -z "$(plafond "$racine/vm_run.sh")" ] && ok "vm_run.sh caps its measure (lock never held without end)" || ko "vm_run.sh without a ceiling: a killed caller keeps the VM's lock (04/12, 228 s): $(plafond "$racine/vm_run.sh")"
sed 's/^timeout "$plafond" //' "$racine/vm_run.sh" > "$t/sansplafond.sh"
sed '/^case "$plafond"/d' "$racine/vm_run.sh" > "$t/zero.sh"
[ -n "$(plafond "$t/zero.sh")" ] && ok "guard seen red on a ceiling of 0" || ko "guard BLIND (ceiling of 0)"
# Packages to download ⇒ the bureau step's own limit; nothing to download ⇒ the ceiling of a plain measurement.
echo 'g() { echo tree-1; }' > "$f/tests/banc/assay/commun.sh"; : > "$f/vm_copier_theme.sh"; : > "$f/vm_instantane.sh"
donne() {   # donne <bureau.sh> <paquets.txt last placed>: its output, vm_run.sh saying the ceiling it received
  sed 's|/tmp/banc-|'"$f"'/banc-|g' "$1" > "$f/bureau.sh"; echo "$2" > "$f/etat/paquets"
  echo 'echo "poste paquets 1 given-${2:-none}"' > "$f/vm_run.sh"
  (cd "$f" && ASSAY_TREE=x ASSAY_STATE="$f/etat" sh bureau.sh 2>&1); }
limite=$(awk '$1=="step"{e=$2} e=="bureau" && $1=="limit"{print $2/1000}' "$racine/assay.conf")
pose() { has "$(donne "$1" tree-0)" "given-$limite" && has "$(donne "$1" tree-1)" given-none || echo x; }
[ -z "$(pose "$racine/tests/banc/assay/bureau.sh")" ] && ok "the packages' download gets the bureau step's limit ($limite s), and only it" \
  || ko "bureau.sh: the packages' download does not get the bureau step's limit: $(donne "$racine/tests/banc/assay/bureau.sh" tree-0 | tail -2)"
sed 's/ $plafond > / > /' "$racine/tests/banc/assay/bureau.sh" > "$t/court.sh"
[ -n "$(pose "$t/court.sh")" ] && ok "guard seen red on a download cut at 60 s" || ko "guard BLIND (download cut at 60 s)"
[ -n "$(plafond "$t/sansplafond.sh")" ] && ok "guard seen red on a measure without a ceiling" || ko "guard BLIND (measure without a ceiling)"
[ -n "$(sans_verrou "$t/mesure.sh")" ] && ok "guard seen red on a measure without the lock" || ko "guard BLIND (measure without the lock)"
# Age of the VM noted per route (cold against run-in), file capped at 2,000 lines.
ages() { grep -v '^[[:space:]]*#' "$1" | grep -q 'tail -n 1999 "$_ages"' || echo x; }
[ -z "$(ages "$racine/tests/vm/lancer.sh")" ] && ok "VM age noted at each route, capped" || ko "lancer.sh no longer notes the VM's age per route (or without a ceiling)"
sed 's/tail -n 1999 "$_ages"/cat "$_ages"/' "$racine/tests/vm/lancer.sh" > "$t/ages.sh"
[ -n "$(ages "$t/ages.sh")" ] && ok "guard seen red on an age reading without a ceiling" || ko "guard BLIND (age without a ceiling)"
# 4. C11 (17/12, operator: « editing a file must not stop the queue »): the background queue plays a FROZEN copy of the
#    bench's tree (copie-fond.sh, in memory), never the working folder; without ASSAY_TREE the copy refuses by name.
copie() { grep -v '^[[:space:]]*#' "$1" | grep -qx 'background-copy sh tests/banc/assay/copie-fond.sh' || echo x; }
[ -z "$(copie "$racine/assay.conf")" ] && ok "background queue plays a frozen copy of the bench's tree" || ko "assay.conf without « background-copy sh tests/banc/assay/copie-fond.sh »: every edit stops the queue"
sed '/^background-copy /d' "$racine/assay.conf" > "$t/conf"
[ -n "$(copie "$t/conf")" ] && ok "guard seen red on a conf without the frozen copy" || ko "guard BLIND (no background-copy)"
o=$(cd "$t" && ASSAY_TREE= sh "$racine/tests/banc/assay/copie-fond.sh"); c=$?
[ "$c" = 2 ] && case "$o" in REFUSED*) true ;; *) false ;; esac && ok "frozen copy refused by name without a tree" || ko "copie-fond.sh without ASSAY_TREE: code $c « $o » (expected 2, REFUSED)"
grep -v '^[[:space:]]*#' "$racine/tests/banc/assay/copie-fond.sh" | grep -q '^d=/dev/sh[m]/' && ok "frozen copy lives in memory" || ko "copie-fond.sh writes its copy outside /dev/shm (never an SSD)"
rm -rf "$t"
[ "$rouge" = 0 ] && memo_garder 26-file-banc "$k" vert
exit $rouge
