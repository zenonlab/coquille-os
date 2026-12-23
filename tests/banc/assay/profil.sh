#!/bin/sh
# assay's `profil` step (14/12/2026, a-faire line 13, doc coquille-matrice-materielle.md): the HARDWARE MATRIX, the
# openQA way: ONE virtual PC of tests/vm/profils.txt per bench, the bench VM's disk booted as that PC on a -snapshot
# (vm_demarrer.sh VM_PROFIL), judged by the coquille itself (`coquille sante --rapport`: verdict + kernel ids).
#   sh tests/banc/assay/profil.sh choisir   prints the profile to play: never green first, then the oldest green
#   sh tests/banc/assay/profil.sh <name>    stops the bench VM, boots the profile, judges, stops it
# 🛑 LAST step of the bench: a RUNNING bench VM is frozen first when routes wait in the queue (their placements live
#    in the frozen state, which a profile never touches), otherwise stopped (one QEMU per disk).
# 🛑 A profile is green ONLY on the expected first line of the report, read from the VM: never on « the VM booted ».
r=$PWD
. "$r/coquille/outils/lieux.sh"
etat=$(etat_git "$r")
liste=$r/tests/vm/profils.txt; marques=$etat/banc/profils
# cle: what a profile judges, as in the bench's tree: the program, the desktop and packaging placed in the VM (each list
# read from its ONE owner), the PCs and the way they boot. Nothing readable (no ASSAY_TREE, a file missing) = no key.
cle() ( [ -n "${ASSAY_TREE:-}" ] || exit 0
  g() { git -C "$r" -c safe.directory='*' rev-parse --verify --quiet "$ASSAY_TREE:$1"; }
  a=$(g coquille && g tests/vm/profils.txt && g tests/banc/assay/profil.sh && g vm_demarrer.sh && g vm_coquille.sh && { git -C "$r" -c safe.directory='*' ls-tree "$ASSAY_TREE" tests/vm/ | grep "profil-" || true; }) || exit 0
  b=$(sh "$r/vm_copier_theme.sh" empreinte "$ASSAY_TREE" 2>/dev/null) || exit 0
  c=$(sh "$r/tests/banc/assay/emballage.sh" empreinte 2>/dev/null) || exit 0
  [ -n "$b" ] && [ -n "$c" ] || exit 0
  echo "$a $b $c" | md5sum | cut -c1-32 )
rang() {   # every profile, « <last green, 0 = never> <key it was green on, - = none> <name> », the oldest first
  mkdir -p "$marques"
  grep -vE '^[[:space:]]*(#|$)' "$liste" | cut -d'|' -f1 | while read -r n; do
    t='' q=''; [ ! -r "$marques/$n" ] || read -r t _ q < "$marques/$n"; echo "${t:-0} ${q:--} $n"
  done | sort -n; }
# 🛑 A profile GREEN on this very key is never played again (23/12/2026: a bench touching one line of assay.conf booted
#    a PC already green on the same program, 18 s of a 28 s round). Every key change makes the ten stale again, one per
#    bench as before; all ten green on this key = nothing printed, « nothing to replay ». No key = always played. Guard 153.
choisir() {   # the profile to play: never green first, then the oldest green among those not judged on this key
  k=$(cle); rang | awk -v k="$k" '(k == "" || $2 != k) && !n { n = $3 } END { if (n) print n }'; }
case ${1:-} in
  choisir) choisir; exit 0 ;;
  # 🛑 assay hands a batch step without a `tests` glob NO name (measured 14/12: usage, exit 2, bench red): empty =
  #    the whole step, so the profile is chosen HERE by the same rule, never refused (like mok.sh).
  #    Called all the same with every profile green on this key (a step forced): the oldest is played, never a hollow green.
  '') n=$(choisir); set -- "${n:-$(rang | awk 'NR == 1 { print $3 }')}"; [ -n "$1" ] || { echo "ROUGE: no profile in tests/vm/profils.txt"; exit 1; } ;;
