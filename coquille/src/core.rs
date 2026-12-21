//! CORE: the single loop, its sources, the dispatch of events to the pieces, the core's D-Bus service.
//! Read first `bus/mod.rs` (the why) and `piece.rs` (the contract of the pieces).
//!
//! 🛑 D-Bus service of the core `fr.coquille.Coquille` (session bus, path `/fr/coquille/Coquille`):
//!   - `Ouvrir(s piece, s argument)`: `Event::Open` to the named piece (Hyprland shortcuts:
//!     `busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Ouvrir ss lanceur emojis`) ;
//!   - `Pieces() -> as`: the pieces present ;
//!   - `Memoire() -> t`: the live heap in bytes (`memory::live_heap`), read by route 37 to see any leak.
//! 🛑 ACCESSIBILITY bus (AT-SPI, `atspi.rs`): address asked of `org.a11y.Bus` at start (reply read without
//! waiting), then `Socket.Embed` to the registry. Each question collects the targets ON DEMAND (`collect_targets`):
//! nothing at rest. It is the ONLY door to use the windows by name (AI, tests, screen reader).
//! The name is asked WITHOUT a queue: a 2nd shell on the same session stops (code 3), never two
//! bars on top of each other. 🛑 Code 3 is excluded from automatic restart (`RestartPreventExitStatus=3`).

use std::collections::{HashMap, HashSet};
use std::os::fd::{AsFd, BorrowedFd, FromRawFd, OwnedFd, RawFd};
use std::os::unix::process::CommandExt;
use std::process::{Command, Stdio};
use std::rc::Rc;

use smithay_client_toolkit::reexports::calloop::{
    EventLoop, Interest, LoopHandle, Mode, PostAction, RegistrationToken,
    generic::Generic,
    timer::{TimeoutAction, Timer},
};
use smithay_client_toolkit::reexports::calloop_wayland_source::WaylandSource;
use smithay_client_toolkit::reexports::client::{Connection, globals::registry_queue_init};

use crate::bus::dbus::{BusConnection, Genre};
use crate::bus::hypr::{self, common};
use crate::bus::{Address, Event, File, Message, CAP_BY_PASS, WhichBus, Value};
use crate::piece::{Subscriptions, Context, NamePiece, Piece, StartWhen};
use crate::bridge::{ShellPlatform, Bridge};

pub const NAME_DBUS: &str = "fr.coquille.Coquille";
const PEER: &str = "org.freedesktop.DBus.Peer";

/// What `org.freedesktop.DBus.Peer` answers (PURE): `Ping` = empty reply, `GetMachineId` = the identifier read,
/// other = named refusal. `Err` = unknown method.
fn values_peer(member: Option<&str>, machine: impl FnOnce() -> Result<String, String>) -> Result<Result<Vec<Value>, String>, ()> {
    match member {
        Some("Ping") => Ok(Ok(Vec::new())),
        Some("GetMachineId") => Ok(machine().map(|id| vec![Value::Str(id.trim().into())])),
        _ => Err(()),
    }
}

fn answer_peer(m: &Message) -> Result<Message, String> {
    let machine = || std::fs::read_to_string("/etc/machine-id").map_err(|e| format!("machine-id: {e}"));
    match values_peer(m.member().as_deref(), machine) {
        Ok(Ok(v)) => {
            let mut r = m.reply()?;
            r.add(&v)?;
            Ok(r)
        }
        Ok(Err(e)) => m.error("org.freedesktop.DBus.Error.Failed", &e),
        Err(()) => m.error("org.freedesktop.DBus.Error.UnknownMethod", "Peer: Ping, GetMachineId"),
    }
}
pub const PATH_DBUS: &str = "/fr/coquille/Coquille";
/// Exit code « a shell is already running » (excluded from restart by coquille.service).
pub const CODE_ALREADY_LAUNCHED: i32 = 3;

/// Descriptor BORROWED from a D-Bus connection (libdbus owns and closes it): calloop only watches it.
struct FdBorrowed(RawFd);
impl AsFd for FdBorrowed {
    fn as_fd(&self) -> BorrowedFd<'_> {
        // SAFETY: the source is removed from the loop BEFORE the connection (owner of the fd) is closed.
        unsafe { BorrowedFd::borrow_raw(self.0) }
    }
}

/// Live update state (13/12/2026), typed: never two booleans that could disagree.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Update {
    /// Nothing replaced, or a stop was asked (SIGTERM): exit 0, never restarted.
    #[default]
    Idle,
    /// Our program file was replaced: restart once alone in the service.
    Waiting,
    /// Stopping to restart on the new file: exit `CODE_RESTART`.
    Restarting,
}

pub struct Core {
    pub(crate) event_loop: LoopHandle<'static, App>,
    pub(crate) file: File,
    dbus: HashMap<WhichBus, (Rc<BusConnection>, RegistrationToken)>,
    /// Descriptors handed over by the pieces (PipeWire of the settings).
    fds: HashMap<(NamePiece, u64), RegistrationToken>,
    /// Set by `Context::defer_reply` during `Piece::call_dbus` (reset to false before each piece).
    pub(crate) reply_deferred: bool,
    /// Stop asked (SIGTERM) and pieces that still hold the exit (`Context::keep_output`).
    stop: bool,
    kept: HashSet<NamePiece>,
    /// Our program file was replaced (package update): restart on it as soon as nothing of ours still runs in the
    /// service (`alone_in_cgroup`), through the stop path, then exit `CODE_RESTART` (systemd starts the new file).
    update: Update,
    /// Number of the pending `org.a11y.Bus.GetAddress` request (its reply opens the accessibility bus).
    atspi_address: Option<u32>,
    /// `Application.Id` set by the AT-SPI registry.
    atspi_id: i32,
    /// Coverage counters (DEVELOPMENT program only, `--cfg coverage` set by outils/rustc-couverture.sh):
    /// `Coverage("zero")` resets them, `Coverage("<path>")` writes them. Bench map: tests/banc/carte.sh.
    /// ⚠️ NEVER expose it without the cfg: the package has no counters (None ⇒ UnknownMethod).
    coverage: Option<Coverage>,
    /// Variables set LIVE for EVERY program started afterwards (proxy of Settings > Private network): the shell's
    /// environment is frozen at its start. 🛑 Only door: `Context::set_env_launched`; empty at start (the
    /// shell then receives the state kept by systemd, imported from Hyprland).
    env_launched: Vec<(String, String)>,
    /// The ONE PipeWire connection of the default sound (bar, gauge), its loop source and the last state sent.
    /// 🛑 Opened by `Context::sound_connect` only, never by a piece (see `Subscriptions::sound`).
    sound: Option<(crate::pw::sound::Sound, RegistrationToken)>,
    sound_last: crate::pw::sound::StateSound,
}

/// Door of the coverage counters, provided by the binary (the only one to link LLVM's profile engine).
pub type Coverage = fn(&str) -> Result<(), String>;

/// What to do with a D-Bus call after a piece saw it? PURE function (tested): the whole reply rule.
#[derive(Debug, PartialEq)]
enum Issue<T> {
    /// The piece replies now: the core sends.
    Answer(T),
    /// The piece will reply later (`defer_reply`): the core sends NOTHING, not even UnknownMethod.
    Deferred,
    /// Not for it: next piece.
    Next,
}

fn issue<T>(reply: Option<T>, deferred: bool) -> Issue<T> {
    match (reply, deferred) {
        (Some(r), _) => Issue::Answer(r),
        (None, true) => Issue::Deferred,
        (None, false) => Issue::Next,
    }
}

impl Core {
    pub fn dbus(&mut self, bus: WhichBus) -> Result<&BusConnection, String> {
        if !self.dbus.contains_key(&bus) {
            let c = BusConnection::open(bus)?;
            self.plug_dbus(bus, c)?;
        }
        Ok(&self.dbus[&bus].0)
    }

    /// Puts an open connection into the loop (readable ⇒ `receive_dbus`).
    fn plug_dbus(&mut self, bus: WhichBus, c: BusConnection) -> Result<(), String> {
        {
            let c = Rc::new(c);
            let fd = c.fd()?;
            let token = self
                .event_loop
                .insert_source(Generic::new(FdBorrowed(fd), Interest::READ, Mode::Level), move |_, _, app: &mut App| {
                    app.receive_dbus(bus);
                    Ok(PostAction::Continue)
                })
                .map_err(|e| format!("D-Bus in the loop: {e}"))?;
            self.dbus.insert(bus, (c, token));
        }
        Ok(())
    }

    /// Opens the accessibility bus at `adresse` and registers with the registry (`Socket.Embed`, reply ignored: the
    /// registry sets our `Id` through `Properties.Set`).
    fn open_atspi(&mut self, address: &str) -> Result<(), String> {
        let c = BusConnection::open_address(address)?;
        let me = c.name_unique().ok_or("accessibility bus: no unique name")?;
        let mut m = Message::call(crate::atspi::REGISTRY, crate::atspi::ROOT, "org.a11y.atspi.Socket", "Embed")?;
        m.add(&[Value::Struct(vec![Value::Str(me), Value::Path(crate::atspi::ROOT.into())])])?;
        c.send(&m)?;
        eprintln!("coquille: accessibility (AT-SPI): registered with the registry");
        self.plug_dbus(WhichBus::Accessibility, c)
    }

    fn close_dbus(&mut self, bus: WhichBus) {
        if let Some((c, token)) = self.dbus.remove(&bus) {
            // ⚠️ MANDATORY order: remove the watching of the fd BEFORE closing the connection that owns it.
            self.event_loop.remove(token);
            drop(c);
        }
    }

    pub fn launch(&mut self, argv: &[&str], piece: NamePiece) -> Result<u32, String> {
        crate::programs::allowed_argv(argv)?;
        self.launch_with(argv, piece, false, None, &[]).map(|(pid, _)| pid)
    }

    /// USER's application (`Exec` of a `.desktop` file): only door without the `programs::PROGRAMS` list.
    /// 🛑 ONLY door that sets the GRAPHICS CARD chosen in Settings (`bus::gpu`, read at each start: nothing kept).
    pub fn launch_app(&mut self, argv: &[&str], id: &str, piece: NamePiece) -> Result<u32, String> {
        let id = if id.ends_with(".desktop") { id.to_string() } else { format!("{id}.desktop") };
        let env = crate::bus::gpu::env_for(&id);
        if !env.is_empty() {
            eprintln!("coquille: {id} started with {}", env.iter().map(|(k, v)| format!("{k}={v}")).collect::<Vec<_>>().join(" "));
        }
        let (pid, _) = self.launch_with(argv, piece, APP_PIPE, None, &env)?;
        // 🛑 The user's application LEAVES the coquille's cgroup at once: coquille.service is KillMode=mixed, so
        // everything left in it is killed when the coquille stops (crash restart, update restart, session end).
        // 13/12/2026: every app opened from the dock or the launcher died with the coquille, unsaved work lost.
        // Never remove this move; a failure is said (the app runs, but still dies with the coquille).
        let (name, args) = app_scope(&id, pid);
        let r = crate::bus::Message::call(SYSTEMD, SYSTEMD_PATH, SYSTEMD_MANAGER, "StartTransientUnit").and_then(|mut m| {
            m.add(&args)?;
            m.no_reply();
            self.dbus(WhichBus::Session)?.send(&m)
        });
        if let Err(e) = r {
            eprintln!("coquille: {id}: own scope {name} not created ({e}): it will stop with the coquille");
        }
        Ok(pid)
    }

