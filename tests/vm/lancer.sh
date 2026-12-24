#!/bin/sh
# Plays routes of the preview VM (from WSL's Arch): sh tests/vm/lancer.sh [tout | 02-lanceur 16-tableau ...]
# Each route goes ALONE into a THROW-AWAY COPY of the prepared VM (vm_instantane.sh, 15/12/2026), preceded by
# commun.sh (single library) and followed by `exit $rouge`, and it is timed: beyond the `# plafond:` of its header
# (60 s at most, operator's rule: a test of more than one minute does not exist), it is ROUGE even if it succeeded.
# ASSAY_LANES copies play at once (`lanes` of the vm step in assay.conf, the one source; 1 without it), each route
# on a fresh one: no route ever plays on what another left.
# Output: each route's vert/ROUGE lines in the order asked, then one line per route (duration/ceiling), then the verdict.
# Code 0 = all green; 1 = at least one red; 3 = VM unreachable or frozen (verdict INCONNU, never green).
# 🛑 FROZEN VM ≠ ROUGE: under VirtualBox (« snail » mode, Hyper-V taken by WSL) the virtual processor froze
# up to 56 s (`soft lockup`, 29/11). Cause removed (VM moved to QEMU/KVM, vm_demarrer.sh), safety net KEPT: a red route
# whose duration contains a freeze WRITTEN in the VM's kernel journal is replayed ONCE; frozen again =
# INCONNU (code 3). A red without a freeze in the journal stays ROUGE: the proof comes from the kernel, never from a guess.
# 🛑 READ WHOLE BEFORE ACTING (29/11/2026): the whole script is ONE `{ ... }` block, which sh parses at once before
# running it. Without it, sh reads the file as it goes: editing it during a bench mixed two versions.
# Guard: tests/statique/25-lecture-entiere.sh.
{
# 🛑 PLAYED ONLY BY THE BENCH (operator, 30/11/2026: « 2 benches in a row = forbidden, make it impossible »):
# tests/banc.sh (BANC_JOUEUR=banc|sabotage, after the test-time counter), the background queue (fond) or assay
# (assay: tests/banc/assay/parcours.sh, foreground and background queue). Direct call = named refusal, BEFORE any action.
# The harness refuses the command too (garde-tests-longs-core.js).
case "${BANC_JOUEUR:-}" in banc|fond|sabotage|assay) ;; *)
  echo "REFUSED: a route is played through sh tests/banc.sh --vm (or --sabotage <route>), never lancer.sh directly."; exit 4 ;;
esac
ici=$(cd "$(dirname "$0")" && pwd)
depot=$(cd "$ici/../.." && pwd)
ssh="$depot/vm_ssh.sh"
gel="$depot/vm_instantane.sh"
# 🛑 VM RESTARTED or program replaced ⇒ ALL placement marks removed, desktop INCLUDED (04/12: restarted by the
# 2 h 30 rule, the VM loses vm_theme.sh's mounts (D: read-only) and the placed program (bind on tmpfs);
# only program and packaging were forgotten, 58-depot-local played without D: = red). The next bench places everything again.
# The frozen state goes with them (it holds those placements). Guard tests/statique/87-programme-vm.sh.
oublier_poses() { sh "$gel" oublier; rm -f "$_etat/assay/bureau" "$_etat/assay/programme" "$_etat/assay/emballage" \
  "$_etat/banc/theme" "$_etat/banc/deploye" "$_etat/banc/emballage"; }
