#!/bin/sh
# THE FAILED-PASSWORD COUNTER NEVER CROSSES A ROUTE (12/12/2026): routes type wrong passwords on purpose; pam_faillock
# adds them up (3 in 15 min = account locked 10 min), so route 40 saw the RIGHT password refused and the next routes'
# SSH logins were refused (sshpass code 5). tests/vm/commun.sh MUST reset it before each route (outside a comment,
# with a ko when the reset fails) and the EXIT epilogue of tests/vm/lancer.sh MUST reset it after each route.
# couvre: tests/vm/commun.sh tests/vm/lancer.sh
# sabotage: reset removed from commun.sh ; reset without ko ; reset removed from the epilogue
. "$(dirname "$0")/commun.sh"
d=$(mktemp -d)
fautes() {   # fautes <commun.sh> <lancer.sh>
  grep -v '^[[:space:]]*#' "$1" | grep -q '^sudo -n faillock --user "\$(id -un)" --reset || ko ' \
    || echo "commun.sh: counter not reset before the route (with its ko)"
  grep -v '^[[:space:]]*#' "$2" | grep '_epilogue() {' | grep -q 'faillock --user \\"\\$(id -un)\\" --reset' \
    || echo "lancer.sh: epilogue does not reset the counter"
  true
}
C="$racine/tests/vm/commun.sh"; L="$racine/tests/vm/lancer.sh"
f=$(fautes "$C" "$L")
[ -z "$f" ] && ok "failed-password counter reset before and after each route" || ko "$(echo "$f" | tr '\n' ';')"
a=""
s() { [ -n "$1" ] || a="$a [$2]"; }
sed '/^sudo -n faillock/d' "$C" > "$d/c"; s "$(fautes "$d/c" "$L")" "reset removed from commun.sh"
sed 's/^\(sudo -n faillock --user "$(id -un)" --reset\) ||.*/\1/' "$C" > "$d/k"; s "$(fautes "$d/k" "$L")" "reset without ko"
sed 's/sudo -n faillock --user \\"\\$(id -un)\\" --reset; //' "$L" > "$d/l"; s "$(fautes "$C" "$d/l")" "reset removed from the epilogue"
rm -rf "$d"
[ -z "$a" ] && ok "sabotages seen red" || ko "sabotage not seen:$a"
exit $rouge
