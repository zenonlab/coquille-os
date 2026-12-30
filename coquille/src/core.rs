//! CORE (crate `coquille-core`, 22/12/2026: only the binary depends on it, so a change of the loop rebuilds no piece):
//! the single loop, its sources, the dispatch of events to the pieces, the core's D-Bus service.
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

mod core_engine;
mod core_app;

// The core's bricks seen under `crate::`, as in a piece.
use coquille_foundation::*;

use crate::bus::names::{A11Y_BUS, A11Y_BUS_PATH, COQUILLE, ERROR_UNKNOWN_METHOD, ERROR_UNKNOWN_OBJECT, SYSTEMD, SYSTEMD_MANAGER, SYSTEMD_PATH};
use std::collections::{HashMap, HashSet};
use std::os::fd::{AsFd, BorrowedFd, FromRawFd, OwnedFd, RawFd};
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
use crate::launching::{APP_PIPE, spawn};
use crate::piece::{Context, Engine, NamePiece, Piece, StartWhen, Subscriptions};
use crate::bridge::{Bridge, LoopTimers, ShellPlatform, Tick};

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
        Err(()) => m.error(ERROR_UNKNOWN_METHOD, "Peer: Ping, GetMachineId"),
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
    event_loop: LoopHandle<'static, App>,
    file: File,
    dbus: HashMap<WhichBus, (Rc<BusConnection>, RegistrationToken)>,
    /// Descriptors handed over by the pieces (PipeWire of the settings).
    fds: HashMap<(NamePiece, u64), RegistrationToken>,
    /// Set by `Context::defer_reply` during `Piece::call_dbus` (reset to false before each piece).
    reply_deferred: bool,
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
            // Any piece can have a menu open: a click elsewhere closes it.
            Event::Click(_) => true,
            // Ouvrir, Fd, ProcessusTermine, Interne, FenetreFermee, FenetreQuittee only make sense for ONE piece:
            // never broadcast.
            _ => false,
        },
    }
}

/// The loop's timers, lent to the bridge (`LoopTimers`: the bridge never knows the core).
struct Timers(LoopHandle<'static, App>);

impl LoopTimers for Timers {
    fn start(&self, delay: std::time::Duration, mut tick: Tick) -> Option<RegistrationToken> {
        let step = move |_, _: &mut (), app: &mut App| tick(&mut app.bridge).map_or(TimeoutAction::Drop, TimeoutAction::ToDuration);
        self.0.insert_source(Timer::from_duration(delay), step).ok()
    }
    fn stop(&self, token: RegistrationToken) {
        self.0.remove(token);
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
    let (globals, file_wl) = registry_queue_init::<Bridge>(&conn).expect("registre Wayland");
    stages.mark("registry"); // a round trip: the compositor's first answer, slow while it is still starting
    let qh = file_wl.handle();
    let mut event_loop: EventLoop<'static, App> = EventLoop::try_new().expect("boucle calloop");
    let h = event_loop.handle();

    let file = File::default();
    let bridge = match Bridge::new(&globals, &qh, conn.clone(), Box::new(Timers(h.clone())), file.clone(), last) {
        Ok(p) => p,
        Err(e) => {
            eprintln!("coquille: {e}");
            std::process::exit(1);
        }
    };
    stages.mark("bridge");
    let core = Core::new(h.clone(), file, coverage);
    let pieces = all.into_iter().map(|p| {
        let ab = p.subscriptions();
        (p, ab)
    });
    let mut app = App { bridge, core, pieces: pieces.collect(), waiting: Vec::new(), second_wave: Vec::new() };
    // ONE round trip before the pieces start: the screens (`wl_output`, their name) are then known, and the
    // bar sits on each of them from the start. Reply of the compositor, never a fixed-length wait.
    let mut file_wl = file_wl;
    if let Err(e) = file_wl.roundtrip(&mut app.bridge) {
        eprintln!("coquille: initial Wayland round trip: {e}");
    }
    h.insert_source(WaylandSource::new(conn.clone(), file_wl), |_, queue, app: &mut App| queue.dispatch_pending(&mut app.bridge)).expect("source Wayland");
    stages.mark("round trip");

    // SINGLE instance per session: the core's D-Bus name decides (the D-Bus daemon is the arbiter, no home-made lock).
    match app.core.dbus(WhichBus::Session).and_then(|c| c.ask_name(COQUILLE)) {
        Ok(true) => {}
        Ok(false) => {
            eprintln!("coquille: a coquille already runs on this session ({COQUILLE} is taken)");
            std::process::exit(CODE_ALREADY_LAUNCHED);
        }
        Err(e) => eprintln!("coquille: session bus unavailable, service {COQUILLE} missing: {e}"),
    }
    // Accessibility (AT-SPI): address of the bus asked WITHOUT waiting; the reply opens the bus (recevoir_dbus).
    let request = Message::call(A11Y_BUS, A11Y_BUS_PATH, A11Y_BUS, "GetAddress")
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
            crate::lock_screen::write_words();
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

impl Core {
    /// The state at start (tested: a shell born « stopping » would exit at once, one born « updating » would restart).
    fn new(event_loop: LoopHandle<'static, App>, file: File, coverage: Option<Coverage>) -> Core {
        Core { event_loop, file, dbus: HashMap::new(), fds: HashMap::new(), reply_deferred: false, stop: false, kept: HashSet::new(), update: Update::Idle, atspi_address: None, atspi_id: 0, coverage, env_launched: Vec::new(), sound: None, sound_last: Default::default() }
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
mod core_tests_compositor;

#[cfg(test)]
mod core_tests;

#[cfg(test)]
mod core_tests_first_image;

#[cfg(test)]
mod core_tests_app_scope;

#[cfg(test)]
mod core_tests_live_update;
