# THE BENCH VM'S DOOR (tests/banc/vm-idle-stop.sh): who makes the idle VM give its memory back to a compilation, and when.
# Taken out of guard 64 on 23/12/2026 (pass 1798013963): its decision is assay's, so each new assay replayed the whole
# workshop guard with it (4.3 s, the static step's longest pole, for 4.5 s of budget).
# couvre: forge.conf coquille/outils/compiler.sh coquille/outils/lieux.sh tests/banc/vm-idle-stop.sh tests/banc/assay/rust.sh
# sabotage: an unconditional VM stop put back in compiler.sh or the rust step ; vm-idle-stop removed from make-room ; the VM door told no « started » or no « short », its stop-queue act ignored, its lock not held ; a frozen state never given back ; VM stopped without compaction ; the marker kept, or cleared after the build
. "$(dirname "$0")/commun.sh"
# Kept result (memo_* of commun.sh, guard 108): every file read below is in the key, and assay, whose decision is played.
km=$(memo_cle "$racine/forge.conf" "$racine/coquille/outils/compiler.sh" "$racine/coquille/outils/lieux.sh" \
  "$racine/tests/banc/vm-idle-stop.sh" "$racine/tests/banc/assay/rust.sh" "$(command -v assay)")
if o=$(memo_lire porte-vm "$km"); then echo "$o" | sed 's/$/ [kept: same inputs]/'; exit $rouge; fi
mesurer() {
# Bench VM at rest stopped before a build ONLY when the memory door says the build does not fit (07/12/2026): every
# build passes forge's door, which counts the running VM; forge's make-room (forge.conf: « bench short », after the
# WSL cache) is the ONE place that stops it, never if a player holds it (lock, banc-fond, banc-vm). compiler.sh and
# the bench rust step NEVER stop it unconditionally (05/12 that was the only defence, before the door; since then it
# only cost the next --vm bench the VM's restart, 18 s of the replay round). paquet.sh still stops it (package build).
# Since 06/12/2026 the « one turn of grace after the VM is given » and « code 7 only from a cut » rules are forge's
# (contract F12 and F6, tests making_room_grants_one_turn_of_grace_then_cuts and door::*, Desktop/forge): the
# former watchdog-block and cut-line checks of compiler.ps1 judged code that no longer exists.
vm_rendue() {   # vm_rendue <compiler.sh> <rust.sh> <the door's wrong decisions> <forge.conf>
  ! grep -v '^[[:space:]]*#' "$1" | grep -q 'vm-idle-stop' \
    && grep -v '^[[:space:]]*#' "$4" | grep -qE '^make-room .*; *\{linux\} sh \.\./tests/banc/vm-idle-stop\.sh bench short$' \
    && ! grep -v '^[[:space:]]*#' "$2" | grep -q 'vm-idle-stop' \
    && [ -z "$3" ]
}
# The door's DECISIONS, played on a copy with a fake systemctl, flock and vm_arreter.sh (2026-12-05: the background
# queue kept its VM while a compilation was cut three times; it yields when memory is short, nothing else does).
# decisions <vm-idle-stop.sh> [first] : one line per wrong decision, empty = all right.
decisions() {   # with a 2nd argument: stops at the first wrong decision (a sabotage needs no more)
  _d=$(mktemp -d); mkdir -p "$_d/tests/banc" "$_d/bin" "$_d/.git/assay"; cp "$1" "$_d/tests/banc/vm-idle-stop.sh"
  mkdir -p "$_d/coquille/outils"; cp "$racine/coquille/outils/lieux.sh" "$_d/coquille/outils/"   # the bench facts (VERROU_VM…), the REAL source
  printf 'echo stopped >> "%s/log"\n' "$_d" > "$_d/vm_arreter.sh"
  # 🛑 Every script the door runs EXISTS in the fake root (19/12/2026: `sh vm_instantane.sh` absent = bash searches
  # the whole PATH, Windows folders included, 109 ms per case, 70 cases: 3.2 s, the step's heaviest check).
  : > "$_d/vm_instantane.sh"; : > "$_d/coquille/outils/rendre-cache.sh"
  printf '#!/bin/sh\n[ "$1" = stop ] && { echo "stop $2" >> "%s/log"; exit 0; }\n[ "$1" = show ] && { echo inv-42; exit 0; }\ncase " $ACTIFS " in *" $3 "*) exit 0 ;; esac; exit 3\n' "$_d" > "$_d/bin/systemctl"
  printf '#!/bin/sh\n[ -z "$PRIS" ]\n' > "$_d/bin/flock"; chmod +x "$_d/bin/systemctl" "$_d/bin/flock"
  # `frozen` among the units = the VM is off, its frozen state still in memory.
  # `away` among the units = the queue only waits for GitHub (assay's state `background-away`).
  # cas : <units active> <lock taken: 1 or empty> <this bench's demarrer ran: 1 = marker holds its InvocationID, empty
  # = a previous bench's> <arguments> <expected log, | between lines>
  while IFS=';' read -r actifs pris dem args attendu; do
    : > "$_d/log"; if [ -n "$dem" ]; then echo inv-42; else echo inv-41; fi > "$_d/marque"
    case " $actifs " in *" away "*) : > "$_d/.git/assay/background-away" ;; *) rm -f "$_d/.git/assay/background-away" ;; esac
    case " $actifs " in *" frozen "*) : > "$_d/etat" ;; *) rm -f "$_d/etat" ;; esac
    VM_ETAT=$_d/etat BANC_VM_DEMARRE=$_d/marque ACTIFS=$actifs PRIS=$pris PATH="$_d/bin:$PATH" sh "$_d/tests/banc/vm-idle-stop.sh" $args > /dev/null 2>&1
    vu=$(tr '\n' '|' < "$_d/log"); vu=${vu%|}
    [ "$vu" != "$attendu" ] && echo "[$actifs] lock=${pris:-free} demarrer=${dem:-no} args=[$args]: expected « $attendu », got « $vu »" || continue
    [ -z "${2-}" ] || break
  done <<EOF
