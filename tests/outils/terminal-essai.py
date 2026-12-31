"""terminal-garde.sh on real windows (guard 240). A window is a pty here: closing it = closing the pty, as foot does.
A sleeping process plays Hyprland. Stops at the first fault, and never leaves a server or a process behind."""
import atexit, fcntl, glob, os, pty, shutil, struct, subprocess, sys, tempfile, termios, time

script = sys.argv[1]
d = tempfile.mkdtemp()
env = dict(os.environ, XDG_RUNTIME_DIR=d, TMUX_TMPDIR=d, HYPRLAND_INSTANCE_SIGNATURE="x", TERM="foot",
           SHELL="/bin/sh")
env.pop("TMUX", None)
os.makedirs(d + "/hypr/x")

def say(what, ok, detail=""):
    print(("ok  " if ok else "KO  ") + what, "" if ok else detail, flush=True)
    if not ok:
        sys.exit(1)


def hyprland():
    p = subprocess.Popen(["tail", "-f", "/dev/null"])
    atexit.register(p.wait)
    atexit.register(p.kill)
    open(d + "/hypr/x/hyprland.lock", "w").write(f"{p.pid}\nwayland-1\n")
    return p


def window(*args):
    pid, fd = pty.fork()
    if pid == 0:
        os.execvpe("sh", ["sh", script, *args], env)
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))
    return pid, fd


def until(f, s=2.0):
    end = time.monotonic() + s
    while time.monotonic() < end:
        if f():
            return True
        time.sleep(0.02)
    return False


def tmux(g, *a):
    return subprocess.run(["tmux", "-L", g, *a], env=env, capture_output=True, text=True)


def guards():
    return [os.path.basename(s) for s in glob.glob(f"{d}/tmux-{os.getuid()}/coquille-*") if tmux(os.path.basename(s), "has-session").returncode == 0]


@atexit.register
def clean():
    for g in guards():
        tmux(g, "kill-server")
    shutil.rmtree(d, True)


def close(w):
    os.close(w[1])
    os.waitpid(w[0], 0)


h = hyprland()
w = window()
say("a window opens its guarded shell", until(lambda: len(guards()) == 1), str(guards()))
g = guards()[0]
os.write(w[1], b"n=0; while :; do n=$((n+1)); echo work-$n; read -t 1 x < /dev/null; tail -f /dev/null --pid=1 & kill $!; done\n")
say("the work runs", until(lambda: "work-3" in tmux(g, "capture-pane", "-p").stdout), tmux(g, "capture-pane", "-p").stdout[-300:])
say("no bar shown", tmux(g, "show", "-gv", "status").stdout.strip() == "off")
h.kill()  # not reaped on purpose: a dead Hyprland waiting for its parent
time.sleep(0.05)
close(w)
say("Hyprland dead, window gone: the work goes on", guards() == [g], str(guards()))
h.wait()
n = tmux(g, "capture-pane", "-p").stdout
h = hyprland()
w = window("reprendre", g)
os.set_blocking(w[1], False)
seen = b""


def read():
    global seen
    try:
        seen += os.read(w[1], 65536)
    except (BlockingIOError, OSError):
        pass
    return b"work-" in seen


say("the window comes back with its text", until(read), repr(seen[-200:]))
close(w)
say("window closed by the user: its programs end", until(lambda: guards() == []), str(guards()))

w = window()
until(lambda: len(guards()) == 1)
h.kill()
close(w)
subprocess.run(["sh", script, "rouvrir"], env=env)
say("normal login: what an earlier session left is ended", until(lambda: guards() == []), str(guards()))
h.wait()
w = window("lancer", "sh", "-c", "echo 'one  word'; read x")
until(lambda: len(guards()) == 1)
w_out = lambda: "".join(tmux(x, "capture-pane", "-p").stdout for x in guards())
h = hyprland()
close(w)
say("a program run by name ends with its window", until(lambda: guards() == []), str(guards()))
w = window("lancer", "sh", "-c", "echo 'one  word'; read x")
say("its arguments arrive as they are", until(lambda: "one  word" in w_out()), w_out()[-200:])
h.kill()
close(w)
say("and it outlives the desktop", len(guards()) == 1, str(guards()))
subprocess.run(["sh", script, "rouvrir"], env=env)
until(lambda: guards() == [])
h.wait()
w = window()
until(lambda: len(guards()) == 1)
os.write(w[1], b"exit\n")
say("exit closes the window", until(lambda: os.waitpid(w[0], os.WNOHANG)[0] != 0))
say("nothing left behind", guards() == [], str(guards()))
