#!/bin/sh
# In the bench VM, on a machine that built it from nothing (tests/ci/file-de-fond.sh poses): waits until the graphical
# session that vm_session.sh logs in and vm_theme.sh restarts ANSWERS (compositor, then coquille on the bus). Without
# it the programme step restarted a coquille with no session to live in (GitHub run 51083087983, 22/12/2026:
# « service: failed »). Bound 90 s (first start of Hyprland in software rendering on a slow machine), always asked.
export XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus
repond() { busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Pieces > /dev/null 2>&1; }
n=0; until repond || [ "$n" -ge 450 ]; do sleep 0.2; n=$((n + 1)); done
[ "$n" -lt 450 ] && { echo "desktop ready ($((n / 5)) s)"; exit 0; }
echo "ROUGE: the desktop does not answer after 90 s (active terminal: $(cat /sys/class/tty/tty0/active); coquille.service: $(systemctl --user is-active coquille.service)); end of Hyprland's output, then the coquille's journal:"
tail -n 20 /tmp/hypr.log
journalctl --user -u coquille.service -n 15 -o cat --no-pager
exit 1