arch-apercu;;;;stopped
arch-apercu banc-fond;;;;
arch-apercu banc-fond;;;short;stop banc-fond|stopped
arch-apercu banc-fond;;;bench short;stop banc-fond|stopped
arch-apercu banc-vm;;1;short;
arch-apercu banc-vm;;;short;
arch-apercu banc-vm banc-fond;;1;bench short;stop banc-fond
arch-apercu banc-vm;;1;bench short;
arch-apercu banc-vm;;;bench short;stopped
arch-apercu banc-vm;;;bench;
arch-apercu banc-vm;1;;bench short;
arch-apercu;1;;short;
arch-apercu banc-fond;1;;short;stop banc-fond
arch-apercu banc-fond away;;;short;stopped
arch-apercu banc-vm banc-fond away;;1;bench short;
;;;short;
frozen;;;short;stopped
frozen;1;;short;
frozen banc-vm;;1;bench short;
EOF
  rm -rf "$_d"
}
d=$(decisions "$racine/tests/banc/vm-idle-stop.sh")
[ -z "$d" ] && ok "VM door: 19 decisions right (queue yields only when short, never while it only waits for GitHub, never a held VM, a previous bench's idle VM gives way before demarrer)" || ko "VM door: $(echo "$d" | tr '\n' ';')"
# The decision is assay's (C33, proven there on all 64 cases); here the WIRING is sabotaged: a fact not handed over,
# an act not done, the lock not held.
s=$(mktemp); sed 's/ && mots="\$mots started"/ \&\& :/' "$racine/tests/banc/vm-idle-stop.sh" > "$s"
[ -n "$(decisions "$s" first)" ] && ok "VM door seen red when « this bench started its VM » is not told" || ko "VM door guard BLIND (started fact lost)"
sed 's/mots="\${bench:+bench} \${short:+short} up"/mots="${bench:+bench} up"/' "$racine/tests/banc/vm-idle-stop.sh" > "$s"
[ -n "$(decisions "$s" first)" ] && ok "VM door seen red when « memory short » is not told" || ko "VM door guard BLIND (short fact lost)"
sed 's/\*" stop-queue "\*)/*" never "*)/' "$racine/tests/banc/vm-idle-stop.sh" > "$s"
[ -n "$(decisions "$s" first)" ] && ok "VM door seen red when the queue is never stopped" || ko "VM door guard BLIND (stop-queue act ignored)"
sed 's/ && \[ ! -e "[^]]*background-away" \]//' "$racine/tests/banc/vm-idle-stop.sh" > "$s"
[ -n "$(decisions "$s" first)" ] && ok "VM door seen red when a queue waiting for GitHub is stopped" || ko "VM door guard BLIND (remote queue stopped)"
sed 's/ || \[ -e "\$VM_ETAT" \]//' "$racine/tests/banc/vm-idle-stop.sh" > "$s"
[ -n "$(decisions "$s" first)" ] && ok "VM door seen red when a frozen state keeps its memory" || ko "VM door guard BLIND (frozen state kept)"
sed 's/flock -n 9 || exit 0/:/' "$racine/tests/banc/vm-idle-stop.sh" > "$s"
[ -n "$(decisions "$s" first)" ] && ok "VM door seen red when a held VM is stopped" || ko "VM door guard BLIND (lock not held)"
rm -f "$s"
# A ROUND's build comes before its demarrer: the rust step clears « this bench started its VM » BEFORE it builds
# (13/12/2026: --sabotage auto replays every step per mutant under one banc-vm InvocationID, the 1st round's marker
# kept the idle VM through 5 mutant builds, the door refused them all, « did not build the mutation »).
tour_neuf() {   # tour_neuf <rust.sh>: the marker is removed by a live line before the first build
  awk '/^[[:space:]]*#/ {next} /rm -f .*BANC_VM_DEMARRE/ && !b {r=1} /compiler_coquille|cargo / {b=1} END {exit !r}' "$1"
}
s=$(mktemp)
tour_neuf "$racine/tests/banc/assay/rust.sh" && ok "rust step: each round frees the idle VM before its build (marker cleared first)" || ko "rust step no longer clears the bench-started marker before its build: from the 2nd mutant on, the idle VM blocks every build"
grep -v 'BANC_VM_DEMARRE")"' "$racine/tests/banc/assay/rust.sh" > "$s"; tour_neuf "$s" && ko "round guard BLIND (marker kept)" || ok "round guard seen red when the marker is kept"
{ grep -v 'BANC_VM_DEMARRE")"' "$racine/tests/banc/assay/rust.sh"; grep 'BANC_VM_DEMARRE")"' "$racine/tests/banc/assay/rust.sh"; } > "$s"; tour_neuf "$s" && ko "round guard BLIND (marker cleared after the build)" || ok "round guard seen red when the marker is cleared after the build"
rm -f "$s"
p="$racine/coquille/outils/compiler.sh"; q="$racine/tests/banc/assay/rust.sh"; v="$racine/tests/banc/vm-idle-stop.sh"; f="$racine/forge.conf"
vm_rendue "$p" "$q" "$d" "$f" && ok "build: idle bench VM kept when the door says it fits, stopped by make-room only" || ko "forge.conf's make-room no longer stops the idle VM, or compiler.sh / the rust step stop it unconditionally (VM restart paid at every replay)"
t2=$(mktemp); sed 's| ; {linux} sh ../tests/banc/vm-idle-stop.sh bench short||' "$f" > "$t2"; vm_rendue "$p" "$q" "$d" "$t2" && ko "make-room guard BLIND" || ok "make-room guard seen red without the VM step"; rm -f "$t2"
s=$(mktemp); { cat "$q"; echo 'sh tests/banc/vm-idle-stop.sh bench'; } > "$s"
s2=$(mktemp); { cat "$p"; echo '[ -f ../tests/banc/vm-idle-stop.sh ] && sh ../tests/banc/vm-idle-stop.sh'; } > "$s2"
vm_rendue "$p" "$s" "$d" "$f" || vm_rendue "$s2" "$q" "$d" "$f" && ko "unconditional VM stop guard BLIND" || ok "unconditional VM stop guard seen red (rust step and compiler.sh)"
rm -f "$s" "$s2"
# The VM's pages reach Windows only once WSL drops + compacts (2026-12-06: cut at 2,658 MB right after the stop,
# 5,666 MB after compaction): the door hands the memory back after vm_arreter.sh, through THE host door
# (coquille/outils/rendre-cache.sh, whose drop + compaction guard 99 judges).
pages_rendues() {   # pages_rendues <vm-idle-stop.sh>
  grep -v '^[[:space:]]*#' "$1" | grep -A1 'sh vm_arreter.sh' | grep -q 'sh coquille/outils/rendre-cache.sh'
}
pages_rendues "$v" && ok "VM given back: pages compacted for Windows" || ko "VM given back without compaction (build killed with the VM's memory still committed)"
s=$(mktemp); grep -v 'sh coquille/outils/rendre-cache.sh' "$v" > "$s"
pages_rendues "$s" && ko "VM pages guard BLIND (no compaction)" || ok "VM pages guard seen red without compaction"
rm -f "$s"
}
o=$(mesurer); echo "$o"; case "$o" in *ROUGE*) rouge=1 ;; *) memo_garder porte-vm "$km" "$o" ;; esac
exit $rouge
