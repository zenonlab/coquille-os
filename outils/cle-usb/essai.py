"""THE INSTALL KEY USED LIKE ITS OWNER WOULD (goal of 23/12/2026), on a virtual PC without network. Started by essai.sh.

First the desktop is TRIED from the key: opened, looked at, a write on the PC's disk attempted by root from another console
(the disk must stay the same to the byte), then its « Install » icon, found by its name in the launcher, goes on.
Plays the assistant's six questions with REAL keys (QMP input-send-event, one position per character in the layout the
screen has at that moment, asked to xkbcli), waits for the installation, lets the PC restart BY ITSELF with the key
still plugged in (so the default start is proven too), logs in on the welcome screen, then switches the PC off.
A picture of each screen is written: they are LOOKED AT, a machine only judges that each one came.

Waits are asked of the SCREEN (the only thing this PC shows): a band of it changed, then stayed. Polls declared, bounded.
Usage: python essai.py <qmp socket> <folder of the pictures> [mok] [luks]     exit 0 = the desktop answered to the end
luks = the disk is encrypted: the phrase is typed on the keyboard of its owner, first in the assistant, then before the start,
where the firmware reads the same keys as an American keyboard (that is what is proven).
mok = Secure Boot is on: the code is READ on the last screen, like its owner does, then typed in MokManager.
"""

import gzip
import hashlib
import json
import os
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
FONT = "/usr/share/kbd/consolefonts/eurlatgr.psfu.gz"  # the font assistant.sh sets
# The console's own cursor on an empty cell (an underline that blinks for ever), never a letter of another font: a good
# screen was refused every other time (23/12/2026).
CURSOR_CELL = bytes(LINE - 2) + b"\xff\xff"
UNKNOWN = "\ufffd"  # a cell drawn in another font than the one asked
USER, PASSWORD = "camille", "azerty7x"
GROUND = bytes.fromhex("1a1b26")  # the OS's own background, that of the screen before the start (outils/grub-phrase.sh)
PHRASE = "azerty mw 24;"  # signs an American keyboard has on other keys: also read by essai.sh, which opens the disk with it


def glyphs(font):
    """Drawing of a cell => its character, read in the console font itself (PSF1: 16 rows of 8 dots, then for each
    drawing its characters in UTF-16, ended by FFFF). 🛑 Another format is refused by name: read as this one it
    recognised nothing, and the essay said the screen was empty (23/12/2026)."""
    if font[:2] != b"\x36\x04" or font[3] != LINE or not font[2] & 2:
        raise SystemExit(f"KEY-OS RED: {FONT} is not a PSF1 font with its characters, 8x{LINE}")
    count = 512 if font[2] & 1 else 256
    names, out, at = font[4 + count * LINE:].decode("utf-16-le", "replace").split("\uffff"), {}, 4
    for i in range(count):
        out.setdefault(font[at:at + LINE], names[i][:1] or "?")
        at += LINE
    out.setdefault(CURSOR_CELL, " ")
    return out


def words(w, h, rgb, known):
    """The lines of a console screen, each cell compared with the drawings of its font."""
    ground, lines = rgb[:3], []
    for y in range(0, h - LINE + 1, LINE):
        line = ""
        for x in range(0, w - 7, 8):
            cell = bytes(sum((rgb[(r * w + x + b) * 3:(r * w + x + b) * 3 + 3] != ground) << (7 - b) for b in range(8))
                         for r in range(y, y + LINE))
            line += known.get(cell, UNKNOWN)
        lines.append(line.strip())
    return lines