    /// Like `launch`, but the program's standard INPUT is the file `entree` (opened here read-only):
    /// `wl-copy --type image/png` receives a capture without pipe nor thread (the core reads the file for it).
    pub fn launch_input(&mut self, argv: &[&str], input: &std::path::Path, piece: NamePiece) -> Result<u32, String> {
        let prog = argv.first().copied().unwrap_or("");
        crate::programs::allowed_argv(argv)?;
        let f = std::fs::File::open(input).map_err(|e| format!("{prog}: open {}: {e}", input.display()))?;
        self.launch_with(argv, piece, false, Some(f), &[]).map(|(pid, _)| pid)
    }

    /// Like `launch`, but the standard output arrives through a NON-BLOCKING pipe returned to the caller (see
    /// `Context::launch_reading`). The end of the program also arrives as `ProcessFinished`.
    pub fn launch_reading(&mut self, argv: &[&str], piece: NamePiece) -> Result<(u32, OwnedFd), String> {
        crate::programs::allowed_argv(argv)?;
        let (pid, output) = self.launch_with(argv, piece, true, None, &[])?;
        Ok((pid, output.ok_or_else(|| format!("{}: output pipe missing", argv[0]))?))
    }

    /// Like `launch_input`, but the standard input is `texte` in a file in MEMORY (`memfd_create`,
    /// MFD_CLOEXEC): never on disk, never as argument (account password, dconf settings of the proxy).
    pub fn launch_text(&mut self, argv: &[&str], text: &str, piece: NamePiece) -> Result<u32, String> {
        use std::io::Write as _;
        crate::programs::allowed_argv(argv)?;
        let fd = unsafe { libc::memfd_create(c"coquille-entree".as_ptr(), libc::MFD_CLOEXEC) };
        if fd < 0 {
            return Err(format!("memfd: {}", std::io::Error::last_os_error()));
        }
        let mut f = std::fs::File::from(unsafe { OwnedFd::from_raw_fd(fd) });
        f.write_all(text.as_bytes()).map_err(|e| format!("memfd: {e}"))?;
        // Reading from the start through a NEW descriptor (own position, closed here after the start).
        let input = std::fs::File::open(format!("/proc/self/fd/{fd}")).map_err(|e| format!("memfd: {e}"))?;
        self.launch_with(argv, piece, false, Some(input), &[]).map(|(pid, _)| pid)
    }

    /// Sets the variables given to EVERY program started afterwards (door of `Context::set_env_launched`).
    pub fn set_env_launched(&mut self, pairs: Vec<(String, String)>) {
        self.env_launched = pairs;
    }

    fn launch_with(&mut self, argv: &[&str], piece: NamePiece, pipe: bool, input: Option<std::fs::File>, env: &[(String, String)]) -> Result<(u32, Option<OwnedFd>), String> {
        let prog = argv.first().copied().unwrap_or("");
        // Variables set live first, then those of the call (graphics card) which win.
        let env: Vec<(String, String)> = self.env_launched.iter().chain(env).cloned().collect();
        let (child, output) = spawn(argv, pipe, input, &env)?;
        let pid = child.id();
        // pidfd (Linux ≥ 5.3): the kernel makes this descriptor readable when the program ends.
        let fd = unsafe { libc::syscall(libc::SYS_pidfd_open, pid as libc::c_int, 0) } as RawFd;
        if fd < 0 {
            return Err(format!("pidfd_open({pid}) refused: the end of {prog} would never be seen"));
        }
        let fd = unsafe { OwnedFd::from_raw_fd(fd) };
        let file = self.file.clone();
        let mut child = Some(child);
        self.event_loop
            .insert_source(Generic::new(fd, Interest::READ, Mode::Level), move |_, _, _| {
                if let Some(mut e) = child.take() {
                    // The process is finished (pidfd readable): try_wait REAPS it, no zombie.
                    let code = e.try_wait().ok().flatten().and_then(|s| s.code());
                    file.push(Address::Piece(piece), Event::ProcessFinished { pid, code });
                }
                Ok(PostAction::Remove)
            })
            .map_err(|e| format!("surveiller {prog} : {e}"))?;
        Ok((pid, output))
    }

    #[allow(dead_code)] // contract published through Contexte::surveiller_fd
    pub fn watch_fd(&mut self, fd: OwnedFd, token: u64, piece: NamePiece) -> Result<(), String> {
        let file = self.file.clone();
        let t = self
            .event_loop
            .insert_source(Generic::new(fd, Interest::READ, Mode::Level), move |_, _, _| {
                file.push(Address::Piece(piece), Event::Fd { token });
                Ok(PostAction::Continue)
            })
            .map_err(|e| format!("watch descriptor {token}: {e}"))?;
        if let Some(old) = self.fds.insert((piece, token), t) {
            self.event_loop.remove(old);
        }
        Ok(())
    }

    #[allow(dead_code)] // contract published through Contexte::oublier_fd
    pub fn forget_fd(&mut self, token: u64, piece: NamePiece) {
        if let Some(t) = self.fds.remove(&(piece, token)) {
            self.event_loop.remove(t);
        }
    }
}

/// Starts `argv` detached (process group of its own, input and errors to /dev/null). `tube` ⇒ its standard output
/// is returned as a NON-BLOCKING descriptor (`O_NONBLOCK`): 🛑 MANDATORY, the single loop reads without ever waiting;
/// otherwise /dev/null. `entree` = file given as standard input (otherwise /dev/null: a started program NEVER waits for the
/// keyboard). Separate function so it can be tested without loop (tests `non_blocking_output_pipe`,
/// `standard_input_from_a_file`).
/// Gives the started program an EMPTY signal mask. 🛑 MANDATORY on EVERY program started by the shell: it
/// blocks SIGTERM (signalfd, `signal_stop`) and a child INHERITS the mask at exec (measured on 02/12: orca started with
/// SigBlk 0x4000, `pkill -TERM` without effect, route 49 RED). std::process does NOT reset it.
pub fn signals_renders(c: &mut Command) -> &mut Command {
    // SAFETY: between fork and exec, only async-signal-safe calls (sigemptyset, sigprocmask).
    unsafe {
        c.pre_exec(|| {
            let mut empty: libc::sigset_t = std::mem::zeroed();
            libc::sigemptyset(&mut empty);
            if libc::sigprocmask(libc::SIG_SETMASK, &empty, std::ptr::null_mut()) != 0 {
                return Err(std::io::Error::last_os_error());
            }
            Ok(())
        })
    }
}

/// Puts the program about to start at the LOWEST priority, CPU and disk (programs in `programs::BACKGROUND`):
/// `SCHED_IDLE` (sched(7): runs only when nothing else wants the CPU) and I/O class idle (ioprio_set(2):
/// IOPRIO_WHO_PROCESS = 1, IOPRIO_CLASS_IDLE = 3 in bits 13 and up). 🛑 Both, or the disk walk still competes.
/// `background` false = nothing changed (every other launch keeps the normal priority).
fn background_priority(c: &mut Command, background: bool) -> &mut Command {
    if !background {
        return c;
    }
    // SAFETY: between fork and exec, only raw system calls (sched_setscheduler, ioprio_set), async-signal-safe.
    unsafe {
        c.pre_exec(|| {
            let param = libc::sched_param { sched_priority: 0 };
            if libc::sched_setscheduler(0, libc::SCHED_IDLE, &param) != 0 {
                return Err(std::io::Error::last_os_error());
            }
            if libc::syscall(libc::SYS_ioprio_set, 1, 0, 3 << 13) != 0 {
                return Err(std::io::Error::last_os_error());
            }
            Ok(())
        })
    }
}

fn spawn(argv: &[&str], pipe: bool, input: Option<std::fs::File>, env: &[(String, String)]) -> Result<(std::process::Child, Option<OwnedFd>), String> {
    let (prog, args) = argv.split_first().ok_or("empty command")?;
    let mut child = background_priority(signals_renders(&mut Command::new(prog)), crate::programs::BACKGROUND.contains(prog))
        .args(args)
        .envs(env.iter().map(|(k, v)| (k.as_str(), v.as_str())))
        .stdin(input.map_or_else(Stdio::null, Stdio::from))
        .stdout(if pipe { Stdio::piped() } else { Stdio::null() })
        .stderr(Stdio::null())
        // Process group of its own: a signal to the shell (service restart) does not touch the started application.
        .process_group(0)
        .spawn()
        .map_err(|e| format!("start {prog}: {e}"))?;
    let output = match child.stdout.take() {
        Some(s) => {
            let fd = OwnedFd::from(s);
            let raw = std::os::fd::AsRawFd::as_raw_fd(&fd);
            // SAFETY: valid descriptor, owned by `fd` during both calls.
            let ok = unsafe {
                let f = libc::fcntl(raw, libc::F_GETFL);
                f >= 0 && libc::fcntl(raw, libc::F_SETFL, f | libc::O_NONBLOCK) >= 0
            };
            if !ok {
                return Err(format!("{prog}: output pipe cannot be made non-blocking"));
            }
            Some(fd)
        }
        None => None,
    };
    Ok((child, output))
}

/// Does a piece receive this event? PURE function (tested): it is the whole addressing rule of the bus.
pub fn recipient(a: Address, ev: &Event, name: NamePiece, ab: Subscriptions) -> bool {
    match a {
        Address::Piece(n) => n == name,
        Address::All => match ev {
            Event::Hypr(_) => ab.hypr,
            Event::Minute => ab.minute,
            Event::Sound(_) => ab.sound,
            Event::MessageDBus { .. } => true,
            // Contract between pieces: any piece can be a reader of a public state.
            Event::Announcement(_) => true,
            // 🛑 Screen plugged, removed or changed (Wayland): ANY piece can have one surface per screen. Fell into
            // « never broadcast » until 29/11: the bar never came back on a replugged screen (22-ecrans RED).
            Event::ScreensChanges => true,
            // Stop asked: any piece can have a job to finish (recording of the dashboard).
            Event::Stop => true,
            // Collection of the targets (AI, tests): any piece can have clickable elements.
            Event::CollectTargets => true,
            // Ouvrir, Fd, ProcessusTermine, Interne, FenetreFermee, FenetreQuittee only make sense for ONE piece:
            // never broadcast.
            _ => false,
        },
    }
}

pub struct App {
    pub bridge: Bridge,
    pub core: Core,
    pieces: Vec<(Box<dyn Piece>, Subscriptions)>,
    /// Pieces NOT STARTED yet (second wave and on demand, `waves`): no broadcast reaches them, a request starts them.
    waiting: Vec<usize>,
    /// Pieces of the second wave not started yet: started together once the first image is presented.
    second_wave: Vec<usize>,
}

