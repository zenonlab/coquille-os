# couvre: coquille/src/tor.rs coquille/torrc coquille/coquille-tor.service coquille/src/switches.rs coquille/src/settings/network_private_piece.rs coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs coquille/src/settings/vpn coquille/src/settings/common.slint
# plafond: 60
# --- Tor (goal 2026-12-05, doc coquille-tor.md): OFF by default; on in Settings > Private network, the C tor client
# runs as a user service with SOCKS on 127.0.0.1:9050 ONLY. Proof of a real exit: check.torproject.org says IsTor
# through the SOCKS port; off again: 0 tor process, port closed, nothing goes out through it.
# Delivered state = off (choice file absent, service stopped): given back at the end. The data directory (consensus
# cache, written and bounded by tor) is kept: the next start does not download the whole directory again.
conf=$HOME/.config/coquille/tor.conf
rm -f "$conf"; systemctl --user stop coquille-tor.service 2>/dev/null
! pgrep -x tor >/dev/null && [ -z "$(ss -Hltn 'sport = :9050')" ] && vert "tor: off by default, no tor process, SOCKS port closed" || ko "tor: running by default ($({ pgrep -ax tor; } 2>&1 | extrait '' 3) $({ ss -Hltn 'sport = :9050'; } 2>&1 | extrait '' 3))"
t=$(date +%s)
ouvrir reglages vpn-parefeu
cliquer_nom coquille-reglages "Réseau Tor"
# Bootstrap = the Tor network answers (distant): bounded at 30 s, said with the last journal line when it fails.
attendre "grep -qx 'actif = oui' $conf" && attendre "journalctl --user -u coquille-tor --since @$t -o cat --no-pager | grep -q 'Bootstrapped 100%'" 300 \
  && vert "tor: switched on, bootstrapped in $(( $(date +%s) - t )) s" \
  || ko "tor: never bootstrapped ($({ journalctl --user -u coquille-tor --since @$t -n 3 -o cat --no-pager 2>&1 | tr '\n' ' '; } 2>&1 | extrait '' 3))"
[ "$(ss -Hltn 'sport = :9050' | awk '{print $4}')" = 127.0.0.1:9050 ] && vert "tor: SOCKS on loopback only" || ko "tor: SOCKS listens elsewhere ($({ ss -Hltn 'sport = :9050' | tr '\n' ' '; } 2>&1 | extrait '' 3))"
# socks5h: the NAME goes to Tor (SafeSocks refuses an address resolved locally). --max-time = distant network bound.
# The EXIT relay is a stranger picked at random (14/12: answer '' in 1 s; 17/12, pass 1797551746: « TLS connect error:
# unexpected eof », the exit dropped the stream). A Tor client meets a bad exit by taking ANOTHER circuit (Tor Browser:
# « New circuit for this site »): a new SOCKS user name = a new circuit (IsolateSOCKSAuth, tor's default). Two circuits
# at most, 15 s each (60 s ceiling); red only when both fail, each attempt named. Never the same circuit replayed.
rs=""; ok_tor=""
for circuit in banc-1 banc-2; do
  r=$(curl -sS --max-time 15 --proxy "socks5h://$circuit:x@127.0.0.1:9050" https://check.torproject.org/api/ip 2>&1); cr=$?
  echo "$r" | grep -q '"IsTor":true' && { ok_tor=$circuit; break; }
  rs="$rs [$circuit: curl code $cr, answer '$r']"
done
[ -n "$ok_tor" ] && vert "tor: real exit through the Tor network (check.torproject.org: IsTor, circuit $ok_tor${rs:+, after$rs})" \
  || ko "tor: no exit through Tor on two circuits ($rs; tor: $({ journalctl --user -u coquille-tor --since @$t -o cat --no-pager; } 2>&1 | extrait '' 3))"
cliquer_nom coquille-reglages "Réseau Tor"
attendre "grep -qx 'actif = non' $conf" && attendre "! pgrep -x tor >/dev/null" 50 && [ -z "$(ss -Hltn 'sport = :9050')" ] \
  && vert "tor: switched off, 0 tor process, SOCKS port closed" || ko "tor: the switch does not stop it ($({ pgrep -ax tor; } 2>&1 | extrait '' 3))"
curl -s --max-time 3 --socks5-hostname 127.0.0.1:9050 https://check.torproject.org/api/ip >/dev/null; c=$?
# curl 7 = connection refused, 97 = SOCKS proxy handshake failed: nothing goes out through Tor any more.
{ [ "$c" = 7 ] || [ "$c" = 97 ]; } && vert "tor: nothing goes out through it once off (curl code $c)" || ko "tor: still answers once off (curl code $c)"
fermer_ouverte coquille-reglages
rm -f "$conf"
