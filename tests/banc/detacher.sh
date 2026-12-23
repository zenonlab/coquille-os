#!/bin/sh
# DETACHED BENCH: ONLY door to start `sh tests/banc.sh` outside the command that calls it (the bench lasts longer than
# a command's 10 s) and read its verdict.
#   sh tests/banc/detacher.sh lancer [bench options]   ⇒ transient systemd unit `banc-vm`, journal $JOURNAL
#   sh tests/banc/detacher.sh etat <id>                  ⇒ en cours / verdict, rouges, ORDRE, code de fin (lignes utiles seules)
#   sh tests/banc/detacher.sh reparer-canal             ⇒ units cut off from Windows (lancer says so): WSL restarted, zone saved
#   sh tests/banc/detacher.sh attendre <id>              ⇒ waits for that bench's end (process exit), then `etat <id>`
# 🛑 `lancer` prints `etat <id>` (id = launch second): each launch gets its OWN read command, so the harness's replay
# guard never refuses the first read of a new bench as a replay of the last one (13/12/2026: verdict unreadable).
# Same id read twice with nothing changed = polling, refused by that guard as it should. Guard 86.
# 🛑 Paid twice on 02/12: started by hand through `wsl … sh -c '… echo FIN $? …'`, the `$?` was evaluated by WSL's
# shell AT LAUNCH ⇒ « FIN 1 » written in hard under a GREEN BENCH (false red). Here the code is taken by `corps`, in the
# same shell as the bench, never through a command line. Guard tests/statique/86-banc-detache.sh.
# 🛑 systemd-run, NEVER `setsid … &`: WSL kills detached processes when wsl.exe returns (measured on 29/11).
racine=$(cd "$(dirname "$0")/../.." && pwd)
. "$racine/coquille/outils/lieux.sh"; etat=$(etat_git "$racine")   # guard 171
JOURNAL=${BANC_JOURNAL:-/dev/shm/banc.log}
unites_vivantes() { systemctl list-units --state=active,activating --no-legend --plain 'banc-*' 'arch-apercu*' 'essai-*' 'forge-*' 'porte-plafond-*' '*-hote.scope'; }
case ${1:-} in
  corps)   # corps <journal> [options]: plays the bench, then writes its code. Called by `lancer` (or by guard 86).
    # FIN carries the round's wall time: the replay round (goal ≤ 25 s) is read from etat, never from the journal.
    j=$2; shift 2; debut=$(date +%s)
    # 🛑 The foreground bench is what is AWAITED: its VM and copies ask the door at rank 2 (lancer_par_porte, 18/12/2026:
    #    a copy at rank 0 waited 2.9 s behind rank-1 fleet builds, bench RED too slow). Guard 98.
    # 🛑 THE PASS SAYS IT USES ITS VM (20/12/2026, pass 1797766363: the bench VM, idle while the pass built, was stopped
    #    by the door for the fake PC install, the pass ended UNKNOWN). A live job of the door NEEDS « bench VM » for the
    #    whole pass (admit `--needs`: told apart from an abandoned VM by that fact, NEVER by a name spared in a file,
    #    operator: « no exception, ever »); it ends with this shell (`tail --pid`), killed pass included. 512 MB =
    #    the smallest measured ceiling under which WSL's interop still starts (doc admit-learn.md). Guard 86 plays this
    #    body with a fake bench (BANC_SH): no door job then.
    [ -n "${BANC_SH:-}" ] || ( PORTE_RANG=2 declarer_besoin banc-usage "bench pass" "bench VM" )
    PORTE_RANG=2 sh "${BANC_SH:-$racine/tests/banc.sh}" "$@" > "$j" 2>&1
    c=$?; rm -rf "$PROGRAMME_GARDE"   # set aside but never placed (step not needed, pass cut short)
    echo "FIN $c in $(( $(date +%s) - debut )) s" >> "$j" ;;
  lancer)
    shift
    systemctl is-active --quiet banc-vm && { echo "bench already running (unit banc-vm): sh $0 etat $(cat "$JOURNAL.id" 2>/dev/null)"; exit 3; }
    # 🛑 The bench runs in a unit: with init's channel to Windows dead, every build of it fails on a cause that is not the
    #    code's (23/12/2026: « BENCH RED: rust (exit code 1): no output »). Asked BEFORE the launch, UNKNOWN by name.
    ${BANC_CANAL:-canal_windows} || { echo "UNKNOWN: bench not started: systemd units no longer reach Windows (init's channel /run/WSL/1_interop is dead). Repair it with: sh $0 reparer-canal"; exit 3; }
    systemctl reset-failed banc-vm 2>/dev/null
    id=$(date +%s)
    systemd-run --quiet --unit=banc-vm --collect --working-directory="$racine" sh "$racine/tests/banc/detacher.sh" corps "$JOURNAL" "$@" \
      && echo "$id" > "$JOURNAL.id" && echo "bench started (journal $JOURNAL): read it with sh $0 etat $id" ;;
  reparer-canal)  # gives init's channel to Windows back: build zone saved, then this distribution restarted (it starts
    # again by itself at the next command). Restartable: cut short, the same command goes on where it was.
    ${BANC_CANAL:-canal_windows} && { echo "channel to Windows alive: nothing to repair"; exit 0; }
    # 🛑 A restart kills whatever runs here: anything of the workshop alive = refused by its name, never guessed idle.
    v=$(${BANC_UNITES:-unites_vivantes} | cut -d' ' -f1 | tr '\n' ' ')
    [ -z "$v" ] || { echo "UNKNOWN: channel not repaired, still running here: $v"; exit 3; }
    BIBLIOTHEQUES=$BIBLIOTHEQUES_MACHINE ${BANC_RENDRE:-sh "$racine/coquille/outils/chantier.sh" rendre} || { echo "UNKNOWN: channel not repaired: the build zone was not given back"; exit 3; }
    echo "distribution restarted: launch the bench again"; ${BANC_RELANCE:-relancer_distribution} ;;
  arreter)  # arreter <id>: stops THIS bench (a pass stuck at the memory door, a pass made useless by a fix), says it in its
    # journal (FIN 130), and never touches another bench. The ONE door to stop a pass (17/12/2026: no verb existed, a
    # stop by the unit's name was refused as watching). Its tests stay as they were: the next pass replays them.
    dernier=$(cat "$JOURNAL.id" 2>/dev/null)
    [ -n "${2:-}" ] && [ "$2" = "$dernier" ] || { echo "STALE: bench ${2:-?} is not the last one launched ($dernier): nothing stopped"; exit 2; }
    systemctl is-active --quiet banc-vm || { echo "bench $2 already ended: sh $0 etat $2"; exit 0; }
    # 🛑 The foreign load probe is its own unit (lancer_par_porte): stopping banc-vm left it holding its room and 6
    # cores (19/12/2026, every later build waited). Whatever a pass starts only for itself stops HERE with it.
    systemctl stop banc-vm && sh "$racine/tests/banc/charge-sonde.sh" arreter \
      && echo "FIN 130 in 0 s (stopped by detacher.sh arreter)" >> "$JOURNAL" && echo "bench $2 stopped" ;;
  attendre)  # attendre <id>: blocks until THIS bench's unit ends, then prints `etat <id>`.
    # 🛑 The wait is on the process's EXIT (the kernel says it: `tail --pid`), never a delay nor a poll. It is the ONE
    # long command the harness lets run in the background (operator's yes, 15/12/2026: the agent sat idle after every
    # pass because nothing could tell it the verdict was there). Guard 86; harness exemption `ATTENTE_BANC`.
    dernier=$(cat "$JOURNAL.id" 2>/dev/null)
    [ -n "${2:-}" ] && [ "$2" = "$dernier" ] || { echo "STALE: bench ${2:-?} is not the last one launched ($dernier): sh $0 attendre $dernier"; exit 2; }
    p=$(${BANC_PID_UNITE:-systemctl show -p MainPID --value banc-vm} 2>/dev/null)
    if [ -n "$p" ] && [ "$p" != 0 ]; then tail --pid="$p" -f /dev/null; fi
    # The bench's OWN code (its FIN), never 0 under a red: whoever waits reads the code first (23/12/2026). Guard 86.
    sh "$0" etat "$2"; c=$?; [ $c -eq 0 ] || exit $c
    exit "$(sed -n 's/^FIN \([0-9][0-9]*\) .*/\1/p' "$JOURNAL" | tail -n 1)" ;;
  etat)
    [ -f "$JOURNAL" ] || { echo "no bench (journal $JOURNAL missing)"; exit 3; }
    # 🛑 An id that is not the last launch's = the verdict of ANOTHER bench: refused by name, never shown as this one.
    dernier=$(cat "$JOURNAL.id" 2>/dev/null)
    [ -z "${2:-}" ] || [ "$2" = "$dernier" ] || { echo "STALE: bench $2 is not the last one launched ($dernier): sh $0 etat $dernier"; exit 2; }
    if grep -q '^FIN ' "$JOURNAL"; then
      # Useful lines of the bench (assay writes SLOW, BENCH, ORDER; the RED routes; detacher.sh FIN). 🛑 A route red by
      # an assay finding (C28: state, contagion, mute) has NO `ROUGE  ` line: its `assay-finding:` line is its only cause
      # (14/12: ORDER named 71 and 72, etat showed nothing about them).
      grep -aE '^(ROUGE  |ROUGE: |SLOW|BENCH |ORDER|FIN |MUTATION|INCONNU|REFUSED|UNKNOWN|VM start: |VM slow boot: |rust: build |statique: |deployed [(]|vm phases: |step .* despite the mutation|assay-finding: |RED |BACKGROUND |selection |LINE |LINES: |bench pass: |sabotage |profile |forge test of |cold static |clean rebuild: |full: |frozen copy: )' "$JOURNAL" | cut -c1-2000
      # 🛑 A RUST red names its test (16/12/2026, pass 1797443112: « BENCH RED: rust (exit code 101) » alone, the failing
      # test unreadable without the forbidden journal): cargo's `test x ... FAILED`, `thread 'x' panicked at` with the
      # message line after it, and compile errors.
      grep -aE -A1 "^(test .* FAILED$|thread '.*' panicked at |error(\\[E[0-9]+\\])?: )" "$JOURNAL" | grep -v '^--$' | head -20 | cut -c1-400
      # 🛑 ORDER also names reds of the BACKGROUND queue (an earlier bench): their cause lives only in its journal, which
      # nobody may read by hand (watch guard). Each such route without its `ROUGE  <route> ` line here gets the LAST red
      # block of the background journal (the `ROUGE  ` lines just above `ROUGE  <route> `). 14/12: 71, 72 unreadable.
      for r in $(grep -a '^ORDER' "$JOURNAL" | sed -n 's/.*MEASURE the cause of \(.*\) in the system.*/\1/p'); do
        grep -aq "^ROUGE  $r " "$JOURNAL" && continue
        # The block = from the route's start line (`-- <route>`, as vm-occupee.sh reads it) to its red line.
        awk -v r="$r" 'index($0, "-- " r) == 1 { b = ""; on = 1 } on { b = b $0 "\n" }
          index($0, "ROUGE  " r " ") == 1 { last = b " (background queue)"; on = 0 }
          END { if (last != "") print last; else print "ROUGE  " r ": no red line in the background journal either" }' \
          "${FOND_JOURNAL:-$etat/assay/background.journal}" | cut -c1-400
      done
      # 🛑 The background queue's LAST stop with its reason (assay C11 journals every one: yielded, stale front removed,
      # runner not started, no verdict, tree moved). 15/12/2026: 92 routes left, the queue inactive, reason unreadable.
      grep -aE '^== .*(queue (stopped|yielded)|stale front removed)' "${FOND_JOURNAL:-$etat/assay/background.journal}" 2>/dev/null | tail -1 | sed 's/^== /background queue: /' | cut -c1-300
    elif ! ${BANC_VIVANT:-systemctl is-active --quiet banc-vm}; then
      # 🛑 No FIN and no unit = the bench DIED without a verdict (10/12/2026: etat answered RUNNING for hours on a dead
      # bench). NEVER answer RUNNING here: name the death and give systemd's own record of how the unit ended (the
      # only witness left: the unit is --collect, the journal stops mid-step). Guard 86.
      echo "DEAD: bench ended without a verdict (unit banc-vm gone, no FIN in $JOURNAL). How the unit ended:"
      ${BANC_FIN_UNITE:-journalctl -u banc-vm --no-pager -n 6 -o cat} 2>&1 | cut -c1-300
      echo "Last step reached: $(grep -aE '^(-- |step |assay: )' "$JOURNAL" | tail -1 | cut -c1-200)"
      exit 4
    else
      # 🛑 A running bench is NEVER watched (06/12: hours lost polling it; assay C22): no progress given, only the
      # work to do meanwhile, code 3 (no verdict). Guard 86.
      echo "RUNNING: no verdict yet. Do NOT watch it (no polling, no sleep). Next task now: $(cd "$racine" && ${ASSAY:-assay} next)"
      echo "Read the verdict with: sh $0 etat $dernier, once that task is done."
      exit 3
    fi ;;
  *) echo "usage: sh $0 lancer [bench options] | etat <id> | attendre <id> | reparer-canal"; exit 2 ;;
esac