# 🛑 ONE VM, ONE player: kernel lock (given back when the process dies), taken by EVERY launcher (bench, background queue, hand).
# No idle timer stops the VM any more, only the
# memory door when a job needs the room (assay.conf, 18/12/2026).
. "$(dirname "$0")/../../coquille/outils/lieux.sh"   # VERROU_VM and the other bench facts
_etat=$(etat_git "$depot")   # the checkout's git state, even from a copy whose .git is a file (guard 171)
# 🛑 A wait for the VM is NAMED and TIMED (17/12/2026, pass 1797509774: vm foreground 284,602 ms for 10 routes of
# ~15 s, the rest unexplained): who holds it (vm-occupee.sh), then the « vm phases: » line below. Guard 65.
_ph=$(date +%s%N); exec 9>"$VERROU_VM"; flock -n 9 || sh "$depot/tests/banc/vm-occupee.sh"; flock -w "$ATTENTE_MAX_S" 9 || abandon_verrou VM
_ms() { echo $(( ($(date +%s%N) - $1) / 1000000 )); }; _phases="lock $(_ms "$_ph") ms"
# borner <seconds> <what> <command...>: a gesture before the routes ENDS, or leaves its evidence (stderr): QEMU's word on
# the VM and its save, then the live processes of the host and of the VM with the kernel function they wait in.
# 🛑 Paid on 22/12/2026 (GitHub run 51091289309): 12 min of silence after « desktop unlocked », nothing to read, the
# cause unknown. Every gesture between the lock and the first route goes through it (guard 162 rule 13).
borner() {
  _bs=$1 _bq=$2; shift 2
  timeout -k 5 "$_bs" "$@"; _bc=$?
  case $_bc in 124|137)
    { echo "ROUGE (VM): $_bq: no end after $_bs s (evidence below)"
      echo "evidence, QEMU: $(moniteur "$VM_MONITEUR" 'info status' | tr '\n' ' ') save: $(moniteur "$VM_MONITEUR" 'info migrate' | head -4 | tr '\n' ' ')"
      # 🛑 This launcher and its children FIRST, by number: the 25 youngest of a busy host hold none of them (23/12/2026).
      echo "evidence, launcher:"; ps -o pid,ppid,etimes,stat,wchan:24,args -p $$ --ppid $$ | cut -c1-200
      echo "evidence, host:"; ps -eo pid,ppid,etimes,stat,wchan:24,args --sort=start_time | tail -25 | cut -c1-200
      echo "evidence, VM:"; timeout 15 sh "$ssh" 'ps -eo pid,ppid,etimes,stat,wchan:24,args --sort=start_time | tail -30 | cut -c1-200'
    } >&2 ;;
  esac
  return $_bc
}
# 🛑 The state probe (contract C28 of assay): what a route leaves behind is ASKED, never guessed. `_sonde` prints the
# state after a route (`assay-probe key=value`), `assay between` judges it against the state before (assay.conf
# `findings`, `repairs`, `findings-allow`) and runs the declared repair ITSELF: no remedy in the launcher.
# Exit of between: 0 go on, 1 this route RED (refused, or its repair failed), 2 stop (skip: the rest UNKNOWN, queued).
# Paid on 10/12/2026: 54 restarts the session, the new Hyprland looped on screen 2, the 9 next routes ×2.
# 🛑 A probe value is the STATE, never a program's chatter: every command of the probe sends stderr to /dev/null, never
# The volume is read until WirePlumber answers, 2 s at most (16/12/2026, pass 1797437716: 08 and 24 red « mic read-empty »;
# measured on a copy: a session change makes WirePlumber enumerate its devices again, the source is briefly unreadable).
# `2>&1` (MEASURED 15/12, pass 1797299792: PipeWire's timestamped RTKit warnings got into sound=/mic=, the value changed
# at every read, 5 routes red for nothing). Guard 159.
# `failed` = every failed unit, system AND user, sorted: a route that leaves one is RED by name (repairs-red). Paid on
# 14/12/2026: 98 said a healthy VM sick on coquille-maj-auto.service left failed by an earlier route. 🛑 No space in a value
# (the probe splits on spaces). `windows` = classes of the open windows, sorted; `sound`/`mic` = default output/input
# NAME, volume and mute, as PipeWire says them. Paid on 15/12/2026: a Thunar « Images » window left open made 23 red.
# 🛑 A volume read that FAILS says so (`read-failed-<code>`), never an empty value read as a residue (16/12: 19 « (none) »,
#    then 16 « micro-vmVolume:_1.00 -> micro-vm », name read and volume lost; 150 reads at rest on a copy: 0 failure). Guard 159.
_sonde='echo "assay-probe hyprland=$(hyprctl instances 2>/dev/null | sed -n "s/^[[:space:]]*pid: *//p" | tail -1) failed=$({ systemctl --failed --plain --no-legend; systemctl --user --failed --plain --no-legend; } 2>/dev/null | cut -d" " -f1 | sort | tr "\n" ,) windows=$(HYPRLAND_INSTANCE_SIGNATURE=$(ls -t "$XDG_RUNTIME_DIR/hypr" 2>/dev/null | head -1) hyprctl clients 2>/dev/null | grep -o "class: [^ ]*" | cut -c8- | sort | tr "\n" ,) sound=$(wpctl inspect @DEFAULT_AUDIO_SINK@ 2>/dev/null | sed -n "s/.*node.name = .\(.*\)./\1/p")$(r=0; until { v=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null) || v="read-failed-$?"; }; [ -n "$v" ] && [ "${v#read-}" = "$v" ] || [ $r -ge 20 ]; do r=$((r+1)); sleep 0.1; done; echo "${v:-read-empty}" | tr " " _) mic=$(wpctl inspect @DEFAULT_AUDIO_SOURCE@ 2>/dev/null | sed -n "s/.*node.name = .\(.*\)./\1/p")$(r=0; until { v=$(wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null) || v="read-failed-$?"; }; [ -n "$v" ] && [ "${v#read-}" = "$v" ] || [ $r -ge 20 ]; do r=$((r+1)); sleep 0.1; done; echo "${v:-read-empty}" | tr " " _)"'
# FROZEN VM (vm_instantane.sh): the VM is prepared and probed ONCE, frozen to RAM, then every route plays on a copy of
# it. A valid frozen state = nothing to start nor prepare: the routes begin at once (its age and program were kept
# with it). Otherwise: start, checks, preparation, probe, freeze, as before the 15/12, then the copies.
if sh "$gel" valide; then
  _u=$(sed -n 1p "$VM_ETAT.age"); _p=$(sed -n 2p "$VM_ETAT.age")
