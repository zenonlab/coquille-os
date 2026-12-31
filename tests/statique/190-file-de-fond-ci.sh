# THE BACKGROUND QUEUE ON GITHUB (21/12/2026): outils/image-banc.sh builds the bench VM's disk from nothing,
# tests/ci/file-de-fond.sh plays the steps inside an Arch container, .github/workflows/file-de-fond.yml starts it.
# Rules held here: the disk script never overwrites a disk (the hand-made one carries the operator's environment),
# reads the frozen archive date in vm_theme.sh (one source, never a date of its own); the CI script refuses outside
# GitHub (it removes the checkout's public key); the workflow never runs on a push (tens of minutes each) and calls
# each step the CI script knows, and only those.
# The remote template (tests/ci/distant.sh) never sends a tree that is not HEAD's: UNKNOWN (3), named.
# couvre: outils/image-banc.sh outils/paquets-atelier.txt coquille/outils/compiler.sh tests/banc/assay/demarrer.sh tests/ci/borne.sh tests/ci/file-de-fond.sh tests/ci/distant.sh .github/workflows/file-de-fond.yml vm_theme.sh coquille/outils/lieux.sh assay.conf
# sabotage: the archive date written in image-banc.sh
# sabotage: a concurrency group with cancel-in-progress in the workflow
# sabotage: a call given up that leaves its run going ; a finished run cancelled ; the bench never calling a stale one off
# sabotage: a plain run value holding ": " (invalid YAML)
# sabotage: a command that never ends, run by borne (it must end with its process tree, code 124)
# sabotage: the runner without qemu-hw-display-virtio-gpu (QEMU crashes without a word, run 50953783411)
# sabotage: the runner without GNU time (compiler.sh refuses to build, run 51025730725)
# sabotage: a native machine lacking a workshop package (refused, the command said)
# sabotage: the container left with docker's 64 MB of /dev/shm (the frozen VM does not fit)
# sabotage: the disk's packages installed with the host's pacman.conf (its NoExtract rules, run 51029701874)
# sabotage: the container started with no machine id (systemd-firstboot waited on a console, run 50949391546)
. "$(dirname "$0")/commun.sh"
s=$racine/outils/image-banc.sh; c=$racine/tests/ci/file-de-fond.sh; w=$racine/.github/workflows/file-de-fond.yml
t=$(mktemp -d); : > "$t/disque.qcow2"
sortie=$(sh "$s" "$t/disque.qcow2" 2>&1); code=$?
[ "$code" = 2 ] && has "$sortie" 'never overwritten' && ok "bench disk: an existing disk is refused" \
  || ko "bench disk: an existing disk was not refused (code $code: $sortie)"
date_ecrite() { grep -v '^ *#' "$1" | grep -cE '[0-9]{4}/[0-9]{2}/[0-9]{2}'; }
[ "$(date_ecrite "$s")" = 0 ] && grep -q "^archive=.*ARCHIVE=.*vm_theme[.]sh" "$s" \
  && ok "bench disk: archive date read in vm_theme.sh" || ko "bench disk: archive date not read in vm_theme.sh (one source)"
sed 's|^archive=.*|archive=2026/11/29|' "$s" > "$t/sabote.sh"
[ "$(date_ecrite "$t/sabote.sh")" != 0 ] && ok "bench disk guard seen red on a written date" || ko "bench disk guard BLIND to a written date"
sortie=$(env -u GITHUB_ACTIONS sh "$c" outils 2>&1); code=$?
[ "$code" = 2 ] && has "$sortie" 'CI only' && ok "CI queue: refused outside GitHub" || ko "CI queue: ran outside GitHub (code $code)"
grep -qE '^ *(push|pull_request|schedule):' "$w" && ko "CI queue: the workflow starts on push, pull request or schedule" \
  || ok "CI queue: started by hand only (workflow_dispatch)"
etapes=$(sed -n 's/^\([a-z]*\))$/\1/p' "$c" | sort | tr '\n' ' ')
appelees=$(sed -n 's|.*tests/ci/file-de-fond[.]sh \([a-z]*\)$|\1|p' "$w" | sort | tr '\n' ' ')
[ -n "$etapes" ] && [ "$etapes" = "$appelees" ] && ok "CI queue: the workflow calls every step ($etapes)" \
  || ko "CI queue: steps « $etapes » against workflow « $appelees »"
sortie=$(ASSAY_TREE=0000000000000000000000000000000000000000 sh "$racine/tests/ci/distant.sh" 'true' 2>&1); code=$?
[ "$code" = 3 ] && has "$sortie" "is not HEAD's" && ok "remote template: a tree other than HEAD's is UNKNOWN, never sent" \
  || ko "remote template: a foreign tree was not refused as UNKNOWN (code $code: $sortie)"
