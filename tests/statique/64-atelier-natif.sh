# IDENTICAL WORKSHOP FROM WINDOWS AND FROM THE OS (operator, 01/12/2026: « everything must work the same »; « I
# start an agent on the real OS and it improves it live »). Rules:
#  1. Every build rule lives in coquille/outils/compiler.sh; under Windows forge runs it (forge.conf
#     `runner`: the PC's lock, floors, budget, make-room, cut, since 06/12/2026) and compiler.ps1 only calls
#     forge: it NEVER calls cargo, mold or chantier.sh, and never watches nor cuts by itself (two doors diverge).
#  2. The bench builds through ITS single function `compiler_coquille` (relay under WSL, forge on the OS, the SAME
#     forge.conf): no powershell.exe called elsewhere in the bench.
#  4. forge.conf is the same file on every machine: `{linux}` says « a Linux command », the machine file says how
#     (06/12/2026); a wsl written in it would break the native OS.
#  5. The native OS gets its build door at installation: installer.sh runs outils/poser-forge.sh (forge, machine file
#     with `linux none`, cargo wrapper, assay: stack check and every stack hook run its gates; admit, the memory door
#     of every heavy job that is not a build, proven by `admit status`), refused where lieux.sh says the door is Windows' forge.exe; paquets.txt
#     carries mold (compiler.sh refuses without it); the build zone is mounted at startup for the user (fstab line
#     from chantier.sh, measured 06/12 in the VM: the user could not create /run/chantier-coquille, code 9).
#  3. No Windows path (/mnt/c, /mnt/r, wslpath) in the workshop scripts outside lieux.sh and the relays.
# couvre: forge.conf paquets.txt outils/poser-forge.sh outils/forge-machine-linux.conf outils/forge-evict-idle.service outils/forge-evict-idle.timer outils/forge-evict-idle.shutdown.service outils/installer.sh coquille/outils tests/banc.sh tests/banc tests/banc/assay tests/vm vm_copier_theme.sh vm_theme.sh vm_emballage.sh vm_coquille.sh vm_run.sh vm_ssh.sh vm_capture.sh vm_demarrer.sh outils/zenonlab-outils
# sabotage: a cargo in compiler.ps1 ; a watchdog in compiler.ps1 ; a runner that skips compiler.sh ; wsl written in forge.conf ; the OS bench without forge ; poser-forge without its WSL refusal ; the evict-idle unit or its enable removed ; installer without poser-forge ; poser-forge without assay ; poser-forge without admit or its proof ; machine keys never added ; mold removed ; installer without the zone's fstab line ; a powershell.exe outside compiler_coquille ; a /mnt/r written in paquet.sh ; an unconditional VM stop put back in compiler.sh or the rust step ; vm-idle-stop removed from make-room ; the VM door told no « started » or no « short », its stop-queue act ignored, its lock not held ; VM stopped without compaction
. "$(dirname "$0")/commun.sh"
# 🛑 Kept result (memo_* of commun.sh, guard 108): every verdict below is a PURE function of the files in the key
# (sabotages played on copies of them, fake systemctl and flock): same bytes = same verdict, never replayed (07/12/2026:
# 0.9 s warm, up to 3.0 s under load, the long pole of the static run). If you make this check read a new file, you
# MUST add it to the key: a file read and not keyed = a green kept after that file broke.
# 🛑 The VM routes (tests/vm/*.sh) are NOT in the key: only `chemins` reads them, one awk of a few ms run EVERY time,
# outside the memo (15/12/2026: the routes in the key made each route edit replay the 19 sabotages, 5.2 s of
# computing, the static step's longest pole). If you make the memoized part read a route, key it again.
chemins() {   # chemins <racine>: Windows paths or tools hard-coded where lieux.sh must say them
  r=$1; set -- ; for f in "$r"/tests/banc/*.sh "$r"/tests/vm/*.sh "$r"/coquille/outils/paquet.sh "$r"/coquille/outils/compiler.sh "$r"/coquille/outils/chantier.sh "$r"/vm_copier_theme.sh "$r"/vm_theme.sh "$r"/vm_emballage.sh "$r"/vm_coquille.sh "$r"/vm_run.sh "$r"/vm_ssh.sh "$r"/vm_capture.sh "$r"/vm_demarrer.sh; do
    [ -f "$f" ] && set -- "$@" "$f"
  done
  # ONE awk over every file, never a loop file x grep (2026-12-06: ~80 processes per call). Comments skipped.
  awk -v r="$r/" '!/^[[:space:]]*#/ && /\/mnt\/[a-z]([\/"[:space:]]|$)|wslpath|powershell\.exe/ && !(FILENAME in vu) {
    vu[FILENAME] = 1; f = FILENAME; if (index(f, r) == 1) f = substr(f, length(r) + 1); print f ": Windows path or tool hard-coded (lieux.sh)" }' "$@"
}
w=$(chemins "$racine")
[ -z "$w" ] && ok "workshop: no Windows path or tool hard-coded in the bench, routes and VM scripts" || ko "workshop: $(echo "$w" | tr '\n' ';')"
km=$(memo_cle "$racine/forge.conf" "$racine/paquets.txt" "$racine/outils/poser-forge.sh" "$racine/outils/installer.sh" "$racine/outils/zenonlab-outils/PKGBUILD" \
  "$racine/outils/forge-machine-linux.conf" "$racine"/outils/forge-evict-idle.* "$racine/coquille/outils/compiler.ps1" "$racine/coquille/outils/compiler.sh" \
  "$racine/coquille/outils/paquet.sh" "$racine/coquille/outils/chantier.sh" "$racine/tests/banc.sh" "$racine"/tests/banc/*.sh \
  "$racine"/tests/banc/assay/*.sh "$racine"/vm_copier_theme.sh "$racine"/vm_theme.sh "$racine"/vm_emballage.sh \
  "$racine"/vm_coquille.sh "$racine"/vm_run.sh "$racine"/vm_ssh.sh "$racine"/vm_capture.sh "$racine"/vm_demarrer.sh \
  "$(command -v assay)")   # the VM door's decision is assay's (C33): a new assay judges again
if o=$(memo_lire atelier "$km"); then echo "$o" | sed 's/$/ [kept: same inputs]/'; exit $rouge; fi
mesurer() {
defauts() {   # defauts <racine>
  r=$1; sans_comm() { grep -v '^[[:space:]]*#' "$@" 2>/dev/null; }; nl='
'
  # 🛑 Each file read ONCE into a variable; fixed text by `has`, an exact line (grep -x) by `has` between newlines
  # (19/12/2026: 26 pipelines per call x 20 sabotage calls, 5.5 s of computing cold, the step's heaviest check).
  ps1=$(sans_comm "$r/coquille/outils/compiler.ps1"); fc=$(sans_comm "$r/forge.conf"); pf=$(sans_comm "$r/outils/poser-forge.sh")
  pk=$(sans_comm "$r/outils/zenonlab-outils/PKGBUILD"); ins=$(sans_comm "$r/outils/installer.sh"); ml="$nl$(sans_comm "$r/outils/forge-machine-linux.conf")$nl"
  ev="$nl$(sans_comm "$r/outils/forge-evict-idle.service")$nl"; sd="$nl$(sans_comm "$r/outils/forge-evict-idle.shutdown.service")$nl"; pq="$nl$(sans_comm "$r/paquets.txt")$nl"
  echo "$fc" | grep -qE '^runner \{linux\} sh outils/compiler\.sh$' || echo "forge.conf: runner does not call outils/compiler.sh"
  echo "$fc" | grep -qw 'wsl' && echo "forge.conf writes wsl: how a machine runs Linux belongs to forge's machine file (linux)"
  has "$(sans_comm "$r/tests/banc/assay/commun.sh")" 'forge --conf "$PWD/forge.conf"' || echo "the bench does not build through forge on the OS (compiler_coquille)"
  has "$pf" '[ "$PORTE_FORGE" = linux ] ||' || echo "poser-forge.sh does not refuse where the door is Windows' forge.exe"
  echo "$ins" | grep -q 'arch-chroot .*outils/poser-forge\.sh' || echo "installer.sh does not give the OS its build door (poser-forge.sh)"
  # 20/12/2026: the tools are SHIPPED by the signed package zenonlab-outils (pacstrap, then pacman updates them);
  # poser-forge.sh sets the machine up around them and builds nothing (built once at install, never updated before).
  echo "$ins" | grep -q 'pacstrap .* coquille zenonlab-outils' || echo "installer.sh does not install the tools package (zenonlab-outils): the OS has no build door, nothing updates it"
  has "$pf" 'cargo install' && echo "poser-forge.sh builds the tools: the package ships them, pacman updates them"
  has "$pk" '_cargo "$OUTILS_ASSAY" -p assay' || echo "zenonlab-outils does not place assay: stack check and the stack hooks are red on the OS"
  has "$pk" '_cargo "$OUTILS_ADMIT" -p admit-cli --bin admit' && has "$pf" '"$b/admit" status' || echo "zenonlab-outils does not place admit (or poser-forge.sh never proves it answers): the bench VM and local AI start uncounted on the OS"
  has "$pf" '!($1 in have)' || echo "poser-forge.sh does not add the keys forge learned to an existing machine file: forge refuses every build there"
  # 23/12/2026: a key that left forge (floor-ram-mb: the memory reserve is admit's alone) is taken out by forge itself,
  # AFTER the shipped values are added: before, each new key would be written off and never get its value.
  _ajout=$(echo "$pf" | grep -n '!(\$1 in have)' | head -1 | cut -d: -f1); _ote=$(echo "$pf" | grep -n '/forge" --fill-machine "\$m"' | head -1 | cut -d: -f1)
  [ -n "$_ote" ] && [ "${_ajout:-0}" -lt "$_ote" ] || echo "poser-forge.sh does not run forge --fill-machine after the shipped values: a retired key refuses every build, or a new one stays off"
  echo "$ml" | grep -q '^floor-ram-mb' && echo "the OS machine file writes a memory reserve beside admit's floor-mb"
  has "$pf" "enable --now forge-evict-idle.timer" && has "$ev" "${nl}ExecStart=/usr/bin/forge --evict-idle$nl" || echo "the OS never runs forge --evict-idle (poser-forge.sh, forge-evict-idle.service): idle build folders keep the RAM when no build runs"
  # 20/12/2026: a shutdown empties /dev/shm with no eviction; the folders are parked first (forge F6e).
  has "$pf" "enable --now forge-evict-idle.timer forge-evict-idle.shutdown.service" && has "$sd" "${nl}ExecStop=/usr/bin/forge --evict-idle all$nl" || echo "the OS never parks its build folders before it stops (forge-evict-idle.shutdown.service): a shutdown loses them"
  # 22/12/2026 (run 50949391546): inside pacman's scriptlet, a start job queued behind an unfinished boot never ends.
  has "$pf" "systemctl --no-block enable --now forge-evict-idle" || echo "poser-forge.sh waits for its units to start: inside pacman, a boot that never finishes hangs the install"
  has "$ml" "${nl}linux none$nl" || echo "the OS machine file does not run Linux commands directly (linux none)"
  # 07/12/2026: a build waits behind the human's work but before the background (admit rank 1), and the target is
  # never counted beside the job (Linux charges tmpfs writes to the job itself).
  has "$ml" "${nl}priority 1$nl" || echo "the OS machine file does not rank builds at the memory door (priority 1)"
  has "$ml" "${nl}ram-target no$nl" || echo "the OS machine file counts the build target beside the job (ram-target no)"
  has "$pq" "${nl}mold$nl" || echo "paquets.txt lacks mold: compiler.sh refuses on the OS"
  echo "$ins" | grep -q 'chantier\.sh" fstab .*>> "\$m/etc/fstab"' || echo "installer.sh does not mount the build zone for the user (chantier.sh fstab)"
  has "$ps1" '& $forge --conf $conf' || echo "compiler.ps1 does not build through forge (forge.conf)"
  echo "$ps1" | grep -qE 'Start-Job|pkill|Get-CimInstance' && echo "compiler.ps1 watches or cuts by itself: forge does it (floors, make-room, cut)"
  echo "$ps1" | grep -qE -e '-- *env [^|]*cargo|chantier\.sh|command -v mold' && echo "compiler.ps1 copies a build rule (cargo, mold, chantier.sh): it lives in compiler.sh"
  has "$(sans_comm "$r/coquille/outils/compiler.sh")" 'cargo $commande' || echo "compiler.sh does not run cargo"
  n=$(sans_comm "$r/tests/banc.sh" "$r"/tests/banc/assay/*.sh | grep -c '"$_ps"')
  [ "$n" -eq 1 ] || echo "the bench calls powershell.exe $n times (expected: 1, in compiler_coquille of tests/banc/assay/commun.sh)"
}
d=$(defauts "$racine")
[ -z "$d" ] && ok "workshop: one single build door, identical under Windows and on the OS" || ko "workshop: $(echo "$d" | tr '\n' ';')"
t=$(mktemp -d); mkdir -p "$t/coquille/outils" "$t/tests/banc" "$t/tests/vm"; cp "$racine/forge.conf" "$t/"
cp "$racine/coquille/outils/compiler.ps1" "$racine/coquille/outils/compiler.sh" "$racine/coquille/outils/paquet.sh" "$t/coquille/outils/"; mkdir -p "$t/tests/banc/assay"; cp "$racine"/tests/banc/assay/*.sh "$t/tests/banc/assay/"
cp "$racine/tests/banc.sh" "$t/tests/"
echo '& wsl -d archlinux -u root -- env X=1 cargo build' >> "$t/coquille/outils/compiler.ps1"; a=$(defauts "$t" | grep -c 'copies a build rule')
cp "$racine/coquille/outils/compiler.ps1" "$t/coquille/outils/"; echo '"$_ps" -File x.ps1' >> "$t/tests/banc/assay/rust.sh"; b=$(defauts "$t" | grep -c 'powershell.exe 2 times')
cp "$racine/tests/banc.sh" "$t/tests/"; echo 'R=/mnt/r' >> "$t/coquille/outils/paquet.sh"; c=$(chemins "$t" | grep -c 'paquet.sh')
cp "$racine/coquille/outils/paquet.sh" "$t/coquille/outils/"; cp "$racine"/tests/banc/assay/*.sh "$t/tests/banc/assay/"
echo '$g = Start-Job { 1 }' >> "$t/coquille/outils/compiler.ps1"; e=$(defauts "$t" | grep -c 'watches or cuts')
cp "$racine/coquille/outils/compiler.ps1" "$t/coquille/outils/"; sed -i 's|^runner .*|runner {linux} cargo|' "$t/forge.conf"; f=$(defauts "$t" | grep -c 'runner does not call')
mkdir -p "$t/outils/zenonlab-outils"; cp "$racine/outils/poser-forge.sh" "$racine/outils/installer.sh" "$racine/outils/forge-machine-linux.conf" "$racine"/outils/forge-evict-idle.* "$t/outils/"; cp "$racine/paquets.txt" "$t/"
pkb="$racine/outils/zenonlab-outils/PKGBUILD"; cp "$pkb" "$t/outils/zenonlab-outils/"
cp "$racine/forge.conf" "$t/"; sed -i 's|{linux}|wsl -d archlinux -u root --|g' "$t/forge.conf"; g=$(defauts "$t" | grep -c 'writes wsl')
cp "$racine/forge.conf" "$t/"; sed -i 's|forge --conf "$PWD/forge.conf" $1|sh "$PWD/coquille/outils/compiler.sh" "$1"|' "$t/tests/banc/assay/commun.sh"; h=$(defauts "$t" | grep -c 'without\|through forge on the OS')
cp "$racine/tests/banc/assay/commun.sh" "$t/tests/banc/assay/"; sed -i '/PORTE_FORGE" = linux/d' "$t/outils/poser-forge.sh"; i=$(defauts "$t" | grep -c 'does not refuse where')
cp "$racine/outils/poser-forge.sh" "$t/outils/"; sed -i '/outils\/poser-forge\.sh$/d' "$t/outils/installer.sh"; j=$(defauts "$t" | grep -c 'installer.sh does not give')
cp "$racine/outils/installer.sh" "$t/outils/"; sed -i '/^mold$/d' "$t/paquets.txt"; k=$(defauts "$t" | grep -c 'lacks mold')
cp "$racine/paquets.txt" "$t/"; sed -i '/chantier\.sh" fstab/d' "$t/outils/installer.sh"; l=$(defauts "$t" | grep -c 'mount the build zone')
cp "$racine/outils/installer.sh" "$t/outils/"; sed -i 's|-p assay|-p x|' "$t/outils/zenonlab-outils/PKGBUILD"; m=$(defauts "$t" | grep -c 'does not place assay')
cp "$pkb" "$t/outils/zenonlab-outils/"; sed -i '/in have)/d' "$t/outils/poser-forge.sh"; n=$(defauts "$t" | grep -c 'keys forge learned')
cp "$racine/outils/poser-forge.sh" "$t/outils/"; sed -i 's|-p admit-cli|-p x|' "$t/outils/zenonlab-outils/PKGBUILD"; o=$(defauts "$t" | grep -c 'does not place admit')
cp "$pkb" "$t/outils/zenonlab-outils/"; sed -i '/admit" status/d' "$t/outils/poser-forge.sh"; p=$(defauts "$t" | grep -c 'does not place admit')
cp "$racine/outils/poser-forge.sh" "$t/outils/"; sed -i 's|^priority 1$|priority 0|' "$t/outils/forge-machine-linux.conf"; q=$(defauts "$t" | grep -c 'rank builds at the memory door')
cp "$racine/outils/forge-machine-linux.conf" "$t/outils/"; sed -i '/^ram-target no$/d' "$t/outils/forge-machine-linux.conf"; s=$(defauts "$t" | grep -c 'target beside the job')
cp "$racine/outils/forge-machine-linux.conf" "$t/outils/"; sed -i "s/--evict-idle/--status/" "$t/outils/forge-evict-idle.service"; x=$(defauts "$t" | grep -c "never runs forge --evict-idle")
cp "$racine/outils/forge-evict-idle.service" "$t/outils/"; sed -i "s/enable --now forge-evict-idle/enable --now x/" "$t/outils/poser-forge.sh"; y=$(defauts "$t" | grep -c "never runs forge --evict-idle")
cp "$racine/outils/poser-forge.sh" "$t/outils/"; sed -i "s/^ExecStop=.*/ExecStop=\/usr\/bin\/forge --status/" "$t/outils/forge-evict-idle.shutdown.service"; z=$(defauts "$t" | grep -c "never parks its build folders")
cp "$racine"/outils/forge-evict-idle.* "$t/outils/"; sed -i 's/ coquille zenonlab-outils / coquille /' "$t/outils/installer.sh"; u=$(defauts "$t" | grep -c 'does not install the tools package')
cp "$racine/outils/installer.sh" "$t/outils/"; echo 'cargo install --path x' >> "$t/outils/poser-forge.sh"; w=$(defauts "$t" | grep -c 'builds the tools')
cp "$racine/outils/poser-forge.sh" "$t/outils/"; sed -i 's/ --no-block / /' "$t/outils/poser-forge.sh"; nb=$(defauts "$t" | grep -c 'waits for its units to start')
cp "$racine/outils/poser-forge.sh" "$t/outils/"; sed -i '/--fill-machine "\$m"/d' "$t/outils/poser-forge.sh"; fm=$(defauts "$t" | grep -c 'does not run forge --fill-machine')
cp "$racine/outils/poser-forge.sh" "$t/outils/"; echo 'floor-ram-mb 256' >> "$t/outils/forge-machine-linux.conf"; fr=$(defauts "$t" | grep -c 'memory reserve beside')
rm -rf "$t"
[ "$fm" -ge 1 ] && [ "$fr" -ge 1 ] && [ "$a" -ge 1 ] && [ "$b" -ge 1 ] && [ "$c" -ge 1 ] && [ "$e" -ge 1 ] && [ "$f" -ge 1 ] && [ "$g" -ge 1 ] && [ "$h" -ge 1 ] && [ "$i" -ge 1 ] && [ "$j" -ge 1 ] && [ "$k" -ge 1 ] && [ "$l" -ge 1 ] && [ "$m" -ge 1 ] && [ "$n" -ge 1 ] && [ "$o" -ge 1 ] && [ "$p" -ge 1 ] && [ "$q" -ge 1 ] && [ "$s" -ge 1 ] && [ "$x" -ge 1 ] && [ "$y" -ge 1 ] && [ "$z" -ge 1 ] && [ "$u" -ge 1 ] && [ "$w" -ge 1 ] && [ "$nb" -ge 1 ] && ok "workshop guard seen red on its twenty-three sabotages" || ko "workshop guard BLIND (sabotages seen: cargo $a, powershell $b, /mnt/r $c, watchdog $e, runner $f, wsl $g, OS bench $h, poser-forge $i, installer $j, mold $k, zone $l, assay $m, machine keys $n, admit $o, admit proof $p, priority $q, ram-target $s, evict-idle unit $x, evict-idle enable $y, park $z, tools package $u, tools built $w, no-block $nb)"
# Bench VM at rest stopped before a build ONLY when the memory door says the build does not fit (07/12/2026): every
# build passes forge's door, which counts the running VM; forge's make-room (forge.conf: « bench short », after the
# WSL cache) is the ONE place that stops it, never if a player holds it (lock, banc-fond, banc-vm). compiler.sh and
# the bench rust step NEVER stop it unconditionally (05/12 that was the only defence, before the door; since then it
# only cost the next --vm bench the VM's restart, 18 s of the replay round). paquet.sh still stops it (package build).
# Since 06/12/2026 the « one turn of grace after the VM is given » and « code 7 only from a cut » rules are forge's
# (contract F12 and F6, tests making_room_grants_one_turn_of_grace_then_cuts and door::*, Desktop/forge): the
# former watchdog-block and cut-line checks of compiler.ps1 judged code that no longer exists.
vm_rendue() {   # vm_rendue <compiler.sh> <rust.sh> <vm-idle-stop.sh> <forge.conf>
  ! grep -v '^[[:space:]]*#' "$1" | grep -q 'vm-idle-stop' \
    && grep -v '^[[:space:]]*#' "$4" | grep -qE '^make-room .*; *\{linux\} sh \.\./tests/banc/vm-idle-stop\.sh bench short$' \
    && ! grep -v '^[[:space:]]*#' "$2" | grep -q 'vm-idle-stop' \
    && [ -z "$(decisions "$3")" ]
}
# The door's DECISIONS, played on a copy with a fake systemctl, flock and vm_arreter.sh (2026-12-05: the background
# queue kept its VM while a compilation was cut three times; it yields when memory is short, nothing else does).
# decisions <vm-idle-stop.sh> : one line per wrong decision, empty = all right.
decisions() {
  _d=$(mktemp -d); mkdir -p "$_d/tests/banc" "$_d/bin" "$_d/.git/assay"; cp "$1" "$_d/tests/banc/vm-idle-stop.sh"
  mkdir -p "$_d/coquille/outils"; cp "$racine/coquille/outils/lieux.sh" "$_d/coquille/outils/"   # the bench facts (VERROU_VM…), the REAL source
  printf 'echo stopped >> "%s/log"\n' "$_d" > "$_d/vm_arreter.sh"
  # 🛑 Every script the door runs EXISTS in the fake root (19/12/2026: `sh vm_instantane.sh` absent = bash searches
  # the whole PATH, Windows folders included, 109 ms per case, 70 cases: 3.2 s, the step's heaviest check).
  : > "$_d/vm_instantane.sh"; : > "$_d/coquille/outils/rendre-cache.sh"
  printf '#!/bin/sh\n[ "$1" = stop ] && { echo "stop $2" >> "%s/log"; exit 0; }\n[ "$1" = show ] && { echo inv-42; exit 0; }\ncase " $ACTIFS " in *" $3 "*) exit 0 ;; esac; exit 3\n' "$_d" > "$_d/bin/systemctl"
  printf '#!/bin/sh\n[ -z "$PRIS" ]\n' > "$_d/bin/flock"; chmod +x "$_d/bin/systemctl" "$_d/bin/flock"
  # `away` among the units = the queue only waits for GitHub (assay's state `background-away`).
  # cas : <units active> <lock taken: 1 or empty> <this bench's demarrer ran: 1 = marker holds its InvocationID, empty
  # = a previous bench's> <arguments> <expected log, | between lines>
  while IFS=';' read -r actifs pris dem args attendu; do
    : > "$_d/log"; if [ -n "$dem" ]; then echo inv-42; else echo inv-41; fi > "$_d/marque"
    case " $actifs " in *" away "*) : > "$_d/.git/assay/background-away" ;; *) rm -f "$_d/.git/assay/background-away" ;; esac
    BANC_VM_DEMARRE=$_d/marque ACTIFS=$actifs PRIS=$pris PATH="$_d/bin:$PATH" sh "$_d/tests/banc/vm-idle-stop.sh" $args > /dev/null 2>&1
    vu=$(tr '\n' '|' < "$_d/log"); vu=${vu%|}
    [ "$vu" = "$attendu" ] || echo "[$actifs] lock=${pris:-free} demarrer=${dem:-no} args=[$args]: expected « $attendu », got « $vu »"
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
EOF
  rm -rf "$_d"
}
d=$(decisions "$racine/tests/banc/vm-idle-stop.sh")
[ -z "$d" ] && ok "VM door: 16 decisions right (queue yields only when short, never while it only waits for GitHub, never a held VM, a previous bench's idle VM gives way before demarrer)" || ko "VM door: $(echo "$d" | tr '\n' ';')"
# The decision is assay's (C33, proven there on all 64 cases); here the WIRING is sabotaged: a fact not handed over,
# an act not done, the lock not held.
s=$(mktemp); sed 's/ && mots="\$mots started"/ \&\& :/' "$racine/tests/banc/vm-idle-stop.sh" > "$s"
[ -n "$(decisions "$s")" ] && ok "VM door seen red when « this bench started its VM » is not told" || ko "VM door guard BLIND (started fact lost)"
sed 's/mots="\${bench:+bench} \${short:+short} up"/mots="${bench:+bench} up"/' "$racine/tests/banc/vm-idle-stop.sh" > "$s"
[ -n "$(decisions "$s")" ] && ok "VM door seen red when « memory short » is not told" || ko "VM door guard BLIND (short fact lost)"
sed 's/\*" stop-queue "\*)/*" never "*)/' "$racine/tests/banc/vm-idle-stop.sh" > "$s"
[ -n "$(decisions "$s")" ] && ok "VM door seen red when the queue is never stopped" || ko "VM door guard BLIND (stop-queue act ignored)"
sed 's/ && \[ ! -e "[^]]*background-away" \]//' "$racine/tests/banc/vm-idle-stop.sh" > "$s"
[ -n "$(decisions "$s")" ] && ok "VM door seen red when a queue waiting for GitHub is stopped" || ko "VM door guard BLIND (remote queue stopped)"
sed 's/flock -n 9 || exit 0/:/' "$racine/tests/banc/vm-idle-stop.sh" > "$s"
[ -n "$(decisions "$s")" ] && ok "VM door seen red when a held VM is stopped" || ko "VM door guard BLIND (lock not held)"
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
vm_rendue "$p" "$q" "$v" "$f" && ok "build: idle bench VM kept when the door says it fits, stopped by make-room only" || ko "forge.conf's make-room no longer stops the idle VM, or compiler.sh / the rust step stop it unconditionally (VM restart paid at every replay)"
t2=$(mktemp); sed 's| ; {linux} sh ../tests/banc/vm-idle-stop.sh bench short||' "$f" > "$t2"; vm_rendue "$p" "$q" "$v" "$t2" && ko "make-room guard BLIND" || ok "make-room guard seen red without the VM step"; rm -f "$t2"
s=$(mktemp); { cat "$q"; echo 'sh tests/banc/vm-idle-stop.sh bench'; } > "$s"
s2=$(mktemp); { cat "$p"; echo '[ -f ../tests/banc/vm-idle-stop.sh ] && sh ../tests/banc/vm-idle-stop.sh'; } > "$s2"
vm_rendue "$p" "$s" "$v" "$f" || vm_rendue "$s2" "$q" "$v" "$f" && ko "unconditional VM stop guard BLIND" || ok "unconditional VM stop guard seen red (rust step and compiler.sh)"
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
o=$(mesurer); echo "$o"; case "$o" in *ROUGE*) rouge=1 ;; *) memo_garder atelier "$km" "$o" ;; esac
exit $rouge
