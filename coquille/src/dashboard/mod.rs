//! « tableau » PIECE (Super+G; Ctrl+Shift+Escape = Processes section): the « Dashboard » over the desktop,
//! the home-made equivalent of the Windows game bar, with NOTHING in memory at rest.
//! 🛑 NORMAL WINDOW since 28/11/2026 (`ctx.create_window`, class `coquille-tableau`, fixed LARGEUR × HAUTEUR):
//! floating and centred by the rule `dashboard-coquille` of hyprland.lua, ROUNDED and neon-bordered by Hyprland
//! (zero cost). As a « layer » surface, it had square corners without border and overlapped the dock. If you change
//! HAUTEUR, it MUST stay ≤ screen height − 176 (bar 32 + dock 62 + margin 10 + 2 × 36 of air): 600 for an
//! 800 screen (test `does_not_overlap_the_dock`). TRANSIENT panel: closes on Escape, on the same shortcut,
//! on Super+Q (`WindowClosed`) and when it LOSES the keyboard (`WindowLeft`), like the launcher.
//!
//! Arguments of `Ouvrir ss tableau <arg>`: empty = open/close; `processus` = open on the Processes section
//! (task manager) or close if it is already shown; `enregistrer` = start/stop the screen video
//! recording WITHOUT opening the panel. Escape (or the same shortcut) closes; Tab changes section.
//!
//! Content: mixer (output, input, applications) = CORE `pw::mixer` (shared with Settings > Sound), never copied; music (`playerctl --follow`, alive
//! only while the panel is open); capture (capture piece); recording (wf-recorder, card of the SCREENS or processor,
//! never the 7900 XT: `sources::node_render`) with indicator `Announcement::Recording` for the bar; do not disturb
//! (toggle of the notifications piece); game mode (Lua of the mode-jeu piece); recent clipboard (`cliphist list`,
//! 16 KiB read at most).
//!
//! 🛑 NOTHING AT REST: window created at EACH opening, DESTROYED at each closing (its `Win` dropped, src/bridge/mod.rs; 30/11, Settings
//! model), models emptied. /proc (processor, memory) read every 1 s ONLY while the panel is visible (`slint::Timer` stopped at closing);
//! the list of programs ONLY while the Processes section is visible. playerctl and cliphist ended at closing.
//! 🛑 The PipeWire connection is THROWN AWAY at each closing (`Drop` of `pw::mixer::Pw`: proxies, core, context,
//! loop): no PipeWire object at rest. What stays after the first opening (declared): the Slint component.
//! 🛑 Declared time: `DELAY_BEFORE_CAPTURE` (150 ms) lets Hyprland repaint the screen WITHOUT the panel before grim
//! freezes it (no core door says « image presented »: reason `indécidable` for the piece);
//! `CAP_VIDEO` (2 h) bounds the size of a forgotten recording.
//! Programs started (to declare in programs.rs / paquets.txt): wf-recorder, playerctl, cliphist, hyprctl.

// Core seen under `crate::` (one crate per piece since 29/11/2026: the paths stay those of before).
// Glob import: a `use crate::files;` of the piece masks it without conflict.
#[allow(unused_imports)]
use coquille_foundation::{failure, n_, tr, trc, trf, trn};
use coquille_foundation::*;

// Interface = crate `coquille-dashboard-ui` (src/dashboard/ui.rs): never `slint!` here.
pub use coquille_dashboard_ui::{DeviceUi, Targets, StartupUi, Track, Proc, ServiceUi, Stat, Dashboard};
// Traits that `slint!` brought into scope by itself (show, window, get::<Global>, map...): MUST stay here.
#[allow(unused_imports)]
use slint::{ComponentHandle as _, Global as _, ModelExt as _};

pub mod sources;
pub mod system;
pub mod storage;
pub mod perf;
pub mod startup;
pub mod services;

use std::collections::HashMap;
use std::path::PathBuf;
use std::rc::Rc;
use std::time::{Duration, Instant};

use slint::{ModelRc, SharedString, VecModel};

use crate::bus::names::{SYSTEMD, SYSTEMD_MANAGER, SYSTEMD_PATH};
use crate::bus::{monitors, notifier, Announcement, TOGGLE_DO_NOT_DISTURB, Event, WhichBus};
use crate::files;
use crate::piece::prelude::*;
use crate::bridge::spec::SpecWindow;
use crate::pw::mixer::{StateSound, Genre, Node, Pw};
use crate::pw::spa;
use sources::Chunk;
use system::{Cpu, Process, Sort};

pub const WIDTH: u32 = 1040;
pub const HEIGHT: u32 = 600;
const TOKEN_PIPEWIRE: u64 = 1;
const TOKEN_MUSIC: u64 = 2;
const TOKEN_PRESS: u64 = 3;
/// Applications shown in the mixer (the others: Settings › Sound).
pub const APPS_SHOWN: usize = 3;
/// Lines of the Processes section.
pub const LINES_PROCESS: usize = 13;
const DELAY_BEFORE_CAPTURE: Duration = Duration::from_millis(150);
const CAP_VIDEO: Duration = Duration::from_secs(2 * 3600);
/// A playerctl line never exceeds this (title + artist): beyond, the line is thrown away.
const CAP_LINE_MUSIC: usize = 4096;
/// Folder of the recordings: the user's Videos folder (xdg-user-dirs) + a sub-folder named in the session's language.
fn recordings_folder() -> Result<PathBuf, String> {
    files::folder(crate::xdg::user_dir(crate::xdg::UserDir::Videos), trc!("folder", "Recordings"))
}

/// 🛑 The class `coquille-tableau` is ALSO written in hyprland.lua (centred floating rule) and tests/vm (routes):
/// if you change it, change all three (test `dashboard_hyprland_rule`).
pub fn spec() -> SpecWindow {
    SpecWindow::fixed("coquille-tableau", tr!("Dashboard"), WIDTH, HEIGHT)
}

enum Msg {
    Volume(i32, i32, f32),
    Mute(i32, i32),
    Section(i32),
    Escape,
    Music(i32),
    Capture(i32),
    CaptureAfterDelay(i32),
    Save,
    Ndd,
    Game,
    Press,
    SortBy(i32),
    Device(i32),
    Startup(i32),
    ChooseService(i32),
    RunSearch(String),
    /// 0 start, 1 stop, 2 restart, 3 enable at boot, 4 disable.
    ActionService(i32),
    Choose(i32),
    Finish,
    Confirm(bool),
    Second,
    CapVideo,
}

/// What a D-Bus call of the Services section waits for.
#[derive(Clone, Debug)]
enum WaitService {
    Units(services::Place),
    Files(services::Place),
    /// Action done on (place, unit); enable/disable then ask for a `Reload`.
    Action(services::Place, String, services::Action),
    /// After `Reload`, the whole list is read again (both places): no place to carry.
    Reload,
}

/// Cap of pending D-Bus calls (a reply that never came does not make the table grow endlessly).
const CAP_WAITS_SERVICES: usize = 32;

fn bus_of(l: services::Place) -> WhichBus {
    match l {
        services::Place::System => WhichBus::System,
        services::Place::Session => WhichBus::Session,
    }
}

/// Program whose output is read (playerctl, cliphist): core door `output.rs`, beginning kept at the cap.
type Reader = crate::output::Output;

struct Recording {
    pid: u32,
    start: Instant,
    path: PathBuf,
    stop_request: bool,
    _cap: slint::Timer,
}

