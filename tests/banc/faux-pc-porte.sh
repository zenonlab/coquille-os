#!/bin/sh
# THE FAKE PC CHAIN THROUGH THE ADMIN DOOR, assay's step `faux-pc` (on request), asked by the single launch (operator, 19/12/2026: « fais passer par la
# porte, fais tout, 0 perte de temps »; class 6 of 18/12: the chain lived outside the launch and two lines of the list,
# SMART MEMORY DOOR and MEMORY DOOR ON THE REAL ARCH, stayed UNKNOWN at every launch).
#   assay run --steps faux-pc      plays it on HEAD (or on the launch's TOUT_VERIFIER_COMMIT): the door jobs' output
# Last line: « assay: essai-chaine green|red|unknown <ms> ». Exit: 0 = all green; 3 = NOT played, said by name on a line
# starting « fake PC: » (no Windows, no admin door, door busy); 8 = the chain's own 3; 7 = the window's trial red; otherwise
# the chain's code (outils/essai-chaine.sh). 🛑 Never the chain's 3 as it is: assay would read a red as « not played ».
# 1. A VERIFICATION CLONE of <commit> on the Windows user's disk (%LOCALAPPDATA%\arch-config-verification): the admin
#    job runs as the Windows user in a session of its own and does NOT see WSL's /dev/shm (MEASURED 19/12/2026:
#    Test-Path of \\wsl.localhost\archlinux\dev\shm = False, wsl.exe answers), and installer-linux.ps1 wants the
#    repository on an NTFS partition. A real clone (Windows' git: hard-linked objects; its own .git FOLDER, read by both
#    gits, never a worktree's `gitdir:` file), moved to <commit> detached and cleaned: the fake PC gets the bundle of
#    THAT commit (essai-disque.sh banc bundles HEAD), never the working folder (class 1).
# 2. ONE admin job at a time (lancer-job.ps1 is mono-instance): a job.ps1 is written only when the door's task is
#    idle, asked of Windows (Get-ScheduledTask); busy = code 3, NAMED, nothing written (17/12/2026: a job.ps1 written
#    while another job ran was played after it).
# 3. Job 1 = `essai-faux-pc.ps1 -Preparer` (the disk's lease released = the disk destroyed, by design: made and
#    installed again), then `-Remplacement`, `-Chaine`, `-Fenetre`. One each: the door's task kills a job at 30 min, an install plus a chain do
#    not fit in one. Each awaited on its END (`lancer-job.ps1 -Attendre <id>`, FileSystemWatcher), never a delay.
# remade-when: bench
set -u
t0_essai=$(date +%s%3N)
trap 's=$?; case $s in 0) v=green ;; 3) v=unknown ;; *) v=red ;; esac; echo "assay: essai-chaine $v $(($(date +%s%3N) - t0_essai))"; exit $s' EXIT
finir() { case $1 in 33) exit 3 ;; 3) exit 8 ;; *) exit "$1" ;; esac; }   # finir <job's code>: 33 = the door was busy
r=$(cd "$(dirname "$0")/../.." && pwd)
. "$r/coquille/outils/lieux.sh"
commit=${TOUT_VERIFIER_COMMIT:-$(git -c safe.directory='*' -C "$r" rev-parse HEAD)}
[ -n "${POWERSHELL:-}" ] || { echo "fake PC: no Windows on this system (the fake PC is a Windows trial): not played"; exit 3; }
porte=$(dossier_windows USERPROFILE)/.diagnostics/ctxroute-8787
[ -f "$porte/lancer-job.ps1" ] || { echo "fake PC: admin door missing ($porte): not played"; exit 3; }
gitw=$(git_windows); [ -n "$gitw" ] || { echo "fake PC: Windows' git missing: not played"; exit 3; }
src=$(git -c safe.directory='*' -C "$r" rev-parse --path-format=absolute --git-common-dir) || exit 3
verif=$(dossier_windows LOCALAPPDATA)/arch-config-verification
wverif=$(chemin_windows "$verif")
# The commit is offered under ONE fixed ref (overwritten each launch: bounded), so a plain fetch reaches it.
git -c safe.directory='*' --git-dir="$src" update-ref refs/verification/launch "$commit" || { echo "fake PC: $commit unknown to $src"; exit 3; }
[ -d "$verif/.git" ] || "$gitw" clone -q --no-checkout -c core.autocrlf=false "$(chemin_windows "$src")" "$wverif" \
  || { echo "fake PC: verification clone not made at $wverif"; exit 3; }
