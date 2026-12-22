# A FROZEN VM IS ASKED TO ITS KERNEL (22/12/2026): `fige` of tests/vm/lancer.sh tells a frozen VM (INCONNU, replayed)
# from a real red. Broken for a day without a word (e4c7f8c): `sh "$ssh""c=..."`, the space lost, so the script and its
# command were ONE file name nobody has: never frozen, every freeze a false red. The line is EXECUTED here, never read.
# couvre: tests/vm/lancer.sh
# sabotage: the script and its command glued into one word
# sabotage: a journal with no freeze (must not be called frozen)
. "$(dirname "$0")/commun.sh"
t=$(mktemp -d); mkdir "$t/bin"
printf '#!/bin/sh\nexit 0\n' > "$t/bin/assay"
# The VM: its command runs here, its `sudo` answers with the kernel journal in $JOURNAL.
printf '#!/bin/sh\necho "$JOURNAL"\n' > "$t/bin/sudo"
printf 'sh -c "$(printf %%s "$1" | sed "s|/tmp/banc-curseur|%s/curseur|")"\n' "$t" > "$t/ssh.sh"
echo here > "$t/curseur"; chmod +x "$t/bin/assay" "$t/bin/sudo"
gele() {  # $1 launcher, $2 kernel journal: the launcher's own `fige`, run
  { sed -n '/^fige() {/p' "$1"; echo 'fige 1 25000 60000'; } > "$t/essai.sh"
  JOURNAL=$2 ssh="$t/ssh.sh" PATH="$t/bin:$PATH" sh "$t/essai.sh" > /dev/null 2>&1
}
l=$racine/tests/vm/lancer.sh; blocage='watchdog: BUG: soft lockup - CPU#1 stuck for 26s!'
gele "$l" "$blocage" && ok "frozen VM: a freeze in the kernel journal is seen" \
  || ko "frozen VM: a freeze in the kernel journal is NOT seen (every freeze a false red)"
gele "$l" 'usb 1-1: new device' && ko "frozen VM: called frozen with no freeze in the journal" \
  || ok "frozen VM: no freeze in the journal, the red stays"
sed 's/sh "$ssh" "c=/sh "$ssh""c=/' "$l" > "$t/colle.sh"
gele "$t/colle.sh" "$blocage" && ko "guard BLIND: script and command glued" \
  || ok "frozen VM guard seen red on script and command glued"
rm -rf "$t"
exit $rouge
