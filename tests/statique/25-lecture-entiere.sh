# LONG scripts of the bench (tests/banc.sh, tests/vm/lancer.sh): all their code is ONE block `{ ... }`, which sh parses
# at once before acting. Without it, sh reads the file as it goes: changing it during an 80 s bench made it
# execute the end of the NEW version behind the beginning of the old one (risk seen on 29/11).
# couvre: tests/banc.sh tests/vm/lancer.sh
# sabotage: a copy of banc.sh one of whose commands left the block
. "$(dirname "$0")/commun.sh"
defauts() {   # defauts <script>: code outside the single block
  awk '/^[[:space:]]*(#|$)/ {next} {n++; if (n == 1 && $0 != "{") print "1st line of code ≠ « { »: " $0; d = $0} END {if (d != "}") print "last line of code ≠ « } »: " d}' "$1"
}
for f in tests/banc.sh tests/vm/lancer.sh; do
  d=$(defauts "$racine/$f")
  [ -z "$d" ] && ok "$f read whole before acting (single block)" || ko "$f: $d"
done
t=$(mktemp); cat "$racine/tests/banc.sh" > "$t"; printf 'echo outside the block\n' >> "$t"
[ -n "$(defauts "$t")" ] && ok "whole-reading guard seen red on a command outside the block" || ko "whole-reading guard BLIND"
rm -f "$t"
exit $rouge