"$gitw" -C "$wverif" fetch -q origin refs/verification/launch && "$gitw" -C "$wverif" -c advice.detachedHead=false checkout -q --force --detach FETCH_HEAD \
  && "$gitw" -C "$wverif" clean -fdxq || { echo "fake PC: verification clone not moved to $commit"; exit 3; }
[ "$("$gitw" -C "$wverif" rev-parse HEAD | tr -d '\r')" = "$commit" ] || { echo "fake PC: verification clone not at $commit"; exit 3; }
echo "fake PC: verification clone $wverif at $commit"
outil=$(chemin_windows "$verif/outils/essai-faux-pc.ps1")
lpj=$(chemin_windows "$porte/lancer-job.ps1")
# 🛑 THE PACKAGE FOLLOWS THE CODE BY ITSELF, BEFORE job 1 (20/12/2026, pass 1797766363: « the newest package is older
#    than the code it ships », nothing built it, two lines UNKNOWN). The REAL installation's tool does it
#    (outils/paquet-frais.sh: built from THIS copy, published, checked again); never written here (guard 19: a bench
#    script never builds a package). Guard 176.
p=$(sh "$r/outils/paquet-frais.sh" 2>&1) || { echo "fake PC: $(echo "$p" | tail -n 1)"; exit 1; }
echo "fake PC: $(echo "$p" | tail -n 1)"

job() {   # job <switch> [<while>]: one admin job running essai-faux-pc.ps1 <switch>, awaited on its end (<while> is
          # played meanwhile, once the job runs); its exit code returned
  etat=$("$POWERSHELL" -NoProfile -Command "(Get-ScheduledTask -TaskName ctxroute-admin-job -EA SilentlyContinue).State" | tr -d '\r')
  case $etat in Ready) ;; *) echo "fake PC: admin door not idle (task « $etat »): $1 not played"; return 33 ;; esac
  # 🛑 The pass rank goes to the job (PORTE_RANG, 2 in a pass): on 19/12 the install asked rank 0 and waited 4 h
  #    behind rank-1 jobs of the same pass. Outside a pass: 0. Guard 98.
  printf "& '%s' %s -Rang %s\r\nexit \$LASTEXITCODE\r\n" "$outil" "$1" "${PORTE_RANG:-0}" > "$porte/jobs/job.ps1"
  # The door refuses a job that announces no duration (26/12/2026): 1 700 s, its own limit being 30 min; 1 000 s of silence,
  # the memory door alone may hold one for 600. Guard 221.
  t=$(mktemp); "$POWERSHELL" -NoProfile -ExecutionPolicy Bypass -File "$lpj" -DureeMaxS 1700 -SilenceMaxS 1000 -AttenteS 7 > "$t" 2>&1; c=$?
  id=$(head -n 1 "$porte/jobs/job-id.txt" | tr -d '\r ')
  if [ "$c" -eq 2 ] && grep -q "du job $id en" "$t"; then
    echo "fake PC: $1 = admin job $id, awaited on its end"
    [ -z "${2:-}" ] || "$2"
    "$POWERSHELL" -NoProfile -ExecutionPolicy Bypass -File "$lpj" -Attendre "$id" > "$t" 2>&1; c=$?
  fi
  tr -d '\r' < "$t"; rm -f "$t"
  echo "fake PC: $1 ended, code $c"; return $c
}

