"""Every interleaving of the coquille build zone's protocol, read from the REAL scripts (20/12/2026, guard 182).

Why: the zone is shared by two processes that never talk to each other: a build (coquille/outils/compiler.sh) and a
give-back (`chantier.sh rendre`, run by the memory door whenever a request waits for room). Their bugs are ORDER bugs:
on 18/12 a lock was added after `monter`, and for two days nothing showed that a give-back falling between the two made
cargo rebuild 82 crates (pass 1797799739). A test of one run never sees that; trying EVERY interleaving does, in
milliseconds. Like ctxroute's case corpus, nobody has to think of the bad timing: the explorer tries them all.

How: the build's steps are READ from compiler.sh in their line order (monter, shared lock, restore asked again, hot
copy marker dropped, cargo, marker put back), the give-back's and the restore's guards from chantier.sh. Move a line in a script and
the model moves with it. Then a depth-first search over every interleaving of one build with up to K give-backs,
from four starting zones, checks the invariants below. Exit 0 = all hold, 1 = a violation (with its trace), 2 = the
scripts no longer contain what the model reads (refuse to judge rather than judge a fiction).

Invariants:
  I1 cargo never starts on an EMPTY zone while a hot copy exists (it would rebuild everything, third parties
     included), except after the round bound written in compiler.sh (declared: time, never a wrong build).
  I2 cargo never starts on a HALF zone, and no half zone holding `debug` is ever left for the next build.
  I3 nothing empties the zone while cargo runs.
  I4 a give-back keeps the hot copy only if the zone IS that copy (else a stale ~1 GB copy is restored later).
  I5 a give-back never writes a half zone over the hot copy.
  I6 no step waits on a lock its own process holds (deadlock).
"""
import re
import sys

K_GIVEBACKS = 3


def code_lines(path):
    with open(path, encoding="utf-8") as f:
        return [(i + 1, l.rstrip("\n")) for i, l in enumerate(f) if not l.lstrip().startswith("#")]


def first(lines, needle, start=0):
    for n, l in lines:
        if n > start and needle in l:
            return n, l
    return None, None


def block(lines, start_re, end_re):
    out, inside = [], False
    for _, l in lines:
        if not inside and re.match(start_re, l):
            inside = True
            continue
        if inside and re.match(end_re, l):
            break
        if inside:
            out.append(l)
    return "\n".join(out)


def bounded(lines):
    b = 'flock -w "$ATTENTE_MAX_S" '
    return [(n, re.sub(r' \|\| abandon_verrou [^;]*?(?=;|$)', '', l.replace(b, 'flock '))) for n, l in lines]


def read_scripts(compiler, chantier):
    # A bounded wait (`flock -w "$ATTENTE_MAX_S" … || abandon_verrou`, guard 183) is the same lock for the
    # interleavings: the give-up ends the build UNKNOWN, it never changes who holds the zone.
    c, z = (bounded(code_lines(s)) for s in (compiler, chantier))
    loop, _ = first(c, "while :; do")
    m, _ = first(c, "chantier.sh monter")
    lock, _ = first(c, "flock -s 8")
    q, ql = first(c, "chantier.sh a-restaurer")
    marker_name = None
    for _, l in z:
        mm = re.match(r"^COPIE_A_JOUR=(\S+)$", l)
        if mm:
            marker_name = mm.group(1)
    drop, _ = first(c, 'rm -f "$zone/%s"' % marker_name) if marker_name else (None, None)
    cargo, _ = first(c, "cargo $commande")
    if not (m and cargo):
        return None, "compiler.sh no longer holds `chantier.sh monter` or `cargo $commande`: the model cannot judge"
    bound = None
    if ql:
        b = re.search(r'"\$tour" -lt (\d+)', ql)
        bound = int(b.group(1)) if b else None
    q_releases = False
    if q:
        nxt = [l for n, l in c if q <= n <= q + 1]
        q_releases = any("exec 8>&-" in l for l in nxt) and any("continue" in l for l in nxt) and loop is not None and loop < m
    back, bl = first(c, ': > "$zone/%s"' % marker_name) if marker_name else (None, None)
    had = back and any('[ ! -e "$zone/%s" ] || copie=1' % marker_name in l for n, l in c if drop and n < drop)
    steps = sorted([(n, s) for n, s in [(m, "M"), (lock, "L"), (q, "Q"), (drop, "I"), (cargo, "C"), (back, "R")] if n])
    restaurer = block(z, r"^  restaurer\(\) \{$", r"^  \}$")
    rendre = block(z, r"^rendre\)$", r"^  ;;$")
    flags = {
        "restore_locked": "flock -x 9" in restaurer,
        "restore_recheck": "restauration_due ||" in restaurer,
        "marker_set": bool(marker_name) and ': > "$Z/$COPIE_A_JOUR"' in restaurer,
        "rendre_nb_lock": bool(re.search(r"flock -n -x 8 \|\| .*exit [1-9]", rendre)),
        "rendre_half_check": '-f "$Z/.restauration" ]; then' in rendre.split("tar -cf")[0],
        "rendre_marker_check": '-f "$Z/$COPIE_A_JOUR" ]' in rendre.split("tar -cf")[0],
        "q_releases": q_releases,
        "back_if_had": bool(had and '[ -n "$copie" ]' in bl),
        "back_if_nothing": bool(back and '[ "$unites" = 0 ]' in bl and '[ "$code" -eq 0 ]' in bl),
        "bound": bound,   # None = no re-ask at all: an emptied zone is never excused
    }
    return ([s for _, s in steps], flags), None