#[derive(Default)]
pub struct PieceDashboard {
    ui: Option<(IdSurface, Win<Dashboard>)>,
    section: i32,
    second: Option<slint::Timer>,
    pw: Option<Pw>,
    sound: StateSound,
    sound_message: String,
    cpu: Option<Cpu>,
    cpu_part: f32,
    memory: Option<(u64, u64)>,
    ticks: HashMap<u32, u64>,
    /// Disk + cards per pid at the previous reading, and its instant (rates = difference / real elapsed time).
    es: HashMap<u32, system::MeasureEs>,
    es_instant: Option<Instant>,
    /// Cards of the machine (PCI address ⇒ short name), read at opening: MULTI-CARD, no card written in hard.
    names_cards: HashMap<String, String>,
    /// Performance section: curves (panel visible ONLY), previous counters of the disks and the network.
    history: perf::History,
    disks_prec: HashMap<String, storage::Counters>,
    network_prec: HashMap<String, (u64, u64)>,
    perf_instant: Option<Instant>,
    devices: Vec<perf::Device>,
    device_chosen: String,
    cpu_info: Option<(String, usize)>,
    /// Startup section: read when ENTERING the section (and after each toggle), never every second.
    startup: Option<Vec<startup::Input>>,
    startup_message: String,
    /// Services section: list per bus (system, session), pending D-Bus calls (bus, number) ⇒ what they are.
    services: Vec<services::Service>,
    services_received: HashMap<services::Place, (Option<Vec<services::Service>>, Option<HashMap<String, String>>)>,
    services_waits: HashMap<(WhichBus, u32), WaitService>,
    service_chosen: Option<(services::Place, String)>,
    search: String,
    services_message: String,
    sort: Sort,
    all: Vec<Process>,
    chosen: Option<(u32, String)>,
    confirm: bool,
    message_process: String,
    music: Option<Reader>,
    chunk: Option<Chunk>,
    press: Option<Reader>,
    recent: Vec<String>,
    ndd: bool,
    game: bool,
    rec: Option<Recording>,
}

fn genre_of(g: i32) -> Genre {
    match g {
        0 => Genre::Output,
        1 => Genre::Input,
        _ => Genre::App,
    }
}

fn track(n: &Node) -> Track {
    Track { id: n.id as i32, title: n.title.as_str().into(), detail: n.sub_title.as_str().into(), volume: spa::cursor_average(&n.volumes), mute: n.mute }
}

fn kill(pid: u32, signal: i32) -> bool {
    // SAFETY: plain system call; the pid comes from a program started by the piece or chosen by the person.
    unsafe { libc::kill(pid as i32, signal) == 0 }
}

/// Every model of the panel emptied: the piece's closing AND the memory bench, in the SAME order (one door, guard 90).
fn empty_models(ui: &Dashboard) {
    ui.set_apps(ModelRc::default());
    ui.set_process(ModelRc::default());
    ui.set_devices(ModelRc::default());
    ui.set_detail_curve(ModelRc::default());
    ui.set_stats(ModelRc::default());
    ui.set_startup(ModelRc::default());
    ui.set_services(ModelRc::default());
    ui.set_recent(ModelRc::default());
}

impl PieceDashboard {
    fn visible(&self, ctx: &Context) -> bool {
        self.ui.as_ref().is_some_and(|(id, _)| ctx.visible(*id))
    }

    fn create(&mut self, ctx: &mut Context) -> Result<(), String> {
        if self.ui.is_some() {
            return Ok(());
        }
        let ui = ctx.create_window(spec(), Dashboard::new)?;
        let id = ui.id();
        // Targets: names and places collected ON REQUEST (AT-SPI, `coquille ordi`; contract in the core, targets.rs).
        ui.global::<Targets>().on_note(coquille_foundation::targets::callback("coquille-tableau", id));
        let env = Rc::new(ctx.sender());
        macro_rules! link {
            ($on:ident, |$($a:ident),*| $m:expr) => {{
                let e = env.clone();
                ui.$on(move |$($a),*| e.send($m));
            }};
        }
        link!(on_volume, |g, id, v| Msg::Volume(g, id, v));
        link!(on_mute, |g, id| Msg::Mute(g, id));
        link!(on_section_chosen, |s| Msg::Section(s));
        link!(on_escape, | | Msg::Escape);
        link!(on_music, |a| Msg::Music(a));
        link!(on_capture, |i| Msg::Capture(i));
        link!(on_save, | | Msg::Save);
        link!(on_toggle_ndd, | | Msg::Ndd);
        link!(on_toggle_game, | | Msg::Game);
        link!(on_clip_board, | | Msg::Press);
        link!(on_sort_by, |t| Msg::SortBy(t));
        link!(on_device_chosen, |i| Msg::Device(i));
        link!(on_startup_toggle, |i| Msg::Startup(i));
        link!(on_service_chosen, |i| Msg::ChooseService(i));
        link!(on_search_service, |t| Msg::RunSearch(t.to_string()));
        link!(on_action_service, |a| Msg::ActionService(a));
        link!(on_choose, |p| Msg::Choose(p));
        link!(on_finish, | | Msg::Finish);
        link!(on_confirm, |o| Msg::Confirm(o));
        self.ui = Some((id, ui));
        Ok(())
    }

    fn open(&mut self, section: i32, ctx: &mut Context) {
        if let Err(e) = self.create(ctx) {
            return eprintln!("coquille: task manager: {e}");
        }
        self.section = section;
        if self.pw.is_none() {
            match Pw::connect().and_then(|(pw, fd)| ctx.watch_fd(fd, TOKEN_PIPEWIRE).map(|_| pw)) {
                Ok(pw) => {
                    self.pw = Some(pw);
                    self.sound_message.clear();
                    self.pipewire();
                }
                Err(e) => {
                    eprintln!("coquille: task manager: {e}");
                    self.sound_message = tr!("The sound (PipeWire) is not responding.").into();
                }
            }
        }
        self.music = self.launch_reader(ctx, &["playerctl", "--follow", "metadata", "--format", sources::FORMAT_MUSIC], TOKEN_MUSIC, CAP_LINE_MUSIC * 2);
        self.press = self.launch_reader(ctx, &["cliphist", "list"], TOKEN_PRESS, sources::CAP_CLIPHIST);
        self.reading(ctx);
        let env = ctx.sender();
        let t = slint::Timer::default();
        t.start(slint::TimerMode::Repeated, Duration::from_secs(1), move || env.send(Msg::Second));
        self.second = Some(t);
        self.display();
        if let Some((id, ui)) = &self.ui {
            if let Err(e) = ctx.show(*id) {
                eprintln!("coquille: task manager: {e}");
            }
            ui.invoke_take_focus();
        }
    }

    fn launch_reader(&self, ctx: &mut Context, argv: &[&str], token: u64, cap: usize) -> Option<Reader> {
        let r = Reader::launch_with(ctx, argv, token, cap, crate::output::Cap::KeepStart);
        r.map_err(|e| eprintln!("coquille: task manager: {}: {e}", argv[0])).ok()
    }

    fn stop_reader(l: Option<Reader>, _token: u64, ctx: &mut Context) {
        if let Some(l) = l {
            let pid = l.pid;
            l.close(ctx);
            kill(pid, libc::SIGTERM);
        }
    }

    /// Closing: buffer given back, timer stopped, read programs ended, models and tables emptied.
    fn close(&mut self, ctx: &mut Context) {
        if let Some((_, ui)) = &self.ui {
            // 🛑 Models emptied BEFORE the destruction (like the `apercu` memory bench, which follows the same order).
            empty_models(ui);
        }
        // 🛑 Nothing at rest: dropping the `Win` destroys the window at the end of the turn (src/bridge/mod.rs).
        self.ui = None;
        self.second = None;
        Self::stop_reader(self.music.take(), TOKEN_MUSIC, ctx);
        Self::stop_reader(self.press.take(), TOKEN_PRESS, ctx);
        self.chunk = None;
        self.recent = Vec::new();
        self.cpu = None;
        self.ticks = HashMap::new();
        self.all = Vec::new();
        self.es = HashMap::new();
        self.es_instant = None;
        self.history = perf::History::default();
        self.disks_prec = HashMap::new();
        self.network_prec = HashMap::new();
        self.perf_instant = None;
        self.devices = Vec::new();
        self.startup = None;
        self.startup_message.clear();
        self.services = Vec::new();
        self.services_received = HashMap::new();
        self.services_waits = HashMap::new();
        self.service_chosen = None;
        self.search.clear();
        self.services_message.clear();
        self.chosen = None;
        self.confirm = false;
        self.message_process.clear();
        // 🛑 PipeWire connection THROWN AWAY: descriptor forgotten BEFORE the `Drop` (never a token to a closed fd).
        if self.pw.take().is_some() {
            ctx.forget_fd(TOKEN_PIPEWIRE);
        }
        self.sound = StateSound::default();
    }

