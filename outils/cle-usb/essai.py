"""THE INSTALL KEY USED LIKE ITS OWNER WOULD (goal of 23/12/2026), on a virtual PC without network. Started by essai.sh.

Plays the assistant's six questions with REAL keys (QMP input-send-event, one position per character in the layout the
screen has at that moment, asked to xkbcli), waits for the installation, lets the PC restart BY ITSELF with the key
still plugged in (so the default start is proven too), logs in on the welcome screen, then switches the PC off.
A picture of each screen is written: they are LOOKED AT, a machine only judges that each one came.

Waits are asked of the SCREEN (the only thing this PC shows): a band of it changed, then stayed. Polls declared, bounded.
Usage: python essai.py <qmp socket> <folder of the pictures>       exit 0 = the desktop answered to the end
"""

import json
import re
import socket
import struct
import subprocess
import sys
import time
import zlib

LINE = 16  # height of a console line (eurlatgr 8x16)
CURSOR = 32  # lines of dots a blinking text cursor may move without the screen being another one
TITLE = bytes.fromhex("7dcfff")
USER, PASSWORD = "camille", "azerty7x"


class Pc:
    def __init__(self, path, folder):
        self.s = socket.socket(socket.AF_UNIX)
        self.s.connect(path)
        self.f = self.s.makefile("rb")
        self.folder, self.n = folder, 0
        json.loads(self.f.readline())
        self.ask("qmp_capabilities")

    def ask(self, command, **arguments):
        self.s.sendall(json.dumps({"execute": command, "arguments": arguments}).encode() + b"\n")
        while True:
            line = self.f.readline()
            if not line:
                raise SystemExit("KEY-OS RED: the virtual PC is gone")
            r = json.loads(line)
            if "error" in r:
                raise SystemExit(f"KEY-OS RED: {command}: {r['error']['desc']}")
            if "return" in r:
                return r["return"]

    def screen(self):
        path = self.folder + "/screen.ppm"
        self.ask("screendump", filename=path)
        data = open(path, "rb").read()
        m = re.match(rb"P6\s+(\d+)\s+(\d+)\s+255\s", data)
        return int(m[1]), int(m[2]), data[m.end():]

    def picture(self, name):
        w, h, rgb = self.screen()
        raw = b"".join(b"\0" + rgb[y * w * 3:(y + 1) * w * 3] for y in range(h))
        def chunk(kind, body):
            return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
        self.n += 1
        path = f"{self.folder}/{self.n:02d}-{name}.png"
        with open(path, "wb") as out:
            out.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                      + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))
        print(f"KEY-OS screen {path}", flush=True)

    def key(self, code, down):
        kind = "number" if isinstance(code, int) else "qcode"
        self.ask("input-send-event", events=[{"type": "key", "data": {"down": down, "key": {"type": kind, "data": code}}}])
        time.sleep(0.04)  # DECLARED time: a typist's pace; the guest gives no event when it has read a key

    def press(self, *codes):
        for c in codes:
            self.key(c, True)
        for c in reversed(codes):
            self.key(c, False)

    def write(self, text, layout):
        for c in text:
            out = subprocess.run(["xkbcli", "how-to-type", "--layout", layout, c], capture_output=True, text=True).stdout
            direct = out.split("=== Direct", 1)[-1].split("\n===", 1)[0]
            for line in direct.splitlines():
                m = re.match(r"\s*(\d+)\s.*\[\s*(.*?)\s*\]", line)
                if m and m[2] in ("", "Shift"):
                    self.press(*(["shift"] if m[2] else []), int(m[1]) - 8)
                    break
            else:
                raise SystemExit(f"KEY-OS RED: no key for one character in layout {layout}")

    def band(self, first, last):
        w, _, rgb = self.screen()
        return rgb[first * LINE * w * 3:last * LINE * w * 3]

    def rows_changed(self, a, b):
        """How many lines of dots differ between two pictures of the whole screen."""
        w = self.screen()[0] * 3
        return sum(a[i:i + w] != b[i:i + w] for i in range(0, max(len(a), len(b)), w))

    def until(self, what, limit, ready, settled=lambda a, b: a == b):
        """Polls until ready() is true three times in a row with the same picture of what it returns."""
        end, last, same = time.monotonic() + limit, None, 0
        while time.monotonic() < end:
            v = ready()
            same = same + 1 if v is not None and last is not None and settled(v, last) else 0
            last = v
            if same >= 3:
                return v
            time.sleep(0.2)  # DECLARED time: a virtual screen gives no event when it is redrawn
        self.picture("RED-" + what.replace(" ", "-"))
        raise SystemExit(f"KEY-OS RED: {what}: not seen in {limit} s")

    def question(self, name, before, limit=20):
        """The title and the header of the next question, once they changed and stayed."""
        def ready():
            # Title and question ONLY (lines 0-3): the line under them holds the cursor, which blinks for ever (23/12/2026).
            b = self.band(0, 4)  # TITLE's colour: the assistant's own, never a boot menu nor a kernel line
            return b if b != before and TITLE in b else None
        b = self.until(name, limit, ready)
        self.picture(name)
        return b

    def drawn(self):
        """A drawn screen (welcome screen, desktop): many shades (smoothed letters), never a text console."""
        _, _, rgb = self.screen()
        shades = {rgb[i:i + 3] for i in range(0, len(rgb), 3 * 7)}
        return rgb if len(shades) > 60 else None


