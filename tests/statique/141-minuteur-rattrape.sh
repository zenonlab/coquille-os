# A user timer with `Persistent=true` CATCHES UP a tick missed while it was off: turning its switch on starts a
# real pass at once. A route that runs that pass ITSELF (the service's ExecStart command, `coquille maj-auto`)
# races with it, and the last writer wins the outcome file (10/12/2026: 94 read « no-news » written by the timer's
# pass in the same second as its own « postponed »). Rule: before running the command, the route stops the timer
# (`systemctl --user stop|disable --now <timer>`), then asks systemd that no pass is running.
# The timers, their services and commands are READ from coquille/*.timer and *.service: a new timer is judged alone.
# couvre: *.timer *.service tests/vm
# sabotage: route 94 without the stop of its timer
. "$(dirname "$0")/commun.sh"
# course <routes dir>: one line per route that runs a persistent timer's command with no stop of that timer before.
course() {
  for t in "$racine"/coquille/*.timer; do
    grep -q '^Persistent=true' "$t" || continue
    n=$(basename "$t"); s="${t%.timer}.service"
    cmd=$(sed -n 's|^ExecStart=/usr/bin/||p' "$s")
    [ -n "$cmd" ] || { echo "$n: no ExecStart=/usr/bin/… in $(basename "$s")"; continue; }
    awk -v cmd="$cmd" -v t="$n" '
      FNR == 1 { stop = 0 }
      /^[[:space:]]*#/ { next }
      index($0, "stop " t) || index($0, "disable --now " t) { stop = 1 }
      # The EXACT pass: the command not followed by another word (`coquille maj-auto sante` is another step).
      (i = index($0, cmd)) && substr($0, i + length(cmd)) !~ /^[ \t]+[a-z]/ && !stop && !seen[FILENAME]++ {
        print FILENAME ":" FNR ": runs `" cmd "` while " t " may catch up (stop it first)"
      }
    ' "$1"/[0-9][0-9]-*.sh
  done
}
d=$(course "$racine/tests/vm")
[ -z "$d" ] && ok "persistent timers: every route that runs their pass stops the timer first" || ko "$(echo "$d" | tr '\n' ';')"
w=$(mktemp -d)
cp "$racine"/tests/vm/[0-9][0-9]-*.sh "$w/"
sed -i '/^systemctl --user stop coquille-maj-auto.timer$/d' "$w/94-maj-reportee.sh"
[ -n "$(course "$w")" ] && ok "seen red: route 94 without the stop of its timer" || ko "guard BLIND (94 without the stop)"
rm -rf "$w"
exit $rouge