esac
n=$1
l=$(grep "^$n|" "$liste") || { echo "ROUGE: profile « $n » not in tests/vm/profils.txt"; exit 1; }
attendu=$(echo "$l" | cut -d'|' -f5); geste=$(echo "$l" | cut -d'|' -f6)
mo=$(echo "$l" | cut -d'|' -f7); coeurs=$(echo "$l" | cut -d'|' -f8)
# One player on the VM (lancer.sh, vm_run.sh, vm_coquille.sh take the same lock).
exec 9>"$VERROU_VM"
flock -n 9 || sh "$r/tests/banc/vm-occupee.sh"; flock -w 60 9 || { echo "profile $n UNKNOWN: the VM lock stayed held 60 s"; exit 3; }
# 🛑 Routes left for the background queue need the bench VM's PLACEMENTS. Since 15/12 they live in the FROZEN STATE
#    (vm_instantane.sh), which a profile never touches (-snapshot; vm_demarrer.sh keeps the state for VM_PROFIL). So a
#    RUNNING bench VM is FROZEN first, never stopped bare, and a queue is NEVER a refusal: « queue not empty ⇒
#    UNKNOWN », written on 14/12 before the frozen state, made EVERY bench UNKNOWN once the foreground was bounded
#    (17/12, passes 1797517488, 1797519043: « hardware unreachable »). Guard 153.
p=$(cat "$VM_PID" 2>/dev/null)
if [ -s "$etat/assay/queued" ] && [ -n "$p" ] && kill -0 "$p" 2>/dev/null; then
  f=$(sh "$r/vm_instantane.sh" figer 2>&1) || { echo "profile $n UNKNOWN: the bench VM could not be frozen for the queued routes: $f"; exit 3; }
