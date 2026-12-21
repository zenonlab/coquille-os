#!/usr/bin/env python3
"""Every interleaving of a VM player with the two scripts that STOP the bench VM, read from the real scripts.

Operator, 2026-12-20: « never a regression again, I cannot count on my memory ». The bench VM has ONE player at a
time (lock $VERROU_VM: lancer.sh, vm_run.sh, vm_capture.sh, vm_coquille.sh, vm_emballage.sh, profil.sh). Two scripts
stop it from outside: vm-idle-stop.sh (forge's make-room, idle VM) and tout-verifier.sh (clean rebuild), both through
vm_arreter.sh. Found by this model on 2026-12-20: vm-idle-stop.sh LOOKED at the lock (`flock -n FILE true`: taken and
let go at once) then stopped the VM unlocked, and tout-verifier.sh stopped it bare: a player that took the lock in
between lost its VM mid-play.

Read from the scripts (code lines only, comments dropped):
  idle_holds    vm-idle-stop.sh opens the lock on fd 9 and takes it (`flock -n 9`) BEFORE calling vm_arreter.sh
  idle_looks    vm-idle-stop.sh looks at the lock without keeping it (`flock -n "$VERROU_VM" true`)
  stop_locks    vm_arreter.sh takes the lock (fd 9, handed down or opened) BEFORE it ends the VM
Actors: one player (lock, play, let go), the idle stop, the bare stop (tout-verifier). Invariants:
  V1 the VM is stopped while a player holds the lock and plays on it
  V2 deadlock: someone still has to move and nobody can
Exit: 0 all hold, 1 a violation (with its trace), 2 the scripts could not be read (RED, never green).
Usage: vm-modele.py <vm-idle-stop.sh> <vm_arreter.sh>
"""
import re
import sys


def code(path):
    try:
        with open(path, encoding="utf-8") as f:
            return [l.rstrip("\n") for l in f if not re.match(r"\s*#", l)]
    except OSError as e:
        print(f"vm model: cannot read {path}: {e}")
        sys.exit(2)


def first(lines, pred):
    for i, l in enumerate(lines):
        if pred(l):
            return i
    return None


def read(idle_path, stop_path):
    idle, stop = code(idle_path), code(stop_path)
    call = first(idle, lambda l: "vm_arreter.sh" in l)
    end = first(stop, lambda l: "poweroff" in l or re.search(r"\bkill \"\$p\"", l))
    if call is None or end is None:
        print("vm model: cannot find the stop in the scripts (vm_arreter.sh call, or its poweroff/kill)")
        sys.exit(2)
    opened = first(idle, lambda l: 'exec 9>"$VERROU_VM"' in l)
    taken = first(idle, lambda l: re.search(r"flock -n 9\b", l))
    looks = first(idle, lambda l: re.search(r'flock -n "\$VERROU_VM" true', l))
    lock = first(stop, lambda l: re.search(r"flock( -w \S+)? 9\b", l))
    return {
        "idle_holds": opened is not None and taken is not None and opened <= taken < call,
        "idle_looks": looks is not None and looks < call,
        "stop_locks": lock is not None and lock < end,
    }


def explore(f):
    # state: (player, idle, bare, holder, vm_on)
    #   player: 0 before, 1 holds+plays, 2 done   idle: 0 start, 1 holds, 2 looked (free), 3 stop-waiting, 9 done
    #   bare: 0 start, 1 stop-waiting, 9 done      holder: None | "p" | "i" | "b"
    start = (0, 0, 0, None, True)
    seen, stack, parent = {start}, [start], {start: None}

    def moves(s):
        p, i, b, h, on = s
        out = []
        if p == 0 and h is None:
            # A player starts the VM itself when it is off (vm_demarrer.sh), always under the lock.
            out.append(((1, i, b, "p", True), "player takes the lock, starts the VM if off, plays"))
        if p == 1:
            out.append(((2, i, b, None, on), "player lets go"))
        if i == 0:
            if f["idle_holds"]:
                out.append(((p, 1, b, "i", on), "idle stop takes the lock") if h is None else ((p, 9, b, h, on), "idle stop: lock held, VM kept"))
            elif f["idle_looks"]:
                out.append(((p, 2, b, h, on), "idle stop looks: lock free, let go") if h is None else ((p, 9, b, h, on), "idle stop: lock held, VM kept"))
            else:
                out.append(((p, 3, b, h, on), "idle stop goes to stop"))
        if i in (2, 3):
            if f["stop_locks"]:
                if h is None:
                    out.append(((p, 1, b, "i", on), "vm_arreter.sh takes the lock"))
            else:
                out.append(((p, 9, b, h, False), "idle stop ends the VM"))
        if i == 1:
            out.append(((p, 9, b, None, False), "idle stop ends the VM, lets go"))
        if b == 0:
            out.append(((p, i, 1, h, on), "clean rebuild goes to stop"))
        if b == 1:
            if f["stop_locks"]:
                if h is None:
                    out.append(((p, i, 9, h, False), "clean rebuild ends the VM under the lock"))
            else:
                out.append(((p, i, 9, h, False), "clean rebuild ends the VM"))
        return out

    while stack:
        s = stack.pop()
        p, i, b, h, on = s
        if p == 1 and not on:
            return "V1 the VM was stopped while a player held the lock and played", trace(parent, s)
        nxt = moves(s)
        if not nxt and not (p == 2 and i == 9 and b == 9):
            return "V2 deadlock: someone still has to move and nobody can", trace(parent, s)
        for t, why in nxt:
            if t not in seen:
                seen.add(t)
                parent[t] = (s, why)
                stack.append(t)
    return None, len(seen)


def trace(parent, s):
    out = []
    while parent[s] is not None:
        s, why = parent[s]
        out.append(why)
    return list(reversed(out))


def main():
    if len(sys.argv) != 3:
        print(__doc__.strip().splitlines()[-1])
        return 2
    f = read(sys.argv[1], sys.argv[2])
    bad, info = explore(f)
    if bad:
        print(f"VIOLATION {bad}")
        for step in info:
            print(f"  - {step}")
        return 1
    print(f"vm model: {info} states, every interleaving of a player with the idle stop and the clean rebuild's stop "
          f"holds V1-V2 (idle holds {f['idle_holds']}, stop locks {f['stop_locks']})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
