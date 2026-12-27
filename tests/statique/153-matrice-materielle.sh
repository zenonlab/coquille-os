#!/bin/sh
# HARDWARE MATRIX (14/12/2026, doc coquille-matrice-materielle.md): tests/vm/profils.txt lists virtual PCs, the bench's
# `profil` step plays ONE per bench (tests/banc/assay/profil.sh) by booting the bench VM's disk as that PC
# (vm_demarrer.sh VM_PROFIL). This check refuses:
# - a profile line without its 8 fields, or without an expected verdict (a profile nobody can call green or red);
# - a rotation that does not play a never-green profile first, then the oldest green (one profile played forever);
# - a profile boot WITHOUT -snapshot (the bench VM's disk written by a foreign PC's boot);
# - a profile step that stops the VM while routes are still queued for it (background queue made INCONNU);
# - a profile judged on the disk's PACKAGE instead of the bench program (15/12: old package, `sante` unknown, red),
#   or a vm_coquille.sh that reopens the lock its caller hands down (it would wait for itself);
# - a profile with NO display device (`-vga none`: no real PC has none; the boot loader spun in the BIOS, 15/12), a
#   profile boot not bounded within the step's limit, or a step that can end without stopping its VM;
# - a PC size (memory, processors) written in a profile and never given to QEMU, a guest counted at the memory door for
#   less than it may touch, or a user's gesture (`@x`) whose red, or a program ended for lack of memory, is not the
#   profile's red (23/12/2026: every profile had 2 GB and 4 processors, no other size was ever tried).
# couvre: vm_arreter.sh tests/vm/profils.txt tests/banc/assay/profil.sh vm_demarrer.sh assay.conf vm_coquille.sh coquille/outils/lieux.sh tests/vm/profil-navigateur.sh vm_theme.sh tests/vm/commun.sh
# sabotage: slow session unexplained ; VM end looked at once per second ; clean stop cut short ; program sent after the start ; program dropped under a running PC ; another program believed ; folder not given to QEMU ; mounted after the login screen ; PC size ignored ; guest under-counted ; gesture red ignored ; gesture red mute ; host peak ignored ; unread peak mute ; gesture's own red dropped ; peak read where WSL has none ; program ended for lack of memory unsaid ; green profile replayed on the same key ; key ignoring the program ; clone although fresh ; zone program not handed ; program left in the build zone ; field missing ; rotation by name ; snapshot removed ; running VM stopped bare ; queue refused ; empty name refused ; package judged ; lock reopened ; no display device ; unbounded boot ; no stop on a cut ; program not taken back ; frozen bench VM read as running ; handed program ignored ; take-back refusal mute ; profile VM waits for a clean poweroff
. "$(dirname "$0")/commun.sh"
km=$(memo_cle "$racine/tests/vm/profils.txt" "$racine/tests/banc/assay/profil.sh" "$racine/vm_demarrer.sh" "$racine/coquille/outils/lieux.sh" "$racine/vm_coquille.sh" "$racine/tests/vm/profil-navigateur.sh" "$racine/vm_theme.sh" "$racine/vm_arreter.sh" "$0")
if memo_lire matrice-materielle "$km" > /dev/null; then ok "hardware matrix: profiles, rotation, snapshot (kept verdict)"; exit 0; fi
forme() {   # forme <profils.txt>: faulty lines
  grep -vE '^[[:space:]]*(#|$)' "$1" | awk -F'|' 'NF != 8 || $1 == "" || $5 == "" || ($7 $8) !~ /^[0-9]*$/ || ($7 == "") != ($8 == "") { print "line « " $0 " »" }
    $2 ~ /-vga none/ { print "no display device in « " $1 " » (a card without driver = a device Linux cannot drive)" }
    # A gesture on two cards: a new Hyprland loops on the copy to the second (92 % of the only processor, 24/12/2026).
    $6 ~ /^@/ && gsub(/-device /, "", $2) != 1 { print "gesture of « " $1 " » not played on ONE screen" }'
}
f=$(forme "$racine/tests/vm/profils.txt")
[ -z "$f" ] && ok "every profile has its 8 fields and an expected verdict" || ko "profils.txt: $f"
d=$(mktemp -d); printf 'x|a|||healthy|||\n' > "$d/p.txt"; printf 'y|a|||\n' >> "$d/p.txt"
[ -n "$(forme "$d/p.txt")" ] && ok "seen red: field missing" || ko "guard BLIND: field missing"
printf 'z|-vga none|||text-login|||\n' > "$d/p2.txt"
[ -n "$(forme "$d/p2.txt")" ] && ok "seen red: no display device" || ko "guard BLIND: no display device"
printf 'g||||healthy|@x|2048|1\n' > "$d/p3.txt"; printf 'g|-device a -device b|||healthy|@x|2048|1\n' > "$d/p4.txt"
[ -n "$(forme "$d/p3.txt")" ] && [ -n "$(forme "$d/p4.txt")" ] && ok "seen red: gesture on two screens" || ko "guard BLIND: gesture on two screens"
# The PC's size, PLAYED: vm_demarrer.sh's own profile lines with the real lieux.sh, then what vm_qemu asks the door and
# QEMU for. A guest told more than PROFIL_TOUCHE_MB is counted for that, and the kernel's peak is judged after.
taille() {   # taille <vm_demarrer.sh> <lieux.sh>: « <place> <cores> <-m> <-smp> » of a small, a big and a bench-sized PC
  rm -rf "$d/v"; mkdir -p "$d/v/tests/vm"; printf 's|||||g|2048|1\nb|||||g|16384|8\nn|||||||\n' > "$d/v/tests/vm/profils.txt"
  { echo ". '$2'; ATELIER=essai; lancer_par_porte() { p=\$3; c=\$4; m=; q=; while [ \$# -gt 0 ]; do case \$1 in -m) m=\$2 ;; -smp) q=\$2 ;; esac; shift; done; printf '%s %s %s %s/' \$((p - VM_PLACE_PLUS)) \$c \$m \$q; }; d=$d/v"
    echo 'VM_PLACE_PLUS=$((VM_PLACE_MB - 2600))'
    sed -n '/^  if \[ -n "[$]{VM_PROFIL:-}" \]; then$/,/^  fi$/p' "$1"; echo 'vm_qemu u s m p d'; } > "$d/v/joue.sh"
  for _t in s b n; do VM_PROFIL=$_t sh "$d/v/joue.sh" 2>/dev/null; done
}
juste='2600 1 2048M 1/3624 8 16384M 8/2600 4 2048M 4/'
v=$(taille "$racine/vm_demarrer.sh" "$racine/coquille/outils/lieux.sh")
[ "$v" = "$juste" ] && ok "a profile's memory and processors reach QEMU and the memory door" || ko "PC size: « $v », expected « $juste »"
grep -v '^    machine_profil ' "$racine/vm_demarrer.sh" > "$d/sab.sh"
[ "$(taille "$d/sab.sh" "$racine/coquille/outils/lieux.sh")" != "$juste" ] && ok "seen red: PC size ignored" || ko "guard BLIND: PC size ignored"
sed 's/PROFIL_TOUCHE_MB:=3072/PROFIL_TOUCHE_MB:=1024/' "$racine/coquille/outils/lieux.sh" > "$d/sab.sh"
[ "$(taille "$racine/vm_demarrer.sh" "$d/sab.sh")" != "$juste" ] && ok "seen red: guest under-counted" || ko "guard BLIND: guest under-counted"
promise() { l=$(grep -v '^ *#' "$1"); has "$l" 'accel=kvm,memory-backend=ram ' && has "$l" 'id=ram,size=${VM_GUEST_MB}M,reserve=off'; }
promise "$racine/coquille/outils/lieux.sh" && ok "a guest bigger than this machine starts" || ko "lieux.sh: the guest's memory is set aside, a PC bigger than this machine never starts"
sed 's/,reserve=off//' "$racine/coquille/outils/lieux.sh" > "$d/sab.sh"
promise "$d/sab.sh" && ko "guard BLIND: guest memory set aside" || ok "seen red: guest memory set aside"
geste() {   # geste <profil.sh>: its own lines PLAYED, « <gesture red> <host peak red> » (empty = not the profile's red)
  mkdir -p "$d/g/tests/vm"; : > "$d/g/tests/vm/commun.sh"; echo x > "$d/g/tests/vm/profil-x.sh"; echo "exit \$SORTIE" > "$d/g/vm_ssh.sh"
  { echo "r=$d/g; n=x; mo=; coeurs=; geste=@x; part() { :; }; machine_profil() { VM_PLACE_MB=2600; }; pic_porte() { echo \$PIC; }"
    sed -n "/^fait=''; rate=''$/,/^esac$/p; /^machine_profil /,/^\\[ \"[$]{pic:-0}\" /p" "$1"; echo 'echo "<$rate>"'; } > "$d/g/joue.sh"
  for _g in '0 2000' '1 2000' '0 2601'; do SORTIE=${_g% *} PIC=${_g#* } sh "$d/g/joue.sh" 2>&1 | sed -n 's/^<\(.*\)>$/\1/p' | cut -c1-8 | tr ' \n' '_/'; done
}
v=$(geste "$racine/tests/banc/assay/profil.sh")
[ "$v" = "/the_user/the_host/" ] && grep -q '^\[ -z "[$]rate" \] || .*exit 1' "$racine/tests/banc/assay/profil.sh" && ok "a red gesture and a guest over its count are the profile's red" || ko "profile gesture: « $v »"
grep -v '^ *\[ [$]c -eq 0 \] ||' "$racine/tests/banc/assay/profil.sh" > "$d/sab.sh"
[ "$(geste "$d/sab.sh")" != "/the_user/the_host/" ] && ok "seen red: gesture red ignored" || ko "guard BLIND: gesture red ignored"
grep -v '^\[ "[$]{pic:-0}" -le' "$racine/tests/banc/assay/profil.sh" > "$d/sab.sh"
[ "$(geste "$d/sab.sh")" != "/the_user/the_host/" ] && ok "seen red: host peak ignored" || ko "guard BLIND: host peak ignored"
# A red never without its cause (23/12/2026, pass 1798049557): a gesture ended with no red line gives its code and its
# last words; one that named its own red has it repeated in the verdict (pass 1798049859: named, and seen by nobody); a host peak that could not be read says why.
muet() {   # muet <profil.sh>: what the profile says of a mute red, of a named one, of an unread peak
  geste "$1" >/dev/null
  for _g in 'echo "last words"; exit 7' 'echo "ROUGE  mine"; exit 1'; do echo "$_g" > "$d/g/vm_ssh.sh"; PIC=2000 sh "$d/g/joue.sh" 2>&1; done | grep '^<'
  echo 'exit 0' > "$d/g/vm_ssh.sh"; PIC="cat: memory.peak: missing" sh "$d/g/joue.sh" 2>&1 | grep 'not read'; }
dit() { v=$(muet "$1"); has "$v" 'ended with code 7 and no red line; last said: last words' && has "$v" '@x: mine>' && has "$v" 'not read: cat: memory.peak: missing'; }
dit "$racine/tests/banc/assay/profil.sh" && ok "a red gesture and an unread peak always say why" || ko "profil.sh: a mute red: « $v »"
grep -v 'and no red line' "$racine/tests/banc/assay/profil.sh" > "$d/sab.sh"
dit "$d/sab.sh" && ko "guard BLIND: gesture red mute" || ok "seen red: gesture red mute"
grep -v 'of the host not read' "$racine/tests/banc/assay/profil.sh" > "$d/sab.sh"
dit "$d/sab.sh" && ko "guard BLIND: unread peak mute" || ok "seen red: unread peak mute"
grep -v 's/^ROUGE  /: /p' "$racine/tests/banc/assay/profil.sh" > "$d/sab.sh"
dit "$d/sab.sh" && ko "guard BLIND: gesture's own red dropped" || ok "seen red: gesture's own red dropped"
# The peak is PLAYED on a job made of this very shell: a number, on every kernel (WSL's has no memory.peak).
lu() { mkdir -p "$d/cg/x"; echo $$ > "$d/cg/x/cgroup.procs"
  sh -c "systemctl() { echo /x; }; $(grep '^ *pic_porte() { sed' "$1" | sed "s#/sys/fs/cgroup#$d/cg#"); pic_porte x" 2>/dev/null | grep -cE '^[1-9][0-9]*$'; }
[ "$(lu "$racine/coquille/outils/lieux.sh")" = 1 ] && ok "the memory a PC took of the host is read on this kernel" || ko "lieux.sh: pic_porte reads no number on this kernel"
sed 's/VmHWM/memory.peak/' "$racine/coquille/outils/lieux.sh" > "$d/sab.sh"
[ "$(lu "$d/sab.sh")" = 1 ] && ko "guard BLIND: peak read where WSL has none" || ok "seen red: peak read where WSL has none"
tues() { ligne=$(grep '^\[ "[$]_tues" = 0 \]' "$1"); _tues=3 sh -c "ko() { echo \"RED \$1\"; }; $ligne"; }
has "$(tues "$racine/tests/vm/profil-navigateur.sh")" "RED 3 program" && ok "a program ended for lack of memory is a red" || ko "profil-navigateur.sh: an oom_kill is not a red"
grep -v '^\[ "[$]_tues" = 0' "$racine/tests/vm/profil-navigateur.sh" > "$d/sab.sh"
has "$(tues "$d/sab.sh")" "RED 3 program" && ko "guard BLIND: program ended for lack of memory unsaid" || ok "seen red: program ended for lack of memory unsaid"
# Rotation EXECUTED in a fake root (the real lieux.sh copied, guard 64): b never green ⇒ b; all green ⇒ the oldest.
tourne() {   # tourne <profil.sh>: the profile chosen with a never green, then with all green
  rm -rf "$d/r"; mkdir -p "$d/r/tests/vm" "$d/r/.git/banc/profils" "$d/r/coquille/outils"
  cp "$racine/coquille/outils/lieux.sh" "$d/r/coquille/outils/"
  printf 'a|||||\nb|||||\nc|||||\n' > "$d/r/tests/vm/profils.txt"
  echo "300 green" > "$d/r/.git/banc/profils/a"; echo "100 green" > "$d/r/.git/banc/profils/c"
  printf '%s ' "$(cd "$d/r" && sh "$1" choisir 2>/dev/null)"
  echo "200 green" > "$d/r/.git/banc/profils/b"
  printf '%s' "$(cd "$d/r" && sh "$1" choisir 2>/dev/null)"
}
v=$(tourne "$racine/tests/banc/assay/profil.sh")
[ "$v" = "b c" ] && ok "rotation: never green first, then the oldest green" || ko "rotation gave « $v », expected « b c »"
sed 's/| sort -n |/| sort |/; s/echo "${t:-0} ${q:--} $n"/echo "$n - $n"/' "$racine/tests/banc/assay/profil.sh" > "$d/sab.sh"
[ "$(tourne "$d/sab.sh")" != "b c" ] && ok "seen red: rotation by name" || ko "guard BLIND: rotation by name"
# 23/12/2026: a profile green on the SAME program, desktop and packaging is never played again; one of them changed =
# all stale again. EXECUTED in a small repository with stand-ins for the two owners of a fingerprint.
rejoue() {   # rejoue <profil.sh>: all green on this key, then the program changed, then the desktop, then no tree given
  rm -rf "$d/k"; mkdir -p "$d/k/tests/vm" "$d/k/tests/banc/assay" "$d/k/coquille/outils"; cp "$racine/coquille/outils/lieux.sh" "$d/k/coquille/outils/"
  printf 'a|||||\nb|||||\n' > "$d/k/tests/vm/profils.txt"; cp "$1" "$d/k/tests/banc/assay/profil.sh"
  echo 'cat "$(dirname "$0")/desk"' > "$d/k/vm_copier_theme.sh"; echo 'echo pack' > "$d/k/tests/banc/assay/emballage.sh"
  : > "$d/k/vm_demarrer.sh"; : > "$d/k/vm_coquille.sh"; echo one > "$d/k/coquille/x"; echo d1 > "$d/k/desk"
  ( cd "$d/k" && k() { git -c safe.directory='*' -c core.excludesFile= "$@"; } && k init -q . && k add -A && ASSAY_TREE=$(k write-tree) && export ASSAY_TREE || exit 1
    q=$(sed -n '/^cle() (/,/^  echo .*)$/p' tests/banc/assay/profil.sh; echo cle); q=$(r=$PWD sh -c "r=$PWD; $q")
    mkdir -p .git/banc/profils; echo "200 green $q" > .git/banc/profils/a; echo "100 green $q" > .git/banc/profils/b
    c() { sh tests/banc/assay/profil.sh choisir 2>/dev/null; }
    printf '%s/' "$(c)"; echo two > coquille/x; k add -A; ASSAY_TREE=$(k write-tree); printf '%s/' "$(c)"
    echo one > coquille/x; echo d2 > desk; k add -A; ASSAY_TREE=$(k write-tree); printf '%s/' "$(c)"
    ASSAY_TREE=; printf '%s' "$(c)" )
}
v=$(rejoue "$racine/tests/banc/assay/profil.sh")
[ "$v" = "/b/b/b" ] && ok "a profile green on this program and desktop is not replayed; either changed, or no tree: played" || ko "replay of a green profile: « $v », expected « /b/b/b »"
sed 's/(k == "" || $2 != k) && !n/!n/' "$racine/tests/banc/assay/profil.sh" > "$d/sab.sh"
[ "$(rejoue "$d/sab.sh")" = "b/b/b/b" ] && ok "seen red: green profile replayed on the same key" || ko "guard BLIND: green profile replayed on the same key"
sed 's/a=$(g coquille && /a=$(/' "$racine/tests/banc/assay/profil.sh" > "$d/sab.sh"
[ "$(rejoue "$d/sab.sh")" = "//b/b" ] && ok "seen red: key ignoring the program" || ko "guard BLIND: key ignoring the program « $(rejoue "$d/sab.sh") »"
# 23/12/2026: the end of the VM comes from the kernel, its own lines PLAYED: ended = nothing killed, no delay; silent for
# 30 s (code 3) = cut off; the wait itself unusable = said, never a kill of a VM that is stopping cleanly.
arret() {   # arret <vm_arreter.sh>: what is done for each answer of the wait
  { echo 'waitpid() { return "$REP"; }; sleep() { echo slept; VU=1; }; kill() { case $1 in -0) [ -z "$VU" ] ;; *) echo killed ;; esac; }; p=1; VU='
    sed -n '/^waitpid -e/,/^esac$/p' "$1"; } > "$d/arret.sh"
  for _r in 0 3 127; do REP=$_r sh "$d/arret.sh" 2>&1 | grep -oE 'slept|killed|ROUGE' | tr '\n' ' '; printf '/'; done
}
v=$(arret "$racine/vm_arreter.sh")
[ "$v" = "/killed /ROUGE /" ] && ok "the end of the VM is told by the kernel; only a silent one is cut off" || ko "vm_arreter.sh: end of the VM « $v », expected « /killed /ROUGE / »"
sed 's/^waitpid -e.*/waitpid -e; while kill -0 "$p"; do sleep 1; done; true; case $? in/' "$racine/vm_arreter.sh" > "$d/sab.sh"
has "$(arret "$d/sab.sh")" slept && ok "seen red: VM end looked at once per second" || ko "guard BLIND: VM end looked at once per second"
sed 's/^  \*) ! kill.*/  *) kill "$p" ;;/' "$racine/vm_arreter.sh" > "$d/sab.sh"
[ "$(arret "$d/sab.sh")" = "/killed /killed /" ] && ok "seen red: clean stop cut short" || ko "guard BLIND: clean stop cut short"
# 23/12/2026: a session slow to come NAMES the silences of its PC's journal, and the verdict stays the first line. PLAYED.
lente() {   # lente <profil.sh>: its own report lines on a PC whose session came after 5 s, with one 6 s hole in its journal
  mkdir -p "$d/l/.local/state/coquille"; echo healthy > "$d/l/.local/state/coquille/sante-rapport"
  printf '[    5.000000] pc before\n[    5.100000] pc last word\n[   11.200000] pc after\n' > "$d/l/journal"
  printf 'HOME=%s; sudo() { cat %s; }; systemd-run() { :; }; eval "$1"\n' "$d/l" "$d/l/journal" > "$d/l/vm_ssh.sh"
  { echo "r=$d/l; n=x; attendu=healthy; session_la='i=50'; part() { :; }"; sed -n '/^if \[ "[$]attendu" = text-login/,/^fi$/p' "$1"; echo 'echo "verdict <$v>"'; } > "$d/l/joue.sh"
  sh "$d/l/joue.sh" 2>&1
}
nomme() { v=$(lente "$1"); has "$v" 'timing: 6.1 s of silence after: [    5.100000] pc last word' && has "$v" 'timing: session waited 5.0 s' && has "$v" 'verdict <healthy>'; }
nomme "$racine/tests/banc/assay/profil.sh" && ok "a slow session names the silences of its PC, the verdict untouched" || ko "profil.sh: slow session unexplained: « $v »"
sed 's/ -lt 40 / -lt 9999 /' "$racine/tests/banc/assay/profil.sh" > "$d/sab.sh"
nomme "$d/sab.sh" && ko "guard BLIND: slow session unexplained" || ok "seen red: slow session unexplained"
instantane() {   # instantane <vm_demarrer.sh>: empty when a profile boot carries -snapshot
  grep -q '^    l=$(grep "^$VM_PROFIL|"' "$1" && grep -q 'extra="-snapshot ' "$1" && grep -q '^  vm_qemu arch-apercu .* \$extra ' "$1" \
    || echo "profile boot without -snapshot"
}
[ -z "$(instantane "$racine/vm_demarrer.sh")" ] && ok "a profile boots the bench disk on a -snapshot only" || ko "vm_demarrer.sh: $(instantane "$racine/vm_demarrer.sh")"
sed 's/extra="-snapshot /extra="/' "$racine/vm_demarrer.sh" > "$d/vm.sh"
[ -n "$(instantane "$d/vm.sh")" ] && ok "seen red: snapshot removed" || ko "guard BLIND: snapshot removed"
file() { grep -v '^[[:space:]]*#' "$1" | grep -q 'assay/queued.*exit 3' && echo "queue refused (every bench UNKNOWN)"
  grep -q '^  f=$(sh "$r/vm_instantane.sh" figer 2>&1) ||' "$1" || echo "running VM stopped bare (the queued routes lose their placements)"; }
[ -z "$(file "$racine/tests/banc/assay/profil.sh")" ] && ok "the profile keeps the queue's placements (running VM frozen) and never refuses on the queue" || ko "profil.sh: $(file "$racine/tests/banc/assay/profil.sh" | tr '\n' ';')"
grep -v 'vm_instantane.sh" figer' "$racine/tests/banc/assay/profil.sh" > "$d/sab.sh"
[ -n "$(file "$d/sab.sh")" ] && ok "seen red: running VM stopped bare" || ko "guard BLIND: running VM stopped bare"
sed 's|^p=$(cat "$VM_PID" 2>/dev/null)$|if [ -s "$etat/assay/queued" ]; then exit 3; fi\n&|' "$racine/tests/banc/assay/profil.sh" > "$d/sab2.sh"
[ -n "$(file "$d/sab2.sh")" ] && ok "seen red: queue refused" || ko "guard BLIND: queue refused"
# assay hands this batch step NO name (14/12: usage, exit 2, bench red): empty = the step chooses by the same rule.
# Played in the fake root with a queue, so it stops at the queue guard naming the profile it chose (never the VM).
# 18/12: its OWN running VM (a live pid in the fake root), never the real one: green only while the bench VM ran.
vide() { tourne "$1" >/dev/null; sed -i "s|^VM_PID=.*|VM_PID=$d/pid|" "$d/r/coquille/outils/lieux.sh"; echo $$ > "$d/pid"; rm -f "$d/r/.git/banc/profils/b"; mkdir -p "$d/r/.git/assay"; echo x > "$d/r/.git/assay/queued"
  (cd "$d/r" && sh "$1" 2>&1); }
case "$(vide "$racine/tests/banc/assay/profil.sh")" in *"profile b UNKNOWN"*) ok "no name from assay ⇒ the profile is chosen, never refused" ;;
  *) ko "profil.sh without a name: $(vide "$racine/tests/banc/assay/profil.sh" | tr '\n' ' ' | cut -c1-200)" ;; esac