def written(disk):
    """All a disk image holds: where its data lies and what it says, holes passed over (the disk is mostly holes)."""
    seen, at = hashlib.sha256(), 0
    with open(disk, "rb") as f:
        while True:
            try:
                at = os.lseek(f.fileno(), at, os.SEEK_DATA)
            except OSError:  # ENXIO: nothing but a hole up to the end
                return seen.hexdigest()
            end = os.lseek(f.fileno(), at, os.SEEK_HOLE)
            seen.update(f"{at}-{end}:".encode())
            f.seek(at)
            while at < end:
                part = f.read(min(1 << 20, end - at))
                seen.update(part)
                at += len(part)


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

    def text(self):
        return words(*self.screen(), glyphs(gzip.open(FONT).read()))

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

    def state(self, name):
        """Where each processor is, asked twice: a PC that hangs and one that waits show the same picture."""
        seen = [self.ask("human-monitor-command", **{"command-line": "info registers -a"}) for _ in range(2)]
        with open(os.path.join(self.folder, name), "w", encoding="utf-8", newline="\n") as f:
            f.write("\n===== asked again\n".join(seen))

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

    def settled(self, a, b):
        """A text field blinks for ever and a clock changes: a drawn screen is settled when fewer than CURSOR lines move."""
        return self.rows_changed(a, b) < CURSOR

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
            return b if b != before and TITLE in b and not self.drawn() else None  # the desktop's bar has that colour too
        b = self.until(name, limit, ready)
        self.picture(name)
        return b

    def drawn(self):
        """A drawn screen (welcome screen, desktop): many shades (smoothed letters), never a text console."""
        _, _, rgb = self.screen()
        shades = {rgb[i:i + 3] for i in range(0, len(rgb), 3 * 7)}
        return rgb if len(shades) > 60 else None

    def phrase_screen(self, refused=False):
        """Our screen before the start: the OS's background nearly everywhere; refused = its yellow line is there."""
        _, _, rgb = self.screen()
        dots = [rgb[i:i + 3] for i in range(0, len(rgb), 3)]
        yellow = any(d[0] > 200 and d[1] > 200 and d[2] < 130 for d in dots)
        return rgb if dots.count(GROUND) > len(dots) * 0.8 and yellow == refused and len(set(dots)) > 2 else None

    def tried(self, disk, settled):
        """The desktop opened from the key, from « Try the desktop » to its « Install » icon."""
        t, before = time.monotonic(), written(disk)
        self.press("ret")
        self.until("desktop tried from the key", 150, self.drawn, settled)
        self.picture("tried")
        print(f"KEY-OS OK desktop opened from the key in {time.monotonic() - t:.0f} s", flush=True)
        time.sleep(25)  # DECLARED time: its own first settings work unseen, then the welcome sentence shows
        self.picture("tried-later")
        w, h, rgb = self.screen()  # left half, between the bar and the dock: the wallpaper alone (24/12: black, seen by eye only)
        part = b"".join(rgb[y * w * 3:(y * w + w // 2) * 3] for y in range(h // 8, h * 3 // 4, 4))
        if len({part[i:i + 3] for i in range(0, len(part), 3)}) < 20:
            raise SystemExit("KEY-OS RED: no wallpaper in the desktop tried from the key")
        self.press("ctrl", "alt", "f2")
        self.until("second console", 20, lambda: None if self.drawn() else self.band(0, 20), settled)
        for line in ("root", "dd if=/dev/zero of=/dev/nvme0n1 count=8 oflag=direct"):
            self.write(line, "fr")
            self.press("ret")
            time.sleep(3)  # DECLARED time: a console prints when it wants; the answer read is the disk's, below
        self.picture("tried-write-refused")
        if written(disk) != before:
            raise SystemExit("KEY-OS RED: the PC's disk changed while the desktop was only tried")
        print("KEY-OS OK nothing written on the PC, root itself refused by the kernel", flush=True)
        self.press("ctrl", "alt", "f3")
        before = self.until("desktop again", 20, self.drawn, settled)
        self.press("meta_l", "spc")
        self.until("launcher", 20, lambda: s if (s := self.drawn()) and self.rows_changed(s, before) > 100 else None, settled)
        self.write("Installer", "fr")
        time.sleep(2)  # DECLARED time: the list filters as one types
        self.picture("tried-install")
        self.press("ret")


def answer(pc, user, password, phrase=None, disk=None):
    """The assistant's six questions, up to the end of the installation. disk = the desktop is tried from the key first,
    and that disk must stay the same to the byte. Also played by session.py."""
    t = time.monotonic()
    b = pc.question("language", None, 120)
    pc.write("France)", "us")
    time.sleep(0.5)  # DECLARED time: the list filters as one types; only its result line would tell
    pc.picture("language-typed")
    pc.press("ret")
    b = pc.question("keyboard", b)
    pc.press("ret")
    b = pc.question("try-or-install", b)
    if disk:
        pc.tried(disk, pc.settled)
    else:
        pc.press("down")
        pc.press("ret")
    b = pc.question("time-zone", b, 60)
    pc.press("ret")
    b = pc.question("account", b)
    pc.write(user, "fr")
    pc.press("ret")
    for name in ("password", "password-again"):
        b = pc.question(name, b)
        pc.write(password, "fr")
        pc.press("ret")
    b = pc.question("disk", b)
    pc.press("ret")
    b = pc.question("encrypt", b)
    if phrase:
        pc.press("ret")
        for name in ("phrase", "phrase-again"):
            b = pc.question(name, b)
            pc.write(phrase, "fr")
            pc.press("ret")
    else:
        pc.press("down")
        pc.press("ret")
    b = pc.question("summary", b)
    pc.press("left")
    pc.press("ret")
    b = pc.question("installing", b)
    print(f"KEY-OS OK the six questions answered in {time.monotonic() - t:.0f} s", flush=True)
    t = time.monotonic()
    pc.question("installed", b, 900)
    print(f"KEY-OS OK installation ended in {time.monotonic() - t:.0f} s", flush=True)


def log_in(pc, password):
    """From the welcome screen to the desktop. Also played by session.py."""
    t = time.monotonic()
    welcome = pc.until("welcome screen", 180, pc.drawn, pc.settled)
    pc.picture("welcome-screen")
    print(f"KEY-OS OK the PC restarted by itself on the installed system: welcome screen in {time.monotonic() - t:.0f} s", flush=True)
    pc.write(password, "fr")
    pc.press("ret")
    t = time.monotonic()
    def desktop():
        s = pc.drawn()
        # Another screen altogether: the welcome screen with its password typed differs by a few lines only.
        return s if s is not None and pc.rows_changed(s, welcome) > len(s) // (pc.screen()[0] * 3) // 2 else None
    pc.until("desktop", 120, desktop, pc.settled)
    pc.picture("desktop")
    print(f"KEY-OS OK desktop in {time.monotonic() - t:.0f} s", flush=True)


def main():
    if sys.argv[1:] == ["phrase"]:
        print(PHRASE)
        return
    pc = Pc(sys.argv[1], sys.argv[2])
    mok, luks = "mok" in sys.argv[3:], "luks" in sys.argv[3:]
    answer(pc, USER, PASSWORD, PHRASE if luks else None, os.path.dirname(sys.argv[1]) + "/disque.img")
    shown = pc.text()
    if not any("coquille" in x for x in shown) or UNKNOWN in "".join(shown):
        raise SystemExit("KEY-OS RED: the screen is not in the font the assistant asks (letters of other languages lost)")
    if mok:
        code = [x for x in shown if re.fullmatch(r"[bcdefghknprstuvx]{8}", x)]
        if len(code) != 1:
            raise SystemExit(f"KEY-OS RED: the last screen shows no startup code ({len(code)} found)")
    pc.press("ret")
    if mok:
        d = os.path.dirname(sys.argv[1])
        walk = '. "$0"; mok_mdp=$1 && mok_marcher 2 "$2/serie.log" "$2/moniteur" "$2/lu" 120'
        here = os.path.dirname(os.path.abspath(__file__))
        r = subprocess.run(["sh", "-c", walk, here + "/../mok-ecrans.sh", code[0], d], capture_output=True, text=True)
        if r.returncode:
            pc.picture("RED-startup-code")
            pc.state("RED-processors.txt")
            raise SystemExit(f"KEY-OS RED: the startup code: {r.stdout.strip()[-200:]}")
        print("KEY-OS OK the PC asked for the code once and took it", flush=True)
    t = time.monotonic()
    if luks:
        pc.until("phrase asked before the start", 90, pc.phrase_screen)
        pc.picture("phrase-at-start")
        print(f"KEY-OS OK the PC asks for the phrase of the disk, in its own colours, in {time.monotonic() - t:.0f} s", flush=True)
        pc.write("wrong", "us")
        pc.press("ret")
        pc.until("wrong phrase refused", 60, lambda: pc.phrase_screen(refused=True))
        pc.picture("phrase-refused")
        print("KEY-OS OK a wrong phrase is refused and asked again", flush=True)
        t = time.monotonic()
        pc.write(PHRASE, "fr")
        pc.press("ret")
    log_in(pc, PASSWORD)
    time.sleep(20)  # DECLARED time: the first startup works unseen: the desktop is looked at once it is over, no window left on it
    pc.picture("desktop-first-startup")
    pc.ask("system_powerdown")


if __name__ == "__main__":
    main()