    /// Reading of /proc (called at opening and every second, panel visible ONLY).
    fn reading(&mut self, _ctx: &mut Context) {
        let cpu = std::fs::read_to_string("/proc/stat").ok().and_then(|t| system::read_cpu(&t));
        let delta = match (self.cpu, cpu) {
            (Some(a), Some(b)) => {
                self.cpu_part = system::load(a, b);
                b.total.saturating_sub(a.total)
            }
            _ => 0,
        };
        if cpu.is_some() {
            self.cpu = cpu;
        }
        let meminfo = std::fs::read_to_string("/proc/meminfo").unwrap_or_default();
        self.memory = system::read_memory(&meminfo);
        self.reading_performances(&meminfo);
        if self.section == 3 && self.startup.is_none() {
            self.startup = Some(startup::read(&startup::folders()));
        }
        if self.section == 1 {
            let uid = unsafe { libc::getuid() };
            let (mut v, t) = system::compute(&self.ticks, crate::process::read_process(uid), delta);
            self.ticks = t;
            if self.names_cards.is_empty() {
                self.names_cards = system::read_cards().into_iter().map(|c| (c.address, system::name_short(&c.name))).collect();
            }
            // O(P × descriptors) reads per second, Processes section visible ONLY (like Windows).
            let now: HashMap<u32, system::MeasureEs> = v
                .iter()
                .map(|p| {
                    let (io, cards) = system::read_disk_and_cards(p.pid);
                    (p.pid, system::MeasureEs { io, cards })
                })
                .collect();
            let t = Instant::now();
            let elapsed = self.es_instant.map(|a| t.duration_since(a).as_nanos() as u64).unwrap_or(0);
            system::complete(&mut v, &self.es, &now, elapsed);
            self.es = now;
            self.es_instant = Some(t);
            self.all = v;
        } else if !self.ticks.is_empty() {
            self.ticks = HashMap::new();
            self.es = HashMap::new();
            self.es_instant = None;
            self.all = Vec::new();
        }
    }

    /// All the devices, EVERY second while the panel is visible (whatever the section: the curves are full
    /// when Performance opens, like Windows). O(disks + cards + interfaces) reads of /sys and /proc.
    fn reading_performances(&mut self, meminfo: &str) {
        let t = Instant::now();
        let elapsed_ms = self.perf_instant.map(|a| t.duration_since(a).as_millis() as u64).unwrap_or(0);
        self.perf_instant = Some(t);
        let (disks, c) = storage::read(&self.disks_prec, elapsed_ms);
        self.disks_prec = c;
        let raw = perf::read_network(&std::fs::read_to_string("/proc/net/dev").unwrap_or_default());
        let network: Vec<(String, u64, u64)> = raw
            .iter()
            .map(|(n, r, e)| match self.network_prec.get(n) {
                Some(&(r0, e0)) if elapsed_ms > 0 => (n.clone(), r.saturating_sub(r0) * 1000 / elapsed_ms, e.saturating_sub(e0) * 1000 / elapsed_ms),
                _ => (n.clone(), 0, 0),
            })
            .collect();
        self.network_prec = raw.into_iter().map(|(n, r, e)| (n, (r, e))).collect();
        let cards = system::read_cards();
        if self.names_cards.is_empty() {
            self.names_cards = cards.iter().map(|c| (c.address.clone(), system::name_short(&c.name))).collect();
        }
        let (name_cpu, cores) = self
            .cpu_info
            .get_or_insert_with(|| {
                perf::processor(&std::fs::read_to_string("/proc/cpuinfo").unwrap_or_default(), &std::fs::read_to_string("/proc/stat").unwrap_or_default())
            })
            .clone();
        let e = perf::Inputs {
            cpu: (name_cpu, cores, self.cpu_part),
            memory: self.memory,
            exchange: perf::exchange(meminfo),
            disks: &disks,
            cards: &cards,
            network: &network,
        };
        self.devices = perf::devices(&e);
        self.history.add(&self.devices);
        if !self.devices.iter().any(|a| a.key == self.device_chosen) {
            self.device_chosen = "cpu".into();
        }
    }

    /// ASYNCHRONOUS call to the systemd manager of a bus; the reply arrives as `MessageDBus`.
    fn call_systemd(&mut self, ctx: &mut Context, place: services::Place, method: &str, args: Vec<crate::bus::Value>, a: WaitService) {
        let bus = bus_of(place);
        let r = crate::bus::Message::call(SYSTEMD, SYSTEMD_PATH, SYSTEMD_MANAGER, method).and_then(|mut m| {
            m.add(&args)?;
            ctx.dbus(bus)?.send(&m)
        });
        match r {
            Ok(n) => {
                if self.services_waits.len() >= CAP_WAITS_SERVICES {
                    self.services_waits.clear();
                }
                self.services_waits.insert((bus, n), a);
            }
            Err(e) => {
                eprintln!("coquille: task manager: services {method}: {e}");
                self.services_message = tr!("The service manager is not responding").into();
            }
        }
    }

    /// (Re)reads the services of BOTH buses (4 calls).
    fn load_services(&mut self, ctx: &mut Context) {
        for place in [services::Place::System, services::Place::Session] {
            self.services_received.insert(place, (None, None));
            self.call_systemd(ctx, place, "ListUnits", vec![], WaitService::Units(place));
            self.call_systemd(ctx, place, "ListUnitFiles", vec![], WaitService::Files(place));
        }
    }

    fn reply_systemd(&mut self, a: WaitService, message: &crate::bus::Message, ctx: &mut Context) {
        match a {
            WaitService::Units(l) | WaitService::Files(l) => {
                let args = message.arguments();
                let e = self.services_received.entry(l).or_default();
                match a {
                    WaitService::Units(_) => e.0 = Some(services::from_list_units(l, &args)),
                    _ => e.1 = Some(services::from_list_unit_files(&args)),
                }
                if let (Some(u), Some(f)) = (&e.0, &e.1) {
                    let fusion = services::merge(l, u.clone(), f);
                    self.services.retain(|s| s.place != l);
                    self.services.extend(fusion);
                    services::sort_by(&mut self.services);
                    self.services_received.remove(&l);
                }
            }
            WaitService::Action(l, unit, act) => {
                if matches!(act, services::Action::Activate | services::Action::Disable) {
                    self.call_systemd(ctx, l, "Reload", vec![], WaitService::Reload);
                } else {
                    self.load_services(ctx);
                }
                self.services_message = match act {
                    services::Action::Start => trf!("“{}” started", unit),
                    services::Action::Stop => trf!("“{}” stopped", unit),
                    services::Action::Restart => trf!("“{}” restarted", unit),
                    services::Action::Activate => trf!("“{}” will start with the machine", unit),
                    services::Action::Disable => trf!("“{}” will no longer start with the machine", unit),
                };
            }
            WaitService::Reload => self.load_services(ctx),
        }
    }

    fn act_service(&mut self, ctx: &mut Context, act: services::Action) {
        let Some((place, unit)) = self.service_chosen.clone() else { return };
        let (method, args) = services::call(act, &unit);
        self.call_systemd(ctx, place, method, args, WaitService::Action(place, unit, act));
    }

    fn pipewire(&mut self) {
        let Some(pw) = self.pw.as_mut() else { return };
        for n in pw.iterate() {
            self.sound.apply(&n);
        }
    }