impl App {
    fn context_and_piece(&mut self, i: usize) -> (Context<'_>, &mut Box<dyn Piece>) {
        let App { bridge, core, pieces, .. } = self;
        let (p, _) = &mut pieces[i];
        let name = p.name();
        (Context { bridge, core, piece: name }, p)
    }

    /// Empties the queue: each event goes to the addressed pieces, in order. Then reads D-Bus again (a blocking call
    /// of a piece may have left messages read ahead there) and starts again as long as something arrives.
    pub fn dispatch(&mut self) {
        let mut n = 0;
        loop {
            while let Some((a, ev)) = self.core.file.take() {
                n += 1;
                for i in 0..self.pieces.len() {
                    let (name, ab) = (self.pieces[i].0.name(), self.pieces[i].1);
                    let waits = self.waiting.contains(&i);
                    match delivery(waits, recipient(a, &ev, name, ab), matches!(a, Address::Piece(_))) {
                        Delivery::Skip => continue,
                        Delivery::StartThenDeliver => {
                            no_longer_waiting(&mut self.waiting, i);
                            no_longer_waiting(&mut self.second_wave, i);
                            start_pieces(self, &[i]);
                        }
                        Delivery::Deliver => {}
                    }
                    let (mut ctx, p) = self.context_and_piece(i);
                    p.event(&ev, &mut ctx);
                }
                if n >= CAP_BY_PASS {
                    eprintln!("coquille: {n} events in one pass, a piece loops on itself; the rest at the next pass");
                    return;
                }
            }
            let open: Vec<WhichBus> = self.core.dbus.keys().copied().collect();
            let mut received = 0;
            for bus in open {
                received += self.receive_dbus(bus);
            }
            if received == 0 && self.core.file.length() == 0 {
                return;
            }
        }
    }

    /// Reads the pending messages on `bus` and routes them. Returns their number.
    pub fn receive_dbus(&mut self, bus: WhichBus) -> usize {
        let Some((c, _)) = self.core.dbus.get(&bus) else { return 0 };
        let c = c.clone();
        let messages = match c.read() {
            Ok(m) => m,
            Err(e) => {
                eprintln!("coquille: bus {bus:?}: {e}");
                drop(c);
                self.core.close_dbus(bus);
                return 0;
            }
        };
        let n = messages.len();
        for m in messages {
            // Reply to `GetAddress` (accessibility bus): read here, never waited for.
            if bus == WhichBus::Session && self.core.atspi_address.is_some_and(|s| s == m.number_answered()) {
                self.core.atspi_address = None;
                let a = m.arguments().first().and_then(Value::string).map(str::to_string);
                match (m.genre(), a) {
                    (Genre::Reply, Some(a)) => {
                        if let Err(e) = self.core.open_atspi(&a) {
                            eprintln!("coquille: accessibility (AT-SPI) unavailable: {e}");
                        }
                    }
                    _ => eprintln!("coquille: accessibility (AT-SPI): address refused ({:?})", m.name_error()),
                }
                continue;
            }
            match m.genre() {
                Genre::Call => self.call_dbus(bus, &c, m),
                Genre::Signal | Genre::Reply | Genre::Error => {
                    self.core.file.push(Address::All, Event::MessageDBus { bus, message: m })
                }
                Genre::Unknown => {}
            }
        }
        n
    }

    fn call_dbus(&mut self, bus: WhichBus, c: &BusConnection, m: Message) {
        // 🛑 `org.freedesktop.DBus.Peer` on EVERY path and EVERY bus (D-Bus specification): libdbus only does it by itself
        // with its filters, which the shell does not use (`read` pops). Paid on 29/11: the AT-SPI registry
        // sends `Peer.Ping` on « / » every 30 s (registryd/registry.c `ping_applications`) and sets aside
        // any application that answers an error: the shell disappeared from the standard after 30 s at most.
        let reply = if m.interface().as_deref() == Some(PEER) {
            answer_peer(&m)
        } else if bus == WhichBus::Accessibility {
            self.call_atspi(c, &m)
        } else if bus == WhichBus::Session && m.path().as_deref() == Some(PATH_DBUS) && m.interface().as_deref() == Some(NAME_DBUS) {
            self.call_of_foundation(&m)
        } else {
            let mut r = None;
            for i in 0..self.pieces.len() {
                self.core.reply_deferred = false;
                if !self.pieces[i].1.calls.contains(&bus) {
                    continue;
                }
                let (mut ctx, p) = self.context_and_piece(i);
                let rep = p.call_dbus(bus, &m, &mut ctx);
                match issue(rep, self.core.reply_deferred) {
                    Issue::Answer(rep) => {
                        r = Some(Ok(rep));
                        break;
                    }
                    Issue::Deferred => {
                        self.core.reply_deferred = false;
                        return;
                    }
                    Issue::Next => {}
                }
            }
            r.unwrap_or_else(|| m.error("org.freedesktop.DBus.Error.UnknownMethod", "no piece of the shell handles this call"))
        };
        if m.without_reply() {
            return;
        }
        match reply {
            Ok(r) => {
                if let Err(e) = c.send(&r) {
                    eprintln!("coquille: D-Bus reply: {e}");
                }
            }
            Err(e) => eprintln!("coquille: D-Bus reply impossible: {e}"),
        }
    }

    fn call_of_foundation(&mut self, m: &Message) -> Result<Message, String> {
        match m.member().as_deref() {
            Some("Ouvrir") => {
                let args = m.arguments();
                let piece = args.first().and_then(Value::string).unwrap_or("");
                let argument = args.get(1).and_then(Value::string).unwrap_or("").to_string();
                match NamePiece::from_text(piece) {
                    Some(n) if self.pieces.iter().any(|(p, _)| p.name() == n) => {
                        self.core.file.push(Address::Piece(n), Event::Open { argument });
                        m.reply()
                    }
                    _ => m.error("fr.coquille.Coquille.Error.PieceInconnue", &format!("unknown piece: '{piece}'")),
                }
            }
            Some("Pieces") => {
                let names = self.pieces.iter().map(|(p, _)| Value::Str(p.name().text().into())).collect();
                let mut r = m.reply()?;
                r.add(&[Value::Array("s".into(), names)])?;
                Ok(r)
            }
            Some("Memoire") => {
                let mut r = m.reply()?;
                r.add(&[Value::U64(crate::memory::live_heap())])?;
                Ok(r)
            }
            Some("Couverture") if self.core.coverage.is_some() => {
                let what = m.arguments().first().and_then(Value::string).unwrap_or("").to_string();
                match self.core.coverage.map(|f| f(&what)) {
                    Some(Ok(())) => m.reply(),
                    Some(Err(e)) => m.error("fr.coquille.Coquille.Error.Couverture", &e),
                    None => m.error("org.freedesktop.DBus.Error.UnknownMethod", "coverage missing"),
                }
            }
            _ => m.error("org.freedesktop.DBus.Error.UnknownMethod", "methods: Ouvrir(ss), Pieces(), Memoire(); elements by name: AT-SPI (coquille ordi)"),
        }
    }
}

impl App {
    /// SYNCHRONOUS collection of the visible targets (contract in targets.rs): each piece increments `Targets.request`, then
    /// Slint runs the `changed` (`update_timers_and_animations` starts them, read in i-slint-core 1.19 context.rs).
    fn collect_targets(&mut self) {
        // Tree instantiated as at the click (Pont::instancier): collection and click see the SAME layout.
        self.bridge.instantiate();
        crate::targets::empty();
        for i in 0..self.pieces.len() {
            let (mut ctx, p) = self.context_and_piece(i);
            p.event(&Event::CollectTargets, &mut ctx);
        }
        slint::platform::update_timers_and_animations();
    }

    /// Element outside the visible area: the window scrolls (wheel, like the user), then its NEW position is
    /// collected; returns the `y` to aim at. Bounded to 4 turns; no progress (nothing scrolls) ⇒ we stop.
    fn bring_en_view(&mut self, surface: crate::bridge::IdSurface, x: f32, mut y: f32, name: &str, window: &str) -> f32 {
        // Rank among the homonyms, taken BEFORE scrolling: the aimed element is followed, never the first of the name.
        let r = crate::targets::rank(&crate::targets::snapshot(), window, name, x, y);
        for _ in 0..4 {
            let Some(dy) = self.bridge.height(surface).and_then(|h| crate::targets::scroll(y, h)) else { break };
            let h = self.bridge.height(surface).unwrap_or_default();
            if !self.bridge.scroll(surface, x, h / 2.0, dy) {
                break;
            }
            self.collect_targets();
            let Some(new) = crate::targets::center_y_of_rank(&crate::targets::snapshot(), window, name, r) else { break };
            if (new - y).abs() < 1.0 {
                break;
            }
            y = new;
        }
        y
    }

    /// AT-SPI question: collection on demand, PURE reply of `atspi::answer`, action injected into the window.
    fn call_atspi(&mut self, c: &BusConnection, m: &Message) -> Result<Message, String> {
        let Some(o) = m.path().as_deref().and_then(crate::atspi::object) else {
            return m.error(crate::atspi::OBJECT_UNKNOWN, "object unknown to the shell");
        };
        self.collect_targets();
        let tree = crate::atspi::tree(crate::targets::snapshot());
        let me = c.name_unique().unwrap_or_default();
        let (iface, member) = (m.interface().unwrap_or_default(), m.member().unwrap_or_default());
        match crate::atspi::answer(&tree, &me, self.core.atspi_id, o, &iface, &member, &m.arguments()) {
            crate::atspi::Suite::Values(v) => {
                let mut r = m.reply()?;
                r.add(&v)?;
                Ok(r)
            }
            crate::atspi::Suite::Error(name, text) => m.error(name, &text),
            crate::atspi::Suite::Activate { surface, x, y, name, window } => {
                let y = self.bring_en_view(surface, x, y, &name, &window);
                let done = self.bridge.activate(surface, x, y);
                // Trace of what an AI (or a test) does on the machine: always in the journal.
                // Aimed point and height of the window in the journal: a « nothing under the point » reads without guessing (02/12).
                let h = self.bridge.height(surface).unwrap_or_default();
                if done {
                    eprintln!("coquille: AT-SPI: « {name} » of {window} activated");
                } else {
                    eprintln!("coquille: AT-SPI: « {name} » of {window} not taken (nothing under the point {x:.0}, {y:.0}; window {h:.0} high)");
                }
                let mut r = m.reply()?;
                r.add(&[Value::Boolean(done)])?;
                Ok(r)
            }
            crate::atspi::Suite::Write { surface, x, y, name, window, text, secret } => {
                let y = self.bring_en_view(surface, x, y, &name, &window);
                let done = self.bridge.activate(surface, x, y) && self.bridge.write(surface, &text);
                // 🛑 A masked field NEVER gives its text to the journal (password): only its length.
                let said = if secret { format!("{} hidden character(s)", text.chars().count()) } else { format!("« {text} »") };
                eprintln!("coquille: AT-SPI: « {name} » of {window} {}", if done { format!("written: {said}") } else { "not taken".into() });
                let mut r = m.reply()?;
                r.add(&[Value::Boolean(done)])?;
                Ok(r)
            }
            crate::atspi::Suite::SetId(id) => {
                self.core.atspi_id = id;
                m.reply()
            }
        }
    }
}

