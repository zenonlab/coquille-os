# The coverage map NEVER runs when no route was played (code 3: VM not started or frozen). Paid on
# 30/11/2026: dead VM, the map queried its SSH (5 s) and the bench said « map too slow » instead of « UNKNOWN ».
# Since 04/12: assay runs `after` (the map) only if the step is not UNKNOWN; assay.conf's vm step MUST
# therefore say that the launcher's code 3 is UNKNOWN (`unknown-code 3`) and carry the map as `after`.
# couvre: assay.conf
# sabotage: `unknown-code 3` removed from the vm step
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <assay.conf>
  awk '/^step / {s = $2} s == "vm" && /^unknown-code 3$/ {u = 1} s == "vm" && /^after sh tests\/banc\/assay\/carte.sh$/ {a = 1}
    END {if (!u) print "vm step without « unknown-code 3 »: map run even without a played route"; if (!a) print "vm step without the map as after"}' "$1"
}
f=$(fautes "$racine/assay.conf")
[ -z "$f" ] && ok "bench: map skipped when the VM played nothing (code 3 = UNKNOWN)" || ko "bench: $f"
t=$(mktemp); awk '/^step / {s = $2} !(s == "vm" && /^unknown-code 3$/)' "$racine/assay.conf" > "$t"
[ -n "$(fautes "$t")" ] && ok "map guard seen red without « unknown-code 3 »" || ko "map guard BLIND"
rm -f "$t"
exit $rouge
