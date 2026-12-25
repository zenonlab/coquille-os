#!/bin/sh
# FROZEN VM: every route plays on a THROW-AWAY COPY of the prepared bench VM (operator, 15/12/2026: « make this whole
# class of slowness impossible », measured the same day: state saved in 0.5-0.6 s, a copy answering SSH ~1.3 s after
# its start, desktop alive).
#   sh vm_instantane.sh figer        the running VM (prepared, probed) is saved to RAM ($VM_ETAT) then stopped
#   sh vm_instantane.sh valide       code 0 = a frozen state exists and the VM has not written its disk since
#   sh vm_instantane.sh cloner <n>   copy n started from the frozen state on its own overlay; prints its ssh config
#   sh vm_instantane.sh avancer <n>  copy n started ahead, left PAUSED for the next `cloner <n>`, only if there is room for it
#   sh vm_instantane.sh jeter <n>    copy n stopped, its overlay and files removed
#   sh vm_instantane.sh jeter-toutes every live copy thrown away (vm_arreter.sh: the VM's memory given back WHOLE)
#   sh vm_instantane.sh maitre       the VM itself comes back from the frozen state (vm_demarrer.sh), state consumed
#   sh vm_instantane.sh oublier      the frozen state is dropped (cold start, VM stopped for good, too old)
# Why: a route left a window, a failed unit, a volume, and the NEXT route turned red (98, 23, 45, 31 on 14-15/12);
# repairs ran after each; one VM played the routes one by one. A copy starts from the same clean state, is thrown
# away after, and `lanes` copies play at once (assay.conf, tests/vm/lancer.sh). What a route leaves still makes IT red (assay
# C28 probe, read on its copy).
# 🛑 The frozen state is valid ONLY while nothing wrote the disk it was taken on: the VM resumed (maitre) or cold
# started (vm_demarrer.sh) drops it FIRST. Copies write to their own overlay (/dev/shm), the disk is their read-only
# backing: QEMU's image lock then refuses the VM a write while a copy runs (never two writers).
# 🛑 Callers hold $VERROU_VM (lancer.sh, vm_demarrer.sh's callers): one player of the VM and its copies.
# Guard tests/statique/162-vm-instantane.sh.
{
d=$(cd "$(dirname "$0")" && pwd)
. "$d/coquille/outils/lieux.sh"
copie() {   # copie <n>: the places of copy n
  c_u=arch-copie-$1; c_s=/run/$c_u.ssh; c_c=/run/$c_u.ssh_config; c_m=/run/$c_u.moniteur; c_p=/run/$c_u.pret; c_o=/dev/shm/$c_u.qcow2
}
vivante() { p=$(cat "$VM_PID" 2>/dev/null); [ -n "$p" ] && kill -0 "$p" 2>/dev/null; }
# attendre_etat <monitor> <unit>: the state is loaded (« paused », the frozen VM was paused) or the unit is gone.
# A unit waiting at the memory door has no monitor yet: waited, never a failure.
attendre_etat() {
  until moniteur "$1" 'info status' | grep -q 'VM status: paused$'; do
    systemctl is-active --quiet "$2" || { echo "ROUGE: $2 ended while loading the frozen state: $(journalctl -u "$2" -n 2 --no-pager -o cat 2>/dev/null | tr '\n' ' ')"; return 1; }
    sleep 0.1
  done
}
# reprendre <monitor> <ssh config>: runs, answers SSH, and its clock is the host's (frozen at the save otherwise).
# 🛑 RUNNING is ASKED to QEMU (`info status`), never assumed after `cont` (18/12/2026, pass 1797554556: `cont` not
#    taken, the VM stayed « paused », 20 SSH tries into a paused guest, bench UNKNOWN with no cause). `cont` is sent
#    again while it is not running; the red names QEMU's status and its last answer to `cont`. Guard 162.
reprendre() {
  c=$(moniteur "$1" cont 2>&1)
  i=0; until s=$(VM_SSH_CONF=$2 sh "$d/vm_ssh.sh" "sudo -n date -s @$(date +%s) >/dev/null" 2>&1); do
    e=$(moniteur "$1" 'info status' | grep 'VM status:' | tr -d '\r')
    case "$e" in *"status: running"*) ;; *) c=$(moniteur "$1" cont 2>&1) ;; esac
    # 🛑 An `if`, never a test joined by &&: a loop returns its last command, so a copy that answered at the 2nd try was
    #    « failed » and thrown away without a word (24/12/2026, pass 1798105491: 1st try cut after 5 s). Guards 117, 162.
    i=$((i + 1)); if [ $i -ge 20 ]; then echo "ROUGE: frozen state resumed but SSH silent (20 tries; QEMU: ${e:-no status}; cont said: $(echo "$c" | grep -v '^(qemu)' | tr '\n' ' ' | cut -c1-200); ssh said: $(echo "$s" | tr '\n' ' ' | cut -c1-200))"; return 1; fi
  done
}
# 🛑 A frozen state belongs to the MACHINE that saved it (16/12/2026: VM_COEURS 4 -> 2, the state of 4 vCPUs loaded
#    into a 2-vCPU QEMU, « ended while loading the frozen state », bench UNKNOWN). Its signature = the machine's numbers
#    and vm_qemu's own text (lieux.sh), written beside it by figer; `valide` forgets a state of another machine (cold
#    start), never hands it to QEMU. Guard 162.
machine() { { echo "$VM_COEURS $VM_PLACE_MB $VM_GUEST_MB"; sed -n '/^vm_qemu()/,/^}/p' "$d/coquille/outils/lieux.sh"; } | sha256sum | cut -c1-16; }
# demarrer_copie <n>: copy n asked of the door, its state loading; it stays paused until `reprendre`. Sets _t0, _h0.
demarrer_copie() {
  # The QEMU scope (lancer_par_porte, `<unit>-hote.scope`, WSL only) dies AFTER its unit: both are stopped and waited
  # for (arreter_unites), here and in jeter, or a copy cloned again under this number finds a name still taken.
  arreter_unites "$c_u" "$c_u-hote.scope" >&2; rm -f "$c_s" "$c_o" "$c_p.in" "$c_p.out" "$c_p.avance"
  qemu-img create -q -f qcow2 -F qcow2 -b "$VM_DISQUE" "$c_o" || { echo "ROUGE: overlay of copy $1 not created"; return 1; }
  mkfifo "$c_p.in" "$c_p.out"; vm_ssh_conf "$c_s" "$c_c"; _t0=$(date +%s%N); _h0=$(head -n 1 /proc/stat)
  # 🛑 The door's OWN wait (its report), told apart from starting admit and wsl.exe (20/12/2026: « door 767 ms » judged
  #    as a wait; 415 and 612 ms measured by hand with nothing to wait for). Guard 65.
  : > "$c_p.porte"; PORTE_RAPPORT=$c_p.porte; export PORTE_RAPPORT
  vm_qemu "$c_u" "$c_s" "$c_m" "$c_p" "file=$c_o,if=virtio,cache=unsafe,discard=unmap" -incoming "file:$VM_ETAT" \
    || { echo "ROUGE: copy $1 refused (unit $c_u): $(journalctl -u "$c_u" -n 3 --no-pager -o cat 2>/dev/null | tr "\n" " ")"; return 1; }
  unset PORTE_RAPPORT
}
# sans_place: why a copy more does NOT fit beside what runs (code 0), or nothing (code 1: it fits). Two rooms, both asked:
# the door's (memory AND cores of the PC) and this Linux's own (WSL's limit, which no door reads), once every live
# copy has grown to its declared size. 🛑 A head start never waits nor makes anything give way: no room = no head start.
sans_place() {
  _sp=$(place_porte) || { echo "the door does not answer"; return 0; }
  [ "${_sp% *}" -ge "$VM_PLACE_MB" ] && [ "${_sp#* }" -ge "$VM_COEURS" ] || { echo "the door has ${_sp% *} MB and ${_sp#* } cores to spare"; return 0; }
  _sl=$( { systemctl show -p MemoryCurrent --value 'arch-copie-*-hote.scope' 2>/dev/null; grep '^MemAvailable:' "${MEMINFO:-/proc/meminfo}"; } \
    | awk -v p="$VM_PLACE_MB" '/^[0-9]+$/ { r = p - $1 / 1048576; if (r > 0) g += r } /^MemAvailable:/ { l = $2 / 1024 } END { printf "%d", l - g }')
  [ "$_sl" -ge "$VM_PLACE_MB" ] || { echo "this Linux has $_sl MB to spare"; return 0; }
  return 1
}
# en_avance: copy (its places set by `copie`) was started ahead and still lives.
en_avance() { [ "$(cat "$c_p.avance" 2>/dev/null)" = started ] && systemctl is-active --quiet "$c_u"; }
case ${1:-} in
figer)
  vivante || { echo "ROUGE: no running VM to freeze"; exit 1; }
  # Coverage counters start empty in every copy (tests/banc/carte.sh reads what each copy wrote).
  sh "$d/vm_ssh.sh" 'rm -rf /tmp/couverture; mkdir -p /tmp/couverture; sync' || { echo "ROUGE: VM silent before its freeze"; exit 1; }
  rm -f "$VM_ETAT" "$VM_ETAT.neuf"
  moniteur "$VM_MONITEUR" stop >/dev/null
  # Default migration speed is capped (128 MiB/s): uncapped, 866 MiB in 0.6 s from RAM to RAM (15/12).
  moniteur "$VM_MONITEUR" 'migrate_set_parameter max-bandwidth 100G' >/dev/null
  # 🛑 The state is written by US (nc), never by QEMU (`migrate file:`): a page of /dev/shm is charged to the program
  #    that writes it. On native Linux QEMU lives under the door's ceiling (admit: MemoryMax, no swap): the save took
  #    774 MB more there and the kernel killed it (22/12/2026, GitHub runs 51091289309 and 51097652361, replayed here
  #    under the same ceiling). Guard 162 rule 14.
  _g=/run/arch-apercu.gel; rm -f "$_g"
  nc -d -l -U "$_g" > "$VM_ETAT.neuf" & _r=$!
  until [ -S "$_g" ] || ! kill -0 $_r 2>/dev/null; do sleep 0.01; done
  moniteur "$VM_MONITEUR" "migrate -d unix:$_g" | grep -a . && { kill $_r; moniteur "$VM_MONITEUR" cont >/dev/null; echo "ROUGE: VM not frozen (QEMU refused the save above)"; exit 1; }
  until s=$(moniteur "$VM_MONITEUR" 'info migrate' | grep -a '^Status:'); case $s in *completed*|*failed*|*cancel*) true ;; *) false ;; esac; do
    vivante || break   # QEMU gone during its save: no status will ever come, the red below says so
    sleep 0.05
  done
  case $s in *completed*) ;; *) kill $_r 2>/dev/null; moniteur "$VM_MONITEUR" cont >/dev/null; rm -f "$VM_ETAT.neuf" "$_g"
    echo "ROUGE: VM not frozen (${s:-QEMU gone during its save: $(journalctl -u arch-apercu -u arch-apercu-hote.scope -n 4 --no-pager -o cat 2>/dev/null | tr '\n' ' ' | cut -c1-300)})"; exit 1 ;; esac
  # Completed = QEMU closed its end: nc ends once the last byte is in the file.
  wait $_r || { moniteur "$VM_MONITEUR" cont >/dev/null; rm -f "$VM_ETAT.neuf" "$_g"; echo "ROUGE: VM not frozen (its state not written whole)"; exit 1; }
  rm -f "$_g"
  mv "$VM_ETAT.neuf" "$VM_ETAT"; machine > "$VM_ETAT.machine"
  # The VM stops: its memory goes to the copies; its state lives in the file (maitre brings it back).
  # 🛑 And it is SEEN dead (22/12/2026, GitHub run 51101968669: QEMU outlived its unit, kept its place at the memory
  #    door, the first copy waited 600 s for it). Guard 162 rule 15.
  _q=$(cat "$VM_PID" 2>/dev/null); systemctl stop arch-apercu 2>/dev/null; rm -f "$VM_PID"
  [ -z "$_q" ] || timeout "${GEL_FIN_S:-10}" tail -s 0.05 --pid="$_q" -f /dev/null || { echo "ROUGE: VM frozen but still running after its unit stopped (QEMU $_q: $(grep '^0::' "/proc/$_q/cgroup" 2>/dev/null)): it holds the memory the copies need"; exit 1; }
  echo "VM frozen: $(du -m "$VM_ETAT" | cut -f1) MB of state in RAM" ;;
