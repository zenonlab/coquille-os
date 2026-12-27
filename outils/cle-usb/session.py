"""THE FIRST SESSION OF THE WINDOW'S PC, played like its owner would (outils/essayer-session.sh, 27/12/2026).

The key's six questions with the owner's name, the first login, the password the first startup asks to read Windows, then
the wait for the environment. What happens inside is told by session-suite.sh, in a folder both sides see.
Usage: MOTDEPASSE=... python session.py <qmp socket> <folder of the pictures> <folder shared with the PC> <user>
"""

import importlib.util
import os
import sys
import time

LIMIT = 5400  # seconds for the whole environment: 611 measured in a virtual PC on 23/12/2026, projects and downloads aside
SILENCE = 300  # seconds without a sign of life that end the wait: the longest seen is 25 s (27/12/2026, the six stages)
MOVED = 1 << 20  # bytes written on its disk that count as one: a copy or a build says nothing for minutes, and writes
INSIDE = "/srv"  # where the shared folder is laid inside; never /mnt, which holds Windows' own folders

sys.dont_write_bytecode = True  # its compiled copy names this PC's folders: one was committed (27/12/2026)
spec = importlib.util.spec_from_file_location("essai", os.path.join(os.path.dirname(os.path.abspath(__file__)), "essai.py"))
essai = importlib.util.module_from_spec(spec)
spec.loader.exec_module(essai)


def told(folder):
    try:
        with open(folder + "/etat", encoding="utf-8") as f:
            return f.read().split()
    except FileNotFoundError:
        return []


def signs(pc, folder):
    """What moves while the environment comes over: the length of its journal, the bytes the PC wrote on its disks."""
    try:
        said = os.path.getsize(folder + "/suivi.log")
    except FileNotFoundError:
        said = 0
    return said, sum(d["stats"]["wr_bytes"] for d in pc.ask("query-blockstats"))


def blocked(folder):
    """The last line said and the programs still alive (told by session-suite.sh): what to look at first."""
    said = []
    for f in ("suivi.log", "vivants"):
        try:
            with open(f"{folder}/{f}", encoding="utf-8", errors="replace") as h:
                said.append(h.read().strip())
        except FileNotFoundError:
            said.append("")
    return f"last line: {(said[0].splitlines() or ['none'])[-1]}\nstill running:\n{said[1] or 'unknown'}"


def wait_told(pc, folder, words, limit, name):
    """Until the inside says one of the words; a picture every two minutes, so that a still screen is seen at once.
    Ended early when nothing is said nor written for SILENCE: 5400 s waited in front of a blocked program tell nothing more."""
    start = shown = alive = time.monotonic()
    said, wrote = signs(pc, folder)
    while time.monotonic() - start < limit:
        for w in words:
            if w in told(folder):
                return w
        if time.monotonic() - shown > 120:
            shown = time.monotonic()
            pc.picture(name)
        s, w = signs(pc, folder)
        if s != said or w - wrote >= MOVED:
            said, wrote, alive = s, w, time.monotonic()
        elif time.monotonic() - alive > SILENCE:
            pc.picture("RED-" + name)
            raise SystemExit(f"SESSION RED: {name}: nothing said nor written for {SILENCE} s, {blocked(folder)}")
        time.sleep(1)  # DECLARED time: a file written by another PC gives no event through the shared folder
    pc.picture("RED-" + name)
    raise SystemExit(f"SESSION RED: {name}: not over in {limit} s, {blocked(folder)}")


def main():
    path, pictures, folder, user = sys.argv[1:5]
    password = os.environ["MOTDEPASSE"]
    pc = essai.Pc(path, pictures)
    essai.answer(pc, user, password)
    pc.press("ret")
    essai.log_in(pc, password)
    # The second console: a text login, then the follower, started before the password is given.
    pc.press("ctrl", "alt", "f2")
    pc.until("second console", 30, lambda: None if pc.drawn() else pc.band(0, 20), pc.settled)
    for line in (user, password, f"sudo mount -t 9p -o trans=virtio echange {INSIDE}", password, f"sudo sh {INSIDE}/suite.sh {user}"):
        pc.write(line, "fr")
        pc.press("ret")
        time.sleep(4)  # DECLARED time: a console prints when it wants; what counts is told in the shared folder, below
    pc.picture("follower")
    wait_told(pc, folder, ("PASSWORD",), 300, "password-asked")
    pc.press("ctrl", "alt", "f1")
    pc.until("session again", 30, pc.drawn, pc.settled)
    pc.picture("password-asked")
    pc.write(password, "fr")
    pc.press("ret")
    t = time.monotonic()
    if wait_told(pc, folder, ("DONE", "FAILED"), LIMIT, "environment") == "FAILED":
        raise SystemExit(f"SESSION RED: the environment did not come through: {pictures}/suivi.log")
    print(f"SESSION OK environment brought over in {time.monotonic() - t:.0f} s", flush=True)


if __name__ == "__main__":
    main()