    fn display(&self) {
        let Some((_, ui)) = &self.ui else { return };
        ui.set_section(self.section);
        let default = |g| self.sound.list(g).into_iter().find(|n| self.sound.is_default(n)).or_else(|| self.sound.list(g).into_iter().next()).map(track);
        match default(Genre::Output) {
            Some(p) => {
                ui.set_output(p);
                ui.set_a_output(true);
            }
            None => ui.set_a_output(false),
        }
        match default(Genre::Input) {
            Some(p) => {
                ui.set_input(p);
                ui.set_a_input(true);
            }
            None => ui.set_a_input(false),
        }
        let apps: Vec<Track> = self.sound.list(Genre::App).into_iter().take(APPS_SHOWN).map(track).collect();
        ui.set_apps(ModelRc::new(VecModel::from(apps)));
        ui.set_sound_message(self.sound_message.as_str().into());
        match &self.chunk {
            Some(m) => {
                ui.set_a_music(true);
                ui.set_music_title(m.title.as_str().into());
                ui.set_music_artist(m.artist.as_str().into());
                ui.set_music_reading(m.reading);
            }
            None => ui.set_a_music(false),
        }
        ui.set_saved(self.rec.is_some());
        ui.set_chrono(self.rec.as_ref().map(|e| sources::chrono(e.start.elapsed().as_secs())).unwrap_or_default().into());
        ui.set_cpu(self.cpu_part);
        ui.set_cpu_text(system::percent(self.cpu_part).into());
        match self.memory {
            Some((total, available)) => {
                let used = total.saturating_sub(available);
                ui.set_ram(used as f32 / total.max(1) as f32);
                ui.set_ram_text(trf!("{} of {}", system::size(used), system::size(total)).into());
            }
            None => ui.set_ram_text("".into()),
        }
        ui.set_do_not_disturb(self.ndd);
        ui.set_mode_game(self.game);
        let recent: Vec<SharedString> = self.recent.iter().map(|r| r.as_str().into()).collect();
        ui.set_recent(ModelRc::new(VecModel::from(recent)));
        ui.set_sort(self.sort.number());
        if self.section == 1 {
            let lines: Vec<Proc> = system::sort(self.all.clone(), self.sort, LINES_PROCESS)
                .into_iter()
                .map(|p| Proc {
                    pid: p.pid as i32,
                    name: p.name.as_str().into(),
                    cpu: system::percent(p.cpu).into(),
                    memory: system::size(p.memory_kib).into(),
                    disk: system::rate(p.disk_os).into(),
                    card: system::text_cards(&p, &self.names_cards).into(),
                    chosen: self.chosen.as_ref().is_some_and(|(c, _)| *c == p.pid),
                })
                .collect();
            ui.set_process(ModelRc::new(VecModel::from(lines)));
            let summary = if self.message_process.is_empty() {
                trn!("{} program open", "{} programs open", self.all.len())
            } else {
                self.message_process.clone()
            };
            ui.set_summary(summary.into());
        }
        if self.section == 4 {
            let visible_items: Vec<&services::Service> = self.services.iter().filter(|s| services::correspond(s, &self.search)).collect();
            let lines: Vec<ServiceUi> = visible_items
                .iter()
                .map(|s| ServiceUi {
                    name: (if s.description.is_empty() { s.unit.as_str() } else { s.description.as_str() }).into(),
                    unit: s.unit.as_str().into(),
                    state: s.state_text().into(),
                    failure: s.active == "failed",
                    in_progress: s.in_progress(),
                    startup: s.startup_text().into(),
                    place: (if s.place == services::Place::System { tr!("System") } else { "Session" }).into(),
                    chosen: self.service_chosen.as_ref().is_some_and(|(l, u)| *l == s.place && *u == s.unit),
                })
                .collect();
            ui.set_services(ModelRc::new(VecModel::from(lines)));
            let chosen = self.service_chosen.as_ref().and_then(|(l, u)| self.services.iter().find(|s| s.place == *l && s.unit == *u));
            ui.set_service_a_chosen(chosen.is_some());
            ui.set_service_in_progress(chosen.is_some_and(|s| s.in_progress()));
            ui.set_service_toggleable(chosen.is_some_and(|s| s.toggleable()));
            ui.set_service_auto(chosen.is_some_and(|s| s.startup == "enabled"));
            let summary = if !self.services_message.is_empty() {
                self.services_message.clone()
            } else if self.services.is_empty() {
                tr!("Reading the services…").into()
            } else {
                let failures = self.services.iter().filter(|s| s.active == "failed").count();
                let active = self.services.iter().filter(|s| s.in_progress()).count();
                let base = trf!("{}, {} running", trn!("{} service", "{} services", self.services.len() as u64), active);
                if failures > 0 { trf!("{}, {} failed", base, failures) } else { base }
            };
            ui.set_services_summary(summary.into());
        }
        if self.section == 3 {
            let lines: Vec<StartupUi> = self
                .startup
                .iter()
                .flatten()
                .map(|e| StartupUi {
                    name: e.name.as_str().into(),
                    command: e.command.as_str().into(),
                    origin: (if e.of_system { tr!("System") } else { tr!("You") }).into(),
                    active: e.active,
                })
                .collect();
            let n = lines.len();
            ui.set_startup(ModelRc::new(VecModel::from(lines)));
            let summary = if !self.startup_message.is_empty() {
                self.startup_message.clone()
            } else if n == 0 {
                tr!("No application starts with the session").into()
            } else {
                let actives = self.startup.iter().flatten().filter(|e| e.active).count();
                trf!("{} of {} start with the session", actives, n)
            };
            ui.set_startup_summary(summary.into());
        }
        if self.section == 2 {
            let curve = |key: &str| ModelRc::new(VecModel::from(self.history.curve(key)));
            let list: Vec<DeviceUi> = self
                .devices
                .iter()
                .map(|a| DeviceUi { title: a.title.as_str().into(), summary: a.summary.as_str().into(), curve: curve(&a.key), chosen: a.key == self.device_chosen })
                .collect();
            ui.set_devices(ModelRc::new(VecModel::from(list)));
            if let Some(a) = self.devices.iter().find(|a| a.key == self.device_chosen) {
                ui.set_detail_title(a.title.as_str().into());
                ui.set_detail_summary(a.summary.as_str().into());
                ui.set_detail_measure(a.part.is_some());
                ui.set_detail_curve(curve(&a.key));
                let stats: Vec<Stat> = a.details.iter().map(|(n, v)| Stat { name: n.as_str().into(), value: v.as_str().into() }).collect();
                ui.set_stats(ModelRc::new(VecModel::from(stats)));
            }
        }
        ui.set_a_chosen(self.chosen.is_some());
        ui.set_confirmation(match (&self.chosen, self.confirm) {
            (Some((pid, name)), true) => trf!("End “{}” (no. {})? What is not saved will be lost.", name, pid).into(),
            _ => "".into(),
        });
    }

    // ------------------------------------------------------------------ enregistrement

    fn toggle_recording(&mut self, ctx: &mut Context) {
        if self.rec.is_some() {
            self.ask_stop(ctx);
            return;
        }
        let r = (|| -> Result<(u32, PathBuf), String> {
            let v = ctx.screens_hypr(crate::piece::Which::Lit).map_err(|e| e.to_string())?;
            let screen = monitors::monitor_active(&v).ok_or("no display")?.name.clone();
            let d = recordings_folder()?;
            let cap = files::Cap { prefix: trc!("folder", "Recording"), ..files::VIDEOS };
            let gone = files::evict(&d, &cap, 0);
            if !gone.is_empty() {
                eprintln!("coquille: task manager: video ceiling reached, {} removed", gone.len());
            }
            let path = files::path_new(&d, &cap, &chrono::Local::now());
            let aq = std::env::var("AQ_DRM_DEVICES").ok();
            let render = sources::node_render(aq.as_deref(), sources::card_of, sources::node_of_card);
            let argv = sources::argv_recording(&screen, &path.display().to_string(), render.as_deref());
            let argv: Vec<&str> = argv.iter().map(String::as_str).collect();
            Ok((ctx.launch(&argv)?, path))
        })();
        match r {
            Ok((pid, path)) => {
                let env = ctx.sender();
                let cap = slint::Timer::default();
                cap.start(slint::TimerMode::SingleShot, CAP_VIDEO, move || env.send(Msg::CapVideo));
                self.rec = Some(Recording { pid, start: Instant::now(), path, stop_request: false, _cap: cap });
                ctx.announce(Announcement::Recording(true));
            }
            Err(e) => self.notifier(ctx, tr!("Recording failed"), failure("task manager", n_!("The recorder could not start."), &e)),
        }
    }