fi
# `servi` = the profile PC may be reading the program from this host: dropped only once that PC is stopped.
servi=; fin() { sh "$r/vm_arreter.sh" >/dev/null 2>&1; [ -z "$servi" ] || rm -rf /dev/shm/banc-profil "$PROGRAMME_GARDE"; }
# 🛑 The profile VM is STOPPED whatever ends this step: assay cutting it at its `limit` left a profile VM spinning in
#    its boot loader at 100 % of a core (15/12/2026, sans-pilote: 4 min after the bench, SSH « banner exchange »).
trap 'fin; exit 1' HUP INT TERM
# 🛑 The BENCH program is TAKEN BACK from the bench VM before it stops (16/12/2026: 10 min of routes, forge gave its
#    idle build zone back, vm_coquille.sh found no program: profile RED « not placed », no defect in the code). Taken
#    only if its fingerprint (size + date in the VM) is the one vm_coquille.sh wrote (.git/banc/programme-vm): the very
#    program the bench placed after judging it fresh. Otherwise the zone's, judged fresh by vm_coquille.sh. Guard 153.
# 🛑 Each refusal of the take-back is NAMED in `reprise` and printed with a red (16/12, pass 1797379245: taken back
#    nothing, three silent conditions, cause unmeasurable once the VM stopped).
prog=/dev/shm/banc-profil/coquille; rm -rf /dev/shm/banc-profil; mkdir -p /dev/shm/banc-profil
# Each PART timed (16/12/2026, pass 1797387083: 23,410 ms for 20,000, no part named): `part <name>` adds the time since
# the previous mark to the line `profile <n> parts:` printed with the verdict, so the costliest part is read, never guessed.
t_part=$(date +%s%N); parts=
part() { _m=$(date +%s%N); parts="$parts $1 $(( (_m - t_part) / 1000000 ))"; t_part=$_m; }
empreinte=$(cat "$etat/banc/programme-vm" 2>/dev/null || true)
# 🛑 Between passes the bench VM is FROZEN (vm_instantane.sh): the program it placed in its tmpfs lives in the frozen
#    STATE, the VM itself no longer runs (16/12, pass 1797385076: « nc: Connection refused », profile red). Then the
#    program is taken back from a THROWAWAY copy of that state (`cloner 9`, thrown away right after), never from a
#    VM that is not there. Guard 153.
conf=$VM_SSH_CONF; copie=
# 🛑 The zone's program judged FRESH by vm_coquille.sh (the same lines as the placement: cargo's input list) IS the
#    program of this tree: taken as is, no throwaway copy of the frozen VM (18/12/2026, pass 1797554758: take-back
#    3,257 ms of a 21,319 ms step over its 20,000 budget). The take-back stays for a zone given back (16/12). Guard 153.
# 🛑 And it is SET ASIDE at once (garder_programme, lieux.sh, the rust step's own way), placed from there: the profile
#    PC's start asks the memory door for room, the door has the build zone given back, and a program left in the zone is
#    gone before its placement (23/12/2026, pass 1797989967: judged fresh, « missing » 40 s later, profile RED). A copy
#    that fails (zone going away right now) = not fresh, the take-back below. Guard 153 plays these lines, zone emptied.
if sh "$r/vm_coquille.sh" --frais >/dev/null 2>&1 && { [ ! -x "$ZONE/debug/coquille" ] || garder_programme "$ZONE" >/dev/null 2>&1; } && [ -r "$PROGRAMME_GARDE/coquille.d" ]; then frais=1; else frais=; fi
if [ -z "$frais" ] && ! sh "$r/vm_ssh.sh" true >/dev/null 2>&1 && c=$(sh "$r/vm_instantane.sh" cloner 9 2>&1 | tail -1) && [ -f "$c" ]; then conf=$c; copie=9; fi
[ -n "$frais" ] || vu=$(VM_SSH_CONF=$conf sh "$r/vm_ssh.sh" 'stat -c "%s %Y" /usr/bin/coquille' 2>&1 | tail -1)
if [ -n "$frais" ]; then reprise="zone program fresh, set aside then placed"
elif [ -z "$empreinte" ]; then reprise="no programme fingerprint in the bench state (banc/programme-vm)"
elif [ "$vu" != "$empreinte" ]; then reprise="bench VM program « $vu » is not the placed one « $empreinte »"
elif ! e=$(sshpass -p arch scp -F "$conf" arch-apercu:/usr/bin/coquille "$prog" 2>&1); then reprise="scp failed: $e"
else reprise=taken; echo "$prog:" > "$prog.d"; fi   # no input to compare: its freshness was judged when the bench placed it
if [ -n "$copie" ]; then sh "$r/vm_instantane.sh" jeter "$copie"; fi
[ "$reprise" = taken ] || { rm -f "$prog"; prog=; }
# 🛑 The program set aside is HANDED as COQUILLE_PROGRAMME, never placed by an empty one: an empty one is the bench VM's
#    placement (fingerprint rewritten, frozen state forgotten) done in a -snapshot PC. Removed once the PC is stopped.
pose=$prog; [ -z "$frais" ] || pose=$PROGRAMME_GARDE/coquille
part take-back
fin
part stop
# 🛑 A PC that does not boot is RED within the step's limit (120 s): boot bounded to 60 s (a profile boots in ~10 s),
#    stop ≤ 35 s (vm_arreter.sh cuts a silent VM after 30 s). Unbounded, vm_demarrer.sh tried SSH for 90 s and assay
#    killed the step first: no verdict, no stop (15/12). Guard 153.
# 🛑 GIVEN BEFORE THE START (23/12/2026, smallest PC 31,452 ms for 20,000): the PC mounts this folder over its own program
#    before the login screen (vm_theme.sh, banc-programme.service), so it starts once, on the program judged, like a user's.
servi=1; if [ -n "$pose" ]; then VM_PROGRAMME=$(dirname "$pose"); export VM_PROGRAMME; fi
VM_PROFIL=$n timeout 60 sh "$r/vm_demarrer.sh" || { echo "ROUGE: profile $n: the VM did not start as that PC within 60 s"; fin; exit 1; }
part start
# 🛑 The BENCH program, never the package on the disk (15/12/2026, measured in the carte-son PC: the package of
#    11/12 did not know `coquille sante`, started a SECOND desktop, refused code 3 « fr.coquille.Coquille is taken »:
#    no report, profile red « sante-rapport: No such file »). The bench program lives in a tmpfs over
#    /usr/bin/coquille (vm_coquille.sh), gone at every boot: placed again here under the lock held above (handed
#    down on fd 9), then the session health run again by the program judged. Guard 153.
# Since 23/12 only when the PC does not run the program given to it at its start (a disk placed before that unit): READ in
#    the PC (file system, size and date), and said, so a slow placement is explained.
vu=$(sh "$r/vm_ssh.sh" 'echo "$(findmnt -rno FSTYPE /usr/bin/coquille) $(stat -c "%s %Y" /usr/bin/coquille)"' 2>&1 | tail -1)
if [ -z "$pose" ] || [ "$vu" != "9p $(stat -c '%s %Y' "$pose")" ]; then
  echo "profile $n: program placed after the start, the PC had « $vu »"
  COQUILLE_PROGRAMME=$pose sh "$r/vm_coquille.sh" > /tmp/banc-profil-pose.txt 2>&1 || { tail -3 /tmp/banc-profil-pose.txt; echo "ROUGE: profile $n: the bench program was not placed (take-back: $reprise) (vm_coquille.sh)"; fin; exit 1; }
  # A health run that fails says WHY (its own `sick: …` line), never systemctl's bare « control process exited » (18/12,
  # pass 1797554758: unit failed, verdict healthy later, cause unread). Guard 153.
  sh "$r/vm_ssh.sh" 'XDG_RUNTIME_DIR=/run/user/1000 systemctl --user restart coquille-sante.service 2>/dev/null || { echo "session health run again failed: $(XDG_RUNTIME_DIR=/run/user/1000 journalctl --user -u coquille-sante.service -n 3 -o cat | tr "\n" " ")"; exit 1; }' || echo "profile $n: session health not run again (coquille-sante.service)"
