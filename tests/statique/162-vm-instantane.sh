# FROZEN VM (vm_instantane.sh, 15/12/2026, operator: « make this whole class of slowness impossible »): every route
# plays on a THROW-AWAY copy of the prepared VM, never on the VM itself, and the frozen state is valid only while
# nothing wrote the disk it was taken on. Four rules hold that, each seen red on its sabotage:
#  1. ONE QEMU command for the bench VM and its copies (vm_qemu, lieux.sh): a copy with another machine is refused by
#     QEMU when it loads the state; no bench script writes qemu-system-x86_64 itself.
#  2. lancer.sh plays a route (`jouer`) ONLY inside `essai`, after `cloner` and after VM_SSH_CONF points to that copy.
#  3. vm_demarrer.sh drops the frozen state BEFORE a cold start (the cold VM writes the disk).
#  4. vm_instantane.sh maitre consumes the state (mv) BEFORE the VM it resumes can run.
#  5. every stop of a copy stops its QEMU scope (`<unit>-hote.scope`) too, through arreter_unites (guard 195): the scope dies
#     after its unit, and a copy cloned again under that number would find the name taken (seen 15/12).
#  6. the vm step of assay.conf says `lanes N` and NEVER `foreground all`, and lancer.sh takes its number of copies
#     from ASSAY_LANES alone: the pass plans in wall time (a second copy count in lieux.sh could drift from the plan).
#     Foreground BOUNDED (operator 16/12: « only the concerned ones, the others later »): the reds first (rank 1),
#     then the shortest while the budget holds, the rest in the background queue (`foreground all` made a core
#     change play 100 routes in 626 s before the 3 reds had their verdict).
# couvre: coquille/outils/lieux.sh vm_demarrer.sh vm_instantane.sh tests/vm/lancer.sh tests/banc assay.conf vm_coquille.sh vm_emballage.sh vm_*.sh tests/vm tests/ci
# sabotage: VM beside an orphan copy ; cont assumed taken (no info status after it) ; a route played outside essai, jouer before cloner, oublier after the cold start, maitre without its mv, a copy stopped without its scope, the vm step without `lanes N`, the vm step with `foreground all`, lancer.sh counting copies elsewhere ; copies over the physical cores ; a frozen state of another machine resumed ; the WSL scope waited for on native Linux ; a dead copy waited for without end ; a gesture before the routes without its bound ; the frozen state written by QEMU itself
. "$(dirname "$0")/commun.sh"
qemu_ailleurs() { grep -ln 'qemu-system-x86_64' "$@" 2>/dev/null; }
# jouer_hors_copie <lancer.sh>: lines where a route is played outside essai, or essai's order broken
jouer_hors_copie() {
  awk '
    /^essai\(\) *\{/ { dans = 1; next }
    dans && /^}/ { dans = 0; next }
    /^[[:space:]]*#/ { next }
    dans && /vm_instantane|"\$gel" cloner/ && !cl { cl = NR }
    dans && /VM_SSH_CONF=\$\(/ && !cf { cf = NR }
    /jouer "/ && !/^jouer\(\)/ {
      if (!dans) print FILENAME ":" NR ": route played outside essai"
      else if (!cl || !cf) print FILENAME ":" NR ": route played before its copy is started and addressed"
    }' "$1"
}
# avant_texte <file> <first pattern> <second pattern>: the first pattern comes BEFORE the second (non-comment lines)
avant_texte() { awk -v a="$2" -v b="$3" '/^[[:space:]]*#/ { next } index($0, a) && !x { x = NR } index($0, b) && !y { y = NR } END { exit !(x && y && x < y) }' "$1"; }
q=$(qemu_ailleurs "$racine/vm_demarrer.sh" "$racine/vm_instantane.sh" "$racine"/tests/vm/*.sh "$racine"/tests/banc/*.sh "$racine"/tests/banc/assay/*.sh)
[ -z "$q" ] && ok "one QEMU command for the bench VM and its copies (vm_qemu)" || ko "qemu-system-x86_64 written outside vm_qemu (a copy would not load the frozen state): $q"
j=$(jouer_hors_copie "$racine/tests/vm/lancer.sh")
[ -z "$j" ] && ok "every route plays on a fresh copy (essai: cloner, its ssh config, then jouer)" || ko "$j"
avant_texte "$racine/vm_demarrer.sh" 'vm_instantane.sh" oublier' 'vm_qemu arch-apercu' && ok "a cold start drops the frozen state first" || ko "vm_demarrer.sh starts the VM cold without dropping the frozen state first (copies on a disk that changed)"
sed -n '/^maitre)/,/;;$/p' "$racine/vm_instantane.sh" > "${TMPDIR:-/tmp}/162-maitre.$$"
avant_texte "${TMPDIR:-/tmp}/162-maitre.$$" 'mv "$VM_ETAT" "$VM_ETAT.maitre"' 'vm_qemu arch-apercu' && ok "the VM resumed consumes the frozen state before it runs" || ko "vm_instantane.sh maitre runs the VM before consuming its frozen state"
# portee_oubliee <file>: lines stopping a copy's unit without its -hote.scope in the same call
portee_oubliee() { awk '/^[[:space:]]*#/ { next } /(systemctl stop|arreter_unites) "\$c_u"/ && !/arreter_unites "\$c_u" "\$c_u-hote\.scope"/ { print FILENAME ":" FNR }' "$1"; }
s=$(portee_oubliee "$racine/vm_instantane.sh")
[ -z "$s" ] && appelle "$racine/vm_instantane.sh" 'arreter_unites "[$]c_u" "[$]c_u-hote[.]scope"' && ok "a copy is always stopped with its QEMU scope" || ko "copy stopped without its QEMU scope (name still taken for the next clone): ${s:-no stop of a copy found}"
# voies <assay.conf> <lancer.sh>: what breaks rule 6 (empty = held)
voies() {
  awk '/^step /{ s = $2 } s == "vm" && /^lanes [1-9]/ { l = 1 } s == "vm" && /^foreground all$/ { f = 1 }
    END { if (!l) print "no `lanes N` on the vm step"; if (f) print "`foreground all` on the vm step: the reds wait behind every selected route" }' "$1"
  appelle "$2" 'assay lane count "[$][{]ASSAY_LANES:-1[}]"' || echo "lancer.sh does not take its copy count from ASSAY_LANES (through assay lane count)"
  grep -v '^[[:space:]]*#' "$2" | grep -q 'VM_CLONES' && echo "lancer.sh reads another copy count (VM_CLONES)"
}
v=$(voies "$racine/assay.conf" "$racine/tests/vm/lancer.sh")
[ -z "$v" ] && ok "the pass plays the reds first on its copies, bounded, planned in wall time (lanes, ASSAY_LANES)" || ko "$v"
# 7. (Reads the MACHINE, not only files: no universal memo for this check, memo_cle declared absent on purpose.)
#    Copies at once x vCPUs per copy stay within this machine's PHYSICAL cores minus 2 for the host (15/12: 3 copies of 4
#    vCPUs on 6 cores ran every route 2.4-3.4 times slower, false reds over their ceilings).
coeurs() { _l=$(awk '/^step /{ s = $2 } s == "vm" && /^lanes [0-9]/ { print $2 }' "$1"); _c=$(sed -n 's/^VM_COEURS=\([0-9]*\).*/\1/p' "$2")
  _p=$(lscpu -p=core,socket 2>/dev/null | grep -v '^#' | sort -u | wc -l)
  if [ "$_p" -lt 1 ]; then echo "physical cores unreadable (lscpu)"; elif [ $((_l * _c)) -gt $((_p - 2)) ]; then echo "lanes $_l x VM_COEURS $_c = $((_l * _c)) vCPUs over $_p physical cores minus 2 for the host"; fi; }