    /// ONLY stop door of a recording (button, shortcut, duration cap).
    /// SIGINT: wf-recorder closes the file properly (MP4 index written), then quits ⇒ ProcessusTermine.
    /// 🛑 MANDATORY: announce `Recording(false)` AT ONCE, not only at the end. wf-recorder 0.6 only reads
    /// its stop at the NEXT changed image on screen (`--help`, option -D): still screen = never stopped (measured
    /// on 29/11 in the VM: 32 s then killed, unfinished file). The bar indicator turning off changes the screen, so
    /// delivers that image. ⚠️ DO NOT switch to `-D` (an image encoded continuously: processor busy during the whole recording).
    fn ask_stop(&mut self, ctx: &mut Context) {
        let Some(e) = self.rec.as_mut() else { return };
        e.stop_request = true;
        kill(e.pid, libc::SIGINT);
        ctx.announce(Announcement::Recording(false));
    }

    fn notifier(&self, ctx: &mut Context, title: &str, body: &str) {
        eprintln!("coquille: task manager: {title}: {body}");
        if let Ok(c) = ctx.dbus(WhichBus::Session) {
            let _ = notifier::notifier(c, title, body, None, &[]);
        }
    }

    fn end_recording(&mut self, code: Option<i32>, ctx: &mut Context) {
        let Some(e) = self.rec.take() else { return };
        ctx.keep_output(false);
        ctx.announce(Announcement::Recording(false));
        let name = e.path.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default();
        if e.path.exists() && (e.stop_request || code == Some(0)) {
            self.notifier(ctx, tr!("Recording finished"), &trf!("{}\nIn Videos › Recordings.", name));
        } else {
            self.notifier(ctx, tr!("Recording interrupted"), &trf!("wf-recorder stopped (code {}).", format!("{code:?}")));
        }
        if self.visible(ctx) {
            self.display();
        }
    }

    // ------------------------------------------------------------------ messages

    fn message(&mut self, m: &Msg, ctx: &mut Context) {
        match m {
            Msg::Volume(g, id, v) => {
                if !self.sound.set_volume(self.pw.as_ref(), genre_of(*g), *id as u32, *v) {
                    return;
                }
            }
            Msg::Mute(g, id) => {
                let Some(n) = self.sound.nodes.get_mut(&(*id as u32)).filter(|n| n.genre == genre_of(*g)) else { return };
                n.mute = !n.mute;
                if let Some(pw) = &self.pw {
                    pw.set(*id as u32, n.volumes.len(), None, Some(n.mute));
                }
            }
            Msg::Section(s) => {
                self.section = (*s).clamp(0, 4);
                self.startup = None;
                self.startup_message.clear();
                self.services_message.clear();
                if self.section == 4 {
                    self.load_services(ctx);
                }
                self.chosen = None;
                self.confirm = false;
                self.reading(ctx);
            }
            Msg::Escape => {
                if self.confirm {
                    self.confirm = false;
                } else {
                    return self.close(ctx);
                }
            }
            Msg::Music(a) => {
                let order = match a {
                    0 => "previous",
                    2 => "next",
                    _ => "play-pause",
                };
                if let Err(e) = ctx.launch(&["playerctl", order]) {
                    eprintln!("coquille: task manager: playerctl: {e}");
                }
            }
            Msg::Capture(i) => {
                self.close(ctx);
                let env = ctx.sender();
                let i = *i;
                slint::Timer::single_shot(DELAY_BEFORE_CAPTURE, move || env.send(Msg::CaptureAfterDelay(i)));
                return;
            }
            Msg::CaptureAfterDelay(i) => {
                ctx.open(NamePiece::Capture, if *i == 0 { "zone" } else { "ecran" });
                return;
            }
            Msg::Save => {
                let started = self.rec.is_none();
                if started {
                    // The panel must not be filmed: closed BEFORE, wf-recorder started after the repaint.
                    self.close(ctx);
                }
                self.toggle_recording(ctx);
                if started {
                    return;
                }
            }
            Msg::CapVideo => {
                self.ask_stop(ctx);
                return;
            }
            Msg::Ndd => ctx.open(NamePiece::Notifications, TOGGLE_DO_NOT_DISTURB),
            Msg::Game => {
                self.game = !self.game;
                if let Err(e) = ctx.transient_hypr(&crate::bus::hypr::mode_game(self.game)) {
                    eprintln!("coquille: task manager: game mode: {e}");
                    self.game = !self.game;
                }
            }
            Msg::Press => {
                self.close(ctx);
                ctx.open(NamePiece::Launcher, "presse-papiers");
                return;
            }
            Msg::SortBy(t) => self.sort = Sort::from(*t),
            Msg::ChooseService(i) => {
                let visible_items: Vec<&services::Service> = self.services.iter().filter(|s| services::correspond(s, &self.search)).collect();
                self.service_chosen = usize::try_from(*i).ok().and_then(|i| visible_items.get(i)).map(|s| (s.place, s.unit.clone()));
                self.services_message.clear();
            }
            Msg::RunSearch(t) => {
                self.search = t.clone();
                self.service_chosen = None;
            }
            Msg::ActionService(a) => {
                let act = match a {
                    0 => services::Action::Start,
                    1 => services::Action::Stop,
                    2 => services::Action::Restart,
                    3 => services::Action::Activate,
                    _ => services::Action::Disable,
                };
                self.act_service(ctx, act);
            }
            Msg::Startup(i) => {
                let target = usize::try_from(*i).ok().and_then(|i| self.startup.as_ref()?.get(i)).map(|e| (e.file.clone(), !e.active, e.name.clone()));
                if let Some((file, active, name)) = target {
                    // Effect at the NEXT session start (like Windows); the application already open is not closed.
                    self.startup_message = match startup::toggle(&startup::folders(), &file, active) {
                        Ok(()) if active => trf!("“{}” will start at the next startup", name),
                        Ok(()) => trf!("“{}” will no longer start at the next startup", name),
                        Err(e) => {
                            eprintln!("coquille: task manager: startup {file}: {e}");
                            trf!("Cannot change “{}”.", name)
                        }
                    };
                    let message = std::mem::take(&mut self.startup_message);
                    self.startup = Some(startup::read(&startup::folders()));
                    self.startup_message = message;
                }
            }
            Msg::Device(i) => {
                if let Some(a) = usize::try_from(*i).ok().and_then(|i| self.devices.get(i)) {
                    self.device_chosen = a.key.clone();
                }
            }
            Msg::Choose(pid) => {
                self.confirm = false;
                self.message_process.clear();
                self.chosen = self.all.iter().find(|p| p.pid == *pid as u32).map(|p| (p.pid, p.name.clone()));
            }
            Msg::Finish => self.confirm = self.chosen.is_some(),
            Msg::Confirm(yes) => {
                if *yes && let Some((pid, name)) = self.chosen.take() {
                    self.message_process = if kill(pid, libc::SIGTERM) {
                        trf!("“{}” was told to end.", name)
                    } else {
                        trf!("Cannot end “{}” (already closed, or not yours).", name)
                    };
                }
                self.confirm = false;
            }
            Msg::Second => {
                if !self.visible(ctx) {
                    self.second = None;
                    return;
                }
                self.reading(ctx);
            }
        }
        if self.visible(ctx) {
            self.display();
        }
    }

    fn music_readable(&mut self, ctx: &mut Context) {
        let Some(l) = self.music.as_mut() else { return };
        let finished = l.read();
        // Only the LAST complete line counts (the current state); the rest is thrown away.
        let buffer = l.buffer();
        if let Some(end) = buffer.iter().rposition(|&b| b == b'\n') {
            let full: Vec<u8> = buffer.drain(..=end).collect();
            let text = String::from_utf8_lossy(&full);
            self.chunk = text.lines().last().and_then(sources::read_chunk);
        } else if buffer.len() >= CAP_LINE_MUSIC {
            buffer.clear();
        }
        if finished {
            Self::stop_reader(self.music.take(), TOKEN_MUSIC, ctx);
        }
        if self.visible(ctx) {
            self.display();
        }
    }

    fn press_readable(&mut self, ctx: &mut Context) {
        let Some(l) = self.press.as_mut() else { return };
        if !l.read() {
            return;
        }
        // End of the stream OR cap reached: what we have is read, cliphist is ended (the rest is never kept).
        self.recent = sources::read_recent(&l.text());
        Self::stop_reader(self.press.take(), TOKEN_PRESS, ctx);
        if self.visible(ctx) {
            self.display();
        }
    }
}

impl Piece for PieceDashboard {
    fn name(&self) -> NamePiece {
        NamePiece::Dashboard
    }