/// Pid of the process at the other end of the Wayland socket (`SO_PEERCRED`, socket(7)): the compositor. `None` if unreadable.
fn pid_of_compositor(conn: &Connection) -> Option<u32> {
    use std::os::fd::AsRawFd;
    let fd = conn.backend().poll_fd().as_raw_fd();
    // SAFETY: `ucred` is a plain aggregate of integers; getsockopt writes at most `len` bytes.
    let mut cred: libc::ucred = unsafe { std::mem::zeroed() };
    let mut len = std::mem::size_of::<libc::ucred>() as libc::socklen_t;
    let r = unsafe { libc::getsockopt(fd, libc::SOL_SOCKET, libc::SO_PEERCRED, (&raw mut cred).cast(), &mut len) };
    (r == 0 && cred.pid > 0).then_some(cred.pid as u32)
}

/// pidfd of any process (Linux ≥ 5.3): readable when it ends. `None` if it is already finished.
fn pidfd_of(pid: u32) -> Option<OwnedFd> {
    let fd = unsafe { libc::syscall(libc::SYS_pidfd_open, pid as libc::c_int, 0) } as RawFd;
    // SAFETY: new descriptor returned by the kernel, owned by us alone.
    (fd >= 0).then(|| unsafe { OwnedFd::from_raw_fd(fd) })
}

const SYSTEMD: &str = "org.freedesktop.systemd1";
const SYSTEMD_PATH: &str = "/org/freedesktop/systemd1";
const SYSTEMD_MANAGER: &str = "org.freedesktop.systemd1.Manager";

/// The user's application in ITS OWN scope, the systemd convention for desktops (systemd.io « Desktop Environment
/// Integration »: `app-<launcher>-<ApplicationID>-<RANDOM>.scope`, the pid as the unique part). PURE: the unit's name
/// and the `StartTransientUnit(ssa(sv)a(sa(sv)))` arguments. A character a unit name refuses becomes `_`.
pub fn app_scope(id: &str, pid: u32) -> (String, Vec<crate::bus::Value>) {
    use crate::bus::Value::{Array, Str, Struct, Variant, U32};
    let base = id.strip_suffix(".desktop").unwrap_or(id);
    let clean: String = base.chars().map(|c| if c.is_ascii_alphanumeric() || matches!(c, '_' | '.' | ':') { c } else { '_' }).collect();
    let name = format!("app-coquille-{clean}-{pid}.scope");
    let props = vec![
        Struct(vec![Str("PIDs".into()), Variant(Box::new(Array("u".into(), vec![U32(pid)])))]),
        Struct(vec![Str("CollectMode".into()), Variant(Box::new(Str("inactive-or-failed".into())))]),
    ];
    (name.clone(), vec![Str(name), Str("fail".into()), Array("(sv)".into(), props), Array("(sa(sv))".into(), vec![])])
}

/// Is the process followed by this pidfd finished? Question asked to the kernel without waiting (poll, delay 0).
/// TESTS only: the loop judges the compositor through `process_finished_inside` (see `BOUND_END_COMPOSITOR`).
#[cfg(test)]
fn process_finished(pidfd: BorrowedFd) -> bool {
    process_finished_inside(pidfd, std::time::Duration::ZERO)
}

/// Does the process finish within the `bound`? Waits for a kernel EVENT (pidfd readable at its end), returned as soon as it
/// arrives; the bound only serves for the process that does not finish.
fn process_finished_inside(pidfd: BorrowedFd, bound: std::time::Duration) -> bool {
    use std::os::fd::AsRawFd;
    let mut p = libc::pollfd { fd: pidfd.as_raw_fd(), events: libc::POLLIN, revents: 0 };
    let ms = bound.as_millis().min(i32::MAX as u128) as i32;
    loop {
        let n = unsafe { libc::poll(&mut p, 1, ms) };
        if n < 0 && std::io::Error::last_os_error().kind() == std::io::ErrorKind::Interrupted {
            continue;
        }
        return n == 1 && p.revents & libc::POLLIN != 0;
    }
}

/// Wayland connection BROKEN: MAXIMUM delay for the compositor to finish. Declared reason: `indécidable` (alive-or-
/// frozen). Measured on 02/12 (session restarted): the socket closes BEFORE the end of the process; judged without waiting, the
/// « alive » compositor gave code 1, systemd RESTARTED the shell with the old signature, killed by PartOf
/// less than 1 s later. 🛑 DO NOT put `process_finished` (delay 0) back at this place: the parasitic restart comes back.
const BOUND_END_COMPOSITOR: std::time::Duration = std::time::Duration::from_secs(2);

/// Starts the shell and never returns (except on stop).
/// MAXIMUM delay between SIGTERM and the exit, if a piece still holds. Declared reason: `indécidable` (wf-recorder
/// only reads its stop at the next image; compositor dead = never an image again, alive-or-frozen not observable).
/// 🛑 Stay well BELOW `TimeoutStopSec` (90 s by default): otherwise systemd kills everything and the file stays unfinished.
const BOUND_STOP: std::time::Duration = std::time::Duration::from_secs(5);

/// MAXIMUM wait of the second start wave for the first image. Declared reason: `indécidable` (a compositor that never
/// presents is frozen or slow, not observable): past it, the other pieces start anyway (the password agent, the
/// notification server never wait for a picture that does not come).
const BOUND_FIRST_IMAGE: std::time::Duration = std::time::Duration::from_secs(2);

/// The start waves (16/12/2026), read from each piece's DECLARATION (`Piece::start_when`), registry order kept:
/// (at login, after the first image, on demand). Pure, tested (`first_image_before_the_other_pieces`).
pub(crate) fn waves(when: &[StartWhen]) -> (Vec<usize>, Vec<usize>, Vec<usize>) {
    let of = |w: StartWhen| (0..when.len()).filter(|&i| when[i] == w).collect::<Vec<usize>>();
    (of(StartWhen::AtLogin), of(StartWhen::AfterFirstImage), of(StartWhen::OnDemand))
}

/// The second wave starts when the first image is presented, when the first wave shows nothing (no screen: no bar),
/// or past `BOUND_FIRST_IMAGE`; never twice (`pending` = a second wave still waits). Pure, tested.
pub(crate) fn second_wave_due(pending: bool, presented: bool, any_visible: bool, waited: std::time::Duration) -> bool {
    pending && (presented || !any_visible || waited >= BOUND_FIRST_IMAGE)
}

/// The start is finished once: every piece started and every surface's first image presented. Pure, tested.
pub(crate) fn start_finished_now(announced: bool, all_started: bool, presented: bool) -> bool {
    !announced && all_started && presented
}

/// The loop's sleep: the next Slint timer, cut to what is left of a pending bound. Pure, tested.
pub(crate) fn wait_bound(timer: Option<std::time::Duration>, left: Option<std::time::Duration>) -> Option<std::time::Duration> {
    match (timer, left) {
        (Some(t), Some(l)) => Some(t.min(l)),
        (t, l) => t.or(l),
    }
}

/// What an event does to one piece (16/12/2026, launchd's rule: a request is NEVER lost, it starts its service).
#[derive(Debug, PartialEq)]
pub(crate) enum Delivery {
    Skip,
    Deliver,
    /// A request addressed to THIS piece (`Address::Piece`: Ouvrir, its fd, its window) while it still waits for the
    /// second wave: the piece starts now, then receives it. Measured 16/12 (bench 1797435031): Settings opened right
    /// after a restart never appeared (16, 19, 69, 74 RED), the request was dropped.
    StartThenDeliver,
}

/// 🛑 A broadcast (`Address::All`: Hyprland, minute, screens…) to a waiting piece is skipped: its `start` reads the
/// current state. A request addressed to it starts it first: NEVER dropped. Pure, tested.
pub(crate) fn delivery(waiting: bool, addressed: bool, directed: bool) -> Delivery {
    match (addressed, waiting, directed) {
        (false, _, _) => Delivery::Skip,
        (true, false, _) => Delivery::Deliver,
        (true, true, true) => Delivery::StartThenDeliver,
        (true, true, false) => Delivery::Skip,
    }
}

/// The core's start in named stages, said in ONE journal line (`core ready in 368 ms (platform 2 ms, wayland 1 ms, …)`):
/// a slow stage names itself (route 54 quotes the line), never guessed again.
struct Stages {
    last: std::time::Instant,
    said: String,
}

impl Stages {
    fn new(start: std::time::Instant) -> Self {
        Stages { last: start, said: String::new() }
    }
    fn mark(&mut self, name: &str) {
        let now = std::time::Instant::now();
        let between = if self.said.is_empty() { "" } else { ", " };
        self.said += &format!("{between}{name} {} ms", now.duration_since(self.last).as_millis());
        self.last = now;
    }
    fn said(&self) -> &str {
        &self.said
    }
}

/// Piece `i` starts now: out of the second wave, which never starts it twice. Pure, tested.
pub(crate) fn no_longer_waiting(waiting: &mut Vec<usize>, i: usize) {
    waiting.retain(|&w| w != i);
}

/// The first wave's sources, asked once its image is out (`Piece::after_first_image`), timed like `start_pieces`.
fn after_first_image(app: &mut App, which: &[usize]) {
    each_timed(app, which, "after first image", |p, ctx| p.after_first_image(ctx));
}

/// Starts `which`, then says in ONE journal line how long each start took (`start: bar 412 ms, dock 9 ms`): a slow
/// start names itself (route 54 reads this line into its breakdown), never guessed again.
fn start_pieces(app: &mut App, which: &[usize]) {
    each_timed(app, which, "start", |p, ctx| {
        if let Err(e) = p.start(ctx) {
            eprintln!("coquille: piece « {} » did not start: {e}", p.name().text());
        }
    });
}

/// Runs `step` on each piece of `which` and journals `coquille: <label>: bar N ms, dock N ms` in ONE line: the only
/// timing of the start sequence (route 54 quotes it), never a second copy.
fn each_timed(app: &mut App, which: &[usize], label: &str, mut step: impl FnMut(&mut dyn Piece, &mut Context)) {
    let mut times = Vec::with_capacity(which.len());
    for &i in which {
        let t = std::time::Instant::now();
        let (mut ctx, p) = app.context_and_piece(i);
        step(&mut **p, &mut ctx);
        times.push(format!("{} {} ms", p.name().text(), t.elapsed().as_millis()));
    }
    if !times.is_empty() {
        eprintln!("coquille: {label}: {}", times.join(", "));
    }
}

impl Core {
    pub(crate) fn keep_output(&mut self, piece: NamePiece, keep: bool) {
        if keep {
            self.kept.insert(piece);
        } else {
            self.kept.remove(&piece);
        }
    }
}