v=$(coeurs "$racine/assay.conf" "$racine/coquille/outils/lieux.sh")
[ -z "$v" ] && ok "copies at once x vCPUs fit the physical cores, host kept" || ko "$v"
lc=$(mktemp); sed "s/^lanes [0-9]*/lanes 9/" "$racine/assay.conf" > "$lc"
[ -n "$(coeurs "$lc" "$racine/coquille/outils/lieux.sh")" ] && ok "seen red: copies over the physical cores" || ko "guard BLIND: copies over the physical cores"; rm -f "$lc"
# 8. A frozen state is resumed only by the machine that saved it (16/12: 4-vCPU state loaded by a 2-vCPU QEMU, bench
#    UNKNOWN): figer writes the signature beside it, valide compares it and forgets a foreign state.
signe() { appelle "$1" 'VM_ETAT[.]neuf.*machine > "[$]VM_ETAT[.]machine"' || echo "figer does not sign its state"
  appelle "$1" 'cat "[$]VM_ETAT[.]machine".*= "[$][(]machine[)]"' || echo "valide does not compare the machine signature"; }
v=$(signe "$racine/vm_instantane.sh")
[ -z "$v" ] && ok "a frozen state is resumed only by the machine that saved it" || ko "$v"
ms=$(mktemp); grep -v '= "\$(machine)" \] && exit 0$' "$racine/vm_instantane.sh" > "$ms"
[ -n "$(signe "$ms")" ] && ok "seen red: a frozen state of another machine resumed" || ko "guard BLIND: a frozen state of another machine resumed"; rm -f "$ms"
# Sabotages, each seen red.
t=$(mktemp -d)
printf '%s\n' 'essai() {' '  _o=$(sh "$gel" cloner "$1")' '  VM_SSH_CONF=$(echo "$_o" | tail -n 1)' '  jouer "$2" "$3"' '}' 'jouer "$p" 10' > "$t/hors.sh"
printf '%s\n' 'essai() {' '  jouer "$2" "$3"' '  _o=$(sh "$gel" cloner "$1")' '  VM_SSH_CONF=$(echo "$_o" | tail -n 1)' '}' > "$t/ordre.sh"
printf '%s\n' 'essai() {' '  _o=$(sh "$gel" cloner "$1")' '  VM_SSH_CONF=$(echo "$_o" | tail -n 1)' '  jouer "$2" "$3"' '}' > "$t/bon.sh"
printf '%s\n' 'vm_qemu arch-apercu x' 'sh "$d/vm_instantane.sh" oublier' > "$t/froid.sh"
printf '%s\n' 'qemu-system-x86_64 -m 2G' > "$t/qemu.sh"
grep -v '^lanes ' "$racine/assay.conf" > "$t/conf"; sed 's/^lanes \([0-9]*\)$/lanes \1\nforeground all/' "$racine/assay.conf" > "$t/conf2"
sed 's/"\${ASSAY_LANES:-1}"/"${VM_CLONES:-3}"/' "$racine/tests/vm/lancer.sh" > "$t/lancer.sh"
[ -n "$(jouer_hors_copie "$t/hors.sh")" ] && [ -n "$(jouer_hors_copie "$t/ordre.sh")" ] && [ -z "$(jouer_hors_copie "$t/bon.sh")" ] \
  && ! avant_texte "$t/froid.sh" 'vm_instantane.sh" oublier' 'vm_qemu arch-apercu' && [ -n "$(qemu_ailleurs "$t/qemu.sh")" ] \
  && [ -n "$(sed 's/ "\$c_u-hote\.scope"//' "$racine/vm_instantane.sh" > "$t/portee.sh"; portee_oubliee "$t/portee.sh")" ] \
  && [ -n "$(voies "$t/conf" "$racine/tests/vm/lancer.sh")" ] && [ -n "$(voies "$t/conf2" "$racine/tests/vm/lancer.sh")" ] && [ -n "$(voies "$racine/assay.conf" "$t/lancer.sh")" ] \
  && ok "frozen-VM guard seen red on its 8 sabotages, quiet on the right order" || ko "frozen-VM guard BLIND on a sabotage"