    // `start` = default of the contract: Nothing at start: no surface, no component, no connection.

    fn event(&mut self, ev: &Event, ctx: &mut Context) {
        match ev {
            // Shell stop (SIGTERM): the recording in progress is CLOSED by the only stop door
            // (`ask_stop`), and the exit waits for its end (`end_recording` releases; bound in the core).
            Event::Stop => {
                if self.rec.is_some() {
                    ctx.keep_output(true);
                    self.ask_stop(ctx);
                }
            }
            Event::Open { argument } => match argument.as_str() {
                "" => {
                    if self.visible(ctx) {
                        self.close(ctx);
                    } else {
                        self.open(0, ctx);
                    }
                }
                "services" => {
                    if self.visible(ctx) && self.section == 4 {
                        self.close(ctx);
                    } else if self.visible(ctx) {
                        self.message(&Msg::Section(4), ctx);
                    } else {
                        self.open(4, ctx);
                    }
                }
                "demarrage" => {
                    if self.visible(ctx) && self.section == 3 {
                        self.close(ctx);
                    } else if self.visible(ctx) {
                        self.message(&Msg::Section(3), ctx);
                    } else {
                        self.open(3, ctx);
                    }
                }
                "performances" => {
                    if self.visible(ctx) && self.section == 2 {
                        self.close(ctx);
                    } else if self.visible(ctx) {
                        self.message(&Msg::Section(2), ctx);
                    } else {
                        self.open(2, ctx);
                    }
                }
                "processus" => {
                    if self.visible(ctx) && self.section == 1 {
                        self.close(ctx);
                    } else if self.visible(ctx) {
                        self.message(&Msg::Section(1), ctx);
                    } else {
                        self.open(1, ctx);
                    }
                }
                "enregistrer" => self.toggle_recording(ctx),
                other => eprintln!("coquille: task manager: unknown argument « {other} » (vide, processus, enregistrer)"),
            },
            Event::Fd { token: TOKEN_PIPEWIRE } => {
                self.pipewire();
                // Connection lost (PipeWire restarted): thrown away and SAID; the descriptor forgotten (otherwise it would wake the
                // loop endlessly). Reconnection at the next opening.
                if let Some(e) = self.pw.as_mut().and_then(Pw::error) {
                    eprintln!("coquille: task manager: {e}");
                    ctx.forget_fd(TOKEN_PIPEWIRE);
                    self.pw = None;
                    self.sound = StateSound::default();
                    self.sound_message = tr!("The sound (PipeWire) is not responding.").into();
                    self.display();
                }
                if self.visible(ctx) {
                    self.display();
                }
            }
            Event::Fd { token: TOKEN_MUSIC } => self.music_readable(ctx),
            Event::Fd { token: TOKEN_PRESS } => self.press_readable(ctx),
            Event::MessageDBus { bus, message } if !self.services_waits.is_empty() => {
                let key = (*bus, message.number_answered());
                match message.genre() {
                    crate::bus::dbus::Genre::Reply => {
                        if let Some(a) = self.services_waits.remove(&key) {
                            self.reply_systemd(a, message, ctx);
                            self.display();
                        }
                    }
                    crate::bus::dbus::Genre::Error => {
                        if let Some(a) = self.services_waits.remove(&key) {
                            let name = message.name_error().unwrap_or_default();
                            let text = message.arguments().first().and_then(|v| v.string().map(String::from)).unwrap_or_default();
                            eprintln!("coquille: task manager: services {a:?}: {name}: {text}");
                            self.services_message = if name.contains("AccessDenied") || name.contains("InteractiveAuthorizationRequired") {
                                tr!("Refused: this service needs administrator rights").into()
                            } else {
                                tr!("The action failed (detail in the journal)").into()
                            };
                            self.display();
                        }
                    }
                    _ => {}
                }
            }
            Event::ProcessFinished { pid, code } => {
                if self.rec.as_ref().is_some_and(|e| e.pid == *pid) {
                    self.end_recording(*code, ctx);
                } else if self.music.as_ref().is_some_and(|l| l.pid == *pid) {
                    Self::stop_reader(self.music.take(), TOKEN_MUSIC, ctx);
                }
            }
            // Super+Q (window already hidden by the core) or keyboard gone elsewhere: transient panel, closed.
            Event::WindowClosed(id) | Event::WindowLeft(id) if self.ui.as_ref().is_some_and(|(i, _)| i == id) => {
                if self.visible(ctx) || matches!(ev, Event::WindowClosed(_)) {
                    self.close(ctx);
                }
            }
            Event::CollectTargets => {
                if let Some((id, ui)) = &self.ui {
                    coquille_foundation::collect_targets!(ctx, *id, ui);
                }
            }
            Event::Announcement(Announcement::DoNotDisturb(b)) => {
                self.ndd = *b;
                if self.visible(ctx) {
                    self.display();
                }
            }
            Event::Internal(b) => {
                if let Some(m) = b.downcast_ref::<Msg>() {
                    self.message(m, ctx);
                }
            }
            _ => {}
        }
    }
}

#[cfg(test)]
mod tests {

    /// 🛑 Guard: the stop of a recording (SIGINT) exists ONLY in `ask_stop`, which turns off the bar's
    /// indicator at once. A SIGINT sent elsewhere = stop blocked as long as the screen does not move (32 s measured).
    #[test]
    fn recording_stop_through_the_only_door() {
        let code = include_str!("mod.rs").split("#[cfg(test)]").next().unwrap_or_default();
        let code: String = code.lines().filter(|l| !l.trim_start().starts_with("//")).collect::<Vec<_>>().join("\n");
        assert_eq!(code.matches("SIGINT").count(), 1, "SIGINT sent outside ask_stop");
        let start = code.find("fn ask_stop").expect("door ask_stop missing");
        let end = code[start..].find("\n    }").map(|i| start + i).unwrap_or(code.len());
        let i = code.find("SIGINT").unwrap_or(0);
        assert!(start < i && i < end, "SIGINT outside ask_stop");
        assert!(code[start..end].contains("Announcement::Recording(false)"), "ask_stop MUST turn the indicator off at once");
    }
    use super::*;

    /// Normal window (rounded and bordered by Hyprland), never a layer surface (square corners, without border).
    #[test]
    fn normal_fixed_size_window() {
        assert_eq!(spec(), SpecWindow::fixed("coquille-tableau", "Dashboard", WIDTH, HEIGHT));
        assert_eq!(spec().validate(), Ok(()));
    }

    #[test]
    fn dashboard_hyprland_rule() {
        let lua = std::fs::read_to_string(crate::preview_memory::repo().join("hyprland.lua")).unwrap();
        let rule = lua.lines().find(|l| l.contains(&format!("class = \"^{}$\"", spec().app_id))).expect("dashboard rule absent from hyprland.lua");
        assert!(rule.contains("float = true") && rule.contains("center = true"), "{rule}");
    }

    /// Centred under the bar (Hyprland centres in the free area: under the 32 px bar), the window MUST end at
    /// least 12 px above the unfolded dock on the smallest targeted screen (800 px high, the VM's).
    #[test]
    fn does_not_overlap_the_dock() {
        let screen = 800u32;
        let bar = 32u32;
        let bottom = bar + (screen - bar - HEIGHT) / 2 + HEIGHT;
        let top_of_dock = screen - crate::share::dock::MARGIN_BOTTOM - crate::share::dock::HEIGHT;
        assert!(bottom + 12 <= top_of_dock, "window down to {bottom}, dock from {top_of_dock}");
    }

