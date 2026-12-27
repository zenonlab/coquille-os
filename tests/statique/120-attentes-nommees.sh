# A VM route's `attendre` that fails must SAY so: followed by `|| ko "…"` (or `&&`, `if`, `\` continued), never alone.
# Paid on 07/12/2026: route 31 (phone) had three silent waits (notification plugin, portal chooser, location field);
# one failing let the route go on, and the red came out steps later accusing the wrong thing: each phone red looked
# new, 7 symptom fixes since 30/11. RATCHET 120-attentes-nommees.cliquet: the number of silent waits only GOES DOWN
# (26 on 07/12). More ⇒ RED; fewer ⇒ RED until the ratchet is written down. 🛑 Never raise it: name the wait.
# couvre: tests/vm tests/statique/120-attentes-nommees.cliquet
# sabotage: a silent `attendre` added to a route ; ratchet judged backwards
. "$(dirname "$0")/commun.sh"
muettes() {   # muettes <routes folder>: one line per silent wait (file: line)
  LC_ALL=C awk 'FNR == 1 { if (prev != "") print prev; prev = "" }   # a wait on the LAST line of a file counts too
    { if (prev != "" && $0 !~ /^[[:space:]]*(\|\||&&)/) print prev; prev = "" }
    /^[[:space:]]*attendre / && $0 !~ /(\|\||&&|\\$|; then|^[[:space:]]*if )/ { prev = FILENAME ": " FNR }
    END { if (prev != "") print prev }' "$1"/[0-9]*-*.sh
}
plafond=$(cat "$racine/tests/statique/120-attentes-nommees.cliquet")
n=$(muettes "$racine/tests/vm" | wc -l)
if [ "$n" -gt "$plafond" ]; then ko "silent waits: $n > ratchet $plafond (name each with || ko): $(muettes "$racine/tests/vm" | tail -3 | tr '\n' ' ')"
elif [ "$n" -lt "$plafond" ]; then ko "silent waits: $n < ratchet $plafond: write $n into tests/statique/120-attentes-nommees.cliquet"
else ok "routes: $n silent waits, ratchet held"; fi
t=$(mktemp -d); cp "$racine"/tests/vm/[0-9]*-*.sh "$t/"
printf 'attendre "true"\n' >> "$t/31-telephone.sh"
[ "$(muettes "$t" | wc -l)" -gt "$n" ] && ok "silent waits guard seen red on an added silent wait" || ko "silent waits guard BLIND"
printf 'attendre "true" || ko "named"\n' >> "$t/33-ordi.sh"
[ "$(muettes "$t" | wc -l)" -eq $((n + 1)) ] && ok "silent waits guard: a named wait passes" || ko "silent waits guard: named wait taken for silent"
rm -rf "$t"
exit $rouge