/// SIGTERM blocked then read by signalfd (the kernel delivers it as a readable descriptor: no timer, no
/// asynchronous handler). 🛑 MANDATORY with `KillMode=mixed`: without it, the shell dies on the spot and
/// systemd kills wf-recorder by SIGKILL (unfinished file); without `mixed`, wf-recorder receives SIGTERM and blocks 90 s.
fn signal_stop() -> Option<OwnedFd> {
    unsafe {
        let mut mask: libc::sigset_t = std::mem::zeroed();
        libc::sigemptyset(&mut mask);
        libc::sigaddset(&mut mask, libc::SIGTERM);
        if libc::sigprocmask(libc::SIG_BLOCK, &mask, std::ptr::null_mut()) != 0 {
            return None;
        }
        let fd = libc::signalfd(-1, &mask, libc::SFD_NONBLOCK | libc::SFD_CLOEXEC);
        (fd >= 0).then(|| OwnedFd::from_raw_fd(fd))
    }
}

pub fn start(all: Vec<Box<dyn crate::piece::Piece>>, coverage: Option<Coverage>) -> ! {
    // 🛑 SIGTERM blocked FIRST, before any thread (PipeWire `module-rt`, Slint): a thread inherits the mask of its
    // creator. Blocked afterwards (02/12, route 57 RED): the signal fell on a PipeWire thread, default action,
    // shell killed outright, video unfinished. The started programs leave with an EMPTY mask (std::process resets it at exec).
    let core_started = std::time::Instant::now(); // the core's own share of the start, said before the first wave
    let fd_stop = signal_stop();
    let mut stages = Stages::new(core_started);
    let last = Rc::new(std::cell::RefCell::new(None));
    slint::platform::set_platform(Box::new(ShellPlatform { last: last.clone() })).expect("plateforme Slint");
    // Light mode KEPT (12/21): scheme of the process set BEFORE any window, each piece is born in the right theme.
    crate::appearance::apply_process(crate::switches::Switch::ModeLight.active());
    stages.mark("platform");

    let conn = match Connection::connect_to_env() {
        Ok(c) => c,
        Err(e) => {
            eprintln!("coquille: no Wayland compositor (WAYLAND_DISPLAY): {e}");
            std::process::exit(1);
        }
    };
    // 🛑 OUR compositor = the process at the other end of the Wayland socket, given by the KERNEL (`SO_PEERCRED`), followed
    // by a pidfd. NEVER a file name: at a restarted session, the new Hyprland takes `wayland-1` again (measured
    // on 02/12: « Broken pipe (compositor alive) », restarts in a loop, shell 7 min on the DEAD instance). The rest
    // (signature removed, stop with the session) = Hyprland's official path: coquille.service PartOf=graphical-session.target.
    let end_compositor = pid_of_compositor(&conn).and_then(pidfd_of);
    stages.mark("wayland");
    let (globals, file_wl) = registry_queue_init::<App>(&conn).expect("registre Wayland");
    stages.mark("registry"); // a round trip: the compositor's first answer, slow while it is still starting
    let qh = file_wl.handle();
    let mut event_loop: EventLoop<'static, App> = EventLoop::try_new().expect("boucle calloop");
    let h = event_loop.handle();

    let bridge = match Bridge::new(&globals, &qh, conn.clone(), h.clone(), last) {
        Ok(p) => p,
        Err(e) => {
            eprintln!("coquille: {e}");
            std::process::exit(1);
        }
    };
    stages.mark("bridge");
    let core = Core::new(h.clone(), coverage);
    let pieces = all.into_iter().map(|p| {
        let ab = p.subscriptions();
        (p, ab)
    });
    let mut app = App { bridge, core, pieces: pieces.collect(), waiting: Vec::new(), second_wave: Vec::new() };
    // ONE round trip before the pieces start: the screens (`wl_output`, their name) are then known, and the
    // bar sits on each of them from the start. Reply of the compositor, never a fixed-length wait.
    let mut file_wl = file_wl;
    if let Err(e) = file_wl.roundtrip(&mut app) {
        eprintln!("coquille: initial Wayland round trip: {e}");
    }
    WaylandSource::new(conn.clone(), file_wl).insert(h.clone()).expect("source Wayland");
    stages.mark("round trip");

    // SINGLE instance per session: the core's D-Bus name decides (the D-Bus daemon is the arbiter, no home-made lock).
    match app.core.dbus(WhichBus::Session).and_then(|c| c.ask_name(NAME_DBUS)) {
        Ok(true) => {}
        Ok(false) => {
            eprintln!("coquille: a coquille already runs on this session ({NAME_DBUS} is taken)");
            std::process::exit(CODE_ALREADY_LAUNCHED);
        }
        Err(e) => eprintln!("coquille: session bus unavailable, service {NAME_DBUS} missing: {e}"),
    }
    // Accessibility (AT-SPI): address of the bus asked WITHOUT waiting; the reply opens the bus (recevoir_dbus).
    let request = Message::call("org.a11y.Bus", "/org/a11y/bus", "org.a11y.Bus", "GetAddress")
        .and_then(|m| app.core.dbus(WhichBus::Session).and_then(|c| c.send(&m)));
    match request {
        Ok(n) => app.core.atspi_address = Some(n),
        Err(e) => eprintln!("coquille: accessibility (AT-SPI) not requested: {e}"),
    }
    stages.mark("d-bus");

    let subscribed = app.pieces.iter().fold(Subscriptions::default(), |a, (_, b)| Subscriptions { hypr: a.hypr || b.hypr, minute: a.minute || b.minute, calls: &[], sound: a.sound || b.sound });
    if subscribed.minute {
        // ONE wake-up per minute, aligned on the change of minute (never a loop every second).
        let file = app.core.file.clone();
        h.insert_source(Timer::from_duration(common::delay_next_minute()), move |_, _, _| {
            file.push(Address::All, Event::Minute);
            TimeoutAction::ToDuration(common::delay_next_minute())
        })
        .expect("minute timer");
    }
    if subscribed.hypr {
        match common::open_events() {
            Some(stream) => {
                let file = app.core.file.clone();
                let mut lines = common::Lines::default();
                h.insert_source(Generic::new(stream, Interest::READ, Mode::Level), move |_, stream, _| {
                    use std::io::Read;
                    let mut buffer = [0u8; 4096];
                    let mut s: &std::os::unix::net::UnixStream = stream;
                    loop {
                        match s.read(&mut buffer) {
                            Ok(0) => {
                                eprintln!("coquille: Hyprland event socket closed");
                                return Ok(PostAction::Remove);
                            }
                            Ok(n) => lines.push(&buffer[..n], |l| {
                                if let Some(e) = hypr::translate(l) {
                                    file.push(Address::All, Event::Hypr(e));
                                }
                            }),
                            Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => return Ok(PostAction::Continue),
                            Err(e) => return Err(e),
                        }
                    }
                })
                .expect("source Hyprland");
            }
            None => eprintln!("coquille: Hyprland event socket not found (outside a Hyprland session?)"),
        }
    }

    // 🛑 FIRST IMAGE FIRST (16/12/2026, route 54 measured on a VM copy: bar and dock seen 1.7 s after Hyprland's
    // start, the first image waiting behind the start of the notification server, AT-SPI, Settings' D-Bus calls...).
    // Each piece DECLARES when it starts (`Piece::start_when`): `AtLogin` alone first; `AfterFirstImage` once that
    // image is presented (`second_wave_due`); `OnDemand` at its first request (`delivery`). NEVER start every piece
    // before the first image again: guard `first_image_before_the_other_pieces`.
    let when: Vec<StartWhen> = app.pieces.iter().map(|(p, _)| p.start_when()).collect();
    let (first, second, on_demand) = waves(&when);
    stages.mark("hyprland events");
    eprintln!("coquille: core ready in {} ms ({})", core_started.elapsed().as_millis(), stages.said());
    start_pieces(&mut app, &first);
    app.waiting = [second.as_slice(), on_demand.as_slice()].concat();
    app.second_wave = second;
    let first_wave_started = std::time::Instant::now();

    match fd_stop {
        Some(fd) => {
            let file = app.core.file.clone();
            h.insert_source(Generic::new(fd, Interest::READ, Mode::Level), move |_, fd, app: &mut App| {
                let mut info = [0u8; std::mem::size_of::<libc::signalfd_siginfo>()];
                while unsafe { libc::read(std::os::fd::AsRawFd::as_raw_fd(&**fd), info.as_mut_ptr().cast(), info.len()) } > 0 {}
                app.core.update = Update::Idle;
                begin_stop(app, &file, "stop requested (SIGTERM)");
                Ok(PostAction::Continue)
            })
            .expect("stop source");
        }
        None => eprintln!("coquille: SIGTERM not intercepted (signalfd): a recording in progress will end unfinished"),
    }
    watch_own_program(&h);

    let mut announced = false;
    let mut settled = false; // first image out (or bound): first wave's sources asked, second wave started
    let mut drawing = std::time::Duration::ZERO; // our own rendering until the first image, said with it (route 54)
    loop {
        slint::platform::update_timers_and_animations();
        app.dispatch();
        // 🛑 Surfaces whose `Win` a piece dropped this turn die HERE, before drawing (src/bridge/mod.rs, 16/12/2026).
        app.bridge.destroy_dropped();
        let drawn = std::time::Instant::now();
        app.bridge.draw_all();
        if !settled {
            drawing += drawn.elapsed();
        }
        if second_wave_due(!settled, app.bridge.all_presented(), app.bridge.any_visible(), first_wave_started.elapsed()) {
            settled = true;
            eprintln!(
                "coquille: first image delivered {} ms after the first wave (drawing {} ms, compositor's first configure {} ms)",
                first_wave_started.elapsed().as_millis(),
                drawing.as_millis(),
                app.bridge.wait_compositor.waited.map_or(0, |d| d.as_millis())
            );
            // The first wave asks its sources now (`Piece::after_first_image`), then the second wave starts.
            after_first_image(&mut app, &first);
            let second = std::mem::take(&mut app.second_wave);
            for &i in &second {
                no_longer_waiting(&mut app.waiting, i);
            }
            start_pieces(&mut app, &second);
            continue; // their surfaces and events: this same loop, next turn, before any sleep
        }
        if start_finished_now(announced, settled, app.bridge.all_presented()) {
            announced = true;
            common::announce_first_image();
            // 🛑 Start finished (pieces started, 1st image set): the heap keeps the FREED pages of the start
            // (index of the applications, icons, fonts, D-Bus replies read then thrown away). Giving them back ONCE lowers the
            // memory at rest (20-relance, cap tests/banc/memoire.txt; 02/12: 3,404 KiB for 3,400). ~1 ms.
            crate::memory::release_memory();
        }
        // Program replaced by an update: restart only once NOTHING of ours runs beside us in the service (pacman
        // started from Settings, a recording...): KillMode=mixed would kill it at our exit. Checked at each turn
        // of the loop: the end of such a child is itself an event (its pipe, its pidfd) that wakes the loop.
        if restart_due(app.core.update, app.core.stop, || own_cgroup_procs(), std::process::id()) {
            app.core.update = Update::Restarting;
            let file = app.core.file.clone();
            begin_stop(&mut app, &file, "program updated on disk: restarting on the new one");
        }
        // ⚠️ Delay = the next timer ASKED by Slint (animation, `slint::Timer` of a piece), otherwise `None`:
        // sleep until the next event. NEVER a fixed delay.
        // Stop asked and nothing left to finish: clean exit (0, systemd does not restart a wanted stop; `CODE_RESTART`
        // after an update, systemd starts the new program).
        if app.core.stop && app.core.kept.is_empty() {
            std::process::exit(exit_code(app.core.update));
        }
        let delay = wait_bound(
            slint::platform::duration_until_next_timer_update(),
            (!settled).then(|| BOUND_FIRST_IMAGE.saturating_sub(first_wave_started.elapsed())),
        );
        // 🛑 The ONE give-back of freed memory (src/memory.rs): here, AFTER every free of the turn, before sleeping.
        // A piece never trims; a close only asks (bridge `destroy`), a forgotten one is caught by the free heap's growth.
        crate::memory::release_if_due(at_rest(delay));
        if let Err(e) = event_loop.dispatch(delay, &mut app) {
            // Compositor gone (end of session) ⇒ clean exit 0 (systemd does not restart; the next Hyprland
            // restarts the shell AFTER import-environment); compositor alive ⇒ real failure ⇒ code 1, restarted.
            // Alive = its pidfd is not readable within `BOUND_END_COMPOSITOR` (the kernel says it as soon as it ends). Fallback
            // ONLY if the pid was unreadable at start: the old judgement through the socket's file.
            let compositor_alive = match &end_compositor {
                Some(fd) => !process_finished_inside(fd.as_fd(), BOUND_END_COMPOSITOR),
                None => crate::xdg::execution()
                    .zip(std::env::var_os("WAYLAND_DISPLAY"))
                    .is_some_and(|(d, w)| std::path::Path::new(&d).join(w).exists()),
            };
            eprintln!("coquille: loop stopped: {e} (compositor {})", if compositor_alive { "alive" } else { "gone" });
            std::process::exit(if compositor_alive { 1 } else { 0 });
        }
    }
}