rm -rf "$t" "${TMPDIR:-/tmp}/162-maitre.$$"
# 🛑 Rule 9 (16/12/2026): every placement into the bench VM (program, packaging, desktop) DROPS the frozen state, or
# the copies play what was there before (bench UNKNOWN « the VM's program differs »). Sabotage: the line removed.
oubli() { for f in "$@"; do grep -Eq '(^|\|\| )sh "?(\$ici/)?vm_instantane\.sh"? oublier$' "$f" || echo "$f"; done; }
m=$(oubli "$racine/vm_coquille.sh" "$racine/vm_emballage.sh" "$racine/tests/banc/assay/bureau.sh")
[ -z "$m" ] && ok "frozen VM: each placement (program, packaging, desktop) drops the frozen state" || ko "frozen VM: a placement keeps a frozen state that no longer matches: $m"
appelle "$racine/vm_coquille.sh" '-n "[$][{]COQUILLE_PROGRAMME.*[|][|].*banc/programme-vm' \
  && ok "frozen VM: a profile's placement never rewrites the bench program's fingerprint" || ko "frozen VM: a profile's placement rewrites .git/banc/programme-vm (bench UNKNOWN at the next pass)"
s9=$(mktemp); grep -v 'vm_instantane.sh" oublier' "$racine/vm_emballage.sh" > "$s9"
[ "$(oubli "$s9")" = "$s9" ] && ok "frozen VM rule 9 seen red on its sabotage" || ko "frozen VM rule 9 BLIND"
rm -f "$s9"
# 🛑 Rule 10 (17/12/2026): vm_arreter.sh throws EVERY live copy away BEFORE it looks at the VM (a frozen VM is off,
# its copies are not: 983 MB held at the memory door, fake PC install blocked), and jeter-toutes ASKS systemd for the
# copies (units AND lone -hote scopes), then stops each through `jeter` (unit + scope in one call, rule 5).
copies() { avant_texte "$1" 'vm_instantane.sh" jeter-toutes' 'kill -0 "$p"' || echo "vm_arreter.sh does not throw the copies away before its VM check"
  sed -n '/^jeter-toutes)/,/;;$/p' "$2" | grep -q "systemctl list-units --all .*'arch-copie-\*'" || echo "jeter-toutes does not ask systemd for every copy"
  sed -n '/^jeter-toutes)/,/;;$/p' "$2" | grep -q '(-hote\\)\\{0,1\\}' || echo "jeter-toutes misses a copy whose scope alone survived"
  sed -n '/^jeter-toutes)/,/;;$/p' "$2" | grep -q 'sh "\$0" jeter "\$n"' || echo "jeter-toutes stops a copy outside jeter"; }