def explore(steps, f):
    """DFS over every interleaving. State: (pc, sub, lock, rounds, zone, zver, copy, marker, half_flag, gives, done).
    marker: True = on the zone; "had" = dropped by this build, which found it there; False = absent."""
    seen = set()
    starts = {
        "empty zone, hot copy on D:": (0, 0, None, 1, "E", 0, 0, False, False, 0, False),
        "zone restored from the copy, untouched": (0, 0, None, 1, "F", 0, 0, True, False, 0, False),
        "zone built after its copy": (0, 0, None, 1, "F", 1, 0, False, False, 0, False),
        "zone built, no copy yet": (0, 0, None, 1, "F", 0, None, False, False, 0, False),
    }

    def fail(msg, trace, name):
        return "VIOLATION %s\n  start: %s\n  trace: %s" % (msg, name, " -> ".join(trace))

    def giveback(s):
        pc, sub, lock, rounds, zone, zver, copy, marker, half, gives, done = s
        if lock == "C":   # cargo runs WITHOUT the shared lock: nothing stops the give-back
            return None, "I3 the zone was emptied while cargo ran"
        if lock is not None and f["rendre_nb_lock"]:
            return s, None   # exit 3: a build holds the zone, lease kept
        if zone == "E":
            return s, None   # nothing to give back
        if f["rendre_half_check"] and half:
            pass   # half restored: the copy is never overwritten, the zone is still emptied
        elif f["rendre_marker_check"] and marker is True and copy is not None:
            if not (zone == "F" and zver == copy):
                return None, "I4 the hot copy was kept although the zone is no longer that copy (stale copy on D:)"
        else:
            if zone in ("H", "P"):
                return None, "I5 a half zone was written over the hot copy"
            copy = zver
        return (pc, sub, lock, rounds, "E", zver, copy, False, False, gives + 1, done), None

    def build_step(s):
        """[(new_state, label, violation)]: several when the step may also be killed."""
        pc, sub, lock, rounds, zone, zver, copy, marker, half, gives, done = s
        st = steps[pc]
        nxt = pc + 1
        end = nxt >= len(steps)
        if st == "M" and sub == 1:   # an unlocked restore ends: tar kept writing whatever happened meanwhile
            zone2 = "F" if zone == "H" else "P"
            return [((nxt, 0, lock, rounds, zone2, copy, copy, f["marker_set"], False, gives, end), "monter: restore ends", None)]
        if st == "M":
            due = zone == "E" and copy is not None
            if not due:
                return [((nxt, 0, lock, rounds, zone, zver, copy, marker, half, gives, end), "monter: nothing to restore", None)]
            if f["restore_locked"]:
                if lock is not None:
                    return [(None, "monter", "I6 the restore waits on the zone lock its own build holds (deadlock)")]
                return [((nxt, 0, lock, rounds, "F", copy, copy, f["marker_set"], False, gives, end), "monter: restored under the lock", None),
                        ((nxt, 0, lock, rounds, "E", zver, copy, False, False, gives, True), "monter killed: half zone dropped (demi)", None)]
            return [((pc, 1, lock, rounds, "H", zver, copy, marker, True, gives, False), "monter: restore starts (no lock)", None)]
        if st == "L":
            return [((nxt, 0, "S", rounds, zone, zver, copy, marker, half, gives, end), "flock -s", None)]
        if st == "Q":
            if zone == "E" and copy is not None and f["bound"] is not None and rounds < f["bound"]:
                if f["q_releases"]:
                    return [((steps.index("M"), 0, None, rounds + 1, zone, zver, copy, marker, half, gives, False), "a-restaurer: given back meanwhile, round again", None)]
                return [((steps.index("M"), 0, lock, rounds + 1, zone, zver, copy, marker, half, gives, False), "a-restaurer: round again, lock kept", None)]
            return [((nxt, 0, lock, rounds, zone, zver, copy, marker, half, gives, end), "a-restaurer: zone in place", None)]
        if st == "I":
            return [((nxt, 0, lock, rounds, zone, zver, copy, "had" if marker is True else marker, half, gives, end), "marker dropped", None)]
        if st == "C":
            if sub == 0:
                if zone in ("H", "P"):
                    return [(None, "cargo", "I2 cargo started on a half zone")]
                if zone == "E" and copy is not None and (f["bound"] is None or rounds < f["bound"]):
                    return [(None, "cargo", "I1 cargo started on an emptied zone though the hot copy exists (everything rebuilt)")]
                return [((pc, 1, "C" if lock is None else lock, rounds, zone, zver, copy, marker, half, gives, False), "cargo starts", None)]
            lk = None if lock == "C" else lock
            kept = marker if marker is True or not f["back_if_nothing"] else False   # rebuilt units: never put back
            ends = [((nxt, 0, lk, rounds, "F", max(zver, copy or 0) + 1, copy, kept, half, gives, end), "cargo ends (zone written)", None)]
            if zone == "F":   # nothing to rebuild: the zone stays what it was
                ends.append(((nxt, 0, lk, rounds, zone, zver, copy, marker or "nothing", half, gives, end), "cargo ends (nothing rebuilt)", None))
            return ends
        if st == "R":
            put = marker == "had" or (marker is not False and not f["back_if_had"])
            return [((nxt, 0, lock, rounds, zone, zver, copy, True if put else False, half, gives, end), "marker put back" if put else "marker left off", None)]
        raise AssertionError(st)

    count = 0
    for name, s0 in starts.items():
        stack = [(s0, ["start"])]
        while stack:
            s, trace = stack.pop()
            if s in seen:
                continue
            seen.add(s)
            count += 1
            pc, sub, lock, rounds, zone, zver, copy, marker, half, gives, done = s
            if done:
                lock = None
                s = (pc, sub, None, rounds, zone, zver, copy, marker, half, gives, done)
                if zone == "P":
                    return count, fail("I2 a half zone holding debug is left for the next build (never restored again)", trace, name)
            if not done:
                for ns, label, bad in build_step(s):
                    if bad:
                        return count, fail(bad, trace + [label], name)
                    stack.append((ns, trace + [label]))
            if gives < K_GIVEBACKS:
                ns, bad = giveback(s)
                if bad:
                    return count, fail(bad, trace + ["give-back"], name)
                if ns != s:
                    stack.append((ns, trace + ["give-back"]))
    return count, None


def main():
    if len(sys.argv) != 3:
        print("usage: zone-modele.py <compiler.sh> <chantier.sh>")
        return 2
    read, why = read_scripts(sys.argv[1], sys.argv[2])
    if read is None:
        print("REFUSED: " + why)
        return 2
    steps, flags = read
    count, bad = explore(steps, flags)
    if bad:
        print(bad)
        print("  build steps read: %s ; %s" % (" ".join(steps), " ".join("%s=%s" % kv for kv in sorted(flags.items()))))
        return 1
    print("zone model: %d states, every interleaving of a build with up to %d give-backs holds I1-I6 (steps %s)"
          % (count, K_GIVEBACKS, " ".join(steps)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
