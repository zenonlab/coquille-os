# MEMORY AT REST (goal of 29/11/2026: « never rising »): tests/banc/memoire.txt is the SINGLE SOURCE of the
# PSS ceilings; each is read by a route (otherwise dead ceiling), and none is HIGHER than at the last commit
# (ratchet: too heavy ⇒ lighten, never raise).
# couvre: tests/banc/memoire.txt tests/vm
# sabotage: a raised ceiling, a ceiling no route reads any more
. "$(dirname "$0")/commun.sh"
defauts() {   # defauts <memoire.txt> <memoire.txt of the last commit> <vm folder>
  awk '!/^#/ && NF >= 2 {print $1, $2}' "$1" | while read -r n v; do
    a=$(awk -v n="$n" '$1 == n {print $2}' "$2")
    [ -n "$a" ] && [ "$v" -gt "$a" ] && echo "ceiling raised: $n $a ⇒ $v"
    grep -lq -- "\"$n\"" "$3"/[0-9][0-9]-*.sh 2>/dev/null || echo "dead ceiling (no route reads it): $n"
  done
}
t=$(mktemp -d)
git -c safe.directory='*' -C "$racine" show HEAD:tests/banc/memoire.txt > "$t/avant.txt" 2>/dev/null || cp "$racine/tests/banc/memoire.txt" "$t/avant.txt"
d=$(defauts "$racine/tests/banc/memoire.txt" "$t/avant.txt" "$racine/tests/vm")
[ -z "$d" ] && ok "memory ceilings held, read, never raised" || ko "$d"
sed -E 's/^(coquille-repos-kio +)[0-9]+/\1999999999/' "$racine/tests/banc/memoire.txt" > "$t/haut.txt"
printf 'fantome-kio 1\n' >> "$t/haut.txt"
s=$(defauts "$t/haut.txt" "$racine/tests/banc/memoire.txt" "$racine/tests/vm")
case "$s" in *"raised"*"dead"*) ok "memory guard seen red on a raised ceiling and a dead ceiling" ;; *) ko "memory guard BLIND: $s" ;; esac
rm -rf "$t"
exit $rouge