    /// Preview (images looked at) + PSS before / during / after:
    /// `PREVIEW=<captures folder> cargo test dashboard::tests::preview_and_memory -- --ignored --exact`
    #[test]
    #[ignore]
    fn preview_and_memory() {
        use crate::preview_memory::*;
        installer();
        // « Warm » Slint first (fonts loaded once for the whole program, as in the shell where the
        // bar draws from the start): otherwise « before » ignores ~13 MB that do not belong to the dashboard (measured on 28/11).
        crate::preview_memory::warm(Dashboard::new);
        crate::memory::release_now();
        let before = pss_kib();
        let ui = Dashboard::new().unwrap();
        let f = window();
        ui.show().unwrap();
        let p = |id, t: &str, d: &str, v, m| Track { id, title: t.into(), detail: d.into(), volume: v, mute: m };
        ui.set_a_output(true);
        ui.set_output(p(1, "Haut-parleurs (Navi 44 HDMI)", "", 0.62, false));
        ui.set_a_input(true);
        ui.set_input(p(2, "Micro USB", "", 0.8, true));
        ui.set_apps(ModelRc::new(VecModel::from(vec![p(3, "Firefox", "YouTube", 0.9, false), p(4, "Discord", "Appel vocal", 0.55, false)])));
        ui.set_a_music(true);
        ui.set_music_title("Veridis Quo".into());
        ui.set_music_artist("Daft Punk".into());
        ui.set_music_reading(true);
        ui.set_cpu(0.17);
        ui.set_cpu_text("17 %".into());
        ui.set_ram(0.31);
        ui.set_ram_text("9.8 GB of 31.2 GB".into());
        ui.set_do_not_disturb(true);
        let r: Vec<SharedString> = ["git commit -m « coquille: dashboard »", "Image", "https://wiki.hypr.land/Configuring/Environment-variables/"].map(Into::into).to_vec();
        ui.set_recent(ModelRc::new(VecModel::from(r)));
        let mut t = Vec::new();
        render(&f, WIDTH, HEIGHT, &mut t);
        if let Some(c) = write(&t, WIDTH, HEIGHT, "piece-tableau-accueil.png") {
            eprintln!("APERCU {}", c.display());
        }
        ui.set_saved(true);
        ui.set_chrono("02:13".into());
        render(&f, WIDTH, HEIGHT, &mut t);
        write(&t, WIDTH, HEIGHT, "piece-tableau-enregistrement.png");
        // Processes: real readings of this test (WSL), ranked like the piece.
        let uid = unsafe { libc::getuid() };
        let (v, _) = system::compute(&HashMap::new(), crate::process::read_process(uid), 0);
        let lines: Vec<Proc> = system::sort(v, Sort::Memory, LINES_PROCESS)
            .into_iter()
            .enumerate()
            .map(|(i, p)| Proc { pid: p.pid as i32, name: p.name.into(), cpu: system::percent(0.01 * i as f32).into(), memory: system::size(p.memory_kib).into(), disk: system::rate(if i == 0 { 3_355_443 } else { 0 }).into(), card: (if i == 0 { "RX 9060 XT 120 Mo · RX 7900 XT 9,8 Go 42 %" } else { "" }).into(), chosen: i == 1 })
            .collect();
        ui.set_process(ModelRc::new(VecModel::from(lines.clone())));
        ui.set_section(1);
        ui.set_summary("143 programmes ouverts".into());
        ui.set_a_chosen(true);
        render(&f, WIDTH, HEIGHT, &mut t);
        write(&t, WIDTH, HEIGHT, "piece-tableau-processus.png");
        ui.set_confirmation("End « cargo » (no. 4242)? What is not saved will be lost.".into());
        render(&f, WIDTH, HEIGHT, &mut t);
        write(&t, WIDTH, HEIGHT, "piece-tableau-confirmation.png");
        // Performance: REAL devices of the test's machine (disks, network, cards if any) + 2 example
        // cards (multi-card), sawtooth curves to see the drawing.
        let (disks, _) = storage::read(&HashMap::new(), 0);
        let cards = vec![
            system::Card { address: "0000:03:00.0".into(), name: "Radeon RX 9060 XT".into(), load: Some(0.07), vram_used_kib: Some(612 << 10), vram_total_kib: Some(16 << 20) },
            system::Card { address: "0000:0b:00.0".into(), name: "Radeon RX 7900 XT/7900 XTX".into(), load: Some(0.93), vram_used_kib: Some(17 << 20), vram_total_kib: Some(20 << 20) },
        ];
        let network = perf::read_network(&std::fs::read_to_string("/proc/net/dev").unwrap_or_default());
        let e = perf::Inputs { cpu: ("AMD Ryzen 7 5800X 8-Core Processor".into(), 16, 0.23), memory: Some((32 << 20, 20 << 20)), exchange: Some((0, 0)), disks: &disks, cards: &cards, network: &network };
        let apps = perf::devices(&e);
        let mut h = perf::History::default();
        for k in 0..perf::POINTS {
            let v: Vec<perf::Device> = apps.iter().enumerate().map(|(j, a)| perf::Device { part: Some(((k * (j + 3)) % 37) as f32 / 37.0), ..a.clone() }).collect();
            h.add(&v);
        }
        let chosen = apps.iter().position(|a| a.key == "carte:0000:0b:00.0").unwrap_or(0);
        let list: Vec<DeviceUi> = apps.iter().enumerate().map(|(i, a)| DeviceUi { title: a.title.as_str().into(), summary: a.summary.as_str().into(), curve: ModelRc::new(VecModel::from(h.curve(&a.key))), chosen: i == chosen }).collect();
        ui.set_devices(ModelRc::new(VecModel::from(list.clone())));
        let a = &apps[chosen];
        ui.set_detail_title(a.title.as_str().into());
        ui.set_detail_summary(a.summary.as_str().into());
        ui.set_detail_measure(a.part.is_some());
        ui.set_detail_curve(ModelRc::new(VecModel::from(h.curve(&a.key))));
        ui.set_stats(ModelRc::new(VecModel::from(a.details.iter().map(|(n, v)| Stat { name: n.as_str().into(), value: v.as_str().into() }).collect::<Vec<_>>())));
        ui.set_section(2);
        render(&f, WIDTH, HEIGHT, &mut t);
        write(&t, WIDTH, HEIGHT, "piece-tableau-performances.png");
        let d = |n: &str, c: &str, o: &str, a: bool| StartupUi { name: n.into(), command: c.into(), origin: o.into(), active: a };
        let lines_startup = vec![
            d("Discord", "/usr/bin/discord --start-minimized", "Vous", true),
            d("Nextcloud", "nextcloud --background", "Vous", false),
            d("Steam", "/usr/bin/steam -silent", "Vous", true),
            d("Xapp Status Applet", "xapp-sn-watcher", "System", false),
        ];
        ui.set_startup(ModelRc::new(VecModel::from(lines_startup.clone())));
        ui.set_startup_summary("« Nextcloud » will no longer start at the next boot".into());
        ui.set_section(3);
        render(&f, WIDTH, HEIGHT, &mut t);
        write(&t, WIDTH, HEIGHT, "piece-tableau-demarrage.png");
        let sv = |n: &str, u: &str, e: &str, ec: bool, c: bool, d: &str, l: &str, ch: bool| ServiceUi {
            name: n.into(),
            unit: u.into(),
            state: e.into(),
            failure: ec,
            in_progress: c,
            startup: d.into(),
            place: l.into(),
            chosen: ch,
        };
        ui.set_services(ModelRc::new(VecModel::from(vec![
            sv("CUPS Scheduler", "cups.service", "Failed", true, false, "Manual", "System", false),
            sv("Network Manager", "NetworkManager.service", "Running", false, true, "Automatic", "System", true),
            sv("Bluetooth service", "bluetooth.service", "Running", false, true, "Automatic", "System", false),
            sv("Desktop shell", "coquille.service", "Running", false, true, "On demand", "Session", false),
            sv("PipeWire Multimedia Service", "pipewire.service", "Running", false, true, "On demand", "Session", false),
            sv("OpenSSH Daemon", "sshd.service", "Stopped", false, false, "Manual", "System", false),
        ])));
        ui.set_service_a_chosen(true);
        ui.set_service_in_progress(true);
        ui.set_service_toggleable(true);
        ui.set_service_auto(true);
        ui.set_services_summary("142 services, 31 running, 1 failed".into());
        ui.set_section(4);
        render(&f, WIDTH, HEIGHT, &mut t);
        write(&t, WIDTH, HEIGHT, "piece-tableau-services.png");
        // « during » = panel open after all its views (home, processes, confirmation): the real peak.
        let during = pss_kib();
        // Closing IN THE ORDER of the piece: models emptied, then `ctx.hide` = buffer given back + `bridge::release`.
        empty_models(&ui);
        drop(t);
        crate::bridge::release(&f);
        crate::memory::release_now();
        std::thread::sleep(Duration::from_secs(2));
        let after = pss_kib();
        // What stays after the 1st closing (~2.8 MB, measured on 28/11) may be a cache of the engine (glyphs already
        // drawn) or a leak: only a 2nd opening decides. A leak grows at each opening, a cache does not.
        // Following openings = the SAME views as the 1st (Processes, Performance, Startup), replayed 3 times: a
        // cache fills once then stabilises, a leak grows at EACH opening.
        let mut readings = vec![];
        for _ in 0..4 {
            let mut t = Vec::new();
            ui.set_process(ModelRc::new(VecModel::from(lines.clone())));
            ui.set_devices(ModelRc::new(VecModel::from(list.clone())));
            ui.set_startup(ModelRc::new(VecModel::from(lines_startup.clone())));
            for section in [1, 2, 3] {
                ui.set_section(section);
                render(&f, WIDTH, HEIGHT, &mut t);
            }
            ui.set_process(ModelRc::default());
            ui.set_devices(ModelRc::default());
            ui.set_startup(ModelRc::default());
            drop(t);
            crate::bridge::release(&f);
            crate::memory::release_now();
            std::thread::sleep(Duration::from_millis(700));
            readings.push(pss_kib());
        }
        let after_2 = readings[0];
        eprintln!("MEMORY task manager next openings (PSS KiB): {readings:?}");
        eprintln!("MEMORY task manager (PSS KiB): before {before}, during {during}, 2 s after {after}, after a 2nd opening {after_2}");
        // Measured on 29/11 (5 sections), during display: home +3.9 MB, processes +2.3, performance +1.1,
        // startup +0.0, services +0.7. What stays AFTER closing is NOISY from one run to another, same code: 33,122 or
        // 37,026 KiB for a « before » of ~27,500 (heap given back to the system non-deterministic), NOT ATTRIBUTED.
        // 🛑 Leak = memory that climbs at EACH opening: the last reopening does not exceed the lowest
        // of the first two (never a gap between two noisy measures, which turned red at random).
        let plus_bottom = *readings.iter().take(2).min().unwrap();
        let last = *readings.last().unwrap();
        assert!(last <= plus_bottom + 512, "memory grows at each opening: {readings:?}");
        assert!(plus_bottom < before + 10 * 1024, "what stays after use is too big: before {before}, reopenings {readings:?}");
        let _ = (after, after_2, during);
    }
}

