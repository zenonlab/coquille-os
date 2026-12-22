# `borne <seconds> <command...>` (sourced): runs the command; past <seconds> still running, prints WHY it hangs (the
# process tree with what each process waits on, then systemd's pending jobs), ends it and returns 124.
# Why (run 50943210358, 22/12/2026): pacman sat 29 silent minutes inside the .install of zenonlab-outils, cut by the
# workflow's step timeout with nothing to read: a command that never ends MUST leave its evidence, never a bare cut.
# 🛑 The wait is the KERNEL's (`tail --pid`, woken by the exit), bounded by `timeout`: never a sleep loop (guard 139).
borne() {
  b_s=$1; shift
  "$@" &
  b_p=$!
  if ! timeout "$b_s" tail --pid="$b_p" -f /dev/null; then
    echo "ROUGE: still running after ${b_s} s: $*"
    echo "process tree (wchan = what each one waits on):"
    ps -eo pid,ppid,etime,stat,wchan:24,args --forest 2> /dev/null || ps -ef
    echo "systemd pending jobs:"
    systemctl list-jobs --no-pager 2>&1 || true
    pkill -TERM -P "$b_p" 2> /dev/null || true
    kill -TERM "$b_p" 2> /dev/null || true
    return 124
  fi
  wait "$b_p"
}