sed "s|^  '') n=.*|  '') echo usage; exit 2 ;;|" "$racine/tests/banc/assay/profil.sh" > "$d/sab.sh"
case "$(vide "$d/sab.sh")" in *"profile b UNKNOWN"*) ko "guard BLIND: empty name refused" ;; *) ok "seen red: empty name refused" ;; esac
# The profile places the bench program AFTER its boot and BEFORE judging; vm_coquille.sh keeps a handed-down lock.
pose() { awk '/^[^#]*VM_PROFIL=\$n timeout [0-9]+ sh "\$r\/vm_demarrer.sh"/ { b = NR } /^[^#]*sh "\$r\/vm_coquille.sh"/ && b && !p { p = NR }
  /^[^#]*coquille sante --rapport/ && p { j = 1 } END { if (!j) print "bench program not placed between boot and judgement" }' "$1"
  tient "$2"; }
# tient <script>: its VM lock line, RUN with the lock already held on fd 9 by its caller, keeps it (a reopened
# lock would wait for itself until ATTENTE_MAX_S: abandon, code 3). Behaviour judged, never the line's wording.
tient() { l=$(grep -v '^[[:space:]]*#' "$1" | grep -m1 'flock .*[ "]9\( \|$\)')
  [ -n "$l" ] || { echo "$(basename "$1"): no VM lock line"; return; }
  # The test lock IS the VM lock (VERROU_VM, declared in .assay-locks) moved to a scratch file: lieux.sh keeps it (:=).
  o=$(export VERROU_VM="$d/vm.lock"; : > "$VERROU_VM"
    { flock -n 9 || exit 9; ATTENTE_MAX_S=1 sh -c ". \"$racine/coquille/outils/lieux.sh\"; $l && echo lock-kept-1d7"; } 9>"$VERROU_VM" 2>&1)
  has "$o" lock-kept-1d7 || echo "$(basename "$1") reopens a handed-down lock ($o)"; }
[ -z "$(pose "$racine/tests/banc/assay/profil.sh" "$racine/vm_coquille.sh")" ] && ok "a profile judges the bench program, placed under the lock it holds" \
  || ko "$(pose "$racine/tests/banc/assay/profil.sh" "$racine/vm_coquille.sh" | tr '\n' ';')"
grep -v 'vm_coquille.sh" >' "$racine/tests/banc/assay/profil.sh" > "$d/sab.sh"
[ -n "$(pose "$d/sab.sh" "$racine/vm_coquille.sh")" ] && ok "seen red: package judged" || ko "guard BLIND: package judged"
sed 's/^\[ "$(readlink[^|]*|| //' "$racine/vm_coquille.sh" > "$d/sab2.sh"
[ -n "$(pose "$racine/tests/banc/assay/profil.sh" "$d/sab2.sh")" ] && ok "seen red: lock reopened" || ko "guard BLIND: lock reopened"
# The bench program is TAKEN BACK from the bench VM before the profile stops it, and vm_coquille.sh places the program
# handed to it (16/12/2026: 10 min of routes, the idle build zone given back by forge, profile RED « not placed »).
reprise() { awk '/^[^#]*scp .*arch-apercu:\/usr\/bin\/coquille "\$prog"/ && !f { s = 1 }
  /^fin$/ && !f { f = 1; if (!s) print "bench program not taken back before the VM stops" }
  /^[^#]*COQUILLE_PROGRAMME=\$pose sh "\$r\/vm_coquille.sh"/ { u = 1 } END { if (!u) print "program taken back not handed to vm_coquille.sh" }' "$1"
  appelle "$2" 'bin=[$]COQUILLE_PROGRAMME' || echo "vm_coquille.sh ignores the program handed to it"; }
[ -z "$(reprise "$racine/tests/banc/assay/profil.sh" "$racine/vm_coquille.sh")" ] && ok "a profile places the program the bench VM ran, even with the build zone gone" \
  || ko "$(reprise "$racine/tests/banc/assay/profil.sh" "$racine/vm_coquille.sh" | tr '\n' ';')"
grep -v 'arch-apercu:/usr/bin/coquille' "$racine/tests/banc/assay/profil.sh" > "$d/sab.sh"
[ -n "$(reprise "$d/sab.sh" "$racine/vm_coquille.sh")" ] && ok "seen red: program not taken back" || ko "guard BLIND: program not taken back"
grep -v '|| bin=\$COQUILLE_PROGRAMME' "$racine/vm_coquille.sh" > "$d/sab2.sh"
[ -n "$(reprise "$racine/tests/banc/assay/profil.sh" "$d/sab2.sh")" ] && ok "seen red: handed program ignored" || ko "guard BLIND: handed program ignored"
# A FRESH zone program is the tree's program: handed as is, no throwaway copy of the frozen VM (18/12/2026, pass
# 1797554758: take-back 3,257 ms of a 21,319 ms step), and never an empty COQUILLE_PROGRAMME (bench VM's placement).
zone() { appelle "$1" 'vm_coquille[.]sh" --frais.*frais=1' || echo "zone freshness not asked"
  grep -q '^if \[ -z "\$frais" \] && ! sh "\$r/vm_ssh.sh" true' "$1" || echo "frozen VM cloned although the zone program is fresh"
  tasse "$1" || echo "the programme kept compressed is ignored: a VM is copied to read it back"
  survit "$1" || echo "fresh program gone with the build zone (the profile PC's start has it given back), or not handed"; }
# tasse <profil.sh>: the same lines PLAYED with the zone given back and nothing aside, the programme kept compressed only
# (27/12/2026: a copy of the frozen VM started to read it back, 4,484 ms): handed all the same, its date kept.
tasse() { rm -rf "$d/z" "$d/garde" "$d/fr" "$d/bib"; mkdir -p "$d/z" "$d/fr" "$d/bib"; printf 'exit 0\n' > "$d/fr/vm_coquille.sh"
  printf 'compressed-x\n' | zstd -q > "$d/bib/programme.zst"; touch -d @1000000000 "$d/bib/programme.zst"; printf 'coquille:\n' > "$d/bib/programme.zst.d"
  { echo ". '$racine/coquille/outils/lieux.sh'; ZONE=$d/z; PROGRAMME_GARDE=$d/garde; BIBLIOTHEQUES_MACHINE=$d/bib; r=$d/fr; prog="
    grep -E '^if sh "[$]r/vm_coquille[.]sh" --frais|^pose=' "$1"
    echo '[ -n "$pose" ] && [ -x "$pose" ] && [ -r "$pose.d" ] && [ "$(cat "$pose")" = compressed-x ] && [ "$(stat -c %Y "$pose")" = 1000000000 ]'; } > "$d/tasse.sh"
  sh "$d/tasse.sh" >/dev/null 2>&1; }
# survit <profil.sh>: its OWN lines (freshness asked, program chosen) PLAYED on a fake zone judged fresh, then the zone
# emptied as the memory door does when the profile PC asks for room: the program handed over must still be there.
survit() { rm -rf "$d/z" "$d/garde" "$d/fr"; mkdir -p "$d/z/debug" "$d/fr"; printf 'exit 0\n' > "$d/fr/vm_coquille.sh"
  printf 'x\n' > "$d/z/debug/coquille"; chmod +x "$d/z/debug/coquille"; printf 'coquille:\n' > "$d/z/debug/coquille.d"
  { echo ". '$racine/coquille/outils/lieux.sh'; ZONE=$d/z; PROGRAMME_GARDE=$d/garde; r=$d/fr; prog="
    grep -E '^if sh "[$]r/vm_coquille[.]sh" --frais|^pose=' "$1"
    echo 'rm -rf "$ZONE"/*; [ -n "$pose" ] && [ -x "$pose" ] && [ -r "$pose.d" ]'; } > "$d/survit.sh"
  sh "$d/survit.sh" >/dev/null 2>&1; }
[ -z "$(zone "$racine/tests/banc/assay/profil.sh")" ] && ok "a fresh zone program is set aside and handed, no clone, even with the zone given back meanwhile" || ko "profil.sh: $(zone "$racine/tests/banc/assay/profil.sh" | tr '\n' ';')"
sed 's/programme_de_cote "\$ZONE"/garder_programme "$ZONE"/' "$racine/tests/banc/assay/profil.sh" > "$d/sab5.sh"
has "$(zone "$d/sab5.sh")" "kept compressed is ignored" && ok "seen red: programme kept compressed ignored" || ko "guard BLIND: programme kept compressed ignored"
sed 's/^if \[ -z "\$frais" \] && /if /' "$racine/tests/banc/assay/profil.sh" > "$d/sab5.sh"
[ -n "$(zone "$d/sab5.sh")" ] && ok "seen red: clone although fresh" || ko "guard BLIND: clone although fresh"
grep -v '^pose=' "$racine/tests/banc/assay/profil.sh" > "$d/sab5.sh"
[ -n "$(zone "$d/sab5.sh")" ] && ok "seen red: zone program not handed" || ko "guard BLIND: zone program not handed"
sed 's|pose=\$PROGRAMME_GARDE/coquille|pose=$ZONE/debug/coquille|' "$racine/tests/banc/assay/profil.sh" > "$d/sab5.sh"
[ -n "$(zone "$d/sab5.sh")" ] && ok "seen red: program left in the build zone" || ko "guard BLIND: program left in the build zone"
# A take-back refused is NAMED on the red (16/12, pass 1797379245: three silent conditions, cause lost with the VM).
nomme() { grep -q '^[^#]*ROUGE: profile \$n: the bench program was not placed (take-back: \$reprise)' "$1" || echo "take-back refusal not named on the red"; }
[ -z "$(nomme "$racine/tests/banc/assay/profil.sh")" ] && ok "a refused take-back is named on the red" || ko "$(nomme "$racine/tests/banc/assay/profil.sh")"
sed 's/ (take-back: \$reprise)//' "$racine/tests/banc/assay/profil.sh" > "$d/sab3.sh"
[ -n "$(nomme "$d/sab3.sh")" ] && ok "seen red: take-back refusal mute" || ko "guard BLIND: take-back refusal mute"
# A FROZEN bench VM is read through a throwaway copy of its state, thrown away after (16/12, pass 1797385076).
fige() { grep -q '^[^#]*vm_instantane.sh" cloner 9' "$1" && grep -q 'scp -F "\$conf" arch-apercu' "$1" \
  && grep -q '^[^#]*vm_instantane.sh" jeter "\$copie"' "$1" || echo "frozen bench VM: program taken back from a VM that does not run"; }
[ -z "$(fige "$racine/tests/banc/assay/profil.sh")" ] && ok "a frozen bench VM gives its program through a throwaway copy" || ko "$(fige "$racine/tests/banc/assay/profil.sh")"
grep -v 'vm_instantane.sh" cloner 9' "$racine/tests/banc/assay/profil.sh" > "$d/sab4.sh"
[ -n "$(fige "$d/sab4.sh")" ] && ok "seen red: frozen bench VM read as running" || ko "guard BLIND: frozen bench VM read as running"
# The PC STARTS with the bench program (23/12/2026: 2.7 to 6 s per profile to send it and restart the shell). profil.sh's
# own lines PLAYED, from the start to « placed », on stand-ins: « <given at the start> <sent after> <still there while the
# PC runs> <dropped at its stop> » when the PC runs the program given, then when it runs another one.
donne() {   # donne <profil.sh>
  rm -rf "$d/n"; mkdir -p "$d/n/garde"; echo 'ls "$VM_PROGRAMME/coquille" >/dev/null 2>&1 && echo given >> "$(dirname "$0")/dit"' > "$d/n/vm_demarrer.sh"
  echo 'case $1 in *findmnt*) echo "$PC" ;; esac' > "$d/n/vm_ssh.sh"; echo 'echo sent >> "$(dirname "$0")/dit"' > "$d/n/vm_coquille.sh"; : > "$d/n/vm_arreter.sh"
  { echo "r=$d/n; n=x; reprise=; PROGRAMME_GARDE=$d/n/garde; pose=$d/n/garde/coquille; part() { :; }"
    sed -n '/^servi=; fin() /p; /^servi=1; /,/^part placed$/p' "$1" | sed "s|/dev/shm/banc-profil |$d/n/pris |"
    echo '[ -e "$pose" ] && echo kept >> "$r/dit"; fin; [ -e "$pose" ] || echo dropped >> "$r/dit"'; } > "$d/n/joue.sh"
  for _pc in same other; do
    : > "$d/n/dit"; mkdir -p "$d/n/garde"; echo x > "$d/n/garde/coquille"
    if [ $_pc = same ]; then _pc="9p $(stat -c '%s %Y' "$d/n/garde/coquille")"; else _pc="btrfs 12 34"; fi
    PC=$_pc sh "$d/n/joue.sh" >/dev/null 2>&1; tr '\n' ' ' < "$d/n/dit"; printf /
  done; }
juste='given kept dropped /given sent kept dropped /'
v=$(donne "$racine/tests/banc/assay/profil.sh")
[ "$v" = "$juste" ] && ok "a profile PC starts with the bench program, sent after only when it runs another" || ko "program given: « $v », expected « $juste »"
sab_donne() { sed "$2" "$racine/tests/banc/assay/profil.sh" > "$d/sab.sh"; [ "$(donne "$d/sab.sh")" != "$juste" ] && ok "seen red: $1" || ko "guard BLIND: $1"; }
sab_donne "program sent after the start" 's/^servi=1; .*/servi=1/'
sab_donne "program dropped under a running PC" 's|^part placed$|rm -rf "$PROGRAMME_GARDE"\n&|'
sab_donne "another program believed" 's/ || \[ "$vu" != "9p .*; then$/; then/'
tag() {   # tag <vm_demarrer.sh> <vm_theme.sh>: the folder reaches QEMU, and its tag is mounted before the login screen
  appelle "$1" 'VM_PROGRAMME:[+]-virtfs local,path=[$]VM_PROGRAMME,mount_tag=programme,.*readonly=on' || echo "folder not given to QEMU"
  appelle "$2" 'mount -t 9p .*ro,.* programme /run/coquille-dev' && appelle "$2" 'systemctl enable banc-programme[.]service' || echo "folder not mounted by the VM"
  appelle "$2" "'Before=greetd[.]service " || echo "mounted after the login screen"; }
v=$(tag "$racine/vm_demarrer.sh" "$racine/vm_theme.sh"); [ -z "$v" ] && ok "the folder given is mounted before the login screen" || ko "program given: $(echo "$v" | tr '\n' ';')"
grep -v 'mount_tag=programme' "$racine/vm_demarrer.sh" > "$d/sab.sh"; sed "s/'Before=greetd.service /'Before=/" "$racine/vm_theme.sh" > "$d/sab2.sh"
[ -n "$(tag "$d/sab.sh" "$racine/vm_theme.sh")" ] && ok "seen red: folder not given to QEMU" || ko "guard BLIND: folder not given to QEMU"
[ -n "$(tag "$racine/vm_demarrer.sh" "$d/sab2.sh")" ] && ok "seen red: mounted after the login screen" || ko "guard BLIND: mounted after the login screen"
# The gesture's text reaches the PC with the session awaited BEFORE commun.sh reads Hyprland's instance (23/12/2026: read
# empty on a PC whose SSH answers first, the whole gesture spoke to nobody). profil.sh's own lines PLAYED on a stand-in.
ordre() {   # ordre <profil.sh>: « awaited read », in the order the PC meets them
  mkdir -p "$d/o/tests/vm"; cp "$racine/tests/vm/commun.sh" "$d/o/tests/vm/"; : > "$d/o/tests/vm/profil-x.sh"
  echo 'printf "%s\n" "$1" > "$(dirname "$0")/recu"' > "$d/o/vm_ssh.sh"; : > "$d/o/recu"
  { echo "r=$d/o; geste=@x; mo=; coeurs=; n=x"; sed -n "/^session_la=/p; /^fait=''/,/^esac$/p" "$1"; } > "$d/o/joue.sh"
  sh "$d/o/joue.sh" >/dev/null 2>&1
  awk '/^i=0; until \[ -e \/tmp\/coquille-session-reached \]/ { printf "awaited " } /^export HYPRLAND_INSTANCE_SIGNATURE=/ { printf "read " }' "$d/o/recu"; }
v=$(ordre "$racine/tests/banc/assay/profil.sh")
[ "$v" = "awaited read " ] && ok "a gesture waits for the session before it reads Hyprland's instance" || ko "gesture sent: « $v », expected « awaited read »"
sed 's/echo "\$session_la"; cat/cat/' "$racine/tests/banc/assay/profil.sh" > "$d/sab.sh"
[ "$(ordre "$d/sab.sh")" = "read " ] && ok "seen red: gesture sent before the session" || ko "guard BLIND: gesture sent before the session"
# The step ends in its limit (120 s) and always stops its VM: boot bounded, trap on the signals assay sends.
borne() { grep -q '^VM_PROFIL=\$n timeout [0-9][0-9]* sh "\$r/vm_demarrer.sh"' "$1" || echo "profile boot unbounded"
  grep -q "^trap 'fin; exit 1' HUP INT TERM\$" "$1" || echo "no stop when the step is cut"
  # 18/12: the profile VM (-snapshot) ends at once, the BENCH VM never (its disk is written).
  awk '/--jetable/ && !s { print "the bench VM ended without a clean stop" } /^part start$/ { s = 1 }' "$1"
  grep -q 'vm_arreter.sh" --jetable' "$1" || echo "the profile VM waits for a clean poweroff of a disk it never wrote"; }
[ -z "$(borne "$racine/tests/banc/assay/profil.sh")" ] && ok "a profile is judged within the step's limit and always stops its VM" \
  || ko "profil.sh: $(borne "$racine/tests/banc/assay/profil.sh" | tr '\n' ';')"
sed 's/timeout 60 sh/sh/' "$racine/tests/banc/assay/profil.sh" > "$d/sab.sh"
[ -n "$(borne "$d/sab.sh")" ] && ok "seen red: unbounded boot" || ko "guard BLIND: unbounded boot"
sed 's/vm_arreter.sh" --jetable/vm_arreter.sh"/' "$racine/tests/banc/assay/profil.sh" > "$d/sab.sh"
case "$(borne "$d/sab.sh")" in *"never wrote"*) ok "seen red: the profile VM waits for a clean poweroff" ;; *) ko "guard BLIND: profile VM clean poweroff" ;; esac
grep -v '^trap ' "$racine/tests/banc/assay/profil.sh" > "$d/sab.sh"
[ -n "$(borne "$d/sab.sh")" ] && ok "seen red: no stop on a cut" || ko "guard BLIND: no stop on a cut"
rm -rf "$d"
[ "$rouge" = 0 ] && memo_garder matrice-materielle "$km" vert
exit $rouge
