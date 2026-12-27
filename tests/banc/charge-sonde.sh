#!/bin/sh
# FOREIGN LOAD PROBE (19/12/2026, operator: « make it architecturally impossible »; class 5 of 18/12: two lines of
# the list could never be proven on unchanged code). What a developer's build is to the memory door: a RANK-1 job
# that YIELDS, holds every megabyte the door has spare and keeps half the cores busy. Played by tout-verifier.sh
# beside a pass forced by `banc.sh --again`, so that
#   BENCH CLONE NEVER WAITS: a bench copy (rank 2) must make it yield to start, and its door wait is measured;
#   SLOW UNDER FOREIGN LOAD: a step over its budget beside it must say LOAD (charge.sh names it), never SLOW.
#   sh tests/banc/charge-sonde.sh demarrer     prints « probe: <MB> MB, <cores> cores » once the door admitted it
#   sh tests/banc/charge-sonde.sh arreter      stops it (also safe when it never started)
# 🛑 It goes through lancer_par_porte (lieux.sh), the ONE door of the workshop: rank 1 by PORTE_RANG, yields by
# PORTE_CEDE, exactly a forge build's shape (forge: priority 1, yields). Never `admit run` written here (guard 98).
# 🛑 Its name « foreign load probe » is foreign ON PURPOSE in charge.sh (guard 166 reads every job name).
# 🛑 No spare room (memory left - floor < 256 MB) = a NAMED refusal, code 3: the line stays UNKNOWN, never green.
# remade-when: load tests/banc/tout-verifier.sh
set -u
. "$(dirname "$0")/../../coquille/outils/lieux.sh"
unite=banc-charge-sonde nom="foreign load probe"
case ${1:-} in
  demarrer)
    p=$(porte_memoire); [ -n "$p" ] && [ -x "$p" ] || { echo "ROUGE: memory door (admit) missing at ${p:-?}: probe not started"; exit 2; }
    s=$("$p" status | tr -d '\r' | sed -n 's/^memory left \([0-9]*\) MB, floor \([0-9]*\) MB.*/\1 \2/p')
    [ -n "$s" ] || { echo "ROUGE: \`admit status\` unreadable: probe not started"; exit 2; }
    mo=$(( ${s% *} - ${s#* } - 200 )); c=$(( $(nproc) / 2 )); [ "$c" -ge 1 ] || c=1
    [ "$mo" -ge 256 ] || { echo "probe: no spare room at the door ($s MB left/floor): not started"; exit 3; }
    # 🛑 NO `$` in the command handed to the door (19/12/2026): under WSL the host layer evaluates it once more, an
    # escaped `\$i` arrived EMPTY (« [: -lt: unary operator expected »), the probe died at once, never admitted, two
    # lines UNKNOWN. The c burners are written out here, the command carries none. Guard 178.
    b=; k=0; while [ $k -lt "$c" ]; do b="$b(while :; do :; done) & "; k=$((k + 1)); done
    PORTE_RANG=1 PORTE_CEDE=1 lancer_par_porte "$unite" "foreign load probe" "$mo" "$c" sh -c "${b}wait" || exit 2
    # Admitted = written in the ledger. The door signals nothing to a third party: a bounded poll, DECLARED.
    i=0; until "$p" jobs | tr -d '\r' | awk -F'\t' -v n="$nom" '$5 == n { f = 1 } END { exit !f }'; do
      i=$((i + 1)); [ $i -le 300 ] || { echo "ROUGE: probe not admitted in 60 s"; systemctl stop "$unite" 2>/dev/null; exit 2; }
      sleep 0.2   # DECLARED time: the ledger has no event a shell can wait on
    done
    echo "probe: $mo MB, $c cores, rank 1, yields" ;;
  arreter) systemctl stop "$unite" 2>/dev/null || true ;;
  *) echo "usage: sh tests/banc/charge-sonde.sh demarrer|arreter"; exit 2 ;;
esac