# SMART MEMORY DOOR (a-faire.txt), played WHILE the chain holds `--needs "fake PC disk"`: a probe LEASE is declared
# (bail_porte, the workshop's ONE lease door), then a request bigger than the room left WAITS (lancer_par_porte).
# 🛑 The request is sized on the ROOM LEFT, never on the lease: a lease is memory ALREADY taken, it takes nothing from
#    « memory left » (admit, 20/12/2026). 23/12/2026: asked « lease + 200 », it fitted, never waited, and the probe was
#    accused of not being released. `large` MB above the room, and a lease far bigger: the trial VM that starts meanwhile
#    moves the room by its 2,600 MB without changing the answer. Admitted without waiting = said so, at once. Guard 176. The door must release the idle probe lease by itself (its release writes a mark) and must KEEP
# « fake PC disk », needed by the running chain (its release would destroy the disk mid-chain: the chain turns red).
# 🛑 Played only while the chain runs: after it, nothing needs the disk and such a request would destroy it.
# Lines « lease: ... » read by tout-verifier.sh. The ledger and the mark give no event to a shell: bounded polls, DECLARED.
bail_verif() {
  p=$(porte_memoire); marque=${BAIL_MARQUE:-/dev/shm/faux-pc-porte-bail-rendu}; rm -f "$marque"
  i=0; until "$p" status 2>/dev/null | tr -d '\r' | grep -q 'fake-pc-chain'; do
    i=$((i + 1)); [ $i -le 600 ] || { echo "lease: not played: the chain never showed at the door (fake-pc-chain)"; return; }
    sleep 0.2   # DECLARED time: the ledger has no event a shell can wait on
  done
  s=$("$p" status | tr -d '\r' | sed -n 's/^memory left \([0-9]*\) MB, floor \([0-9]*\) MB.*/\1 \2/p')
  mo=8000; large=1000   # MB
  case $s in [0-9]*' '[0-9]*) demande=$(( ${s% *} - ${s#* } + large )) ;; *) echo "lease: not played: the door's room is unreadable ($s)"; return ;; esac
  [ "$demande" -ge "$large" ] || demande=$large   # already under the floor: any request waits
  bail_porte banc-bail-sonde "lease probe" "$mo" sh -c ": > $marque" || { echo "lease: probe lease not declared"; return; }
  t0=$(date +%s%3N)   # 0 core: it asks MEMORY only, the trial VM of the same rank keeps every core until the chain ends
  lancer_par_porte banc-bail-demande "lease asker" "$demande" 0 true || { echo "lease: asker not started"; systemctl stop banc-bail-sonde 2>/dev/null; return; }
  i=0; until [ -e "$marque" ]; do
    i=$((i + 1)); [ $i -le 900 ] || break
    systemctl is-active -q banc-bail-demande || break   # ended: admitted, nobody waits any more
    sleep 0.2   # DECLARED time: the release's mark is written by admit's child, no event reaches this shell
  done
  attend=$(systemctl is-active banc-bail-demande)
  garde=$("$p" status 2>/dev/null | tr -d '\r' | grep -c 'fake PC disk')
  arreter_unites banc-bail-demande banc-bail-sonde
  if [ -e "$marque" ] && [ "$garde" -gt 0 ]; then echo "lease: probe released by the door in $(( $(date +%s%3N) - t0 )) ms for a waiting request, « fake PC disk » kept (needed by the chain)"
  elif [ -e "$marque" ]; then echo "lease: ROUGE « fake PC disk » gone while the chain needed it"
  elif [ "$attend" != active ]; then echo "lease: ROUGE the request ($demande MB) was admitted without waiting: nothing proven about the probe lease (room read: $s MB left/floor)"
  else echo "lease: ROUGE the idle probe lease was not released in 180 s for a waiting request"; fi
  rm -f "$marque"
}
# 🛑 THIS SCRIPT USES THE FAKE PC DISK from -Preparer to the end of -Chaine (20/12/2026, pass 1797771226: -Preparer
#    ended, a waiting build saw the disk's lease idle and had it destroyed before -Chaine, « R:\faux-pc.vhdx is not
#    plugged »). A live door job that needs « fake PC disk » for this script's whole life, ended with it (tail --pid):
#    the same FACT the bench pass gives for its VM (detacher.sh corps), never an exemption. It holds next to nothing,
#    so the door's strict-minimum plan never stops it: a request that needs the disk's room waits (wait-limit-s).
#    After this script nothing needs the disk: the door may take it back (bail_verif relies on that order).
declarer_besoin banc-faux-pc-usage "fake PC user" "fake PC disk"
job -Preparer || finir $?
job -Remplacement || finir $?   # its Linux erased and installed again: the chain and the window below judge the NEW one (guard 231)
job -Chaine bail_verif; c_chaine=$?
# The window that opens the installed Linux, on the same disk, AFTER the chain (a cut start never spoils the chain's disk):
# its own verdict lines (« WINDOW ... »), said even when the chain is red. Guard 221.
job -Fenetre; c_fenetre=$?
[ "$c_chaine" -eq 0 ] || finir "$c_chaine"
[ "$c_fenetre" -eq 0 ] || exit 7
