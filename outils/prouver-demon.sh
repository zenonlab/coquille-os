#!/bin/sh
# Proof (goal of 01/12, step 3): the ctxroute daemon is RESTARTED by its Linux supervisor (user systemd socket
# placed by ctxroute-rs/service/install-linux.sh, through outils/repliquer.sh). Kills the daemon (kill -9), then requires that a
# new call gets its answer AND that a NEW process serves. User, never root. Code 0 = green.
# Proven in the preview VM on 01/12: 200, pid 7799 killed, 200, pid 7820.
set -u
systemctl --user show-environment >/dev/null 2>&1 || { echo "NOT MEASURED: no user systemd session"; exit 78; }
a=$(systemctl --user show -p Listen --value ctxroute-http.socket | awk 'NR==1{print $1}')
[ -n "$a" ] || { echo "ROUGE: socket ctxroute-http missing"; exit 1; }
appel() { curl -s -o /dev/null -w "%{http_code}" -m 5 "http://$a/"; }
pid() { systemctl --user show -p MainPID --value ctxroute-http.service; }
[ "$(appel)" = 200 ] || { echo "ROUGE: first call without an answer ($a)"; exit 1; }
p1=$(pid); [ "$p1" != 0 ] || { echo "ROUGE: no daemon after the first call"; exit 1; }
kill -9 "$p1"
# Death OBSERVED (the kernel knows), never an assumed delay.
while kill -0 "$p1" 2>/dev/null; do :; done
[ "$(appel)" = 200 ] || { echo "ROUGE: the killed daemon was not restarted ($a)"; exit 1; }
p2=$(pid)
[ "$p2" != 0 ] && [ "$p2" != "$p1" ] || { echo "ROUGE: no new daemon (before $p1, after $p2)"; exit 1; }
echo "VERT: ctxroute daemon killed (pid $p1) then restarted by systemd at the first call (pid $p2)"
