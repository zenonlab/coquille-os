# Each stop of the VM is traced with its caller (paid on 30/11/2026: QEMU vanished twice, caller not found).
# The other half of this check (background queue never « empty » while routes wait: full suite wrongly declared
# finished, VM off with 52 routes left) is assay's rule since 20/12/2026: plan::queue_done, tested (C11).
# couvre: vm_arreter.sh
# sabotage: the stop trace removed
. "$(dirname "$0")/commun.sh"
trace() {   # trace <vm_arreter.sh>: defect
  grep -v '^[[:space:]]*#' "$1" | grep -q '"$VM_ARRETS"' || echo "vm_arreter.sh: stop not traced"; }
ar="$racine/vm_arreter.sh"
[ -z "$(trace "$ar")" ] && ok "VM stops traced with their caller" || ko "$(trace "$ar")"
t=$(mktemp); grep -v 'VM_ARRETS' "$ar" > "$t"
[ -n "$(trace "$t")" ] && ok "trace guard seen red on an untraced stop" || ko "trace guard BLIND (trace)"
rm -f "$t"
exit $rouge