v=$(copies "$racine/vm_arreter.sh" "$racine/vm_instantane.sh")
[ -z "$v" ] && ok "vm_arreter.sh throws every live copy away (systemd asked, lone scopes too)" || ko "$v"
s10=$(mktemp); grep -v 'jeter-toutes$' "$racine/vm_arreter.sh" > "$s10"; s10b=$(mktemp); sed 's/\\(-hote\\)\\{0,1\\}//' "$racine/vm_instantane.sh" > "$s10b"
[ -n "$(copies "$s10" "$racine/vm_instantane.sh")" ] && [ -n "$(copies "$racine/vm_arreter.sh" "$s10b")" ] \
  && ok "rule 10 seen red: copies left alive, a lone scope missed" || ko "rule 10 BLIND"
rm -f "$s10" "$s10b"
# 🛑 Rule 12 (20/12/2026): the VM opens its disk for writing (resume, cold start) only after every live copy is thrown
# away: under $VERROU_VM a copy still alive is an orphan (pass 1797776891: a yielding background queue left one, cont
# refused « write lock », 10 profiles red).
orphelines() { sed -n '/^maitre)/,/;;$/p' "$1" > "$1.m"; avant_texte "$1.m" 'jeter-toutes' 'vm_qemu arch-apercu' || echo "maitre resumes the VM beside a live copy"
  avant_texte "$2" 'vm_instantane.sh" jeter-toutes' 'vm_qemu arch-apercu' || echo "vm_demarrer.sh starts the VM beside a live copy"; rm -f "$1.m"; }