/// The loop is AT REST when it sleeps with no timer, or none before 100 ms: an animation (16 ms) never pays a
/// give-back per frame, a blinking cursor (500 ms) or the clock does not prevent one. Pure, tested (`at_rest_without_a_near_timer`).
pub fn at_rest(delay: Option<std::time::Duration>) -> bool {
    delay.is_none_or(|d| d >= std::time::Duration::from_millis(100))
}

/// A user's application never gets its output on a pipe of ours: nobody reads it, and a pipe never read kills
/// the app (SIGPIPE) at its first write once the coquille drops its end. Test `an_app_output_is_never_piped`.
pub const APP_PIPE: bool = false;

impl Core {
    /// The state at start (tested: a shell born « stopping » would exit at once, one born « updating » would restart).
    fn new(event_loop: LoopHandle<'static, App>, coverage: Option<Coverage>) -> Core {
        Core { event_loop, file: File::default(), dbus: HashMap::new(), fds: HashMap::new(), reply_deferred: false, stop: false, kept: HashSet::new(), update: Update::Idle, atspi_address: None, atspi_id: 0, coverage, env_launched: Vec::new(), sound: None, sound_last: Default::default() }
    }

    /// Opens the shared sound connection if it is closed (start of a reader, gesture after a lost connection).
    /// Idempotent: the second reader finds it open. An error is SAID; the readers keep `known: false`.
    pub fn sound_connect(&mut self) {
        if self.sound.is_some() {
            return;
        }
        let (s, fd) = match crate::pw::sound::Sound::open() {
            Ok(x) => x,
            Err(e) => return eprintln!("coquille: sound: {e}"),
        };
        let t = self.event_loop.insert_source(Generic::new(fd, Interest::READ, Mode::Level), |_, _, app: &mut App| {
            app.core.sound_pump();
            Ok(PostAction::Continue)
        });
        match t {
            Ok(t) => {
                self.sound = Some((s, t));
                self.sound_pump();
            }
            Err(e) => eprintln!("coquille: sound: PipeWire in the loop: {e}"),
        }
    }

    /// Last state sent (`known: false` while PipeWire said nothing or the connection is closed).
    pub fn sound_state(&self) -> crate::pw::sound::StateSound {
        self.sound_last.clone()
    }

    /// Consumes what PipeWire sent; connection lost ⇒ said, closed (source removed BEFORE the connection is dropped).
    /// A CHANGE of state is broadcast (`sound_change`, pure); the same state twice is never sent.
    fn sound_pump(&mut self) {
        let mut lost = None;
        if let Some((s, _)) = self.sound.as_mut() {
            s.iterate();
            lost = s.error();
        }
        if let Some(e) = lost {
            eprintln!("coquille: sound: {e}; reconnecting at the next gesture");
            if let Some((s, t)) = self.sound.take() {
                self.event_loop.remove(t);
                drop(s);
            }
        }
        let now = self.sound.as_ref().map(|(s, _)| s.state()).unwrap_or_default();
        if let Some(e) = sound_change(&self.sound_last, now) {
            self.sound_last = e.clone();
            self.file.push(Address::All, Event::Sound(e));
        }
    }
}

/// What the core sends after reading PipeWire: the new state when it CHANGED, nothing otherwise. PURE (tested).
fn sound_change(last: &crate::pw::sound::StateSound, now: crate::pw::sound::StateSound) -> Option<crate::pw::sound::StateSound> {
    (*last != now).then_some(now)
}

/// Exit code after a stop: 0 = wanted stop (never restarted), `CODE_RESTART` = restart on the updated program
/// (coquille.service `Restart=on-failure` restarts every code but `CODE_ALREADY_LAUNCHED`).
pub const CODE_RESTART: i32 = 75;
fn exit_code(update: Update) -> i32 {
    if update == Update::Restarting { CODE_RESTART } else { 0 }
}

/// ONE stop path (SIGTERM, update): `Event::Stop` broadcast, pieces with work to finish hold the exit
/// (`Context::keep_output`), exit at `kept` empty or at `BOUND_STOP`.
fn begin_stop(app: &mut App, file: &File, why: &str) {
    if app.core.stop {
        return;
    }
    app.core.stop = true;
    eprintln!("coquille: {why}");
    file.push(Address::All, Event::Stop);
    // Wake-up at the bound: the loop never sleeps beyond it, even if nothing else arrives.
    let _ = app.core.event_loop.insert_source(Timer::from_duration(BOUND_STOP), |_, _, app: &mut App| {
        eprintln!("coquille: stopping after {} s, still held by {:?}", BOUND_STOP.as_secs(), app.core.kept);
        std::process::exit(exit_code(app.core.update))
    });
}

/// Live update (13/12/2026): the KERNEL says when our program file is replaced (inotify on its folder: a package
/// manager writes a new file then closes it, or renames one over it). Only under systemd (`INVOCATION_ID`): nobody
/// else would start us again. Never a poll, never the package manager's name.
fn watch_own_program(h: &LoopHandle<'static, App>) {
    if std::env::var_os("INVOCATION_ID").is_none() {
        return;
    }
    let Some((folder, name)) = std::env::current_exe().ok().and_then(|p| Some((p.parent()?.to_path_buf(), p.file_name()?.to_os_string()))) else {
        eprintln!("coquille: own program path unreadable: an update will wait for the next login");
        return;
    };
    let fd = unsafe { libc::inotify_init1(libc::IN_NONBLOCK | libc::IN_CLOEXEC) };
    let c = std::ffi::CString::new(std::os::unix::ffi::OsStrExt::as_bytes(folder.as_os_str())).unwrap_or_default();
    if fd < 0 || unsafe { libc::inotify_add_watch(fd, c.as_ptr(), libc::IN_CLOSE_WRITE | libc::IN_MOVED_TO) } < 0 {
        eprintln!("coquille: update watch on {} not set ({}): an update will wait for the next login", folder.display(), std::io::Error::last_os_error());
        if fd >= 0 {
            unsafe { libc::close(fd) };
        }
        return;
    }
    let fd = unsafe { OwnedFd::from_raw_fd(fd) };
    let name = std::os::unix::ffi::OsStrExt::as_bytes(name.as_os_str()).to_vec();
    let r = h.insert_source(Generic::new(fd, Interest::READ, Mode::Level), move |_, fd, app: &mut App| {
        let mut buffer = [0u8; 4096];
        loop {
            let n = unsafe { libc::read(std::os::fd::AsRawFd::as_raw_fd(&**fd), buffer.as_mut_ptr().cast(), buffer.len()) };
            if n <= 0 {
                break;
            }
            if program_replaced(&inotify_names(&buffer[..n as usize]), &name, app.core.update) {
                app.core.update = Update::Waiting;
                eprintln!("coquille: own program replaced on disk: restart once nothing of ours runs beside us");
            }
        }
        Ok(PostAction::Continue)
    });
    if let Err(e) = r {
        eprintln!("coquille: update watch not inserted: {e}");
    }
}

/// Names carried by a buffer of `inotify_event` (PURE, tested): `wd i32, mask u32, cookie u32, len u32, name[len]`
/// (name padded with NULs).
pub fn inotify_names(mut b: &[u8]) -> Vec<&[u8]> {
    const HEAD: usize = 16;
    let mut out = Vec::new();
    while b.len() >= HEAD {
        let len = u32::from_ne_bytes([b[12], b[13], b[14], b[15]]) as usize;
        let Some(name) = b.get(HEAD..HEAD + len) else { break };
        out.push(&name[..name.iter().position(|&c| c == 0).unwrap_or(len)]);
        b = &b[HEAD + len..];
    }
    out
}

/// Processes of our own cgroup (the service), read from the kernel: `/proc/self/cgroup` (`0::<path>`, cgroup v2)
/// then `/sys/fs/cgroup<path>/cgroup.procs`.
fn own_cgroup_procs() -> Option<String> {
    let c = std::fs::read_to_string("/proc/self/cgroup").ok()?;
    let path = c.lines().find_map(|l| l.strip_prefix("0::"))?;
    std::fs::read_to_string(format!("/sys/fs/cgroup{path}/cgroup.procs")).ok()
}

/// Restart on the updated program NOW? (PURE, tested): an update waits, no stop is under way, and we are alone in
/// the service. `procs` is read only when the first two hold (one file read per loop turn at most while waiting).
pub fn restart_due(update: Update, stopping: bool, procs: impl FnOnce() -> Option<String>, me: u32) -> bool {
    update == Update::Waiting && !stopping && procs().is_some_and(|p| alone_in_cgroup(&p, me))
}

/// Does this inotify batch say OUR program file was replaced, for the first time? (PURE, tested.)
pub fn program_replaced(names: &[&[u8]], own: &[u8], update: Update) -> bool {
    update == Update::Idle && names.iter().any(|n| *n == own)
}

