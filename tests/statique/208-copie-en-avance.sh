# THE NEXT VM COPY LOADS AHEAD, WITHOUT HARM (23/12/2026). 32 s of the 43 s of 10 routes were copies: the next one now
# loads while the route that ended is judged (vm_instantane.sh avancer). Rules, each PLAYED on the real lines:
#  1. never beside a route that plays: loading froze the playing copy 2 to 3 s (measured), hence false reds;
#  2. only if there is room, by the door's word (memory left - floor - what the jobs may still take, free cores) AND this
#     Linux's own memory: a head start never waits, never makes a job give way;
#  3. every copy number a lane may use is thrown away at the end (two per lane).
# couvre: coquille/outils/lieux.sh vm_instantane.sh tests/vm/lancer.sh
# sabotage: copy loaded beside the route ; what the jobs may still take left out ; this Linux's memory unread ; second number of a lane kept
. "$(dirname "$0")/commun.sh"
L=$racine/tests/vm/lancer.sh I=$racine/vm_instantane.sh P=$racine/coquille/outils/lieux.sh
t=$(mktemp -d)
printf '%s\n' '#!/bin/sh' 'cat <<X' 'memory left 9000 MB, floor 3000 MB (machine file x)' '  bench VM (pid 7) ceiling 2600 MB, may still take 1000 MB' \
  'cores: 12 usable of 12 (reserve-cores 0)' '  bench VM (pid 7, priority 2) cores 4' '  bench pass (pid 8, priority 2) cores undeclared (counted as none)' 'X' > "$t/admit"
chmod +x "$t/admit"
fonction() { sed -n "/^$2() {/,/^}/p" "$1"; }
# place <lieux.sh>: what place_porte reads on that door
place() { { echo "porte_memoire() { echo '$t/admit'; }"; fonction "$1" place_porte; echo place_porte; } > "$t/place.sh"; sh "$t/place.sh" 2>&1; }
# reste <vm_instantane.sh> <« MB cores » of the door> <MB available here>: « fits », or why not. A live copy uses 1600 MB.
reste() {
  { echo "VM_PLACE_MB=2600 VM_COEURS=4 MEMINFO=$t/mem; place_porte() { echo '$2'; }; systemctl() { echo $((1600 * 1048576)); }"
    fonction "$1" sans_place; echo 'sans_place || echo fits'; } > "$t/reste.sh"
  echo "MemAvailable: $(($3 * 1024)) kB" > "$t/mem"; sh "$t/reste.sh" 2>&1
}
ordre() { fonction "$1" essai > "$t/essai"; avant "$t/essai" 'jouer "[$]2"' '"[$]gel" avancer' && avant "$t/essai" '"[$]gel" avancer' 'assay between vm "[$]p"'; }
fin() { grep '^trap ' "$1" | grep -q '2 \* _n'; }
[ "$(place "$P")" = "5000 8" ] && ok "the door's spare room: memory left, minus the floor, minus what the jobs may still take" || ko "place_porte reads « $(place "$P") », expected « 5000 8 »"
r="$(reste "$I" '5000 8' 9000)|$(reste "$I" '2599 8' 9000)|$(reste "$I" '5000 3' 9000)|$(reste "$I" '5000 8' 500)"
case "$r" in
  "fits|the door has 2599 MB and 8 cores to spare|the door has 5000 MB and 3 cores to spare|this Linux has "*) ok "a head start only where memory and cores are free, the reason said otherwise" ;;
  *) ko "head start judged wrongly: $r" ;;
esac
ordre "$L" && ok "the next copy loads after the route that plays, while it is judged" || ko "lancer.sh loads the next copy beside a playing route (frozen 2 to 3 s), or too late to gain anything"
fin "$L" && ok "both copy numbers of every lane are thrown away at the end" || ko "lancer.sh leaves the second copy number of a lane alive"
# Sabotages.
sed 's/m -= [$](NF - 1)/m -= 0/' "$P" > "$t/p"; sed 's/^  \[ "[$]_sl" -ge .*/  :/' "$I" > "$t/i"; sed 's/2 \* _n/_n/' "$L" > "$t/f"
awk '/"[$]gel" avancer/ { next } /; jouer "[$]2"/ { print "  sh \"$gel\" avancer \"$_c2\" & _pre=$!" } { print }' "$L" > "$t/o"
n=0; [ "$(place "$t/p")" = "5000 8" ] || n=$((n + 1)); [ "$(reste "$t/i" '5000 8' 500)" = fits ] && n=$((n + 1))
fin "$t/f" || n=$((n + 1)); ordre "$t/o" || n=$((n + 1))
[ $n = 4 ] && ok "guard of the head start seen red on its 4 sabotages" || ko "guard 208 BLIND ($n of 4)"
rm -rf "$t"
exit $rouge