else
  sh "$depot/vm_demarrer.sh" || { echo "INCONNU: preview VM not started (QEMU arch-apercu, SSH through its unix socket): routes NOT played"; exit 3; }
  _u=$(sh "$ssh" 'cut -d. -f1 /proc/uptime; stat -c "%s %Y" /usr/bin/coquille' 2>/dev/null)
  _p=$(echo "$_u" | sed -n 2p); _u=$(echo "$_u" | sed -n 1p)
fi
# 🛑 The VM's program = the one the bench PLACED (fingerprint written by vm_coquille.sh), otherwise NO route: a gesture
# outside the bench (package reinstalled, 02/12) made the queue play on another program, unverifiable reds. Placement
# marks removed ⇒ the next bench places program and packaging again. Guard tests/statique/87-programme-vm.sh.
_pv="$_etat/banc/programme-vm"
if [ -s "$_pv" ] && [ "$_p" != "$(cat "$_pv")" ]; then
  echo "INCONNU (VM): the VM's program ($_p) differs from the one placed by the bench ($(cat "$_pv")): replaced outside the bench (package reinstalled by hand?); routes NOT played, the next bench places it again"
  # Fingerprint KEPT (only the bench's placement rewrites it): a 2nd call refuses too, never a route on the wrong program.
  oublier_poses
  exit 3
fi
# 🛑 VM on for more than 4 h ⇒ restarted BEFORE the routes (safety net only). Paid on 29/11: around 4 h, the VM's session
# bus no longer started any on-demand service (« unit dbus-:1.2-…@N.service could not be found », cause
# NOT measured). Thresholds `VM_DUREE_MAX_S` (14400) and `VM_DUREE_APRES_S` (9000); smaller = proof. A frozen VM keeps
# the age it had when frozen (its copies live a few seconds each).
if [ "${_u:-0}" -gt "${VM_DUREE_MAX_S:-14400}" ]; then
  echo "VM on for $((_u / 60)) min: restarted before the routes (safety net: session bus worn out around 4 h, 29/11)"
  oublier_poses
  sh "$depot/vm_arreter.sh" && sh "$depot/vm_demarrer.sh" || { echo "INCONNU: VM not restarted: routes NOT played"; exit 3; }
  echo "INCONNU (VM): restarted, placements lost: routes NOT played, the next bench places desktop, packaging and program again"; exit 3