/// Are we the ONLY process of the service? (PURE, tested; `cgroup.procs` lists processes, never threads.)
pub fn alone_in_cgroup(procs: &str, me: u32) -> bool {
    let pids: Vec<u32> = procs.split_whitespace().filter_map(|p| p.parse().ok()).collect();
    pids == [me]
}

#[cfg(test)]
mod tests_compositor {
    /// The exit 0 « compositor gone » rests on this judgement: alive ⇒ false, dead ⇒ true, on a REAL process.
    #[test]
    fn pidfd_says_alive_then_finished() {
        use std::os::fd::AsFd;
        let mut child = std::process::Command::new("sleep").arg("30").spawn().unwrap();
        let fd = super::pidfd_of(child.id()).expect("pidfd_open");
        assert!(!super::process_finished(fd.as_fd()), "vivant");
        child.kill().unwrap();
        child.wait().unwrap();
        assert!(super::process_finished(fd.as_fd()), "fini");
    }

    /// Socket break BEFORE the end of the process (session restarted): the bounded wait sees the end as soon as it
    /// arrives, and says « alive » of a process that does not finish.
    #[test]
    fn expected_end_within_bound() {
        use std::os::fd::AsFd;
        use std::time::{Duration, Instant};
        let mut short = std::process::Command::new("sleep").arg("0.2").spawn().unwrap();
        let fd = super::pidfd_of(short.id()).expect("pidfd_open");
        assert!(!super::process_finished(fd.as_fd()), "still alive at first look");
        let t = Instant::now();
        assert!(super::process_finished_inside(fd.as_fd(), super::BOUND_END_COMPOSITOR), "finished within the bound");
        assert!(t.elapsed() < Duration::from_secs(1), "returned at the end of the process, not at the bound ({:?})", t.elapsed());
        short.wait().unwrap();
        let mut long = std::process::Command::new("sleep").arg("30").spawn().unwrap();
        let fd = super::pidfd_of(long.id()).expect("pidfd_open");
        assert!(!super::process_finished_inside(fd.as_fd(), Duration::from_millis(50)), "alive beyond the bound");
        long.kill().unwrap();
        long.wait().unwrap();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::bus::EventHypr;

    /// Reads a NON-BLOCKING pipe of `spawn` until its REAL end (last write end closed).
    /// 🛑 MANDATORY in these tests, never direct `read_to_end`/`read_to_string`: the tests run on several
    /// threads, and the process copied by ANOTHER test (between its fork and its exec) keeps for a moment the write end
    /// of our pipe ⇒ EAGAIN after `wait()` (measured on 02/12: 5 failures out of 12 of `standard_input_from_a_file`).
    /// Time: no delay — `poll` without bound, it is the kernel that knows when the pipe is finished.
    fn read_pipe(fd: OwnedFd) -> Vec<u8> {
        use std::io::Read;
        let mut f = std::fs::File::from(fd);
        let (mut read, mut bloc) = (Vec::new(), [0u8; 4096]);
        loop {
            match f.read(&mut bloc) {
                Ok(0) => return read,
                Ok(n) => read.extend_from_slice(&bloc[..n]),
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                    let mut p = libc::pollfd { fd: std::os::fd::AsRawFd::as_raw_fd(&f), events: libc::POLLIN, revents: 0 };
                    // SAFETY: a single valid pollfd, owned by `p` during the call.
                    unsafe { libc::poll(&mut p, 1, -1) };
                }
                Err(e) if e.kind() == std::io::ErrorKind::Interrupted => {}
                Err(e) => panic!("pipe read: {e}"),
            }
        }
    }

    /// Number of DIRECT reads of a pipe in the tests of this file (outside `read_pipe`): must stay 0.
    fn reading_directs(source: &str) -> usize {
        let trials = source.split_once(concat!("mod ", "tests {")).map_or("", |(_, t)| t);
        trials.matches(concat!(".read", "_to_")).count()
    }

    #[test]
    fn test_pipes_read_by_helper() {
        assert_eq!(reading_directs(include_str!("core.rs")), 0, "pipe read without read_pipe (intermittent EAGAIN)");
        let sabotaged = concat!("mod ", "tests {\n std::fs::File::from(fd).read", "_to_end(&mut v);");
        assert_eq!(reading_directs(sabotaged), 1, "guard BLIND on a direct read");
    }

    /// A program started by a shell that BLOCKS SIGTERM leaves with an empty mask (otherwise `pkill -TERM` on it
    /// does nothing: orca stayed on, 02/12). Seen red without `signals_renders`.
    /// `programs::BACKGROUND` programs run at idle CPU and disk priority; every other launch keeps the normal one.
    #[test]
    fn background_program_takes_only_idle_cpu_and_disk() {
        // Field 41 of /proc/<pid>/stat = scheduling policy (proc(5)): 5 = SCHED_IDLE, 0 = SCHED_OTHER.
        let read = |idle: bool| {
            let probe = background_priority(signals_renders(&mut Command::new("sh")), idle)
                .args(["-c", "cut -d' ' -f41 /proc/$$/stat; ionice -p $$"])
                .stdout(Stdio::piped())
                .output()
                .unwrap();
            String::from_utf8(probe.stdout).unwrap()
        };
        let background = read(true);
        assert!(background.starts_with("5\n") && background.contains("idle"), "background launch: {background}");
        let normal = read(false);
        assert!(normal.starts_with("0\n") && !normal.contains("idle"), "normal launch: {normal}");
    }

    #[test]
    fn program_launched_with_an_empty_mask() {
        unsafe {
            let mut m: libc::sigset_t = std::mem::zeroed();
            libc::sigemptyset(&mut m);
            libc::sigaddset(&mut m, libc::SIGTERM);
            libc::pthread_sigmask(libc::SIG_BLOCK, &m, std::ptr::null_mut());
        }
        let (mut child, fd) = spawn(&["sh", "-c", "grep SigBlk /proc/self/status"], true, None, &[]).unwrap();
        let _ = child.wait(); // NON-BLOCKING pipe: read once the program finished, never before
        let text = String::from_utf8(read_pipe(fd.expect("tube"))).unwrap();
        assert!(text.contains("SigBlk:\t0000000000000000"), "inherited mask: {text}");
    }

    /// Pipe of `launch_reading`: non-blocking (the loop must never wait) and read until the end.
    #[test]
    fn non_blocking_output_pipe() {
        let (mut child, fd) = spawn(&["sh", "-c", "printf \"abc$CARTE\""], true, None, &[("CARTE".into(), "-pci".into())]).unwrap();
        let fd = fd.expect("pipe returned");
        let flags = unsafe { libc::fcntl(std::os::fd::AsRawFd::as_raw_fd(&fd), libc::F_GETFL) };
        assert!(flags & libc::O_NONBLOCK != 0, "O_NONBLOCK obligatoire");
        child.wait().unwrap();
        let s = String::from_utf8(read_pipe(fd)).unwrap();
        assert_eq!(s, "abc-pci", "launch environment passed on (chosen graphics card)");
        let (mut e2, f2) = spawn(&["true"], false, None, &[]).unwrap();
        assert!(f2.is_none(), "without pipe: /dev/null");
        e2.wait().unwrap();
        assert!(spawn(&[], false, None, &[]).is_err());
    }

    #[test]
    fn an_app_output_is_never_piped() {
        let (mut child, fd) = spawn(&["sh", "-c", "echo an app writes"], super::APP_PIPE, None, &[]).unwrap();
        assert!(fd.is_none(), "a pipe nobody reads would kill the app at its first write");
        assert!(child.wait().unwrap().success());
    }

    /// `launch_input` (wl-copy of a capture): the file arrives AS IS on the standard input; without file,
    /// /dev/null (a program that reads its input never blocks).
    #[test]
    fn standard_input_from_a_file() {
        let path = std::env::temp_dir().join(format!("coquille-entree-{}", std::process::id()));
        std::fs::write(&path, b"PNG\x00\xff octets").unwrap();
        let read = |input: Option<std::fs::File>| {
            let (mut e, fd) = spawn(&["cat"], true, input, &[]).unwrap();
            e.wait().unwrap();
            read_pipe(fd.unwrap())
        };
        assert_eq!(read(Some(std::fs::File::open(&path).unwrap())), b"PNG\x00\xff octets");
        assert!(read(None).is_empty(), "without file: /dev/null");
        std::fs::remove_file(&path).unwrap();
    }

    /// The AT-SPI registry sets aside an application whose `Ping` fails: empty reply, never an error.
    #[test]
    fn ping_answers_without_error() {
        assert_eq!(values_peer(Some("Ping"), || unreachable!()), Ok(Ok(Vec::new())));
        assert_eq!(values_peer(Some("GetMachineId"), || Ok("abc\n".into())), Ok(Ok(vec![Value::Str("abc".into())])));
        assert_eq!(values_peer(Some("Autre"), || unreachable!()), Err(()));
    }

    #[test]
    fn deferred_dbus_reply_sends_nothing() {
        assert_eq!(issue(Some(7), false), Issue::Answer(7));
        assert_eq!(issue(Some(7), true), Issue::Answer(7), "a given reply leaves, even with the flag set");
        assert_eq!(issue::<u8>(None, true), Issue::Deferred);
        assert_eq!(issue::<u8>(None, false), Issue::Next);
    }

    #[test]
    fn screens_changed_broadcast_to_every_piece() {
        assert!(recipient(Address::All, &Event::ScreensChanges, NamePiece::Bar, Subscriptions::default()), "without subscription too");
    }

    #[test]
    fn closed_window_never_broadcast() {
        for ev in [Event::WindowClosed(crate::bridge::IdSurface::for_test(0)), Event::WindowLeft(crate::bridge::IdSurface::for_test(0))] {
            assert!(!recipient(Address::All, &ev, NamePiece::Settings, Subscriptions { hypr: true, minute: true, ..Default::default() }));
            assert!(recipient(Address::Piece(NamePiece::Settings), &ev, NamePiece::Settings, Subscriptions::default()));
        }
    }

    #[test]
    fn addressing_of_bus() {
        let nothing = Subscriptions::default();
        let hypr = Subscriptions { hypr: true, minute: false, ..Default::default() };
        let ev = Event::Hypr(EventHypr::FullScreen(true));
        assert!(recipient(Address::All, &ev, NamePiece::ModeGame, hypr));
        assert!(!recipient(Address::All, &ev, NamePiece::Dock, nothing), "not subscribed: nothing received");
        assert!(!recipient(Address::All, &Event::Minute, NamePiece::Bar, hypr));
        assert!(recipient(Address::All, &Event::Minute, NamePiece::Bar, Subscriptions { hypr: false, minute: true, ..Default::default() }));
        let open = Event::Open { argument: String::new() };
        assert!(recipient(Address::Piece(NamePiece::Launcher), &open, NamePiece::Launcher, nothing));
        assert!(!recipient(Address::Piece(NamePiece::Launcher), &open, NamePiece::Dock, nothing));
        assert!(!recipient(Address::All, &open, NamePiece::Launcher, nothing), "Ouvrir never broadcast");
    }