t12=$(mktemp -d); cp "$racine/vm_instantane.sh" "$racine/vm_demarrer.sh" "$t12/"
v=$(orphelines "$t12/vm_instantane.sh" "$t12/vm_demarrer.sh")
[ -z "$v" ] && ok "the VM opens its disk only after every orphan copy is thrown away" || ko "$v"
grep -v '^  sh "$0" jeter-toutes$' "$racine/vm_instantane.sh" > "$t12/vm_instantane.sh"
grep -v 'vm_instantane.sh" jeter-toutes$' "$racine/vm_demarrer.sh" > "$t12/vm_demarrer.sh"
[ "$(orphelines "$t12/vm_instantane.sh" "$t12/vm_demarrer.sh" | wc -l)" -eq 2 ] && ok "rule 12 seen red: VM resumed and started beside a copy" || ko "rule 12 BLIND"
rm -rf "$t12"
# Rule 11 (18/12/2026): a resumed state is RUNNING by QEMU's word, `cont` sent again while it is not, the red names
# the status (pass 1797554556: « paused » after cont, 20 SSH tries into a paused guest, no cause said).
repris() { awk '/^reprendre\(\) \{/ { r = 1 } r && /^}/ { r = 0 } r' "$1" > "$1.r"
  grep -q "info status" "$1.r" && grep -q 'status: running' "$1.r" && grep -q 'QEMU: ' "$1.r" \
    || echo "a resumed state is assumed running after cont (paused guest, SSH tried for nothing)"; rm -f "$1.r"; }
[ -z "$(repris "$racine/vm_instantane.sh")" ] && ok "rule 11: a resumed state is running by QEMU's word" || ko "$(repris "$racine/vm_instantane.sh")"
s11=$(mktemp); grep -v "info status" "$racine/vm_instantane.sh" > "$s11"
[ -n "$(repris "$s11")" ] && ok "rule 11 seen red: cont assumed taken" || ko "rule 11 BLIND"; rm -f "$s11"
# EXECUTED (24/12/2026, pass 1798105491): SSH answering at the 2nd try is a copy that WORKS (the loop returned its last
# test, false: the copy was thrown away, no cause said); SSH that never answers is red and says what ssh said.
d11=$(mktemp -d)
reprise() {   # reprise <vm_instantane.sh> <the try that answers>: what it said, then « code N »
  printf 'echo x >> "%s/n"; [ "$(wc -l < "%s/n")" -ge %s ] || { echo ssh-cause-11 >&2; exit 255; }\n' "$d11" "$d11" "$2" > "$d11/vm_ssh.sh"; : > "$d11/n"
  { echo "d='$d11'; moniteur() { echo 'VM status: running'; }"; sed -n '/^reprendre() {/,/^}/p' "$1"; echo 'reprendre m c; echo "code $?"'; } > "$d11/run"
  sh "$d11/run" 2>&1 | tr '\n' ' '; }
v=$(reprise "$racine/vm_instantane.sh" 2)
[ "$(reprise "$racine/vm_instantane.sh" 1)" = "code 0 " ] && [ "$v" = "code 0 " ] \
  && ok "rule 11: a copy that answers SSH at its 2nd try is kept" || ko "a copy that answers SSH at its 2nd try is thrown away: $v"
v=$(reprise "$racine/vm_instantane.sh" 99)
has "$v" 'ssh-cause-11' && has "$v" 'code 1' && ok "rule 11: a silent SSH is red and says what ssh said" || ko "a silent SSH gives no cause: $v"
sed 's/if \[ \$i -ge 20 \]; then \(.*\); fi$/[ $i -ge 20 ] \&\& { \1; }/' "$racine/vm_instantane.sh" > "$d11/s"
[ "$(reprise "$d11/s" 2)" = "code 1 " ] && ok "rule 11 seen red: the loop returns its last test" || ko "rule 11 BLIND: the loop returns its last test"
rm -rf "$d11"
# 🛑 Rule 13 (22/12/2026, GitHub run 51091289309): every wait for a copy ENDS, on both systems. The door's sign is asked
# of lieux.sh (porte_passee: a scope under WSL, QEMU's monitor on native Linux); a copy that died is UNKNOWN, named.
# EXECUTED: the waiting lines of the real scripts, on a system where the scope never comes, then beside a dead copy.
t13=$(mktemp -d)
# The four cases below that END ONLY BY THEIR BOUND (1 s each) wait side by side: started here in the background, each in
# its own file, judged at the end (« judged together »). One after the other they made this check 4.3 s of the 4.5 budget.
clone_natif() {   # clone_natif <the native porte_passee> : the wait of cloner ends?
  _s=$(mktemp -p "$t13")
  { echo 'systemctl() { case $3 in *-hote.scope) return 1 ;; esac; }; moniteur() { echo "VM status: paused"; }; c_u=g162; c_m=none'
    echo "$1"; sed -n '/^  until porte_passee /p' "$racine/vm_instantane.sh"; echo 'echo clone-went-on-13'; } > "$_s"
  [ "$(timeout 1 sh "$_s" 2>&1)" = clone-went-on-13 ]; }