fi
# COLD VM: cause MEASURED and closed on 01/12 (copy loop to screen 2, cut by preparer.sh). Age of the VM at EACH route:
# `date route ms age_s` in .git/banc/vm-ages.tsv, 2,000 lines kept (declared ceiling, eviction from the tail).
_t0=$(date +%s); _ages="$_etat/banc/vm-ages.tsv"
_ph=$(date +%s%N)
if ! sh "$gel" valide; then
  # Bounds: preparer.sh adds up its own waits (session restarted 30 s, desktop 30 s twice, screens); the others take seconds.
  borner 240 preparation sh "$ssh" "$(cat "$ici/ecran2.sh" "$ici/preparer.sh")"; c=$?
  _phases="$_phases, preparation $(_ms "$_ph") ms"; _ph=$(date +%s%N)
  # 🛑 Code 4 = theme files missing (/tmp emptied) = VM RESTARTED since the last placement, whatever the cause
  # (vm_arreter.sh, shutdown after 10 min, WSL restarted): D: mount and placed program LOST. Never a route
  # on it (04/12: theme copied again then 58-depot-local played without D: = 4 reds): placements forgotten, INCONNU, the next bench
  # places desktop, packaging and program again. Guard tests/statique/87-programme-vm.sh.
  if [ $c -eq 4 ]; then
    oublier_poses
    echo "INCONNU (VM): restarted since the last placement (theme files missing): placements lost, routes NOT played, the next bench places desktop, packaging and program again"; exit 3
  fi
  [ $c -eq 0 ] || { echo "ROUGE (VM): preparation failed, no route played"; exit 1; }
  # Read TWICE, nothing between (assay C28 noise): a key that differs is chatter, assay refuses it by name, no route runs.
  _s0=$(borner 60 "state probe" sh "$ssh" "$_sonde; $_sonde")
  printf '%s\n' "$_s0" | (cd "$depot" && borner 120 "assay between" assay between vm -) || { echo "ROUGE (VM): the state before the first route could not be kept, or the probe reads noise (assay between says which key)"; exit 1; }
  # The probe, age and program travel WITH the frozen state: every copy starts from exactly this.
  printf '%s\n' "$_s0" > "$VM_ETAT.sonde.neuf"; printf '%s\n%s\n' "$_u" "$_p" > "$VM_ETAT.age.neuf"
  borner 180 "VM freeze" sh "$gel" figer || { echo "ROUGE (VM): the prepared VM could not be frozen: no route played"; exit 1; }
  mv "$VM_ETAT.sonde.neuf" "$VM_ETAT.sonde"; mv "$VM_ETAT.age.neuf" "$VM_ETAT.age"
  _phases="$_phases, probe and freeze $(_ms "$_ph") ms"