fi
part placed
# `@x`: a gesture of the user (tests/vm/profil-x.sh, commun.sh in front, like a route): its red is the profile's.
# 🛑 Everything said to the session waits for it FIRST, commun.sh included: its first lines read Hyprland's instance. Paid on
# 23/12/2026 (pc-2go-2coeurs, 3 passes): SSH answered before the session, the instance was read EMPTY once and for all,
# every hyprctl of the gesture spoke to nobody (« terminal: no window »). One text, both callers. Guard 153.
session_la='i=0; until [ -e /tmp/coquille-session-reached ] || [ $i -ge 300 ]; do i=$((i + 1)); sleep 0.1; done'
fait=''; rate=''
case $geste in
  '') ;;
  @*) g=$r/tests/vm/profil-${geste#@}.sh
    fait=$(sh "$r/vm_ssh.sh" "$(echo "$session_la"; cat "$r/tests/vm/commun.sh"; echo "_mo=$mo _coeurs=$coeurs"; cat "$g"; printf '\nexit $rouge\n')" 2>&1); c=$?
    echo "$fait"
    # 🛑 A red gesture always says its cause: its own `ROUGE  ` line, else its code and its last words (23/12/2026, pass
    # 1798049557: red with no line at all, the cause gone with the PC). Guard 153.
    [ $c -eq 0 ] || rate="the user's gesture $geste"
    # Its own lines are repeated IN the verdict: `detacher.sh etat` shows the verdict, never the step's whole output.
    [ $c -eq 0 ] || rate="$rate$(echo "$fait" | sed -n 's/^ROUGE  /: /p' | tr -d '\n' | cut -c1-600)"
    [ $c -eq 0 ] || echo "$fait" | grep -q '^ROUGE  ' || rate="$rate ended with code $c and no red line; last said: $(echo "$fait" | tail -4 | tr '\n' '|' | cut -c1-400)"
    ;;
  *) sh "$r/vm_ssh.sh" "$geste" || echo "profile $n: command before judging failed: $geste" ;;