# In lieux.sh the WSL branch comes first, the native one second.
sed -n 's/^  \(porte_passee() .*\)/\1/p' "$racine/coquille/outils/lieux.sh" > "$t13/signes"
[ "$(wc -l < "$t13/signes")" -eq 2 ] && clone_natif "$(sed -n 2p "$t13/signes")" && ok "rule 13: a copy starts on native Linux too (the door's sign asked of lieux.sh)" || ko "rule 13: on native Linux a copy waits for ever for a sign only WSL gives"
clone_natif "$(sed -n 1p "$t13/signes")" & p_clone=$!
h=$(cd "$racine" && grep -nE '^[^#]*is-active.*-hote' vm_*.sh tests/vm/*.sh tests/banc/*.sh tests/banc/assay/*.sh tests/ci/*.sh)
[ -z "$h" ] && ok "rule 13: no script asks for the WSL scope itself" || ko "rule 13: the WSL scope asked outside lieux.sh (never there on native Linux): $h"
copie_morte() {   # copie_morte <lancer.sh>: the wait for a result ends beside a copy that died without one
  _m=$(mktemp -d -p "$t13")
  { echo '_d=$1; p=07-x; true & wait'; sed -n '/^  until \[ -e "$_d\/$p.fin" \]/p; /^  \[ -e "$_d\/$p.fin" \] ||/p' "$1"; echo 'cat "$_d/$p.out"'; } > "$_m/morte.sh"
  timeout 1 sh "$_m/morte.sh" "$_m" 2>&1 | grep -q '^INCONNU  07-x: '; }
copie_morte "$racine/tests/vm/lancer.sh" && ok "rule 13: a copy that died is UNKNOWN, named" || ko "rule 13: a copy that died is waited for without end"
sed 's/ || \[ -z "$(jobs -pr)" \]; do/; do/' "$racine/tests/vm/lancer.sh" > "$t13/sans.sh"
copie_morte "$t13/sans.sh" & p_morte=$!
appelle "$racine/tests/vm/lancer.sh" 'timeout .* sh "[$]gel" cloner' && ok "rule 13: starting a copy is bounded" || ko "rule 13: lancer.sh starts a copy without a bound"
# Every gesture before the routes is bounded and leaves its evidence (executed: a command that never ends).
{ echo 'moniteur() { echo "VM status: g162"; }; VM_MONITEUR=x; ssh=/dev/null'; sed -n '/^borner() {/,/^}/p' "$racine/tests/vm/lancer.sh"; echo 'borner 1 "gesture g162" tail -f /dev/null'; } > "$t13/borne.sh"
timeout 5 sh "$t13/borne.sh" > "$t13/borne.out" 2>&1 & p_borne=$!
sans_borne() { for g in 'preparation sh "[$]ssh"' '"state probe" sh "[$]ssh"' '"assay between" assay between vm -' '"VM freeze" sh "[$]gel" figer'; do
  appelle "$1" "borner [0-9]+ $g" || echo "$g"; done; }
v=$(sans_borne "$racine/tests/vm/lancer.sh")
[ -z "$v" ] && ok "rule 13: every gesture before the routes is bounded" || ko "rule 13: a gesture before the routes without a bound: $v"
sed 's/borner [0-9]* "VM freeze" //' "$racine/tests/vm/lancer.sh" > "$t13/nu.sh"
[ -n "$(sans_borne "$t13/nu.sh")" ] && ok "rule 13 seen red: the freeze without its bound" || ko "rule 13 BLIND: the freeze without its bound"
# 🛑 Rule 14 (22/12/2026, replayed here: QEMU killed under its 2600 MB): the frozen state is never written by QEMU (its
# pages would count in QEMU's own ceiling on native Linux), and the native ceiling counts the copy's overlay.
ecrit_dehors() { sed -n '/^figer)/,/;;$/p' "$1" > "$t13/figer"
  sed 's/^[[:space:]]*#.*//' "$t13/figer" | grep -q 'migrate -d file:' && echo "QEMU writes the frozen state itself (charged to its ceiling)"
  appelle "$t13/figer" 'nc .*-l .*> "[$]VM_ETAT[.]neuf"' || echo "nobody receives the frozen state"; }