else _phases="$_phases, frozen state reused"; fi
# Read by `detacher.sh etat` (guard 86): a SLOW foreground says where its time went outside the routes.
echo "vm phases: $_phases"
if [ "${1:-tout}" = tout ]; then set -- $(cd "$ici" && ls [0-9]*-*.sh | sed 's/\.sh$//'); fi
_cq='fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille'
# Coverage counters fetched from each copy before it is thrown away (read by tests/banc/carte.sh).
rm -rf "$VM_COUVERTURE"; mkdir -p "$VM_COUVERTURE"
# Freeze of the VM's kernel during the last <N> seconds? (string read as is by SSH)
# 🛑 Only the messages written AFTER the start of THIS try count (position noted by commun.sh in
# /tmp/banc-curseur), and the try MUST have lasted ≥ 20 s (a `soft lockup` = processor frozen ≥ 20 s, kernel threshold).
# Paid on 29/11: read over a time window, the 1st try's freeze (written on thawing) classed INCONNU a 2nd
# try REALLY red in 4 s (capture « 618x738 »). Time window FORBIDDEN: only the cursor.
# 🛑 WHETHER a play may be a freeze is assay's (`assay lane frozen <code> <ms> <ceiling-ms> 20000`, C35: failed or over
#    its ceiling, not already INCONNU, ≥ 20 s); the journal is read here, on the copy, by its cursor.
fige() { assay lane frozen "$1" "$2" "$3" 20000 && sh "$ssh" "c=\$(cat /tmp/banc-curseur 2>/dev/null); [ -n \"\$c\" ] && sudo -n journalctl -k --after-cursor=\"\$c\" --no-pager -o cat 2>/dev/null | grep -qE 'soft lockup|rcu.*stall'"; }
jouer() {   # jouer <route> <ceiling>: live output, code of the route (124 = cut)
  # 🛑 CUT at ceiling + 30 s (VM frozen on 29/11: the bench waited endlessly). Cut = ROUGE, never a wait.
  # Coverage counters (development program, bench map tests/banc/carte.sh): reset before, written
  # after, ONLY if the coquille was not restarted meanwhile (otherwise no map: route replayed at each retouch
  # of the base). Program without counters (package): `Coverage` refused, nothing written, nothing skewed.
  # Memory ceilings (tests/banc/memoire.txt, SINGLE SOURCE) passed to the route in `$_memoire`.
  _mem="$(printf "\n_memoire='%s'\n" "$(grep -v '^#' "$ici/../banc/memoire.txt" | cut -d'#' -f1)")"
  # Processor per process during the route (cpu_releve / cpu_bilan of commun.sh): one « CPU » line in the journal.
  _zero="$(printf '\n%s\n' "busctl --user call $_cq Couverture s zero >/dev/null 2>&1; _cpid=\$(pgrep -x coquille); _cpu0=\$(cpu_releve)")"
  # The state the route leaves, read in the SAME connection (no SSH more): judged by `assay between` after it.
  # 🛑 The epilogue (probe, CPU, coverage) runs from an EXIT trap, NEVER as lines after the route: a route that ends
  # with its own `exit` (76) skipped them. Paid on 10/12/2026: no probe ⇒ a false « Hyprland gone » and a repair
  # run for nothing, coverage of 76 never written. Guard 140.
  # 🛑 The failed-password counter is reset there too (pam_faillock): a route that typed wrong passwords must never
  # lock the account the NEXT route's SSH logs in with (12/12/2026, sshpass code 5; commun.sh, guard 145).
  _ecrire="$(printf '\n%s\n' "_epilogue() { _x0=\$(date +%s%N); sudo -n faillock --user \"\$(id -un)\" --reset; $_sonde; _x1=\$(date +%s%N); cpu_bilan \"\$_cpu0\" $1; _x2=\$(date +%s%N); [ \"\$(pgrep -x coquille)\" = \"\$_cpid\" ] && busctl --user call $_cq Couverture s /tmp/couverture/$1.profraw >/dev/null 2>&1; _x3=\$(date +%s%N); echo \"epilogue: \$(( (_x3 - _x0) / 1000000 )) ms (probe \$(( (_x1 - _x0) / 1000000 )), cpu \$(( (_x2 - _x1) / 1000000 )), coverage \$(( (_x3 - _x2) / 1000000 ))), route clock \$(( (_x3 - \${_t0:-\$_x0}) / 1000000 )) ms\"; }; trap '_s=\$?; set +e; _epilogue; exit \$_s' EXIT")"
  timeout -k 5 $(($2 + 30)) sh "$ssh" "$(echo "$_mem"; cat "$ici/commun.sh"; echo "$_zero"; echo "$_ecrire"; cat "$ici/$1.sh"; printf '\nexit $rouge\n')" 2>&1; _c=$?
  [ $_c -eq 124 ] && echo "ROUGE  $1 cut: no end after $(($2 + 30)) s (VM frozen or unbounded wait)"
  return $_c
}
# 🛑 A shell error in a route (tool missing, unbound variable) = a step NOT played: never green (23/12/2026, GitHub run
# 51197720096: 34 green while `mkfs.vfat: command not found`). The ONE judge is assay's (`assay lane hollow`, C35: 0 = hollow
# and its cause, 1 = sound); any other code (assay older than the question) is a red too, never a silent green. Guard 198.
# creux <output> <route> <code>: the cause FIRST, before any symptom it led to; returns the route's code, never 0 if hollow.
creux() {
  _e=$(assay lane hollow < "$1"); _h=$?
  [ $_h -eq 1 ] && return "$3"
  [ $_h -eq 0 ] || _e="assay lane hollow gave no answer (code $_h): $_e"
  echo "ROUGE  $2: $_e"; [ "$3" -ne 0 ] || return 1
  return "$3"
}
_d=$(mktemp -d)
# essai <copy> <route> <ceiling>: ONE try on a fresh copy, then its state judged by assay ON THAT COPY (a declared repair
# acts on it), its counters fetched, the copy thrown away. Sets c (code), ms, cb (code of assay between).
# 🛑 `assay between` runs under ONE lock for all copies (one state file): the frozen VM's probe is the state
# BEFORE every route (`between vm -`), then the route's probe is judged against it.
essai() {
  p=$2; _k=$(date +%s%N); [ -z "$_pre" ] || { wait "$_pre"; _pre=""; }
  # Bounded: the door may hold a copy ATTENTE_MAX_S, a copy that takes longer never comes (22/12/2026). Guard 162 rule 13.
  _o=$(timeout $((ATTENTE_MAX_S + 60)) sh "$gel" cloner "$1"); c=$?; kms=$(( kms + $(_ms "$_k") ))
  if [ $c -ne 0 ]; then echo "${_o:-the copy gave no cause: a bug of the bench, not of the VM}"; echo "INCONNU  $2: copy $1 of the frozen VM not started (code $c; 124 = nothing after $((ATTENTE_MAX_S + 60)) s)"; c=3; ms=0; cb=0; return; fi
  export VM_SSH_CONF; VM_SSH_CONF=$(echo "$_o" | tail -n 1)
  echo "$_o" | sed -n 's/^clone parts: //p' >> "$_d/$2.parts"
  s=$(date +%s%N); jouer "$2" "$3" > "$_d/$2.essai" 2>&1; c=$?; ms=$(( ($(date +%s%N) - s) / 1000000 ))
  # The next route's copy loads while this one is judged and thrown away, paused (vm_instantane.sh avancer: only if there
  # is room). 🛑 NEVER beside a route that plays (23/12/2026, measured): the playing copy froze 2 to 3 s. Guard 208.
  if [ "$(cat "$_d/i")" -lt "$(wc -l < "$_d/liste")" ]; then sh "$gel" avancer "$_c2" > "$_d/avance.$_c2" 2>&1 & _pre=$!; fi
  creux "$_d/$2.essai" "$2" "$c"; c=$?
  cat "$_d/$2.essai"
  # The state it left, judged (and repaired) by assay: OUTSIDE the route's time, never charged to its ceiling.
  _k=$(date +%s%N)
  { flock -w "$ATTENTE_MAX_S" 7 || abandon_verrou "assay judge"
    (cd "$depot" && assay between vm - < "$VM_ETAT.sonde") > /dev/null
    grep '^assay-probe ' "$_d/$2.essai" | (cd "$depot" && assay between vm "$p"); cb=$?
  } 7>"$_d/assay.lock"
  sshpass -p arch scp -q -F "$VM_SSH_CONF" "arch-apercu:/tmp/couverture/*.profraw" "$VM_COUVERTURE/" 2>/dev/null
  [ -s "$VM_COUVERTURE/coquille.md5" ] || { sh "$ssh" 'md5sum /usr/bin/coquille' 2>/dev/null | cut -c1-32 > "$VM_COUVERTURE/coquille.md5.$1" && mv "$VM_COUVERTURE/coquille.md5.$1" "$VM_COUVERTURE/coquille.md5"; }
  jms=$(( jms + $(_ms "$_k") ))
}
# 🛑 Time OUTSIDE the routes, per copy (17/12/2026, pass 1797510975: foreground 164,851 ms, routes ~15 s, phases 3.3 s,
# ~146 s said nowhere): clone (state loaded, SSH back), judge (assay between, counters fetched), throw. Summed per route
# in its .fin, printed as the 2nd « vm phases: » line after the routes (detacher.sh etat relays it). Guard 65.
_jeter() { _k=$(date +%s%N); sh "$gel" jeter "$1"; tms=$(( tms + $(_ms "$_k") )); }
# What the launcher itself adds to a route's time: the way in (SSH, helpers read) and the epilogue, part by part
# (24/12/2026: 01-coquille 2 679 ms for 774 ms of checks, 1.9 s said nowhere).
epilogue_dit() { sed -n 's/^epilogue: \(.*\), route clock \([0-9]*\) ms$/\2 \1/p' "$1" 2>/dev/null | tail -n 1 | awk -v t="$2" '{ c = $1; $1 = ""; print "way in " t - c " ms, epilogue" $0; n = 1 } END { if (!n) print "epilogue not said" }'; }
attente_copies() { sed -n 's/.*ms, waited \([0-9][0-9]*\) ms).*/\1/p' "$1" 2>/dev/null | awk '{ s += $1 } END { print s + 0 }'; }
# A copy takes the next route of the list (the order asked: assay puts the shortest and the reds first).
prendre() { ( flock -w "$ATTENTE_MAX_S" 8 || abandon_verrou "route list"; k=$(cat "$_d/i"); echo $((k + 1)) > "$_d/i"; sed -n "$((k + 1))p" "$_d/liste" ) 8>"$_d/i.lock"; }
copie() {   # copie <n>: lane n plays routes until the list is empty; each route's output and result in $_d
  # Two copy numbers per lane, taken in turn: the one that plays (_c1), the one started ahead for the next route (_c2).
  _c1=$1; _c2=$(($1 + _n)); _pre=""
  while p=$(prendre) && [ -n "$p" ]; do
    plafond=$(sed -n 's/^# plafond: *\([0-9]*\).*/\1/p' "$ici/$p.sh"); etat=""; kms=0; jms=0; tms=0
    # The kernel journal is read on the copy BEFORE it is thrown away.
    { echo "-- $p"; essai "$_c1" "$p" "$plafond"; gele=""
      if fige "$c" "$ms" "$((plafond * 1000))"; then gele=1; fi
      disque=$(du -m "/dev/shm/arch-copie-$_c1.qcow2" 2>/dev/null | cut -f1)
      _jeter "$_c1"
      if [ -n "$gele" ]; then
        echo "INCONNU  $p: the VM froze during the route (soft lockup in the kernel journal): replayed once on a fresh copy"
        echo "-- $p (2nd try)"; essai "$_c1" "$p" "$plafond"
        if fige "$c" "$ms" "$((plafond * 1000))"; then c=0; etat=INCONNU; fi
        _jeter "$_c1"
      fi
      [ $c -eq 3 ] && { c=0; etat=INCONNU; }
      echo "own time of $p: $ms ms, $(epilogue_dit "$_d/$p.essai" "$ms")"
      echo "copy $_c1 for $p: clone $kms ms, judge $jms ms, throw $tms ms, overlay ${disque:-?} MB"
    } > "$_d/$p.out" 2>&1
    echo "$c $ms $cb ${etat:--} $kms $jms $tms" > "$_d/$p.fin"
    _c=$_c1; _c1=$_c2; _c2=$_c
  done
  # Another lane took the route this one had a copy ready for: thrown away.
  [ -z "$_pre" ] || { wait "$_pre"; sh "$gel" jeter "$_c1"; }
}
rouge=0; inconnu=0; bilan=""; saute=""
: > "$_d/liste"; echo 0 > "$_d/i"
for p in "$@"; do [ -f "$ici/$p.sh" ] && echo "$p" >> "$_d/liste"; done
# Copies at once = assay's (`assay lane count`, C35): the lanes asked by ASSAY_LANES ALONE (the pass plans in wall time
# on them, guard 162), at least 1, never more than the routes.
_n=$(assay lane count "${ASSAY_LANES:-1}" "$(wc -l < "$_d/liste")") || { echo "ROUGE (VM): copies not counted by assay lane: $_n"; rm -rf "$_d"; exit 1; }
trap 's=$?; kill $(jobs -p) 2>/dev/null; i=1; while [ $i -le $((2 * _n)) ]; do sh "$gel" jeter $i; i=$((i + 1)); done; rm -rf "$_d"; exit $s' EXIT
i=1; while [ $i -le "$_n" ]; do copie $i & i=$((i + 1)); done
for p in "$@"; do
  f="$ici/$p.sh"
  [ -f "$f" ] || { echo "ROUGE  unknown route: $p"; rouge=1; continue; }
  # Results come back in the order asked, whichever copy finished first.
  # 🛑 No copy left alive = this result will never come: UNKNOWN named, never a wait without end (guard 162 rule 13).
  until [ -e "$_d/$p.fin" ] || [ -z "$(jobs -pr)" ]; do sleep 0.2; done
  [ -e "$_d/$p.fin" ] || { echo "INCONNU  $p: its copy ended without a result" >> "$_d/$p.out"; echo "0 0 0 INCONNU 0 0 0" > "$_d/$p.fin"; }
  # Skip (C28): a route left a state the next ones must not run on: UNKNOWN, back in assay's queue, never green.
  if [ -n "$saute" ]; then echo "INCONNU  $p: not played, $saute left the state changed (findings: state=skip)"; echo "assay: $p unknown 0"; inconnu=1; continue; fi
  cat "$_d/$p.out"
  read -r c ms cb etat kms jms tms < "$_d/$p.fin"; [ "$etat" = - ] && etat=""
  sk=$(( ${sk:-0} + kms )); sj=$(( ${sj:-0} + jms )); st=$(( ${st:-0} + tms )); sr=$(( ${sr:-0} + ms ))
  [ $((kms + jms + tms)) -gt "${lent_ms:-0}" ] && { lent_ms=$((kms + jms + tms))
    lent="$p (clone $kms ms: $(cat "$_d/$p.parts" 2>/dev/null | tr '\n' ' '); judge $jms ms, throw $tms ms)"; }
  plafond=$(sed -n 's/^# plafond: *\([0-9]*\).*/\1/p' "$f")
  # 🛑 The VERDICT is assay's (`assay lane verdict`, C35): the judge's code first (1 red, 2 the next ones skipped, other =
  #    red named), INCONNU wins, then a code (1 and 124 name themselves, 255 = SSH lost, any other = named), then too
  #    long, then green. A red ALWAYS names its cause on a `ROUGE  ` line (10/12/2026: 32-fond-video red « without a
  #    message »); parcours.sh still names a red that reaches it bare (guard 135).
  v=$(assay lane verdict "$c" "$ms" "$((plafond * 1000))" "$cb" "$([ "$etat" = INCONNU ] && echo 1 || echo 0)") \
    || { echo "ROUGE  $p: verdict not given by assay lane: $v"; v="red go"; }
  echo "$v" | sed -n "s/^cause: /ROUGE  $p: /p"
  sorte=$(echo "$v" | tail -n 1)
  [ "${sorte#* }" = skip-rest ] && saute=$p
  case ${sorte%% *} in
    unknown) etat=INCONNU; inconnu=1 ;;
    red) etat=ROUGE; rouge=1 ;;
    too-long) etat="ROUGE (too long)"; rouge=1
      # 🛑 A too-long red NAMES its slowest step (16/12/2026: 32-fond-video 10 069 ms, no step said, unmeasurable once
      #    the VM was stopped): the longest gap between two timed lines (`… [N ms]`, `jalon N ms:`), `assay lane slowest`.
      lente=$(assay lane slowest jalon < "$_d/$p.out") && lente="${lente%% *} ms up to « ${lente#* } »" || lente="no timed step"
      echo "ROUGE  $p too long: $ms ms for a ceiling of $plafond s, slowest step $lente (shorten the route, never raise the ceiling)" ;;
    *) etat=vert ;;
  esac
  bilan="$bilan$(printf '%-6s %-26s %6.1f s / %s s' "$etat" "$p" "$(echo "$ms" | awk '{print $1/1000}')" "$plafond")