/// Each fixed argv of the piece goes through the `programmes` door (otherwise the function would break in use, silently).
#[cfg(test)]
mod door_programs {
    use super::*;

    #[test]
    fn programs_declared() {
        assert_eq!(crate::programs::allowed(&sources::argv_recording("DP-1", "f", None)[0]), Ok(()));
    }

    /// EXACT leak judge of every window this piece creates (16/12/2026, src/preview_memory.rs): opened and closed
    /// again and again, each one gives back every block, to the block. Guard `every_window_judged_without_leak`.
    #[test]
    fn every_window_of_the_piece_leaks_nothing() {
        crate::preview_memory::window_without_leak("Dashboard", crate::Dashboard::new, |_| ());
    }

    /// 🛑 Every window of the piece rendered SQUARE (18/12/2026, operator: « every screen square, nothing cut »): real
    /// and pseudo-language texts (+40 %), 1x and 2x, judged by the ONE layout judge. Guard `every_window_judged_square`.
    #[test]
    fn every_window_of_the_piece_is_square() {
        let fill = |d: &crate::Dashboard, section: i32| {
            let track = |id, title: &str, detail: &str| crate::Track { id, title: title.into(), detail: detail.into(), volume: 0.45, mute: false };
            d.set_section(section);
            d.set_a_output(true);
            d.set_output(track(1, "Speakers (Realtek High Definition Audio)", "Analog stereo output"));
            d.set_a_input(true);
            d.set_input(track(2, "Microphone (Blue Yeti USB Audio Device)", "USB audio input"));
            d.set_apps(slint::ModelRc::new(slint::VecModel::from(vec![
                track(3, "Firefox", "Video playback"),
                crate::Track { mute: true, ..track(4, "Discord voice call with the whole team", "Communication") },
            ])));
            d.set_a_music(true);
            d.set_music_title("Aruarian Dance (extended version, remastered 2026)".into());
            d.set_music_artist("Nujabes".into());
            d.set_music_reading(true);
            d.set_chrono("01:23:45".into());
            d.set_cpu(0.42);
            d.set_cpu_text("42 %".into());
            d.set_ram(0.68);
            d.set_ram_text("21.8 of 32 GB".into());
            d.set_recent(slint::ModelRc::new(slint::VecModel::from(vec![slint::SharedString::from("Screen recording 2026-12-21 14.32.18.mp4"), slint::SharedString::from("Screen recording 2026-12-20 09.05.44.mp4")])));
            let proc_ = |pid, name: &str, cpu: &str, memory: &str| crate::Proc {
                pid, name: name.into(), cpu: cpu.into(), memory: memory.into(), disk: "0.1 MB/s".into(), card: "2 %".into(), chosen: false,
            };
            d.set_process(slint::ModelRc::new(slint::VecModel::from(vec![
                proc_(1234, "firefox", "12.4 %", "1.2 GB"),
                crate::Proc { chosen: true, ..proc_(23456, "llama-server --model qwen3-coder-30b-a3b-instruct-q4_k_m.gguf --ctx-size 65536", "88.0 %", "18.4 GB") },
                proc_(1, "systemd", "0.0 %", "12 MB"),
            ])));
            d.set_sort(1);
            d.set_summary("214 processes · 3 412 threads".into());
            d.set_a_chosen(true);
            let service = |name: &str, unit: &str, state: &str, failure: bool| crate::ServiceUi {
                name: name.into(), unit: unit.into(), state: state.into(), failure, in_progress: false, startup: "Automatic".into(), place: "System".into(), chosen: false,
            };
            d.set_services(slint::ModelRc::new(slint::VecModel::from(vec![
                service("Network Manager", "NetworkManager.service", "Running", false),
                crate::ServiceUi { chosen: true, ..service("Bluetooth service of the system with a long description", "bluetooth.service", "Failed", true) },
                service("Printing", "cups.service", "Stopped", false),
            ])));
            d.set_services_summary("62 services · 1 failed".into());
            d.set_service_a_chosen(true);
            d.set_service_toggleable(true);
            d.set_service_auto(true);
            let startup = |name: &str, command: &str, active| crate::StartupUi { name: name.into(), command: command.into(), origin: "~/.config/autostart".into(), active };
            d.set_startup(slint::ModelRc::new(slint::VecModel::from(vec![
                startup("Discord", "discord --start-minimized", true),
                startup("Steam", "steam -silent -no-browser -nofriendsui -nochatui", false),
            ])));
            d.set_startup_summary("2 programs start with the session".into());
            let curve = || slint::ModelRc::new(slint::VecModel::from(vec![0.1f32, 0.4, 0.35, 0.8, 0.6, 0.95, 0.2]));
            d.set_devices(slint::ModelRc::new(slint::VecModel::from(vec![
                crate::DeviceUi { title: "Radeon RX 7900 XT".into(), summary: "54 °C · 1 200 rpm".into(), curve: curve(), chosen: true },
                crate::DeviceUi { title: "Samsung SSD 990 PRO 2TB".into(), summary: "41 °C · 12 MB/s".into(), curve: curve(), chosen: false },
            ])));
            d.set_detail_title("Radeon RX 7900 XT".into());
            d.set_detail_summary("Temperature 54 °C · fan 1 200 rpm · 18.4 of 20 GB".into());
            d.set_detail_measure(true);
            d.set_detail_curve(curve());
            let stat = |name: &str, value: &str| crate::Stat { name: name.into(), value: value.into() };
            d.set_stats(slint::ModelRc::new(slint::VecModel::from(vec![stat("Uptime", "3 days 4 hours"), stat("Kernel", "6.18.2-arch1-1"), stat("Memory", "21.8 of 32 GB")])));
        };
        for section in 0..5 {
            crate::preview_memory::window_judged_square("Dashboard", crate::Dashboard::new, |d| fill(d, section), [1040, 600]);
        }
    }
}
