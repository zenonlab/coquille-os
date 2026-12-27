# VM STARTED COLD = PLACEMENTS LOST (05/12/2026: VM off between two benches, « bureau » mark left, routes not
# played, whole bench UNKNOWN). vm_demarrer.sh says « VM started cold: placements lost » in its ONLY branch that starts
# QEMU; assay's demarrer step (tests/banc/assay/demarrer.sh) then removes the bureau, emballage and
# programme marks, so that the SAME bench redoes them. Judged on a fake vm_demarrer.sh (no VM).
# couvre: vm_demarrer.sh tests/banc/assay/demarrer.sh assay.conf tests/banc/detacher.sh coquille/outils/lieux.sh
# sabotage: reboot outside the bench ignored ; unreadable boot id kept the marks ; sentence removed from vm_demarrer.sh ; sentence said outside the start branch ; marks never removed ; marks removed with the VM already on ; code 3 lost ; step that no longer calls the wrapper ; phase line removed ; etat drops the phase line
. "$(dirname "$0")/commun.sh"
V="$racine/vm_demarrer.sh"; E="$racine/tests/banc/assay/demarrer.sh"
P="VM started cold: placements lost"
d=$(mktemp -d)
phrase() {   # phrase <vm_demarrer.sh>: empty if the sentence is said, and ONLY in the branch that starts QEMU
  awk -v p="$P" '/^if ! \{ \[ -n "\$p" \]/ { dedans = 1 } dedans && index($0, "echo \"" p "\"") { vu = 1 } !dedans && index($0, "echo \"" p "\"") { hors = 1 }
    dedans && /^fi$/ { dedans = 0 } END { if (!vu) print "sentence missing from the start branch"; if (hors) print "sentence said outside the start branch" }' "$1"
}
enveloppe() {   # enveloppe <demarrer.sh>: empty if compliant (fake vm_demarrer.sh: cold, warm, warm but REBOOTED, boot id
  # unreadable, unreachable). Boot id kept = « same »; the fake VM answers « same », « new » or nothing.
  for cas in "froid:0:3:same" "chaud:0:0:same" "redemarre:0:3:new" "illisible:0:3:" "mort:3:0:same"; do
    # Unreadable twice in a row: the kept id is empty too, an empty one must NEVER count as « same boot ».
    boot=${cas##*:}; cas=${cas%:*}; if [ -n "$boot" ]; then echo same > "$d/boot"; else : > "$d/boot"; fi
    nom=${cas%%:*}; r=${cas#*:}; code=${r%%:*}; resets=${r#*:}
    case $nom in froid) printf 'echo "%s"\n' "$P" ;; chaud|redemarre|illisible) printf 'exit 0\n' ;; mort) printf 'echo "ROUGE : SSH muet"; exit 1\n' ;; esac > "$d/vm_demarrer.sh"
    o=$(cd "$d" && VERROU_VM="$d/vm.lock" BANC_VM_BOOT="$d/boot" BANC_BOOT_ID="echo $boot" sh "$1"); c=$?
    [ "$c" = "$code" ] || echo "VM $nom: code $c instead of $code"
    n=$(printf '%s\n' "$o" | grep -c '^assay-reset \(bureau\|emballage\|programme\)$')
    [ "$n" = "$resets" ] || echo "VM $nom: $n mark(s) removed instead of $resets"
  done
}
r="$(phrase "$V")$(enveloppe "$E")"
grep -q '^run sh tests/banc/assay/demarrer.sh$' "$racine/assay.conf" || r="$r demarrer step without the wrapper"
[ -z "$r" ] && ok "cold or rebooted VM: placement marks removed, redone in the same bench (same boot: nothing removed)" || ko "cold VM: $r"
a=""
grep -v "echo \"$P\"" "$V" > "$d/v"; [ -n "$(phrase "$d/v")" ] || a="$a [sentence removed]"
{ cat "$V"; printf 'echo "%s"\n' "$P"; } > "$d/v"; [ -n "$(phrase "$d/v")" ] || a="$a [sentence outside the branch]"
sed 's/^case "\$o" in .*/:/' "$E" > "$d/e"; [ -n "$(enveloppe "$d/e")" ] || a="$a [marks never removed]"
sed 's/^case "\$o" in \*"[^"]*"\*)/case "$o" in *)/' "$E" > "$d/e"; [ -n "$(enveloppe "$d/e")" ] || a="$a [marks removed with the VM on]"
sed 's/|| exit 3/|| exit 1/' "$E" > "$d/e"; [ -n "$(enveloppe "$d/e")" ] || a="$a [code 3 lost]"
sed 's/elif \[ "\$b" != .*; then r=1; echo/elif false; then r=1; echo/' "$E" > "$d/e"; [ -n "$(enveloppe "$d/e")" ] || a="$a [reboot outside the bench ignored]"
sed 's/^if \[ -z "\$b" \]; then r=1; elif/if false; then r=1; elif/' "$E" > "$d/e"; [ -n "$(enveloppe "$d/e")" ] || a="$a [unreadable boot id kept the marks]"
rm -rf "$d"
[ -z "$a" ] && ok "cold VM guard seen red on its sabotages" || ko "cold VM guard BLIND:$a"
# A cold start says its phases (door + QEMU, boot until SSH) and `detacher.sh etat` gives that line back (07/12: a 47 s
# `demarrer` for an 8.6 s boot, unmeasurable after the fact).
phases() {   # phases <vm_demarrer.sh> <detacher.sh>: empty = the cold start is split and read
  grep -v '^[[:space:]]*#' "$1" | grep -q 'echo "assay-note VM start: door + QEMU \$(( t1 - froid )) s, boot until SSH' || echo "vm_demarrer.sh no longer says its phases"
  grep -v '^[[:space:]]*#' "$2" | grep -q "|VM start: |" || echo "detacher.sh etat drops the phase line"
}
r=$(phases "$racine/vm_demarrer.sh" "$racine/tests/banc/detacher.sh")
[ -z "$r" ] && ok "cold VM start: its phases said and read by etat" || ko "cold VM start: $r"
d=$(mktemp -d); sed 's/|VM start: |/|/' "$racine/tests/banc/detacher.sh" > "$d/x"; sed '/assay-note VM start: door/d' "$racine/vm_demarrer.sh" > "$d/v"
[ -n "$(phases "$racine/vm_demarrer.sh" "$d/x")" ] && [ -n "$(phases "$d/v" "$racine/tests/banc/detacher.sh")" ] && ok "phase guard seen red on its two sabotages" || ko "phase guard BLIND"; rm -rf "$d"
# A boot that drags says WHERE it is while it lasts, played on a fake QEMU (23/12: 105 s once, nothing said why).
lent() {   # lent <vm_demarrer.sh>: the words said after 15 s without the ready line
  corps=$(sed -n '/^    j=\$((j + 1)); if \[ \$j -ge 5 \]; then$/,/^    fi$/p' "$1")
  ( t=$(mktemp -d); echo $$ > "$t/pid"; pid="$t/pid"; j=4; for _ in 1; do eval "$corps"; done; rm -rf "$t" ) 2>&1
}
dit_lent() { lent "$1" | grep -Eq '^assay-note VM slow boot: after 15 s QEMU used [0-9:-]+ of processor and holds [0-9]+ MB, host load [0-9.]+$' && grep -q '|VM slow boot: |' "$2"; }
B="$racine/tests/banc/detacher.sh"; V="$racine/vm_demarrer.sh"
dit_lent "$V" "$B" && ok "a slow cold boot names its processor time, memory and host load" || ko "a slow cold boot says nothing readable: $(lent "$V")"
d=$(mktemp -d); sed 's/ps -o rss=/ps -o nope=/' "$V" > "$d/v"; sed 's/|VM slow boot: |/|/' "$B" > "$d/x"; a=
dit_lent "$d/v" "$B" && a="$a [memory held not read]"; dit_lent "$V" "$d/x" && a="$a [line dropped by etat]"; rm -rf "$d"
[ -z "$a" ] && ok "slow boot guard seen red on its two sabotages" || ko "slow boot guard BLIND:$a"
exit $rouge