def main():
    pc = Pc(sys.argv[1], sys.argv[2])

    # A text field blinks for ever and a clock changes: a drawn screen is settled when fewer than CURSOR lines move.
    def settled(a, b):
        return pc.rows_changed(a, b) < CURSOR

    t = time.monotonic()
    b = pc.question("language", None, 120)
    pc.write("France)", "us")
    time.sleep(0.5)  # DECLARED time: the list filters as one types; only its result line would tell
    pc.picture("language-typed")
    pc.press("ret")
    for name in ("keyboard", "time-zone"):
        b = pc.question(name, b)
        pc.press("ret")
    b = pc.question("account", b)
    pc.write(USER, "fr")
    pc.press("ret")
    for name in ("password", "password-again"):
        b = pc.question(name, b)
        pc.write(PASSWORD, "fr")
        pc.press("ret")
    b = pc.question("disk", b)
    pc.press("ret")
    b = pc.question("summary", b)
    pc.press("left")
    pc.press("ret")
    b = pc.question("installing", b)
    print(f"KEY-OS OK the six questions answered in {time.monotonic() - t:.0f} s", flush=True)
    t = time.monotonic()
    pc.question("installed", b, 900)
    print(f"KEY-OS OK installation ended in {time.monotonic() - t:.0f} s", flush=True)
    pc.press("ret")
    t = time.monotonic()
    welcome = pc.until("welcome screen", 180, pc.drawn, settled)
    pc.picture("welcome-screen")
    print(f"KEY-OS OK the PC restarted by itself on the installed system: welcome screen in {time.monotonic() - t:.0f} s", flush=True)
    pc.write(PASSWORD, "fr")
    pc.press("ret")
    t = time.monotonic()
    def desktop():
        s = pc.drawn()
        # Another screen altogether: the welcome screen with its password typed differs by a few lines only.
        return s if s is not None and pc.rows_changed(s, welcome) > len(s) // (pc.screen()[0] * 3) // 2 else None
    pc.until("desktop", 120, desktop, settled)
    pc.picture("desktop")
    print(f"KEY-OS OK desktop in {time.monotonic() - t:.0f} s", flush=True)
    time.sleep(20)  # DECLARED time: the first startup's window (settings, end message) is looked at once finished
    pc.picture("desktop-first-startup")
    pc.ask("system_powerdown")


main()