# Anchor of spec/Remote.tla: the run checks out the commit its caller published and prints it, the caller refuses
# any other, and no concurrency group lets one dispatch end another caller's run.
remote_run_plays_its_own_commit() {  # $1 workflow, $2 remote template
  ! grep -q 'cancel-in-progress' "$1" && grep -qE 'ref: [$][{][{] *inputs[.]sha *[}][}]' "$1" \
    && grep -q 'assay-remote-commit: ' "$1" && grep -q 'assay-remote-commit: [$]sha' "$2"
}
d=$racine/tests/ci/distant.sh
remote_run_plays_its_own_commit "$w" "$d" && ok "remote: the run plays its caller's commit, never cancelled by another" \
  || ko "remote: the run may play another commit or be cancelled by another dispatch (spec/Remote.tla)"
sed 's/^permissions:/concurrency:\n  group: q\n  cancel-in-progress: true\npermissions:/' "$w" > "$t/annule.yml"
remote_run_plays_its_own_commit "$t/annule.yml" "$d" && ko "remote guard BLIND to cancel-in-progress" \
  || ok "remote guard seen red on cancel-in-progress"
# 28/12/2026: a queue made stale by a newer commit played its 17 minutes to the end while the new one waited. EXECUTED: what
# the call does when it is ended, against a GitHub of paper: its own run cancelled, found by its id when not yet known,
# nothing once the run is over.
annulation() {  # $1 distant.sh: what is wrong
  sed -n '/^annuler() {/,/^}/p' "$1" > "$t/annuler.sh"
  joue() { sh -c 'api=A; id=uuid-1; parti=$2; run=$3; trouver() { echo 77; }; journal=$4; appel() { echo "$*" >> "$journal"; }; : > "$4"; . "$1"; annuler; cat "$4"' "$t/annuler.sh" "$t/annuler.sh" "$1" "$2" "$t/appels" 2>&1; }
  has "$(joue 1 42)" 'POST A/actions/runs/42/cancel' && has "$(joue 1 '')" 'POST A/actions/runs/77/cancel' || echo "a call given up leaves its run going"
  ! has "$(joue '' 42)" POST && avant "$1" 'etat_run[)]" = completed' '^parti= ' || echo "a finished run is cancelled"
  appelle "$1" '^trap .*annuler;.* EXIT' && appelle "$1" '^trap .exit 143. TERM' || echo "a call ended from outside cancels nothing"
}
jeune() { grep -qE '^remote-superseded [0-9]+$' "$1" || echo "assay.conf: a stale queue is never called off"; }
v=$(annulation "$d"; jeune "$racine/assay.conf"); [ -z "$v" ] && ok "remote: a call given up cancels its own run, and no other" || ko "remote: $v"
b=
sed 's/; annuler;/;/' "$d" > "$t/s"; [ -n "$(annulation "$t/s")" ] || b="$b [call given up]"
sed '/^parti= /d' "$d" > "$t/s"; [ -n "$(annulation "$t/s")" ] || b="$b [finished run]"
sed '/^remote-superseded/d' "$racine/assay.conf" > "$t/s"; [ -n "$(jeune "$t/s")" ] || b="$b [stale never called off]"
# 31/12/2026: GitHub without machines held 105 routes for 94 minutes. EXECUTED against the same GitHub of paper: a run still
# queued past `remote-start` is given back and said by assay's word; one that has its machine is left alone, and the time
# comes from assay.conf alone.
repli() {  # $1 distant.sh, $2 assay.conf: what is wrong
  sed -n '/^annuler() {/,/^}/p; /^sans() {/,/^}/p; /^trop_attendu() /p; /^sans_machine() /p' "$1" > "$t/repli.sh"
  joue_sans() { ASSAY_REMOTE_START_MS=$1 sh -c 'api=A; run=42; parti=1; journal=$2; appel() { echo "$*" >> "$journal"; }; : > "$2"; . "$1"; sans_machine "$3" "$4" && sans why; echo left' "$t/repli.sh" "$t/repli.sh" "$t/appels" "$2" "$3" 2>&1; echo "code $?"; cat "$t/appels"; }
  s=$(joue_sans 300000 queued 300)
  has "$s" 'assay-remote: none why' && has "$s" 'code 3' && has "$s" 'runs/42/cancel' || echo "a run without a machine is not said to assay"
  has "$(joue_sans 300000 queued 299)" left && has "$(joue_sans 300000 in_progress 9000)" left || echo "a run that has its machine, or is young, is given up"
  has "$(joue_sans '' queued 9000)" left || echo "the script holds a duration of its own"
  appelle "$1" '^ *sans_machine .*&& sans ' && appelle "$1" 'dispatch.*|| sans ' || echo "the wait never ends"
  grep -qE '^remote-start [0-9]+$' "$2" || echo "assay.conf: no remote-start, a queue without a machine waits for nothing"
}
reglages=$racine/assay.conf
v=$(repli "$d" "$reglages"); [ -z "$v" ] && ok "remote: GitHub without a machine is said to assay, after the time of assay.conf" || ko "remote: $v"
sed 's/^ *sans_machine .*&& sans .*//' "$d" > "$t/s"; [ -n "$(repli "$t/s" "$reglages")" ] || b="$b [endless queue]"
sed 's/^  echo "assay-remote: none.*/  exit 3/' "$d" > "$t/s"; [ -n "$(repli "$t/s" "$reglages")" ] || b="$b [never said]"
sed 's/ASSAY_REMOTE_START_MS:-}/ASSAY_REMOTE_START_MS:=300000}/' "$d" > "$t/s"; [ -n "$(repli "$t/s" "$reglages")" ] || b="$b [duration in the script]"
sed '/^remote-start/d' "$reglages" > "$t/s"; [ -n "$(repli "$d" "$t/s")" ] || b="$b [setting removed]"
[ -z "$b" ] && ok "cancellation guard seen red on its sabotages" || ko "cancellation guard BLIND:$b"
# Paid on 2026-12-22: `run: echo "assay-remote-commit: $(...)"` is a PLAIN scalar holding ": ", invalid YAML (GitHub:
# « error in your yaml syntax on line 36 »); every dispatch was refused « no workflow_dispatch trigger » for a day.
# A plain value (not quoted, not a block) never holds ": " before its comment; lines inside a block are skipped.
yaml_nu() {  # $1 workflow: prints « line N » for each plain value YAML refuses
  awk '{ match($0, /^ */); ind = RLENGTH }
    bloc >= 0 && (ind > bloc || $0 ~ /^ *$/) { next } { bloc = -1 }
    /^ *#/ { next }
    match($0, /^ *(- +)?[A-Za-z_-]+: /) { v = substr($0, RLENGTH + 1)
      if (v ~ /^[|>]/) { bloc = ind; next }
      c = index(v, " #"); if (c) v = substr(v, 1, c - 1)
      if (v !~ /^["[{]/ && substr(v, 1, 1) != q && index(v, ": ")) print "line " NR }
  ' q="'" bloc=-1 "$1"
}
for f in "$racine"/.github/workflows/*.yml; do
  n=$(yaml_nu "$f"); [ -z "$n" ] && ok "workflow ${f##*/}: no plain value YAML refuses" \
    || ko "workflow ${f##*/}: plain value holding ': ' (quote it or make it a block): $n"
done
printf '      - name: x\n        run: echo "a: b"\n' > "$t/nu.yml"
[ -n "$(yaml_nu "$t/nu.yml")" ] && ok "yaml guard seen red on a plain run holding ': '" || ko "yaml guard BLIND to a plain run holding ': '"
# borne (tests/ci/borne.sh): a command that never ends leaves its evidence and code 124; an ending one keeps its code.
# EXECUTED here; the outils step (silent 29 min in run 50943210358) calls it on pacman and poser-forge.sh.
. "$racine/tests/ci/borne.sh"
sortie=$(borne 1 tail -f /dev/null 2>&1); code=$?
[ "$code" = 124 ] && has "$sortie" 'process tree' && ok "borne: a hung command ends with its process tree" \
  || ko "borne: a hung command ended without its evidence (code $code)"
borne 5 false > /dev/null 2>&1; code=$?
[ "$code" = 1 ] && ok "borne: an ending command keeps its code" || ko "borne: an ending command lost its code ($code)"
appelle "$racine/tests/ci/file-de-fond.sh" 'borne [0-9]+ pacman .*zenonlab-outils' \
  && appelle "$racine/tests/ci/file-de-fond.sh" 'borne [0-9]+ sh .*poser-forge' \
  && ok "CI queue: the tools install is bounded with its evidence" || ko "CI queue: the tools install runs unbounded (borne)"
# 22/12/2026 (run 50949391546): no machine id = first boot, systemd-firstboot waits on a console and holds every job.
id_avant() { appelle "$1" 'systemd-machine-id-setup .*exec /usr/lib/systemd/systemd'; }
grep -v 'systemd-machine-id-setup' "$w" > "$t/sans-id.yml"
id_avant "$w" && ! id_avant "$t/sans-id.yml" && ok "CI queue: the container gets its machine id before systemd starts" \
  || ko "CI queue: systemd starts with no machine id (systemd-firstboot holds the boot), or this check is blind"
# 22/12/2026 (run 51029701874): the container image's NoExtract rules left the VM without /etc/pacman.conf. The disk's
# configuration is EXECUTED here: it names its archive for both repositories and inherits nothing from the host.
conf_propre() {  # $1 image-banc.sh
  _c=$(grep '^conf_base() ' "$1"); [ -n "$_c" ] || return 1
  _c=$(eval "$_c"; conf_base 'Server = https://essai')
  [ "$(printf '%s\n' "$_c" | grep -cx 'Server = https://essai')" = 2 ] && has "$_c" 'SigLevel = Required' \
    && ! has "$_c" NoExtract && ! has "$_c" Include && ! grep -v '^ *#' "$1" | grep -qE '(^|[ "])/etc/pacman[.]conf'
}
sed 's|^conf_base "$serveur" >|sed s/a/a/ /etc/pacman.conf >|' "$s" > "$t/conf-hote.sh"
conf_propre "$s" && ! conf_propre "$t/conf-hote.sh" \
  && ok "bench disk: its packages are installed with its own pacman configuration" \
  || ko "bench disk: its packages follow the host's pacman.conf (NoExtract drops files), or this check is blind"
avant "$s" '^pacstrap ' 'pacman --root .* -Qkq' && ok "bench disk: every file its packages own is checked at once" \
  || ko "bench disk: files missing from the disk are not looked for after pacstrap"
# 22/12/2026 (run 50953783411): virtio-vga and virtio-gpu-pci need the module of a third package none of them names.
a=$racine/outils/paquets-atelier.txt
gpu_pose() { grep -qx 'qemu-hw-display-virtio-gpu' "$1"; }
grep -vx 'qemu-hw-display-virtio-gpu' "$a" > "$t/sans-gpu.txt"
gpu_pose "$a" && ! gpu_pose "$t/sans-gpu.txt" && appelle "$c" 'pacman -Syu .*outils/paquets-atelier[.]txt' \
  && ok "CI queue: the runner installs the module both display devices load" \
  || ko "CI queue: qemu-hw-display-virtio-gpu not installed (QEMU crashes without a word), or this check is blind"
# 22/12/2026 (run 51025730725): compiler.sh refused, « GNU time missing (pacman -S time) ». Every package its refusals
# name is DERIVED from it and must be in the workshop's list: a new refusal never waits for a run to be seen.
manque_paquets() {  # $1 compiler.sh, $2 workshop list: prints each package refused for and not listed
  grep -v '^ *#' "$1" | sed -n 's/.*REFUSED: .*(pacman -S \([a-z0-9-]*\)).*/\1/p' | while read -r p; do
    grep -qx "$p" "$2" || echo "$p"; done
}
k=$racine/coquille/outils/compiler.sh
grep -vx time "$a" > "$t/sans-time.txt"
[ -z "$(manque_paquets "$k" "$a")" ] && [ "$(manque_paquets "$k" "$t/sans-time.txt")" = time ] \
  && ok "CI queue: the workshop list holds every package compiler.sh refuses to build without" \
  || ko "CI queue: compiler.sh would refuse for « $(manque_paquets "$k" "$a") », or this check is blind"
# The native machine's refusal, EXECUTED: a fake pacman says which packages are missing.
refus_natif() {  # $1 what `pacman -T` prints, $2 ATELIER
  { echo "ATELIER=$2; pacman() { [ -z '$1' ] || echo '$1'; }"; grep '^\[ "$ATELIER" = natif \]' "$racine/tests/banc/assay/demarrer.sh"; echo 'echo started'; } > "$t/natif.sh"
  (cd "$racine" && sh "$t/natif.sh" 2>&1)
}
has "$(refus_natif jq natif)" 'sudo pacman -S --needed jq' && ! has "$(refus_natif jq natif)" started \
  && [ "$(refus_natif '' natif)" = started ] && [ "$(refus_natif jq wsl)" = started ] \
  && ok "workshop: a native machine lacking a package is refused with its command" \
  || ko "workshop: a native machine lacking a package is not told (demarrer.sh)"
shm_large() { grep -v '^ *#' "$1" | grep -qE 'docker run .*--shm-size=[2-9]g'; }
sed 's/ --shm-size=6g//' "$w" > "$t/petit.yml"
shm_large "$w" && ! shm_large "$t/petit.yml" && ok "CI queue: /dev/shm holds the frozen VM" \
  || ko "CI queue: /dev/shm left at docker's 64 MB (the frozen VM's state is ~900 MB), or this check is blind"
rm -rf "$t"
exit $rouge
