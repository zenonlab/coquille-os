#!/bin/sh
# WHO HOLDS THE VM? (paid on 01/12/2026: two captures by hand waited for the lock until they were cut, without
# saying anything; it was the full suite in the background queue). Called by vm_run.sh and vm_capture.sh when the lock
# $VERROU_VM is taken: writes on the error output what holds it, then the caller WAITS as before
# (same delay: nothing that saves time changes). Guard tests/statique/65-banc-sans-temps-perdu.sh.
racine=$(cd "$(dirname "$0")/../.." && pwd)
. "$racine/coquille/outils/lieux.sh"; etat=$(etat_git "$racine")   # guard 171
# Since 04/12 the bench is assay: journal of the background queue = .git/assay/background.journal; bench in the foreground
# = kernel lock .git/assay/bench.lock held.
if systemctl is-active --quiet banc-fond 2>/dev/null; then
  p=$(grep -E '^-- ' "$etat/assay/background.journal" 2>/dev/null | tail -1 | cut -c4-)
  echo "VM busy: background queue (full suite), route running: ${p:-unknown}; waiting for the lock (60 s at most)" >&2
elif ! flock -n "$etat/assay/bench.lock" true 2>/dev/null; then
  echo "VM busy: a bench in the foreground; waiting for the lock (60 s at most)" >&2
else
  echo "VM busy: lock taken by another gesture (vm_coquille, vm_emballage or vm_run); waiting (60 s at most)" >&2
fi
