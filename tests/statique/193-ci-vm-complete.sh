# THE BENCH VM BUILT FROM NOTHING HOLDS ALL THE PC'S HOLDS (22/12/2026, GitHub run 51083087983: programme placed in a VM
# where nobody was logged in, « service: failed »). The PC's VM received its automatic login, its simulated hardware and
# its dictation model by hand, over weeks: tests/ci/file-de-fond.sh poses plays each of them, in the order they need.
# And its root is btrfs, like the PC's: on ext4, coquille/instantanes.sh places no snapshot at all.
# couvre: tests/ci/file-de-fond.sh outils/image-banc.sh outils/paquets-atelier.txt vm_session.sh tests/vm_materiel.sh tests/vm_bureau.sh tests/vm_dictee.sh
# sabotage: each placing step removed in turn (login, hardware, desktop awaited, dictation model)
# sabotage: the desktop awaited after the programme step
# sabotage: a placing step left only in the `disque` step (played once, for the kept disk: it hides nothing here)
# sabotage: the disk formatted in ext4
# sabotage: a script cut in the VM whose failure is not named
. "$(dirname "$0")/commun.sh"
c=$racine/tests/ci/file-de-fond.sh; s=$racine/outils/image-banc.sh
t=$(mktemp -d)
# Login before the desktop's packages (vm_theme.sh ends by restarting that login), hardware and desktop before the
# programme (it restarts the coquille, which needs its session), the model last (the coquille itself installs it).
ordre() {
  avant "$1" 'dans_vm vm_session[.]sh' 'assay/bureau[.]sh' && avant "$1" 'assay/bureau[.]sh' 'dans_vm tests/vm_materiel[.]sh' \
    && avant "$1" 'dans_vm tests/vm_materiel[.]sh' 'assay/programme[.]sh' \
    && avant "$1" 'assay/emballage[.]sh' 'dans_vm tests/vm_bureau[.]sh' \
    && avant "$1" 'dans_vm tests/vm_bureau[.]sh' 'assay/programme[.]sh' \
    && avant "$1" 'assay/programme[.]sh' 'dans_vm tests/vm_dictee[.]sh'
}
# The `poses` step ALONE is judged: `disque` plays the same scripts, on the runs that fill the kept disk only.
awk '$0 == "poses)" { d = 1; next } d && /^[a-z*]+[)]/ { exit } d' "$c" > "$t/poses.sh"; p=$t/poses.sh
ordre "$p" && ok "CI VM: login, desktop, hardware, programme and dictation model placed in their order" \
  || ko "CI VM: a placing step is missing or out of order (tests/ci/file-de-fond.sh poses)"
aveugle=
for e in vm_session vm_materiel vm_bureau vm_dictee; do
  grep -v "^ *dans_vm .*$e[.]sh" "$p" > "$t/sans.sh"; ordre "$t/sans.sh" && aveugle="$aveugle $e"
done
awk '/^ *dans_vm .*vm_bureau[.]sh/ { garde = $0; next } { print } /assay\/programme[.]sh/ { print garde }' "$p" > "$t/tard.sh"
ordre "$t/tard.sh" && aveugle="$aveugle desktop-awaited-too-late"
[ -z "$aveugle" ] && ok "CI VM guard seen red on each step removed or late" || ko "CI VM guard BLIND to:$aveugle"
en_btrfs() { appelle "$1" 'mkfs[.]btrfs .*p1' && ! appelle "$1" 'mkfs[.]ext4' && appelle "$1" 'mount -o compress=zstd' && appelle "$1" 'pacstrap .* btrfs-progs'; }
sed 's/mkfs[.]btrfs/mkfs.ext4/' "$s" > "$t/ext4.sh"
en_btrfs "$s" && ! en_btrfs "$t/ext4.sh" && grep -qx btrfs-progs "$racine/outils/paquets-atelier.txt" \
  && ok "bench disk: btrfs root, like the PC's (snapshots exist)" || ko "bench disk: root not btrfs (no snapshot for routes 41, 42, 44, 63, 93), or this check is blind"
# dans_vm EXECUTED with a vm_run.sh that is cut: the script, the code and the ceiling are said, the code is kept.
cat > "$t/vm_run.sh" <<'E'
echo "ceiling=${2-none}"; exit 124
E
nomme() { { grep '^dans_vm() ' "$1"; echo 'dans_vm tests/essai.sh 7; echo went-on'; } > "$t/joue.sh"
  _s=$(cd "$t" && sh joue.sh 2>&1); _c=$?
  [ "$_c" = 124 ] && has "$_s" 'ceiling=7' && has "$_s" 'ROUGE: tests/essai.sh failed' && has "$_s" 'cut at 7 s' && ! has "$_s" went-on; }
sed '/^dans_vm() /s/echo "ROUGE[^"]*"; //' "$c" > "$t/muet.sh"
nomme "$c" && ! nomme "$t/muet.sh" && ok "CI VM: a script that fails in the VM stops the step under its name" \
  || ko "CI VM: a script that fails in the VM is not named, or this check is blind"
rm -rf "$t"
exit $rouge