valide)
  [ -s "$VM_ETAT" ] && ! vivante || exit 1
  [ "$(cat "$VM_ETAT.machine" 2>/dev/null)" = "$(machine)" ] && exit 0
  echo "frozen state of another machine (signature « $(cat "$VM_ETAT.machine" 2>/dev/null) », now « $(machine) »): forgotten, cold start" >&2
  rm -f "$VM_ETAT" "$VM_ETAT.machine"; exit 1 ;;
cloner)
  copie "${2:?copy number}"
  [ -s "$VM_ETAT" ] || { echo "ROUGE: no frozen VM to copy"; exit 1; }
  # Started ahead (avancer) and alive: only what is left of its start is waited for, and only the door's wait from now on
  # is this copy's (_p0). Dead or never started: started here, exactly as without a head start.
  _p0=0
  if en_avance; then _av="started ahead"; _t0=$(date +%s%N); _h0=$(head -n 1 /proc/stat); _p0=$(porte_ms "$c_p.porte"); rm -f "$c_p.avance"
  else _av=$(cat "$c_p.avance" 2>/dev/null); [ "$_av" = started ] && _av="its head start died"; _av="not started ahead${_av:+ ($_av)}"
    demarrer_copie "$2" || exit 1; fi
  # The door lets the job start (porte_passee, lieux.sh: each system has its own sign): door wait and
  # state load are told apart (17/12/2026, pass 1797512074: « door and state loaded 28,229 ms » on one copy).
  until porte_passee "$c_u" "$c_m" || ! systemctl is-active --quiet "$c_u"; do sleep 0.05; done; _td=$(date +%s%N)
  porte_relayer "$c_p.porte" $((_t0 / 1000000))   # the step that waits for this copy is told what the door took
  attendre_etat "$c_m" "$c_u" || { sh "$0" jeter "$2"; exit 1; }; _t1=$(date +%s%N)
  reprendre "$c_m" "$c_c" || { sh "$0" jeter "$2"; exit 1; }
  # 🛑 The copy's own time, by part (17/12/2026, pass 1797511507: one copy took ~24 s, the others ~2): read by lancer.sh,
  # which names the slowest copy. The LAST line stays the ssh config path (callers read `tail -n 1`). Guard 65.
  # 🛑 A resume over 2 s names what held the host and the guest at that moment (20/12/2026, passes 1797786141 and
  #    1797789122: the first copy took ~6.7 s to answer, never reproduced by hand: 0.19 s cold, 0.18 s right after
  #    figer). Read on the line, never guessed. top's 2nd sample = CPU of the last 0.2 s (the 1st counts since start).
  _r=$(( ($(date +%s%N) - _t1) / 1000000 )); _l=
  if [ "$_r" -gt 2000 ]; then
    _top='top -bn2 -d 0.2 -o %CPU | awk "/^top -/ { n++ } n == 2 && \$1 ~ /^[0-9]+\$/ { printf \"%s %s%%, \", \$12, \$9; if (++k == 4) exit }"'
    _l="; slow resume, host: $(sh -c "$_top" 2>&1 | cut -c1-160) guest: $(VM_SSH_CONF=$c_c sh "$d/vm_ssh.sh" "cut -d' ' -f1-3 /proc/loadavg; $_top" 2>&1 | tr '\n' ' ' | cut -c1-200)"
  fi
  # 🛑 Every copy says how busy the host was WHILE it was made (kernel counters, no process): busy cores, and the time
  # Windows took from WSL (steal). 23/12/2026 (pass 1797989967): each part 3 times slower than by hand (1.45 s, six
  # copies in a row), resume just under 2 s, so nothing named what held the machine. Guard 65.
  _h=$(printf '%s\n' "$_h0" "$(head -n 1 /proc/stat)" | awk -v c="$(nproc)" '{ i = $5 + $6; s = $9; t = 0; for (k = 2; k <= 9; k++) t += $k }
    NR == 1 { i0 = i; s0 = s; t0 = t } END { d = t - t0; if (d < 1) d = 1; printf "%.1f of %d cores busy, steal %d %%", (d - i + i0 - s + s0) * c / d, c, (s - s0) * 100 / d }')
  echo "clone parts: door and state loaded $(( (_t1 - _t0) / 1000000 )) ms (door $(( (_td - _t0) / 1000000 )) ms, waited $(( $(porte_ms "$c_p.porte") - _p0 )) ms), resumed with SSH back $_r ms after $((i + 1)) tries, host $_h, $_av$_l"
  echo "$c_c" ;;
avancer)
  # 23/12/2026 (32 s of the 43 s of 10 routes were copies): the NEXT copy loads while the route that ended is judged and
  # thrown away, then waits PAUSED (measured between two routes: 1.4 to 1.5 s instead of 1.9 to 2.8). Its reason for not
  # starting is kept for `cloner`, which says it. Guard 208.
  copie "${2:?copy number}"
  [ -s "$VM_ETAT" ] || { echo "ROUGE: no frozen VM to copy"; exit 1; }
  en_avance && exit 0
  if _w=$(sans_place); then echo "$_w" > "$c_p.avance"; else demarrer_copie "$2" && echo started > "$c_p.avance"; fi ;;