"
  # Verdict read by assay (plan::outcomes): `assay: <route> green|red|unknown <ms>`.
  # 🛑 The duration given to assay = the time this route HELD ITS LANE: the route + its copy (clone, judge, throw).
  #    assay plans the foreground on it (C5); the route alone left ~2 s per route out of the plan (17/12, passes
  #    1797517488 and 1797519043: 15 s of routes + 15 s of copies = 40 s for 30, « the plan itself took longer »).
  #    The route's CEILING stays judged on the route alone ($ms above). Guard 65.
  # 🛑 MINUS what its copies waited at the memory door (`waited N ms`, admit's own report): that time belongs to the
  #    machine, not to the route. 22/12/2026, pass 1797960774: the PC slept 5 h 35 while a copy waited, 68-diaporama was
  #    kept at 20 131 231 ms for ~5 000: a false regression, and an estimate false for three passes. The wait stays SAID
  #    on the « vm phases » line, and the foreground's own budget still counts it. Guard 65.
  # The last number = the part of it that is the copy's: assay plans on the whole and judges « regressed » on the rest
  #    (23/12/2026, pass 1798003693: a copy resumed in 2.6 s instead of 0.2, 01-coquille and 00-services accused).
  pms=$(attente_copies "$_d/$p.parts")
  echo "assay: $p $(case "$etat" in vert) echo green ;; INCONNU) echo unknown ;; *) echo red ;; esac) $((ms + kms + jms + tms - pms)) $((kms + jms + tms - pms))"
  { tail -n 1999 "$_ages" 2>/dev/null; echo "$(date +%F_%T) $p $ms $(( ${_u:-0} + $(date +%s) - _t0 ))"; } > "$_ages.n" && mv "$_ages.n" "$_ages"
done
wait
printf '\n%s' "$bilan"
echo "vm phases: after the routes: routes $((${sr:-0})) ms, copies cloned $((${sk:-0})) ms, judged $((${sj:-0})) ms, thrown $((${st:-0})) ms; slowest copy ${lent:-none}"
# Normal restart: AFTER the routes, never in front of them (header). Cost ~20 s paid outside the measurements.
if [ "${_u:-0}" -gt "${VM_DUREE_APRES_S:-9000}" ]; then
  echo "VM on for $((_u / 60)) min: restarted AFTER the routes (the next bench will not pay for this restart)"
  oublier_poses
  sh "$depot/vm_arreter.sh" && sh "$depot/vm_demarrer.sh" >/dev/null || echo "VM not restarted (the 4 h safety net stays)"
fi
if [ $rouge -ne 0 ]; then echo "ROUGE (VM)"; exit 1
elif [ $inconnu -ne 0 ]; then echo "INCONNU (VM): a route not proven, its « INCONNU  » line above says why (copy not started, VM frozen twice, state skipped); never green"; exit 3
else echo "TOUT VERT (VM, $# routes)"; exit 0; fi
}
