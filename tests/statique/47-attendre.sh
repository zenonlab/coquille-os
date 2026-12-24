# `attendre` (tests/vm/commun.sh) NEVER replays a command that succeeded: an action (click by name, toggle)
# left twice (30/11/2026: « Compte suivant » ×2 at 24 ms, route 51 red, toggles cancelled). Here: the real
# function, extracted from commun.sh, plays a command that counts its runs.
# The preparation has ONE wait of its own (tests/vm/ecran2.sh), judged by the same cases through preparer.sh's `attendre`.
# couvre: tests/vm/commun.sh tests/vm/ecran2.sh tests/vm/preparer.sh
# sabotage: the old ending that replays the command to give back its code; the ceiling counted in tries only
. "$(dirname "$0")/commun.sh"
k=$(memo_cle "$racine/tests/vm/commun.sh" "$racine/tests/vm/ecran2.sh" "$racine/tests/vm/preparer.sh")
if memo_lire 47-attendre "$k" > /dev/null; then ok "attendre: kept verdict (same route helpers)"; exit $rouge; fi
t=$(mktemp -d)
cas_attendre() {   # cas_attendre <commun.sh>
  sed -n '/^attendre() {/,/; }$/p' "$1" > "$t/f.sh"
  juger_attendre
}
cas_preparation() {   # cas_preparation <ecran2.sh>: its wait, called by the line preparer.sh really has
  { sed -n '/^_e2_attendre() {/,/; }$/p' "$1"; grep '^attendre() {' "$racine/tests/vm/preparer.sh"; } > "$t/f.sh"
  juger_attendre
}
juger_attendre() {   # the wait of $t/f.sh, played
  [ -s "$t/f.sh" ] || { echo "fonction attendre introuvable"; return; }
  ( rouge=0; . "$t/f.sh"; : > "$t/n"; attendre "echo x >> $t/n" 5; [ "$(wc -l < "$t/n")" = 1 ] || echo "successful command played $(wc -l < "$t/n") times" )
  ( rouge=0; . "$t/f.sh"; : > "$t/n"; attendre "echo x >> $t/n; [ \$(wc -l < $t/n) -ge 3 ]" 20; [ "$(wc -l < "$t/n")" = 3 ] || echo "success at the 3rd try played $(wc -l < "$t/n") times" )
  ( rouge=0; . "$t/f.sh"; attendre false 2 ) && echo "failure given back as a success"
  # A SLOW command: here each try costs 1 s of the shell's own clock (nothing really waits). 1 s asked = 3 s at most.
  ( rouge=0; . "$t/f.sh"; sleep() { SECONDS=$((SECONDS + 1)); }; : > "$t/n"; attendre "echo x >> $t/n; false" 10
    [ "$(wc -l < "$t/n")" -le 4 ] || echo "slow command: a wait of 1 s played $(wc -l < "$t/n") tries of 1 s" )
}
f="$racine/tests/vm/commun.sh"
[ -z "$(cas_attendre "$f")" ] && ok "attendre: a successful command is played only once, failure stays a failure" || ko "attendre: $(cas_attendre "$f" | tr '\n' ';')"
e="$racine/tests/vm/ecran2.sh"
[ -z "$(cas_preparation "$e")" ] && ok "preparation: its wait follows the same rules" || ko "preparation: its wait: $(cas_preparation "$e" | tr '\n' ';')"
sed 's/ || \[ "$SECONDS" -ge "$_e2fin" \]//' "$e" > "$t/essais2.sh"
case "$(cas_preparation "$t/essais2.sh")" in "slow command: "*) ok "preparation: guard seen red on a ceiling counted in tries only" ;; *) ko "preparation: guard BLIND to a ceiling counted in tries only" ;; esac
# Sabotage : l'ancienne version (until … done; sh -c "$1").
printf '%s\n' 'attendre() { _a_n=0; _a_m=${2:-50}; until sh -c "$1" >/dev/null 2>&1 || [ $_a_n -ge "$_a_m" ]; do sleep 0.1; _a_n=$((_a_n+1)); done; sh -c "$1" >/dev/null 2>&1; }' > "$t/ancien.sh"
[ -n "$(cas_attendre "$t/ancien.sh")" ] && ok "attendre guard seen red on the old ending (action played twice)" || ko "attendre guard BLIND"
sed 's/ || \[ "$SECONDS" -ge "$_a_fin" \]//' "$f" > "$t/essais.sh"
case "$(cas_attendre "$t/essais.sh")" in "slow command: "*) ok "attendre guard seen red on a ceiling counted in tries only" ;; *) ko "attendre guard BLIND to a ceiling counted in tries only" ;; esac
rm -rf "$t"
[ "$rouge" = 0 ] && memo_garder 47-attendre "$k" vert
exit $rouge