jeter)
  copie "${2:?copy number}"
  arreter_unites "$c_u" "$c_u-hote.scope" >&2; rm -f "$c_s" "$c_c" "$c_o" "$c_p.in" "$c_p.out" "$c_p.porte" "$c_p.avance" ;;
jeter-toutes)
  # 🛑 Every copy STILL ALIVE, its unit or only its QEMU scope (vm_arreter.sh). Paid on 17/12: banc-fond stopped by
  # hand left arch-copie-1-hote.scope alive, 983 MB held at the memory door, the fake PC install waited for it. The
  # numbers are ASKED of systemd, never a range guessed. Guard 162 rule 10.
  for n in $(systemctl list-units --all --plain --no-legend 'arch-copie-*' 2>/dev/null \
    | sed -n 's/^arch-copie-\([0-9][0-9]*\)\(-hote\)\{0,1\}\.\(service\|scope\) .*/\1/p' | sort -u); do sh "$0" jeter "$n"; done ;;
maitre)   # needs-lock: vm exclusive
  [ -s "$VM_ETAT" ] && ! vivante || { echo "ROUGE: no frozen VM to resume"; exit 1; }
  # Consumed BEFORE the VM runs: from its first write on, the disk no longer matches the state.
  mv "$VM_ETAT" "$VM_ETAT.maitre"; m0=$(date +%s%3N)
  # 🛑 Under $VERROU_VM a live copy is an ORPHAN by construction (one player): thrown away BEFORE the VM opens its
  # disk for writing. Paid on 20/12 (pass 1797776891): the background queue gave way at 15:28:17, its copy started at
  # 15:28:11 lived on, `cont` was refused « Failed to get "write" lock », 10 profiles red. Guard 162 rule 12.
  sh "$0" jeter-toutes
  m1=$(date +%s%3N)
  rm -f "$VM_SSH_SOCKET" "$VM_PRET.in" "$VM_PRET.out"; mkfifo "$VM_PRET.in" "$VM_PRET.out"; vm_ssh_conf
  vm_qemu arch-apercu "$VM_SSH_SOCKET" "$VM_MONITEUR" "$VM_PRET" "file=$VM_DISQUE,if=virtio,cache=none,discard=unmap" \
    -incoming "file:$VM_ETAT.maitre" -pidfile "$VM_PID" || { rm -f "$VM_ETAT.maitre"; echo "ROUGE: VM refused at its resume (unit arch-apercu)"; exit 1; }
  m2=$(date +%s%3N); attendre_etat "$VM_MONITEUR" arch-apercu; c=$?; m3=$(date +%s%3N)
  [ $c -eq 0 ] && { reprendre "$VM_MONITEUR" "$VM_SSH_CONF"; c=$?; }
  rm -f "$VM_ETAT.maitre"
  [ $c -eq 0 ] && echo "VM resumed from its frozen state (placements kept): orphan copies $((m1 - m0)) ms, unit asked $((m2 - m1)), door and state loaded $((m3 - m2)), SSH back $(($(date +%s%3N) - m3))"; exit $c ;;
oublier)
  rm -f "$VM_ETAT" "$VM_ETAT.neuf" "$VM_ETAT.maitre" "$VM_ETAT.machine" ;;
*) echo "usage: sh vm_instantane.sh figer|valide|cloner <n>|avancer <n>|jeter <n>|maitre|oublier"; exit 2 ;;
esac
}