v=$(ecrit_dehors "$racine/vm_instantane.sh")
[ -z "$v" ] && ok "rule 14: the frozen state is written outside QEMU's ceiling" || ko "rule 14: $v"
sed 's/"migrate -d unix:$_g"/"migrate -d file:$VM_ETAT.neuf"/' "$racine/vm_instantane.sh" > "$t13/file.sh"
[ -n "$(ecrit_dehors "$t13/file.sh")" ] && ok "rule 14 seen red: the frozen state written by QEMU itself" || ko "rule 14 BLIND"
# 🛑 Rule 15 (22/12/2026, run 51101968669): the frozen VM is seen dead before any copy is asked for: its line EXECUTED
# beside a QEMU that outlives its unit (red, named), then beside one that died (goes on).
gel_fini() {   # gel_fini <vm_instantane.sh> <pid> <case>: what figer says after stopping the unit
  { echo "_q=$2; GEL_FIN_S=1"; sed -n '/^figer)/,/;;$/p' "$1" | grep -- '--pid="[$]_q"'; echo 'echo froze-15'; } > "$t13/fini.$3"; sh "$t13/fini.$3" 2>&1; }
tail -f /dev/null & vif=$!
gel_fini "$racine/vm_instantane.sh" $vif vif > "$t13/vif.out" & p_vif=$!
# Judged together: each sabotage waited its whole bound, beside the others.
wait $p_clone && ko "rule 13 BLIND: the WSL scope waited for on native Linux" || ok "rule 13 seen red: the WSL scope waited for on native Linux"
wait $p_morte && ko "rule 13 BLIND: a dead copy waited for without end" || ok "rule 13 seen red: a dead copy waited for without end"
wait $p_borne; c13=$?
[ $c13 -eq 124 ] && grep -q '^ROUGE (VM): gesture g162: no end after 1 s' "$t13/borne.out" && grep -q '^evidence, QEMU: VM status: g162' "$t13/borne.out" && sed -n '/^evidence, launcher:/,/^evidence, host:/p' "$t13/borne.out" | grep -q 'borne[.]sh' \
  && ok "rule 13: a gesture that never ends is cut, named, with its evidence" || ko "rule 13: a gesture that never ends leaves nothing to read (code $c13)"
wait $p_vif; v=$(cat "$t13/vif.out")
has "$v" 'ROUGE: VM frozen but still running' && ! has "$v" froze-15 && ok "rule 15: a VM that outlives its freeze is named, no copy waits for it" || ko "rule 15: a VM that outlives its freeze is not seen: $v"
grep -v -- '--pid="[$]_q"' "$racine/vm_instantane.sh" > "$t13/aveugle.sh"
[ "$(gel_fini "$t13/aveugle.sh" $vif aveugle)" = froze-15 ] && ok "rule 15 seen red: the VM's end not asked" || ko "rule 15 BLIND"
kill $vif; wait $vif 2>/dev/null
[ "$(gel_fini "$racine/vm_instantane.sh" $vif mort)" = froze-15 ] && ok "rule 15: a VM that ended lets the copies start" || ko "rule 15: a dead VM reported as running"
rm -rf "$t13"
exit $rouge
