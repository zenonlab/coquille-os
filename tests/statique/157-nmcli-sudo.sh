# A VM route that WRITES a NetworkManager connection (add, up, down, modify, delete) runs it through `sudo -n`: the bench's
# SSH session is no active seat, polkit refuses it with « Insufficient privileges ». Paid on 14/12/2026: route 91 red
# twice (« no address », then the cause quoted: Insufficient privileges), the VPN routes already did it right.
# couvre: tests/vm
# sabotage: a route line `nmcli connection add …` without sudo ; a route `connection add` without connection.autoconnect no
. "$(dirname "$0")/commun.sh"
fautes() { grep -HnE '(^|[;&|({[:space:]])nmcli([[:space:]]+-[^[:space:]]+([[:space:]]+[0-9]+)?)*[[:space:]]+(c|con|connection)[[:space:]]+(add|up|down|modify|delete|del)([[:space:]]|$)' "$@" | grep -vE 'sudo -n nmcli|^[^:]*:[0-9]+:[[:space:]]*#'; }
f=$(fautes "$racine"/tests/vm/[0-9][0-9]-*.sh)
[ -z "$f" ] && ok "routes: every NetworkManager connection change goes through sudo -n" || ko "nmcli connection change without sudo -n (polkit refuses the SSH session): $f"
t=$(mktemp -d); printf 'nmcli connection add type bluetooth con-name x\n' > "$t/91-x.sh"; printf 'x && nmcli --wait 10 connection up x\n' > "$t/92-y.sh"
[ "$(fautes "$t"/*.sh | wc -l)" = 2 ] && ok "nmcli sudo guard seen red on sabotage (add, and up after &&)" || ko "nmcli sudo guard BLIND"
printf 'sudo -n nmcli connection add x\n# nmcli connection add in a comment\nnmcli -g IP4.ADDRESS connection show x\n' > "$t/93-z.sh"
[ -z "$(fautes "$t/93-z.sh")" ] && ok "nmcli sudo guard quiet on sudo, a comment and a read" || ko "nmcli sudo guard false positive: $(fautes "$t/93-z.sh")"
# 15/12/2026 pass 1797329539 (route 91): `connection add` leaves autoconnect ON, NetworkManager connects at once, the
# route's `connection up` races it on the same link (two BNEP connects, « Source CID already allocated »). A connection
# a route creates carries `connection.autoconnect no` ON ITS `add` LINE: one connect, the route's.
auto() { grep -HnE 'nmcli[^#]*[[:space:]](c|con|connection)[[:space:]]+add([[:space:]]|$)' "$@" | grep -vE 'connection\.autoconnect no|^[^:]*:[0-9]+:[[:space:]]*#'; }
f=$(auto "$racine"/tests/vm/[0-9][0-9]-*.sh)
[ -z "$f" ] && ok "routes: every connection a route creates has autoconnect off (one connect, the route's)" || ko "nmcli connection add without connection.autoconnect no (NetworkManager races the route's up): $f"
printf 'sudo -n nmcli connection add type bluetooth con-name x bluetooth.type panu\n' > "$t/94-a.sh"
printf 'sudo -n nmcli connection add type bluetooth con-name x connection.autoconnect no\n' > "$t/95-b.sh"
[ "$(auto "$t/94-a.sh" | wc -l)" = 1 ] && [ -z "$(auto "$t/95-b.sh")" ] && ok "autoconnect guard seen red on sabotage, quiet on the right form" || ko "autoconnect guard BLIND or false positive"
rm -rf "$t"
exit $rouge