esac
part gesture
# In the VM: the session marks itself reached (coquille sante, share::session_marks::REACHED); the report is made INSIDE
# the session (its Hyprland environment, imported by systemd --user), then read back.
# `text-login` (no graphics device): no session can come up, the welcome screen's fallback is the verdict: tuigreet
# running (coquille/accueil.sh), else what greetd and Hyprland are doing.
if [ "$attendu" = text-login ]; then
  v=$(sh "$r/vm_ssh.sh" 'i=0; until pgrep -x tuigreet >/dev/null || [ $i -ge 120 ]; do i=$((i + 1)); sleep 0.5; done
    if pgrep -x tuigreet >/dev/null; then echo text-login; else echo "no text login: $(ps -eo pid=,comm= | grep -E " (greetd|Hyprland|tuigreet|accueil.sh)$" | tr -s " \n" " ") tuigreet $(command -v tuigreet || echo absent); $(sudo -n journalctl -u greetd -n 2 --no-pager -o cat 2>&1 | tr "\n" " ")"; fi' 2>&1)
else
  # `timing:` = how long the session, then its report, were waited for; more than 4 s of session = the widest silences of the
  # PC's own journal, read before its end (23/12/2026: 9,441 ms once where two replays took 2,700, cause gone with the PC).
  v=$(sh "$r/vm_ssh.sh" "$session_la"'
    echo "timing: session waited $((i / 10)).$((i % 10)) s, reached $(cut -d" " -f1 /proc/uptime) s after the start"
    [ $i -lt 40 ] || sudo -n journalctl -b -o short-monotonic --no-pager 2>/dev/null | awk '"'"'{ t = $0; sub(/^\[ */, "", t); sub(/\].*/, "", t)
      if (t + 0 > 4 && t - p > 0.8) printf "timing: %.1f s of silence after: %s\n", t - p, q; p = t; q = substr($0, 1, 160) }'"'"' | sort -t" " -k2 -rn | sed -n 1,4p
    s=$(systemd-run --user --wait --quiet coquille sante --rapport 2>&1); c=$?
    cat ~/.local/state/coquille/sante-rapport 2>/dev/null || echo "no report: coquille sante --rapport code $c: $(echo "$s" | tail -2 | tr "\n" " ")"' 2>&1)
  echo "$v" | sed -n "s/^timing: /profile $n timing: /p"; v=$(echo "$v" | grep -v '^timing: ')
fi
part judged
# 🛑 What the PC really took from the host, read from the kernel before its end: more than the memory door counted = RED
# (machine_profil, lieux.sh: a guest is told more than it is counted for).
machine_profil "$mo" "$coeurs"; pic=$(pic_porte arch-apercu 2>&1)
case $pic in ''|*[!0-9]*) echo "profile $n: memory taken of the host not read: $(echo "$pic" | tail -1 | cut -c1-200)"; pic= ;; esac
echo "profile $n: took ${pic:-unknown} MB of the host, $VM_PLACE_MB counted at the memory door"
[ "${pic:-0}" -le "$VM_PLACE_MB" ] || rate="${rate:+$rate, }the host gave $pic MB for $VM_PLACE_MB counted at the memory door"
sh "$r/vm_arreter.sh" --jetable >/dev/null 2>&1   # the profile VM: -snapshot, nothing to save
rm -rf /dev/shm/banc-profil "$PROGRAMME_GARDE"
part stop-again
mkdir -p "$marques"
echo "profile $n parts (ms):$parts"
premiere=$(echo "$v" | sed -n 1p)
echo "profile $n: $(echo "$v" | tr '\n' ';' | cut -c1-300)"
[ -z "$rate" ] || { echo "ROUGE: profile $n: $rate"; exit 1; }
if [ "$premiere" = "$attendu" ]; then
  { echo "$(date +%s) green $(cle)"; echo "$v"; echo "$fait" | grep "^machine: "; echo "parts (ms):$parts"; } > "$marques/$n"
  echo "profile $n GREEN: $attendu"; exit 0
fi
echo "ROUGE: profile $n: the report says « $premiere », expected « $attendu »"; exit 1
