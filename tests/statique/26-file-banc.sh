# FAST and SOBER bench (29/11/2026, operator: « we cannot wait », « there are things you cannot do
# at the same time because of memory »):
# 1. assay keeps in the foreground what fits in the budget (background reds first, then the change, the shortest
#    first) and puts EVERYTHING else in the background queue (C4, C5); these are the rules of the original queue
#    script, proven on 20,000 cases by assay's oracles (crates/assay/src/old_bench.rs, C20, 20/12/2026);
# 2. the bench (tests/banc/assay/parcours.sh) plays lancer.sh ONLY on the foreground chosen by assay ({tests}, C4): no full bench in the foreground;
# 3. the VM fits in 2 GB and gives its free pages back to the PC (free-page-reporting balloon, vm_demarrer.sh).
# couvre: assay.conf tests/banc/assay/copie-fond.sh tests/banc/assay/parcours.sh vm_demarrer.sh coquille/outils/lieux.sh vm_coquille.sh vm_run.sh tests/vm/lancer.sh
# sabotage: an age reading without a ceiling, banc.sh that plays the whole selection ($sel), a 4 GB VM without balloon, a QEMU that inherits the lock,
#   a programme placed without the VM's lock (coquille restarted in the middle of a background route),
#   an assay.conf without `background-copy` (the queue would play the live folder and stop at every edit)
. "$(dirname "$0")/commun.sh"
k=$(memo_cle "$racine/assay.conf" "$racine/tests/banc/assay/copie-fond.sh" "$racine/tests/banc/assay/parcours.sh" "$racine/tests/vm/lancer.sh" "$racine/vm_coquille.sh" "$racine/vm_demarrer.sh" "$racine/vm_run.sh" "$racine/coquille/outils/lieux.sh" "$racine/tests/vm/commun.sh")
if memo_lire 26-file-banc "$k" > /dev/null; then ok "file-banc: kept verdict (same queue and VM scripts)"; exit $rouge; fi
t=$(mktemp -d)
# 2 and 3: shape guards, each replayed on its sabotage
joue_tout() { grep -v '^[[:space:]]*#' "$1" | grep 'vm/lancer.sh' | grep -v '"\$@"'
  grep -q '^run sh tests/banc/assay/parcours.sh {tests}$' "$racine/assay.conf" || echo "assay.conf: the vm step does not play the bounded selection ({tests})"; }
vm_lourde() { grep -q -- '-m 2G' "$1" && grep -q 'free-page-reporting=on' "$1" || echo "VM without 2 GB or without balloon"
  # Own unit = lancer_par_porte (lieux.sh, 07/12/2026: its systemd-run --unit is judged by guard 98).
  grep -v '^[[:space:]]*#' "$1" | grep -Eq '^ *lancer_par_porte (arch-apercu|"\$_q_u") ' || echo "QEMU child of the caller (killed with banc-fond.service, 30/11; inherited lock, 29/11)"
  grep -v '^[[:space:]]*#' "$1" | grep -q -- '-daemonize' && echo "QEMU daemonised outside its systemd unit"; }
[ -z "$(joue_tout "$racine/tests/banc/assay/parcours.sh")" ] && ok "the bench plays only the bounded foreground" || ko "the bench plays routes over budget: $(joue_tout "$racine/tests/banc/assay/parcours.sh")"
[ -z "$(vm_lourde "$racine/coquille/outils/lieux.sh")" ] && ok "2 GB VM that gives its free pages back (vm_qemu, the one QEMU command)" || ko "lieux.sh vm_qemu: $(vm_lourde "$racine/coquille/outils/lieux.sh")"
sed 's|lancer.sh "$@"|lancer.sh tests/vm/*.sh|' "$racine/tests/banc/assay/parcours.sh" > "$t/banc.sh"
sed 's/-m 2G/-m 4G/' "$racine/coquille/outils/lieux.sh" > "$t/vm.sh"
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
plafond() { grep -v '^[[:space:]]*#' "$1" | grep -q '^timeout [0-9]* sh "$d/vm_ssh.sh"' || echo x; }
[ -z "$(plafond "$racine/vm_run.sh")" ] && ok "vm_run.sh caps its measure (lock never held without end)" || ko "vm_run.sh without a ceiling: a killed caller keeps the VM's lock (04/12, 228 s)"
sed "s/^timeout 60 //" "$racine/vm_run.sh" > "$t/sansplafond.sh"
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