    /// Memory given back when the loop sleeps long only: never per animation frame, never blocked by the clock.
    #[test]
    fn at_rest_without_a_near_timer() {
        use std::time::Duration;
        assert!(at_rest(None));
        assert!(at_rest(Some(Duration::from_millis(100))));
        assert!(at_rest(Some(Duration::from_secs(60))));
        assert!(!at_rest(Some(Duration::from_millis(16))));
        assert!(!at_rest(Some(Duration::from_millis(99))));
        assert!(at_rest(Some(Duration::from_millis(500))), "a blinking cursor never blocks it");
    }

    /// The ONE sound connection: its state reaches the readers subscribed to `sound` only, and only on a change.
    #[test]
    fn sound_sent_to_its_readers_on_a_change_only() {
        use crate::pw::sound::StateSound;
        let ev = Event::Sound(StateSound::default());
        assert!(recipient(Address::All, &ev, NamePiece::Osd, Subscriptions { sound: true, ..Default::default() }));
        assert!(!recipient(Address::All, &ev, NamePiece::Dock, Subscriptions { hypr: true, minute: true, ..Default::default() }), "not subscribed");
        let a = StateSound { known: true, percent: 40, mute: false, micro: false, camera: false };
        assert_eq!(sound_change(&StateSound::default(), a.clone()), Some(a.clone()), "first known state sent");
        assert_eq!(sound_change(&a, a.clone()), None, "same state never sent twice");
        let muted = StateSound { mute: true, ..a.clone() };
        assert_eq!(sound_change(&a, muted.clone()), Some(muted), "a change is sent");
        assert_eq!(sound_change(&a, StateSound::default()), Some(StateSound::default()), "lost connection = unknown, sent");
    }

    /// Contract between pieces: an announcement reaches ALL pieces, without subscription (the bar reads the state
    /// « do not disturb » published by the notifications).
    #[test]
    fn announcement_broadcast_to_all_without_subscription() {
        let a = Event::Announcement(crate::bus::Announcement::DoNotDisturb(true));
        for n in NamePiece::ALL {
            assert!(recipient(Address::All, &a, n, Subscriptions::default()), "{n:?} did not receive the announcement");
        }
    }
}

#[cfg(test)]
mod tests_first_image {
    use super::{BOUND_FIRST_IMAGE, Delivery, delivery, no_longer_waiting, second_wave_due, start_finished_now, wait_bound, waves};
    use std::time::Duration;

    /// A REQUEST is never lost (16/12/2026, bench 1797435031: Settings opened right after a restart never appeared,
    /// 16, 19, 69, 74 RED): addressed to a piece still waiting for the second wave, it starts it, then is delivered.
    /// A broadcast to a waiting piece is skipped (its `start` reads the current state). And the loop decides
    /// through `delivery` only. Sabotages: a waiting piece's request skipped, a broadcast starting it.
    #[test]
    fn a_request_to_a_waiting_piece_starts_it() {
        assert_eq!(delivery(true, true, true), Delivery::StartThenDeliver, "request to a waiting piece");
        assert_eq!(delivery(true, true, false), Delivery::Skip, "broadcast to a waiting piece");
        assert_eq!(delivery(false, true, true), Delivery::Deliver, "request to a started piece");
        assert_eq!(delivery(false, true, false), Delivery::Deliver, "broadcast to a started piece");
        assert_eq!(delivery(true, false, true), Delivery::Skip, "not addressed");
        assert_eq!(delivery(false, false, false), Delivery::Skip, "not addressed");
        let mut waiting = vec![3, 5, 7];
        no_longer_waiting(&mut waiting, 5);
        assert_eq!(waiting, vec![3, 7], "started on demand: out of the second wave, never started twice");
        let src = include_str!("core.rs");
        let code = &src[..src.find("#[cfg(test)]\nmod tests_first_image").expect("this module")];
        assert!(code.contains("match delivery(waits, recipient(a, &ev, name, ab), matches!(a, Address::Piece(_)))"), "dispatch decides by `delivery`");
        assert!(!code.contains("waiting.contains(&i) {\n"), "no second rule beside `delivery`");
    }

    /// FIRST IMAGE (16/12/2026, route 54: 1.7 s): pieces seen at login alone first, the rest after their image or
    /// the bound; the loop never sleeps past the bound. And the start of `start` goes through the waves: a loop
    /// calling `.start(` on every piece before the first image is RED here (the class, never the instance).
    /// Sabotages: `partition` inverted, `presented ||` dropped, `!any_visible` dropped, `>=` to `>`, `min` to `max`,
    /// the old start loop put back.
    #[test]
    fn first_image_before_the_other_pieces() {
        use crate::piece::StartWhen::{AfterFirstImage as After, AtLogin as Login, OnDemand as Demand};
        assert_eq!(waves(&[After, Login, Demand, Login, After]), (vec![1, 3], vec![0, 4], vec![2]));
        assert!(second_wave_due(true, true, true, Duration::ZERO), "image presented");
        assert!(second_wave_due(true, false, false, Duration::ZERO), "nothing to show (no screen)");
        assert!(!second_wave_due(true, false, true, Duration::from_millis(100)), "image pending");
        assert!(second_wave_due(true, false, true, BOUND_FIRST_IMAGE), "bound reached");
        assert!(!second_wave_due(false, true, true, BOUND_FIRST_IMAGE), "already started: never twice");
        assert!(start_finished_now(false, true, true));
        assert!(!start_finished_now(true, true, true), "announced once");
        assert!(!start_finished_now(false, false, true), "second wave not started");
        assert!(!start_finished_now(false, true, false), "image not presented");
        assert_eq!(wait_bound(Some(Duration::from_secs(5)), Some(Duration::from_secs(1))), Some(Duration::from_secs(1)));
        assert_eq!(wait_bound(None, Some(Duration::from_secs(1))), Some(Duration::from_secs(1)));
        assert_eq!(wait_bound(Some(Duration::from_secs(1)), None), Some(Duration::from_secs(1)));
        assert_eq!(wait_bound(None, None), None);
        let src = include_str!("core.rs");
        let code = &src[..src.find("#[cfg(test)]\nmod tests_first_image").expect("this module")];
        assert_eq!(code.matches(".start(ctx)").count(), 1, "pieces start in ONE place, `start_pieces`");
        assert!(code.contains("start_pieces(&mut app, &first);"), "the first wave alone before the loop");
    }
}

#[cfg(test)]
mod tests_app_scope {
    use super::app_scope;
    use crate::bus::Value;

    #[test]
    fn an_app_gets_its_own_scope_named_by_the_systemd_convention() {
        let (name, args) = app_scope("org.gnome.Loupe.desktop", 4242);
        assert_eq!(name, "app-coquille-org.gnome.Loupe-4242.scope");
        let (odd, _) = app_scope("my app-2", 7);
        assert_eq!(odd, "app-coquille-my_app_2-7.scope", "a dash would split the convention's fields, a space is refused");
        assert_eq!(args.iter().map(|v| v.signature()).collect::<String>(), "ssa(sv)a(sa(sv))");
        let Value::Array(_, props) = &args[2] else { panic!("properties") };
        let Value::Struct(pids) = &props[0] else { panic!("PIDs") };
        assert!(matches!(&pids[0], Value::Str(k) if k == "PIDs"));
        assert!(matches!(&pids[1], Value::Variant(v) if matches!(&**v, Value::Array(_, p) if matches!(p[..], [Value::U32(4242)]))), "the app's own pid moves");
        assert!(matches!(&args[1], Value::Str(m) if m == "fail"));
    }
}

#[cfg(test)]
mod tests_live_update {
    use super::{alone_in_cgroup, exit_code, inotify_names, program_replaced, restart_due, Core, Update, CODE_ALREADY_LAUNCHED, CODE_RESTART};

    fn event(name: &[u8], padded: usize) -> Vec<u8> {
        let mut e = vec![1, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0, 0];
        e.extend_from_slice(&(padded as u32).to_ne_bytes());
        let mut n = name.to_vec();
        n.resize(padded, 0);
        e.extend(n);
        e
    }

    #[test]
    fn the_kernel_events_name_the_replaced_file() {
        let mut b = event(b"coquille", 16);
        b.extend(event(b"other", 8));
        b.extend(event(b"coquille.new", 16));
        assert_eq!(inotify_names(&b), [&b"coquille"[..], b"other", b"coquille.new"]);
        assert!(inotify_names(&b[..20]).is_empty(), "a cut event is never read past its end");
    }

    #[test]
    fn restart_only_alone_and_by_a_code_systemd_restarts() {
        assert!(alone_in_cgroup("42\n", 42));
        assert!(!alone_in_cgroup("42\n77\n", 42), "pacman or a recording beside us: wait, our exit would kill it");
        assert!(!alone_in_cgroup("", 42));
        assert_eq!(exit_code(Update::Idle), 0);
        assert_eq!(exit_code(Update::Waiting), 0, "a stop while an update waits is a wanted stop");
        assert_eq!(exit_code(Update::Restarting), CODE_RESTART);
        assert!(CODE_RESTART != 0 && CODE_RESTART != CODE_ALREADY_LAUNCHED, "0 and 3 are never restarted by coquille.service");
    }

    #[test]
    fn restart_due_only_when_waiting_not_stopping_and_alone() {
        let alone = || Some("42\n".to_string());
        assert!(restart_due(Update::Waiting, false, alone, 42));
        assert!(!restart_due(Update::Idle, false, alone, 42), "no update waiting");
        assert!(!restart_due(Update::Restarting, false, alone, 42), "already restarting");
        assert!(!restart_due(Update::Waiting, true, alone, 42), "a stop is already under way");
        assert!(!restart_due(Update::Waiting, false, || Some("42\n77\n".to_string()), 42), "a child beside us");
        assert!(!restart_due(Update::Waiting, false, || None, 42), "cgroup unreadable: never a restart");
        assert!(!restart_due(Update::Idle, false, || panic!("read while nothing waits"), 42), "the file is read only when needed");
    }

    #[test]
    fn program_replaced_once_and_only_for_our_file() {
        let names: [&[u8]; 2] = [b"other", b"coquille"];
        assert!(program_replaced(&names, b"coquille", Update::Idle));
        assert!(!program_replaced(&names, b"coquille", Update::Waiting), "already waiting: said once");
        assert!(!program_replaced(&names, b"coquille", Update::Restarting), "already restarting");
        assert!(!program_replaced(&names[..1], b"coquille", Update::Idle), "another file of the folder");
        assert!(!program_replaced(&[], b"coquille", Update::Idle));
    }

    #[test]
    fn a_new_shell_starts_idle() {
        let event_loop: super::EventLoop<'static, super::App> = super::EventLoop::try_new().unwrap();
        let c = Core::new(event_loop.handle(), None);
        assert!(!c.stop && !c.reply_deferred && c.kept.is_empty(), "born stopping = exits at once");
        assert_eq!(c.update, Update::Idle, "born updating = restarts at once");
        assert!(c.atspi_address.is_none() && c.atspi_id == 0 && c.env_launched.is_empty() && c.dbus.is_empty() && c.fds.is_empty());
    }
}
