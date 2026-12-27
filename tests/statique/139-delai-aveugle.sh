# A state is ASKED of its authority, never GUESSED with a delay. A bare `sleep N` outside a loop (« the window is
# surely there after 0.3 s ») is a guess: on a slow VM it is false, the next gesture lands on nothing and the red
# accuses the wrong step. Allowed: a sleep INSIDE a loop that asks the authority each turn (`until <test>; do sleep`),
# or a time the operation itself owns, written `# DECLARED time: <why no event exists>` on the same line.
# RATCHET 139-delai-aveugle.cliquet: the number of blind delays only GOES DOWN (10/12/2026: 50 found, debt in
# tests/banc/a-faire.txt). Replace one by `attendre "<authority>"`, then write the new number.
# couvre: *.sh tests/statique/139-delai-aveugle.cliquet
# sabotage: a blind sleep added to a route ; a blind sleep hidden behind a DECLARED on another line ; the ratchet left above the count
. "$(dirname "$0")/commun.sh"
d=$(mktemp -d)
# compter <file>... : one line per blind sleep (file:line). Loop depth = `do` opened, `done` closed (words, outside
# comments and quotes are not parsed: a `do`/`done` inside a string would shift it, none exists today).
compter() {
  LC_ALL=C awk '
    FNR == 1 { prof = 0 }
    {
      l = $0; sub(/^[ \t]*#.*/, "", l); declare = (l ~ /# DECLARED time: /); sub(/[ \t]#.*$/, "", l)
      n = split(l, w, /[ \t;&|(){}]+/); ouvre = 0
      for (i = 1; i <= n; i++) {
        if (w[i] == "do") { prof++; ouvre = 1 }
        else if (w[i] == "done") { if (prof > 0) prof-- }
        else if (w[i] == "sleep" && w[i + 1] ~ /^[0-9]+(\.[0-9]+)?$/ && prof == 0 && !declare && !ouvre) print FILENAME ":" FNR
      }
    }' "$@"
}
fichiers() { find "$1" -name '*.sh' -not -path '*/.git/*' -not -path "$1/tests/statique/*" | sort; }
r=$(compter $(fichiers "$racine") | sed "s|$racine/||")
n=$(printf '%s' "$r" | grep -c .)
plafond=$(cat "$racine/tests/statique/139-delai-aveugle.cliquet")
if [ "$n" -gt "$plafond" ]; then ko "blind delays: $n > ratchet $plafond (ask the authority: attendre \"…\", or # DECLARED time: <why>): $(echo "$r" | tr '\n' ' ' | cut -c1-900)"
elif [ "$n" -lt "$plafond" ]; then ko "blind delays: $n < ratchet $plafond: write $n into tests/statique/139-delai-aveugle.cliquet"
else ok "blind delays: $n, at the ratchet (only goes down)"; fi
# Sabotages and controls on tiny scripts.
printf 'a\nsleep 0.3; wtype -k Escape\n' > "$d/s1.sh"
[ "$(compter "$d/s1.sh")" = "$d/s1.sh:2" ] && ok "seen red: a blind sleep" || ko "guard BLIND: bare sleep not counted"
printf 'until x; do sleep 0.1; done\nwhile :; do\n  sleep 1\ndone\nsleep 2   # DECLARED time: video length\n' > "$d/c1.sh"
[ -z "$(compter "$d/c1.sh")" ] || ko "control: a polling loop or a declared time is accused ($(compter "$d/c1.sh"))"
printf '# DECLARED time: elsewhere\nsleep 2\n' > "$d/s2.sh"
[ -n "$(compter "$d/s2.sh")" ] && ok "seen red: a DECLARED on another line covers nothing" || ko "guard BLIND: DECLARED on another line"
[ "$((n + 1))" -gt "$plafond" ] && ok "seen red: one more blind delay passes the ratchet" || ko "ratchet BLIND"
rm -rf "$d"
exit $rouge
