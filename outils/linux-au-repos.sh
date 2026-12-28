#!/bin/sh
# DOES ANYTHING RUN IN THIS LINUX THAT SOMEBODY WOULD LOSE? Asked by Windows before it stops an idle WSL to give a waiting job its
# memory (outils/disque-wsl.ps1, Stop-LinuxLibre). Usage (root, inside WSL): sh outils/linux-au-repos.sh
#   « IDLE », code 0: nothing runs, the build zone was given back (its hot copy kept on D:)
#   « BUSY: <what> », code 1: left alone
# 🛑 Asked of the system, never a list of programs: a job started here is a TRANSIENT unit (bench, queue, virtual PC, container,
#    build under a ceiling), a program somebody left running is a process outside systemd's units or under a login shell.
# 🛑 The build zone is the one lease that gives itself back: its own command refuses while a build holds it (code 3).
set -u
cd "$(dirname "$0")/.." || exit 1
. coquille/outils/lieux.sh
occupe() { echo "BUSY: $*"; exit 1; }
# laisses <own session id>: stdin « <sid> <cgroup> <command> » per process, prints what somebody left running. WSL makes one login
# of its own at start (login, its shell): those two alone are nobody's work.
laisses() {
  awk -v moi="$1" '$1 == moi || $3 == "/init" { next }
    $2 ~ /\/non-systemd/ { print "process " $3; next }
    $2 ~ /\/session-[^\/]*[.]scope$/ && ++n[$2] > 2 { print "login session program " $3 }'
}
# unites <folder of transient units>: the names of the jobs there, the lease and WSL's own login session left out.
unites() {
  for u in "$1"/*; do
    u=${u##*/}
    case $u in '*'|*.d|chantier-bail.service|session-*.scope) ;; *) echo "$u" ;; esac
  done
}
[ "$ATELIER" = wsl ] || occupe "this Linux is no guest of Windows"
for d in "" $(find /run/user -maxdepth 1 -mindepth 1 2>/dev/null); do
  for u in $(unites "${d:-/run}/systemd/transient"); do
    [ -z "$d" ] || occupe "user unit $u"
    case $(systemctl show -p ActiveState --value "$u") in inactive|failed|'') ;; *) occupe "unit $u" ;; esac
  done
done
v=$(ps -eo sid=,cgroup=,args= | sed 's/^ *//' | laisses "$(ps -o sid= -p $$ | tr -d ' ')" | sed -n 1p)
[ -z "$v" ] || occupe "$v"
env "BIBLIOTHEQUES=${BIBLIOTHEQUES:-$BIBLIOTHEQUES_MACHINE}" sh coquille/outils/chantier.sh rendre >&2 || occupe "a build holds its zone"
systemctl stop chantier-bail.service 2>/dev/null
echo IDLE
