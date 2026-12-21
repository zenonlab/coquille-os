# Restarts of the coquille in the VM routes: FORBIDDEN outside a typed exception. Paid on 29/11: route 31
# restarted it at each attempt, systemd refused to restart it (« start-limit-hit », 5 starts in 10 s) and the
# following routes turned red with no relation to the product. Putting back the wanted state = through the interface, never
# through a restart. TYPED exceptions (closed list, at most one restart each):
#   plantage = the route proves that systemd restarts the killed coquille (20-relance) or that a killed listener leaves nothing
#   (17-dictee).
#   pseudo = the route restarts it under LANGUAGE=qps-ploc then gives the language back (74-pseudo-langue): TWO stop/start pairs, nothing more.
#   arret = the route proves that the coquille's STOP is bounded and closes the running recording (57-arret-enregistrement,
#   02/12: wf-recorder blocked the stop 90 s): ONE `systemctl --user stop coquille` followed by ONE `start`, nothing more.
#   Same rule (one stop, one start) for 69-mode-clair (05/12): the KEPT choice is read again at the core's START, only
#   a real restart proves it.
#   maj = the coquille restarts ITSELF on its replaced program (99-maj-en-direct, 13/12), then ONE restart puts the
#   bench's development program back: one restart at most, counted like « plantage ».
# couvre: tests/vm
# sabotage: a `systemctl --user restart coquille.service` put back in a route ; a 2nd restart in an exception ; a 2nd stop in the « arret » exception, a neighbour service (coquille-nettoyage) that must stay green ; a 3rd stop in the « pseudo » exception
. "$(dirname "$0")/commun.sh"
EXCEPTIONS="17-dictee 20-relance 99-maj-en-direct"
ARRET="57-arret-enregistrement 69-mode-clair"
PSEUDO="74-pseudo-langue"
defauts() {   # defauts <routes folder>: restarts outside an exception, one per line
  # ONE awk pass over every route (05/12/2026: four greps per route, ~1 000 processes with the sabotages, 4.1 s under
  # the bench's load). Same counts as before: comment lines skipped, a line counted once, messages unchanged.
  LC_ALL=C awk -v exc=" $EXCEPTIONS " -v arret=" $ARRET " -v pseudo=" $PSEUDO " '
    function fin() {
      if (p == "") return
      if (index(arret, " " p " ")) {
        if (!(a <= 1 && a == b)) print p ": " a " stop(s), " b " start(s) (exception « arret »: one of each)"
        n -= a + b
      }
      if (index(pseudo, " " p " ")) {
        if (!(a == 2 && b == 2)) print p ": " a " stop(s), " b " start(s) (exception « pseudo »: two of each)"
        n -= a + b
      }
      if (index(exc, " " p " ")) { if (n > 1) print p ": " n " restarts (exception « plantage »: one at most)" }
      else if (n != 0) print p ": restart of the coquille (forbidden: put the state back through the interface)"
    }
    FNR == 1 { fin(); p = FILENAME; sub(/.*\//, "", p); sub(/\.sh$/, "", p); n = a = b = 0 }
    /^[[:space:]]*#/ { next }
    /systemctl --user (restart|stop|start) coquille(\.service)?([^-.[:alnum:]]|$)/ || /^[[:space:]]*p?kill( -[^ ]+)* ("\$\(pgrep -x coquille\)"|"\$avant"|coquille)/ { n++ }
    /systemctl --user stop coquille(\.service)?([^-.[:alnum:]]|$)/ { a++ }
    /systemctl --user start coquille(\.service)?([^-.[:alnum:]]|$)/ { b++ }
    END { fin() }' "$1"/[0-9][0-9]-*.sh
  for e in $EXCEPTIONS; do [ -f "$1/$e.sh" ] || echo "dead exception: $e"; done
}
d=$(defauts "$racine/tests/vm")
[ -z "$d" ] && ok "routes: no restart of the coquille outside the typed exception « plantage »" || ko "restarts: $(echo "$d" | tr '\n' ';')"
t=$(mktemp -d); cp "$racine"/tests/vm/[0-9][0-9]-*.sh "$t/"
printf 'systemctl --user restart coquille.service\n' >> "$t/31-telephone.sh"
[ -n "$(defauts "$t")" ] && ok "restarts guard seen red on a restart" || ko "restarts guard BLIND"
cp "$racine"/tests/vm/31-telephone.sh "$t/"; printf 'kill -9 "$(pgrep -x coquille)"\n' >> "$t/17-dictee.sh"
[ -n "$(defauts "$t")" ] && ok "restarts guard seen red on a 2nd restart in an exception" || ko "restarts guard BLIND (2nd restart)"
cp "$racine"/tests/vm/17-dictee.sh "$t/"; printf 'systemctl --user stop coquille.service\nsystemctl --user start coquille.service\n' >> "$t/57-arret-enregistrement.sh"
[ -n "$(defauts "$t")" ] && ok "restarts guard seen red on a 2nd stop (exception « arret »)" || ko "restarts guard BLIND (2nd stop)"
# A NEIGHBOUR service (coquille-nettoyage, 04/12) is not the coquille: the guard lets it pass (false red of 04/12).
cp "$racine"/tests/vm/57-arret-enregistrement.sh "$t/"; printf 'systemctl --user start coquille-nettoyage.service\n' >> "$t/31-telephone.sh"
[ -z "$(defauts "$t")" ] && ok "restarts guard: a neighbour service is not a restart" || ko "restarts guard: neighbour service taken for the coquille"
cp "$racine"/tests/vm/31-telephone.sh "$t/"; printf 'systemctl --user stop coquille.service
' >> "$t/74-pseudo-langue.sh"
[ -n "$(defauts "$t")" ] && ok "restarts guard seen red on a 3rd stop (exception « pseudo »)" || ko "restarts guard BLIND (3rd stop, pseudo)"
rm -rf "$t"
for e in $ARRET $PSEUDO; do [ -f "$racine/tests/vm/$e.sh" ] || ko "exception « arret » or « pseudo » dead: $e"; done
exit $rouge
