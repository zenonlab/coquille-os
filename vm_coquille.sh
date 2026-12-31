#!/bin/sh
# FAST deployment of the coquille in the preview VM (bench, retouch): the ONLY program compiled in the workshop's tmpfs
# zone (dev profile, incremental: ~2.5 s of compilation measured on 29/11) replaces /usr/bin/coquille,
# then the coquille is restarted. The PACKAGE (service, .desktop shortcuts, PKGBUILD icons) is only rebuilt if
# its packaging changes (tests/banc.sh). To run in WSL's Arch: sh vm_coquille.sh
# 🛑 VM ONLY: never on the real machine (development program, not optimised). RAM is ALWAYS measured
#    on the `release` package.
# 🛑 The session must have IMPORTED its Wayland environment first (23/12/2026: a PC just booted answers SSH before
#    Hyprland is up; the shell was restarted into « no Wayland compositor » 5 times, its start limit reached, 2.5 s lost
#    per profile). Asked to systemd, 10 s at most, then the restart says the real fault. Guard 87.
# 🛑 DECLARED time (`undecidable`): the restarted coquille does not announce when its bus is ready; `Pieces()` is
#    asked again every 0.1 s, 10 s at most, then code 3.
# 🛑 MANDATORY: the VM lock (the one of tests/vm/lancer.sh). Without it, the coquille was restarted IN THE MIDDLE of a
#    background queue route (29/11: 16, 02, 15, 19, 18 red at once, no defect in the code). We wait for the
#    end of the running route (60 s at most, the routes' ceiling).
set -eu
. "$(dirname "$0")/coquille/outils/lieux.sh"   # VERROU_VM and the other bench facts
# 🛑 A caller that ALREADY holds the lock (tests/banc/assay/profil.sh places the bench program in the profile PC)
#    hands it down on fd 9: the same open file, flock returns at once. Reopening it would wait for ITSELF forever.
[ "$(readlink /proc/$$/fd/9 2>/dev/null)" = "$VERROU_VM" ] || exec 9>"$VERROU_VM"; flock -w "$ATTENTE_MAX_S" 9 || abandon_verrou VM
ici=$(cd "$(dirname "$0")" && pwd)
. "$ici/coquille/outils/lieux.sh"   # ZONE
# `COQUILLE_PROGRAMME`: a program handed by tests/banc/assay/profil.sh (the bench program taken back from the bench VM,
# with its own input list), never the zone's: the zone may be gone after 10 idle minutes.
bin=$ZONE/debug/coquille
# The zone was given back since the build: the copy set aside by that build (garder_programme), judged by the same list.
if [ ! -x "$bin" ] && [ -r "$PROGRAMME_GARDE/coquille.d" ]; then bin=$PROGRAMME_GARDE/coquille; fi
# Neither: the one kept beside the zone's hot copy (garder_programme_chaud, compressed), judged by the same list.
if [ ! -x "$bin" ] && [ -r "${BIBLIOTHEQUES_MACHINE:-/nowhere}/programme.zst.d" ]; then bin=$BIBLIOTHEQUES_MACHINE/programme.zst; fi
[ -z "${COQUILLE_PROGRAMME:-}" ] || bin=$COQUILLE_PROGRAMME
[ -x "$bin" ] || { echo "ERROR: $bin missing (compiler.ps1 'build --bin coquille')"; exit 2; }
# 🛑 STALE = refused (01/12: `build --tests` does NOT rebuild the program; a program from 10:12 was placed silently
#    at 10:34, captures and AT-SPI lists wrong). An INPUT of the programme newer than it ⇒ named refusal.
# 🛑 Inputs = CARGO's OWN list (dep-info `coquille.d`, written at each build: every .rs, .slint, .txt, Cargo.toml the
#    binary was made of) and cargo's own rule (an input newer than the output). NEVER the dates of whole folders again
#    (08/12/2026: test-only dictation/proof.rs, absent from the binary, called it stale; the bench then compiled next to
#    its VM and waited at the memory door until cut at 120 s). Missing list = stale (never guessed fresh). Guard 78.
# 🛑 An input that is GONE is stale too (25/12/2026: the copy on D: outlives the compile folder, which leaves with WSL;
#    `-nt` says « not newer » of a missing file). Files cargo generated INSIDE the zone leave with it: not judged.
dep=$bin.d
[ -r "$dep" ] || { echo "ERROR: $dep missing (cargo's input list): compiler.ps1 'build --bin coquille' first"; exit 2; }
perime=$(awk 'NR == 1 { sub(/^[^:]*: */, ""); n = split($0, f, " "); for (i = 1; i <= n; i++) print f[i]; exit }' "$dep" \
  | while IFS= read -r f; do case $f in "$ZONE"/*) ;; *) if [ ! -e "$f" ]; then echo "$f"; break; fi ;; esac; if [ "$f" -nt "$bin" ]; then echo "$f"; break; fi; done)
# 🛑 `if`, NEVER `[ … ] && { … }` as the loop's last command: under `set -e` a fresh program left the loop on status 1
#    and the script died SILENT, code 1 (08/12/2026: bench RED at programme, empty output). Guard 78 RUNS these lines.
[ -z "$perime" ] || { echo "ERROR: stale program ($perime is newer or gone): compiler.ps1 'build --bin coquille' first"; exit 2; }
# Compiled from THIS tree too, not only after its own inputs (a defect placed on purpose, another folder). A program
# handed by profil.sh was judged where it was taken.
[ -n "${COQUILLE_PROGRAMME:-}" ] || entrees_de "$ici" "$dep" || { echo "ERROR: stale program (compiled from another state of the sources): compiler.ps1 'build --bin coquille' first"; exit 2; }
# `--frais`: freshness only (0 fresh, 2 missing or stale), asked by the rust step's rules (tests/banc/assay/regles-rust.txt, `fresh-check`)
# so a programme gone with its build zone (forge gives the zone back after 10 idle min) is rebuilt BEFORE the VM.
if [ "${1:-}" = --frais ]; then exit 0; fi
# 🛑 The VM can be off (the memory door stopped it for a job that needed the room): without this start (no effect if it runs), scp
#    waited ENDLESSLY for a VM that was off (30/11). Same door as tests/vm/lancer.sh.
sh "$ici/vm_demarrer.sh" || { echo "ERROR: preview VM not started (vm_demarrer.sh)"; exit 3; }
# 🛑 A refused copy is NAMED (sshpass exits silent: 5 password refused, 6 host key; 20/12/2026: a profile red « not placed »
#    with an empty output, the cause unseen).
# 🛑 Sent COMPRESSED (23/12/2026: 198 MB of development program, 0.7 to 5.5 s by scp, 0.3 s this way; a hardware profile
#    over its 20 s budget): zstd is in every Arch (pacman needs it). A cut or refused copy fails in the VM's own zstd.
comprime() { case $bin in *.zst) cat "$bin" ;; *) zstd -q -1 -T0 -c "$bin" ;; esac; }
_c=$(comprime | sh "$ici/vm_ssh.sh" 'zstd -dqf -o /tmp/coquille.neuve' 2>&1) || { echo "ROUGE: program not copied to the VM (ssh code $?: 5 = password refused, as while /run/nologin stands; said: ${_c:-no output})"; exit 3; }
# 🛑 FINGERPRINT of the placed program (size + date in the VM) kept in .git/banc/programme-vm: tests/vm/lancer.sh
#    compares it before EACH series of routes. Paid on 02/12: a gesture outside the bench (vm_theme.sh played by hand for a
#    measurement) reinstalled the PACKAGE over the placed program; the background queue played 19, 21, 36 on another program
#    (3 reds, unverifiable cause). Guard tests/statique/87-programme-vm.sh.
# 🛑 PROGRAM IN MEMORY, NEVER ON THE VM'S DISK (03/12/2026): the VM's disk is a file on D: (SSD);
#    `install` to /usr/bin rewrote 170 MB at EACH retouch. Placed in a DEDICATED tmpfs (/run/coquille-dev, 512 MB
#    at most: the old and the new program fit together, /run alone at 392 MB is not enough, measured) then mounted
#    OVER /usr/bin/coquille (bind). VM restarted = mount gone, package back: the programme-vm fingerprint no longer
#    matches, lancer.sh removes the marks and the bench places again (state READ in the target). pacman installs the
#    package: the VM hook coquille-dev-retirer.hook (vm_theme.sh) unmounts first. Guard 91-vm-sans-ssd.sh.
# 🛑 Placement failure = the system's error message KEPT (04/12: 2>/dev/null threw it away, mute red « not placed »).
#    `umount -l` MANDATORY: the running coquille holds the mount, plain umount = « target is busy » (measured 04/12);
#    lazy (umount(8)): the old process keeps its file until the restart that follows.
_e=$(sh "$ici/vm_ssh.sh" 'echo arch | sudo -S sh -c "mkdir -p /run/coquille-dev && { findmnt -rn /run/coquille-dev >/dev/null || mount -t tmpfs -o size=512M,mode=755 coquille-dev /run/coquille-dev; } && { ! findmnt -rn /usr/bin/coquille >/dev/null || umount -l /usr/bin/coquille; } && mv /tmp/coquille.neuve /run/coquille-dev/coquille && chmod 755 /run/coquille-dev/coquille && mount --bind /run/coquille-dev/coquille /usr/bin/coquille" 2>/tmp/pose.err || { echo "ERROR: program not placed in memory (/run/coquille-dev, mount on /usr/bin/coquille): $(grep -v "password for" /tmp/pose.err | tail -2 | tr "
" " ")"; exit 3; }
export XDG_RUNTIME_DIR=/run/user/1000
i=0; until systemctl --user show-environment 2>/dev/null | grep -q "^WAYLAND_DISPLAY=" || [ $i -ge 100 ]; do i=$((i + 1)); sleep 0.1; done
systemctl --user reset-failed coquille.service 2>/dev/null; systemctl --user restart coquille.service
i=0; until busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Pieces >/dev/null 2>&1; do
  i=$((i + 1)); [ $i -gt 100 ] && { echo "ERROR: restarted coquille silent (active terminal: $(cat /sys/class/tty/tty0/active), expected tty1; service: $(systemctl --user is-active coquille.service); last line: $(journalctl --user -u coquille.service -n1 -o cat --no-pager))"; exit 3; }; sleep 0.1; done
stat -c "%s %Y" /usr/bin/coquille') || { echo "$_e"; exit 3; }
# 🛑 The fingerprint is the BENCH VM's program: a profile's placement (COQUILLE_PROGRAMME, a -snapshot PC) NEVER
#    rewrites it (16/12/2026, pass 1797413466: the profile wrote its own date, the frozen bench state then disagreed,
#    bench UNKNOWN « the VM's program differs »). Guard 162 rule 9.
# A fresh clone has no .git/banc yet (the CI runner): its first writer makes it.
mkdir -p "$(etat_git "$ici")/banc"
[ -n "${COQUILLE_PROGRAMME:-}" ] || echo "$_e" | tail -1 > "$(etat_git "$ici")/banc/programme-vm"
# 🛑 Placed in the bench VM ⇒ its FROZEN state no longer matches it: dropped here (16/12/2026: copies cloned from a
#    state frozen before the placement played the OLD program, bench UNKNOWN « the VM's program differs »). Guard 162.
#    Not for a profile (COQUILLE_PROGRAMME: a -snapshot PC, the bench VM's frozen state stays true).
[ -n "${COQUILLE_PROGRAMME:-}" ] || sh "$ici/vm_instantane.sh" oublier
