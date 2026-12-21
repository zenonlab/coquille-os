//! « lanceur » PIECE: replaces wofi (applications), emojis.sh, presse-papiers.sh, aide.sh, alimentation.sh, in ONE surface,
//! + the view of the windows of Super+Tab (`fenetres` mode, 29/11/2026).
//!
//! CONTRAT :
//! - Opens on `Event::Open { argument }`; `argument` → `Mode` through `Mode::from_argument` (empty =
//!   applications; unknown = named refusal on stderr). Hyprland shortcuts: `busctl --user call
//!   fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Ouvrir ss lanceur <mode>`.
//!   Same mode while it is open ⇒ closed (toggle, like a key that opens/closes); other mode ⇒ switches.
//! - NORMAL WINDOW (`ctx.create_window`, class `coquille-lanceur`, 720 × 528 fixed, since 28/11): floating
//!   and centred by `hl.window_rule` of hyprland.lua, rounded and neon-bordered by Hyprland like Settings (🛑 never
//!   a layer surface: it stayed square; never transparent corners: the only exception granted = the dock).
//!   Closes on Escape, on the choice, on Super+Q (`WindowClosed`) and when it LOSES the keyboard
//!   (`WindowLeft`: click elsewhere, like the Start menu). Created at opening, DESTROYED at closing
//!   (its `Win` dropped; 30/11: nothing at rest, like Settings), DATA FREED (applications, emojis, history: read again at the next opening).
//! - `/` prefix = change mode in the same place (`/em fusée` ⇒ emojis, query « fusée »).
//! - Sources of truth READ AGAIN at each opening, never copied: `.desktop` (XDG), `~/.config/hypr/emojis-<code>.txt`,
//!   `-- aide:` of `~/.config/hypr/hyprland.lua`, `cliphist list` (cliphist stays the store), Hyprland's `j/clients`
//!   (windows: the most recent first, the PREVIOUS one chosen at once, like Alt+Tab; Enter = `hypr::lua_focus`).
//! - Written files: `files.rs` (cap + eviction declared).
//! - 🛑 No fixed delay, no thread: the power countdown is a one-second `slint::Timer`, the
//!   output of cliphist arrives through `watch_fd` (core door `output.rs`).
//!
//! Applications mode Spotlight-style (29/11/2026): a typed CALCULATION (`computation.rs`) answers at the top (Enter copies the
//! result), then the applications, then the matching RECENT FILES (`recent.rs`, GTK registry, opened by
//! `gio open`, the type's default application).
//! Files: `state.rs` (pure logic: ranking, keys ⇒ actions, view), `blur.rs` (relevance), `applis` (filter of the
//! CORE's .desktop reader `coquille_foundation::apps`), `sources.rs` (emojis, help, cliphist, icons), `files.rs`, `ui.slint`.

// Core seen under `crate::` (one crate per piece since 29/11/2026: the paths stay those of before).
// Glob import: a `use coquille_foundation::files;` of the piece masks it without conflict.
#[allow(unused_imports)]
use coquille_foundation::{failure, n_, tr, trf};
use coquille_foundation::*;

// Interface = crate `coquille-launcher-ui` (src/launcher/ui.rs): never `slint!` here (tests/statique/11-crates-ui.sh).
pub use coquille_launcher_ui::{Targets, LauncherKey, Launcher, Line};
// Traits that `slint!` brought into scope by itself (show, window, get::<Global>, map...): MUST stay here.
#[allow(unused_imports)]
use slint::{ComponentHandle as _, Global as _, ModelExt as _};

/// Applications of the launcher: the SINGLE `.desktop` reader is in the CORE (`coquille_foundation::apps`, shared with the dock); here
/// only the launcher's choice: `inside_the_launcher` (visible, not setting tools of another program), sorted by name. ⚠️ NEVER put a reader of its own back here.
pub mod apps {
    pub use coquille_foundation::apps::*;

    pub fn load() -> Vec<App> {
        let mut r: Vec<App> = coquille_foundation::apps::load().into_iter().filter(coquille_foundation::apps::inside_the_launcher).collect();
        r.sort_by_key(|a| super::blur::fold(&a.name));
        r
    }
}
pub mod computation;
pub mod state;
pub mod files;
pub mod blur;
pub mod ai;
pub mod recent;
pub mod search;
pub mod sources;

use std::collections::HashMap;
use std::rc::Rc;

use state::{POWER, Action, Data, Element, State, Key};
use files::{Counters, Pins, CAP_APPS, CAP_EMOJIS};

use crate::piece::prelude::*;
use crate::bridge::spec::SpecWindow;

/// Sub-modes of the launcher (CLOSED list; the D-Bus argument is the text of `Mode::text`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mode {
    Applications,
    Emojis,
    ClipBoard,
    Help,
    Power,
    Windows,
    /// Question to the local AI (`ia.rs`).
    Ai,
}

impl Mode {
    pub const ALL: [Mode; 7] = [Mode::Applications, Mode::Windows, Mode::Ai, Mode::Emojis, Mode::ClipBoard, Mode::Help, Mode::Power];

    pub fn text(self) -> &'static str {
        match self {
            Mode::Applications => "applications",
            Mode::Emojis => "emojis",
            Mode::ClipBoard => "presse-papiers",
            Mode::Help => "aide",
            Mode::Power => "alimentation",
            Mode::Windows => "fenetres",
            Mode::Ai => "ia",
        }
    }

    /// Empty = applications; unknown = `None` (named refusal by the caller, never a guessed mode).
    pub fn from_argument(a: &str) -> Option<Mode> {
        if a.is_empty() {
            return Some(Mode::Applications);
        }
        Mode::ALL.into_iter().find(|m| m.text() == a)
    }
}

/// Geometry: MUST follow ui.slint (margin 18, field 46, tabs, 8 lines of 46, footer 22).
pub const WIDTH: u32 = 720;
pub const HEIGHT: u32 = 528;

/// 🛑 The class `coquille-lanceur` is ALSO written in hyprland.lua (centred floating rule) and tests/vm (routes):
/// changing it = changing all three.
pub fn spec() -> SpecWindow {
    SpecWindow::fixed("coquille-lanceur", tr!("Launcher"), WIDTH, HEIGHT)
}

/// Messages of the Slint callbacks to the piece.
enum Message {
    Edited(String),
    Key(Key),
    Click(usize),
    Tab(usize),
    Second,
}

fn key_from(k: LauncherKey) -> Key {
    match k {
        LauncherKey::Up => Key::Top,
        LauncherKey::Down => Key::Bottom,
        LauncherKey::PageUp => Key::PageTop,
        LauncherKey::PageDown => Key::PageBottom,
        LauncherKey::Enter => Key::Input,
        LauncherKey::Escape => Key::Escape,
        LauncherKey::Tab => Key::Tab,
    }
}

/// What is done with the output of a read program.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Goal {
    /// `cliphist list` ⇒ historique.
    List,
    /// `cliphist decode` of an entry ⇒ to pin.
    Pin,
    /// `plocate` on the file index ⇒ found files (`search.rs`).
    Files,
}

/// Index of the file names of the home folder (`search.rs`): `~/.cache/coquille/fichiers.db`.
/// Space: one compressed name per file (plocate), bounded by the home folder; rewritten whole, never grown.
fn index_files() -> Option<std::path::PathBuf> {
    crate::xdg::cache().map(|c| c.join("coquille").join("fichiers.db"))
}

/// AI answer being read (stream, shown as it comes).
/// Outputs read through the core door `output.rs` (never a copy of the reading here).
struct ReadingAi {
    output: crate::output::Output,
    stream: ai::Stream,
    address: String,
}

struct Reading {
    output: crate::output::Output,
    goal: Goal,
}

#[derive(Default)]
pub struct PieceLauncher {
    ui: Option<(IdSurface, Win<Launcher>)>,
    state: Option<State>,
    d: Data,
    timer: Option<slint::Timer>,
    reading: Option<Reading>,
    reading_ai: Option<ReadingAi>,
    token: u64,
    /// Icons already decoded (emptied at closing; bounded by the number of applications).
    icons: HashMap<String, Option<slint::Image>>,
    /// Typing of an emoji (wtype) WAITING for the keyboard to have left the launcher: started at the first
    /// Hyprland `activewindow` that is no longer the launcher (`typing_ready`). Only one at a time, forgotten at opening.
    typing: Option<Vec<String>>,
}

/// 🛑 The typing of an emoji leaves ONLY when Hyprland SAYS the active window is no longer the launcher
/// (`activewindow>>CLASS,...`, emitted after the keyboard moved). Started right after closing,
/// wtype sometimes typed before Hyprland had given the keyboard back to the previous window: emoji LOST (seen 2 times out of 4
/// in the VM routes (tests/vm) on 28/11, launcher as a normal window). ⚠️ NEVER replace by a delay: the compositor knows.
fn typing_ready(class_active: &str) -> bool {
    class_active != spec().app_id
}

fn path_state(name: &str) -> Option<std::path::PathBuf> {
    files::folder_state().map(|d| d.join(name))
}

/// Fills the interface from the state (free function: also used by the preview of the tests).
fn push_view(ui: &Launcher, e: &State, d: &Data, icons: &mut HashMap<String, Option<slint::Image>>) {
    let lines: Vec<Line> = state::lines_visible(e, d)
        .into_iter()
        .map(|l| {
            let image = if l.icon.is_empty() {
                None
            } else {
                icons
                    .entry(l.icon.clone())
                    .or_insert_with(|| crate::icons::find(&[l.icon.as_str()], &crate::icons::APPS, None).and_then(|p| std::fs::read(p).ok()).and_then(|o| slint::Image::load_from_svg_data(&o).ok()))
                    .clone()
            };
            Line {
                title: l.title.into(),
                detail: l.detail.into(),
                glyph: l.glyph.into(),
                a_icon: image.is_some(),
                icon: image.unwrap_or_default(),
                pinned: l.pinned,
                bright: l.bright,
            }
        })
        .collect();
    let request_mode = e.request.starts_with('/');
    ui.set_genre(match e.mode {
        _ if request_mode => 0,
        Mode::Help => 1,
        Mode::Power => 2,
        Mode::Emojis => 3,
        Mode::Ai => 4,
        _ => 0,
    });
    ui.set_reply(if e.mode == Mode::Ai { state::text_reply(&d.ai).into() } else { Default::default() });
    ui.set_lines(slint::ModelRc::new(slint::VecModel::from(lines)));
    ui.set_chosen(e.chosen as i32 - e.start as i32);
    ui.set_prompt(state::prompt(e.mode).into());
    ui.set_foot(state::foot(e).into());
    ui.set_digits(e.mode == Mode::Power && e.request.is_empty());
    ui.set_mode_active(Mode::ALL.iter().position(|m| *m == e.mode).unwrap_or(0) as i32);
    let total = match e.mode {
        Mode::Applications => d.apps.len(),
        Mode::Emojis => d.emojis.len(),
        Mode::ClipBoard => d.clips.len() + d.pins.0.len(),
        Mode::Help => d.help.len(),
        Mode::Power => state::power_shown(d),
        Mode::Windows => d.windows.len(),
        Mode::Ai => 0,
    };
    let count = if e.mode == Mode::ClipBoard && !d.clips_loaded && !request_mode {
        "Chargement…".to_string()
    } else if e.mode == Mode::Ai && !request_mode {
        if d.ai.state == ai::StateAi::InProgress { tr!("The AI is writing…").to_string() } else { String::new() }
    } else if e.results.is_empty() {
        tr!("No results").to_string()
    } else if request_mode || e.mode == Mode::Power {
        String::new()
    } else {
        trf!("{} of {}", thousands(e.results.len()), thousands(total))
    };
    ui.set_count(count.into());
}

/// 1923 ⇒ « 1 923 »: grouping of `computation::group` (single source of the launcher).
fn thousands(n: usize) -> String {
    computation::group(&n.to_string())
}

fn names_modes() -> slint::ModelRc<slint::SharedString> {
    slint::ModelRc::new(slint::VecModel::from(Mode::ALL.iter().map(|m| slint::SharedString::from(state::name_mode(*m))).collect::<Vec<_>>()))
}

impl PieceLauncher {
    /// Loads the mode's data (and ONLY it: the rest is freed).
    fn load(&mut self, mode: Mode, ctx: &mut Context) -> String {
        self.stop_reading(ctx);
        self.d = Data::default();
        let mut message = String::new();
        match mode {
            Mode::Applications => {
                self.d.apps = apps::load();
                self.d.recent = recent::load();
                self.indexer(ctx);
                self.d.usage_apps = path_state("lanceur-applis.txt").map_or_else(|| Counters::new(CAP_APPS), |p| Counters::load(&p, CAP_APPS));
            }
            Mode::Emojis => {
                self.d.usage_emojis = path_state("lanceur-emojis.txt").map_or_else(|| Counters::new(CAP_EMOJIS), |p| Counters::load(&p, CAP_EMOJIS));
                match sources::folder_hypr().map(|d| d.join(sources::emojis_file(crate::i18n::current_code(), |f| d.join(f).is_file()))) {
                    Some(p) => match std::fs::read_to_string(&p) {
                        Ok(t) => self.d.emojis = sources::parse_emojis(&t),
                        Err(e) => message = failure("launcher", n_!("A file of the launcher cannot be read."), &format!("{}: {e}", p.display())).to_string(),
                    },
                    None => message = trf!("{} not found: HOME is not set.", "emojis-en.txt"),
                }
            }
            Mode::ClipBoard => {
                self.d.pins = path_state("presse-papiers-epingles.txt").map(|p| Pins::load(&p)).unwrap_or_default();
                if let Err(e) = self.read(ctx, &["cliphist", "list"], Goal::List) {
                    self.d.clips_loaded = true;
                    message = failure("launcher", n_!("The clipboard history is unavailable."), &e).to_string();
                }
            }
            Mode::Help => match sources::folder_hypr().map(|d| d.join("hyprland.lua")) {
                Some(p) => match std::fs::read_to_string(&p) {
                    Ok(t) => {
                        // Custom shortcuts (gap 6/21): the help shows the CHOSEN keys, only if active.
                        let choice = if crate::switches::Switch::Shortcuts.active() { ctx.shortcuts_guards() } else { Default::default() };
                        self.d.help = crate::bus::hypr::shortcuts::help_followed(&t, &choice)
                    }
                    Err(e) => message = failure("launcher", n_!("A file of the launcher cannot be read."), &format!("{}: {e}", p.display())).to_string(),
                },
                None => message = trf!("{} not found: HOME is not set.", "hyprland.lua"),
            },
            // Read at each opening (efivars files, no process): « Restart into Windows » only if Windows can start.
            Mode::Power => self.d.windows_boot = crate::boot_choice::read().windows,
            Mode::Ai => {}
            Mode::Windows => match ctx.windows_hypr() {
                Some(c) => self.d.windows = state::windows(c, &apps::Index::load(), &spec().app_id),
                None => message = tr!("windows unreadable: Hyprland is not responding").into(),
            },
        }
        if !message.is_empty() {
            eprintln!("coquille: launcher: {message}");
        }
        message
    }

    fn open(&mut self, mode: Mode, request: &str, ctx: &mut Context) {
        // A typing still waiting aimed at the previous window: reopening the launcher cancels it (never typed elsewhere).
        self.typing = None;
        self.stop_timer();
        if let Err(e) = self.create(ctx) {
            return eprintln!("coquille: launcher: {e}");
        }
        let message = self.load(mode, ctx);
        let mut e = State::new(mode);
        e.request = request.to_string();
        e.filter(&self.d);
        e.message = message;
        if let Some((id, ui)) = &self.ui {
            ui.set_request(request.into());
            push_view(ui, &e, &self.d, &mut self.icons);
            if let Err(err) = ctx.show(*id) {
                eprintln!("coquille: launcher: {err}");
            }
            ui.invoke_take_focus();
        }
        self.state = Some(e);
    }

    fn close(&mut self, ctx: &mut Context) {
        self.stop_timer();
        self.stop_reading(ctx);
        // 🛑 Nothing at rest: dropping the `Win` destroys the window at the end of the turn (src/bridge/mod.rs).
        self.ui = None;
        self.state = None;
        self.d = Data::default();
        self.icons.clear();
    }

    fn stop_timer(&mut self) {
        if let Some(t) = self.timer.take() {
            t.stop();
        }
    }

    fn stop_reading(&mut self, ctx: &mut Context) {
        if let Some(l) = self.reading.take() {
            l.output.close(ctx);
        }
        // Pipe closed: curl dies at its next write (SIGPIPE), the AI stops being read.
        if let Some(l) = self.reading_ai.take() {
            l.output.close(ctx);
        }
    }

    /// Asks the question to the local AI (`ia` mode opened if needed, the question kept in the field).
    fn ask(&mut self, question: String, ctx: &mut Context) {
        if question.is_empty() {
            return;
        }
        if self.state.as_ref().is_none_or(|e| e.mode != Mode::Ai) {
            self.open(Mode::Ai, &question, ctx);
        }
        self.stop_reading(ctx);
        let conf = sources::folder_hypr().and_then(|d| d.parent().map(|p| p.join("coquille").join("ia.conf")));
        let r = ai::setting(&conf.and_then(|p| std::fs::read_to_string(p).ok()).unwrap_or_default());
        let argv = ai::argv(&r, &question);
        let a: Vec<&str> = argv.iter().map(String::as_str).collect();
        self.d.ai = ai::Exchange { question, reply: String::new(), state: ai::StateAi::InProgress };
        self.token += 1;
        // As it comes: each read is taken by the stream (`tampon`), the cap is on the TOTAL (`read_count`).
        let launches = crate::output::Output::launch_with(ctx, &a, self.token, ai::CAP_REPLY, crate::output::Cap::KeepStart);
        match launches.map(|output| ReadingAi { output, stream: ai::Stream::default(), address: r.address.clone() }) {
            Ok(l) => self.reading_ai = Some(l),
            Err(e) => {
                eprintln!("coquille: launcher: AI: {e}");
                self.d.ai.state = ai::StateAi::Error;
                self.d.ai.reply = tr!("The question could not be sent (curl missing?).").into();
            }
        }
        self.refilter();
    }

    /// AI answer readable: each piece shows as soon as it arrives (like ChatGPT), cap `CAP_REPLY`.
    fn ai_readable(&mut self, ctx: &mut Context) {
        let Some(l) = self.reading_ai.as_mut() else { return };
        let finished = l.output.read() || l.output.read_count() >= ai::CAP_REPLY;
        if let Some(e) = l.output.error() {
            eprintln!("coquille: launcher: AI: {e}");
        }
        let received = std::mem::take(l.output.buffer());
        let mut chunks = l.stream.push(&received);
        if finished {
            chunks.extend(l.stream.finish());
        }
        let x = &mut self.d.ai;
        for m in chunks {
            match m {
                ai::Chunk::Text(t) => x.reply.push_str(&t),
                ai::Chunk::End => x.state = ai::StateAi::Finished,
                ai::Chunk::Error(e) => {
                    x.state = ai::StateAi::Error;
                    x.reply = failure("launcher", n_!("The AI could not answer."), &e).to_string();
                }
            }
        }
        if finished {
            let Some(l) = self.reading_ai.take() else { return };
            l.output.close(ctx);
            let x = &mut self.d.ai;
            if x.state == ai::StateAi::InProgress {
                if x.reply.trim().is_empty() {
                    x.state = ai::StateAi::Error;
                    x.reply = trf!("The local AI is not responding ({}). Address and model: ~/.config/coquille/ia.conf.", l.address);
                } else {
                    x.state = ai::StateAi::Finished;
                }
            }
            eprintln!("coquille: launcher: AI: reply {:?} ({} words)", x.state, x.reply.split_whitespace().count());
        }
        self.refilter();
    }

    /// Results computed again (the query is kept) then view redrawn.
    fn refilter(&mut self) {
        if let Some(e) = self.state.as_mut() {
            let c = e.chosen;
            e.filter(&self.d);
            e.chosen = c.min(e.results.len().saturating_sub(1));
        }
        self.redraw();
    }

    /// File index absent or older than `search::AGE_MAX`: rebuilt IN THE BACKGROUND at idle CPU and disk priority
    /// (updatedb is in `programs::BACKGROUND`: a full walk of a big home costs seconds of CPU; separate process that
    /// ends on its own). Never at rest: only when the launcher opens.
    fn indexer(&mut self, ctx: &mut Context) {
        let (Some(index), Some(custom)) = (index_files(), std::env::var_os("HOME")) else { return };
        let age = std::fs::metadata(&index).and_then(|m| m.modified()).ok().and_then(|t| t.elapsed().ok());
        if !search::index_stale(age) {
            return;
        }
        if let Some(d) = index.parent()
            && let Err(e) = std::fs::create_dir_all(d)
        {
            return eprintln!("coquille: launcher: {}: {e}", d.display());
        }
        let a = search::build(&custom.to_string_lossy(), &index.to_string_lossy());
        let v: Vec<&str> = a.iter().map(String::as_str).collect();
        match ctx.launch(&v) {
            Ok(_) => eprintln!("coquille: launcher: file index rebuilt (age {age:?})"),
            Err(e) => eprintln!("coquille: launcher: file index: {e}"),
        }
    }

    /// Typed query (applications): files searched in the index (answer through the loop, never waited for).
    fn find_files(&mut self, ctx: &mut Context) {
        let Some(e) = self.state.as_ref().filter(|e| e.mode == Mode::Applications && !e.request.starts_with('/')) else { return };
        let Some(index) = index_files().filter(|i| i.exists()) else { return };
        match search::find(&index.to_string_lossy(), &e.request) {
            Some(a) => {
                let v: Vec<&str> = a.iter().map(String::as_str).collect();
                if let Err(err) = self.read(ctx, &v, Goal::Files) {
                    eprintln!("coquille: launcher: file search: {err}");
                }
            }
            None => {
                self.d.found.clear();
                self.refilter();
            }
        }
    }

    /// Starts `argv` and reads its output through the loop (never a wait). Replaces the current reading (never that of
    /// the AI, which has its own: a keystroke does not cut an answer).
    fn read(&mut self, ctx: &mut Context, argv: &[&str], goal: Goal) -> Result<(), String> {
        if let Some(l) = self.reading.take() {
            l.output.close(ctx);
        }
        self.token += 1;
        let output = crate::output::Output::launch_with(ctx, argv, self.token, sources::CAP_READING, crate::output::Cap::KeepStart)?;
        self.reading = Some(Reading { output, goal });
        Ok(())
    }

    /// Readable descriptor: consume everything (LEVEL-triggered watching), finish at 0 bytes or at the cap.
    fn readable(&mut self, token: u64, ctx: &mut Context) {
        let Some(l) = self.reading.as_mut().filter(|l| l.output.token == token) else { return };
        if !l.output.read() {
            return;
        }
        if let Some(e) = l.output.error() {
            eprintln!("coquille: launcher: reading: {e}");
        }
        let Some(l) = self.reading.take() else { return };
        let goal = l.goal;
        let bytes = l.output.close_bytes(ctx);
        if goal == Goal::Files {
            let custom = std::env::var_os("HOME").map(std::path::PathBuf::from).unwrap_or_default();
            self.d.found = search::parse(&bytes, &custom);
            eprintln!("coquille: launcher: search: {} file(s) found", self.d.found.len());
            return self.refilter();
        }
        let Some(e) = self.state.as_mut() else { return };
        match goal {
            Goal::Files => {}
            Goal::List => {
                self.d.clips = sources::parse_cliphist(&bytes, sources::CAP_HISTORY);
                self.d.clips_loaded = true;
                // Event read by route 04: the keys go AFTER the list (a key before = the 1st line chosen, 05/12).
                eprintln!("coquille: launcher: clipboard: {} item(s) listed", self.d.clips.len());
                let request = e.request.clone();
                e.type_text(&request, &self.d);
            }
            Goal::Pin => {
                e.message = match String::from_utf8(bytes) {
                    Ok(t) => match self.d.pins.toggle(&t) {
                        Ok(_) => {
                            if let Some(p) = path_state("presse-papiers-epingles.txt")
                                && let Err(err) = self.d.pins.save(&p)
                            {
                                eprintln!("coquille: launcher: {err}");
                            }
                            let request = e.request.clone();
                            e.type_text(&request, &self.d);
                            String::new()
                        }
                        Err(err) => err,
                    },
                    Err(_) => tr!("Image or binary data: only text can be pinned").into(),
                };
            }
        }
        self.redraw();
    }

    fn redraw(&mut self) {
        if let (Some((_, ui)), Some(e)) = (&self.ui, &self.state) {
            push_view(ui, e, &self.d, &mut self.icons);
        }
    }

    fn execute(&mut self, a: Action, ctx: &mut Context) {
        match a {
            Action::Nothing => {}
            Action::Redraw => self.redraw(),
            Action::Close => self.close(ctx),
            Action::ChangeMode(m, request) => self.open(m, &request, ctx),
            Action::Reverse(_) => {
                self.stop_timer();
                let t = slint::Timer::default();
                let sender = ctx.sender();
                // Timer ASKED by the piece (allowed by the core's law): one second, the time to cancel.
                t.start(slint::TimerMode::Repeated, std::time::Duration::from_secs(1), move || sender.send(Message::Second));
                self.timer = Some(t);
                self.redraw();
            }
            Action::Cancel => {
                self.stop_timer();
                self.redraw();
            }
            Action::Pin(el) => self.pin(el, ctx),
            // Quick preview: the `apercu` piece opens (the launcher closes on its own when losing the keyboard).
            Action::Preview(el @ (Element::File(_) | Element::Found(_))) => {
                if let Some(f) = self.file(el) {
                    ctx.open(NamePiece::Preview, &f.path.to_string_lossy());
                }
            }
            Action::Preview(_) => {}
            Action::Choose(el) => self.choose(el, ctx),
        }
    }

    /// File of a line (recent or found by the index).
    fn file(&self, el: Element) -> Option<&recent::Recent> {
        match el {
            Element::File(i) => self.d.recent.get(i),
            Element::Found(i) => self.d.found.get(i),
            _ => None,
        }
    }

    fn pin(&mut self, el: Element, ctx: &mut Context) {
        match el {
            Element::Pinned(i) => {
                if let Some(t) = self.d.pins.0.get(i).cloned() {
                    let _ = self.d.pins.toggle(&t);
                    if let Some(p) = path_state("presse-papiers-epingles.txt")
                        && let Err(err) = self.d.pins.save(&p)
                    {
                        eprintln!("coquille: launcher: {err}");
                    }
                }
                if let Some(e) = self.state.as_mut() {
                    let request = e.request.clone();
                    e.type_text(&request, &self.d);
                }
                self.redraw();
            }
            Element::Clip(i) => {
                let Some(line) = self.d.clips.get(i).map(|c| c.line.clone()) else { return };
                // FULL content (cliphist's preview is truncated): decoded by cliphist itself.
                if let Err(err) = self.read(ctx, &["sh", "-c", "printf '%s\\n' \"$1\" | cliphist decode", "sh", &line], Goal::Pin)
                    && let Some(e) = self.state.as_mut()
                {
                    e.message = failure("launcher", n_!("This item could not be pinned."), &err).to_string();
                    self.redraw();
                }
            }
            _ => {}
        }
    }

    fn choose(&mut self, el: Element, ctx: &mut Context) {
        // Commands to start AFTER closing. The typing (wtype) additionally waits for Hyprland to have given the keyboard back
        // to the previous window (`typing_ready`).
        let mut commands: Vec<Vec<String>> = Vec::new();
        // User's application (`.desktop`): `launch_app`, the other commands are fixed programs.
        let mut app: Option<(Vec<String>, String)> = None;
        // Typing of an emoji: deferred until the keyboard leaves (`typing_ready`), never started here.
        let mut typing: Option<Vec<String>> = None;
        match el {
            // Question: the launcher STAYS open, the answer is written into it.
            Element::Ask => {
                let q = self.state.as_ref().map(|e| e.request.trim().to_string()).unwrap_or_default();
                return self.ask(q, ctx);
            }
            Element::CopyReply => commands.push(vec!["wl-copy".into(), "--".into(), self.d.ai.reply.clone()]),
            Element::App(i) => {
                let Some(a) = self.d.apps.get(i) else { return };
                let id = a.id.clone();
                app = Some((apps::command(a), id.clone()));
                self.d.usage_apps.count(&id);
                if let Some(p) = path_state("lanceur-applis.txt")
                    && let Err(e) = self.d.usage_apps.save(&p)
                {
                    eprintln!("coquille: launcher: {e}");
                }
            }
            Element::Emoji(i) => {
                let Some(x) = self.d.emojis.get(i) else { return };
                let character = x.character.clone();
                // Copied AND typed (in case the window refuses the typing), like emojis.sh.
                // ⚠️ wtype requires a UTF-8 locale (« Failed to deencode » otherwise, measured): LC_ALL set here.
                // 🛑 C.UTF-8 = shipped INSIDE the glibc package (/usr/lib/locale/C.utf8, owned by glibc: measured on
                // 05/12), present on any system; a named locale (fr_FR...) exists only if locale-gen made it.
                commands.push(vec!["wl-copy".into(), character.clone()]);
                typing = Some(vec!["env".into(), "LC_ALL=C.UTF-8".into(), "wtype".into(), character.clone()]);
                self.d.usage_emojis.count(&character);
                if let Some(p) = path_state("lanceur-emojis.txt")
                    && let Err(e) = self.d.usage_emojis.save(&p)
                {
                    eprintln!("coquille: launcher: {e}");
                }
            }
            Element::Pinned(i) => {
                let Some(t) = self.d.pins.0.get(i) else { return };
                commands.push(vec!["wl-copy".into(), "--".into(), t.clone()]);
            }
            Element::Clip(i) => {
                let Some(c) = self.d.clips.get(i) else { return };
                commands.push(vec!["sh".into(), "-c".into(), "printf '%s\\n' \"$1\" | cliphist decode | wl-copy".into(), "sh".into(), c.line.clone()]);
            }
            Element::Power(i) => commands.push(POWER[i].2.iter().map(|s| s.to_string()).collect()),
            Element::Computation => {
                let Some(v) = self.state.as_ref().and_then(|e| e.computation) else { return };
                commands.push(vec!["wl-copy".into(), "--".into(), computation::copy(v)]);
            }
            // Recent file: the default application of its type (GIO reads the XDG associations), never a guessed application.
            Element::File(_) | Element::Found(_) => {
                let Some(f) = self.file(el) else { return };
                // 🛑 A user's window: `launch_app` (own scope), never `commands` (programs::APPS).
                app = Some((vec!["gio".into(), "open".into(), f.path.to_string_lossy().into_owned()], "gio-open".into()));
            }
            // Focus AFTER the launcher closes (otherwise Hyprland would give it back to the previous window). Workspace changed if needed.
            Element::Window(i) => {
                let Some(f) = self.d.windows.get(i) else { return };
                match crate::bus::hypr::lua_focus(&f.address) {
                    Some(lua) => commands.push(crate::bus::hypr::argv_gesture(&lua).map(String::from).to_vec()),
                    None => eprintln!("coquille: launcher: window address refused: {:?}", f.address),
                }
            }
            // Help: Enter closes (like the wofi window of aide.sh); mode: handled by the state.
            Element::Help(_) | Element::Mode(_) => {}
        }
        self.close(ctx);
        self.typing = typing;
        if let Some((c, id)) = app {
            let argv: Vec<&str> = c.iter().map(String::as_str).collect();
            if let Err(e) = ctx.launch_app(&argv, &id) {
                eprintln!("coquille: launcher: {e}");
            }
        }
        for c in commands {
            let argv: Vec<&str> = c.iter().map(String::as_str).collect();
            if let Err(e) = ctx.launch(&argv) {
                eprintln!("coquille: launcher: {e}");
            }
        }
    }
}

impl Piece for PieceLauncher {
    fn name(&self) -> NamePiece {
        NamePiece::Launcher
    }

    /// Hyprland: `activewindow` only (keyboard leaving before the typing of an emoji, `typing_ready`).
    fn subscriptions(&self) -> Subscriptions {
        Subscriptions::HYPR
    }

    // `start` = default of the contract: NOTHING AT REST: window created at opening (`create`), destroyed at closing (`fermer`).

    fn event(&mut self, ev: &Event, ctx: &mut Context) {
        self.event_launcher(ev, ctx);
    }
}

impl PieceLauncher {
    /// Window created at OPENING (never in `start`); already there ⇒ nothing.
    fn create(&mut self, ctx: &mut Context) -> Result<(), String> {
        if self.ui.is_some() {
            return Ok(());
        }
        let ui = ctx.create_window(spec(), Launcher::new)?;
        let id = ui.id();
        // Targets: tabs and lines collected ON REQUEST (AT-SPI, `coquille ordi`; contract in the core, targets.rs).
        ui.global::<Targets>().on_note(coquille_foundation::targets::callback("coquille-lanceur", id));
        ui.set_modes(names_modes());
        let env = Rc::new(ctx.sender());
        let e = env.clone();
        ui.on_edited(move |t| e.send(Message::Edited(t.to_string())));
        let e = env.clone();
        ui.on_key(move |t| e.send(Message::Key(key_from(t))));
        let e = env.clone();
        ui.on_digit(move |n| {
            if (1..=9).contains(&n) {
                e.send(Message::Key(Key::Digit(n as u8)));
            }
        });
        let e = env.clone();
        ui.on_click(move |i| e.send(Message::Click(i.max(0) as usize)));
        let e = env;
        ui.on_tab(move |i| e.send(Message::Tab(i.max(0) as usize)));
        self.ui = Some((id, ui));
        Ok(())
    }

    fn event_launcher(&mut self, ev: &Event, ctx: &mut Context) {
        match ev {
            Event::Open { argument } => match Mode::from_argument(argument) {
                None => eprintln!("coquille: launcher: unknown mode « {argument} » (modes: {})", Mode::ALL.map(Mode::text).join(", ")),
                Some(m) => {
                    let open = self.ui.as_ref().is_some_and(|(id, _)| ctx.visible(*id));
                    if open && self.state.as_ref().is_some_and(|e| e.mode == m) {
                        self.close(ctx);
                    } else {
                        self.open(m, "", ctx);
                    }
                }
            },
            Event::CollectTargets => {
                if let Some((id, ui)) = &self.ui {
                    coquille_foundation::collect_targets!(ctx, *id, ui);
                }
            }
            Event::Fd { token } if self.reading_ai.as_ref().is_some_and(|l| l.output.token == *token) => self.ai_readable(ctx),
            Event::Fd { token } => self.readable(*token, ctx),
            Event::Hypr(EventHypr::WindowActive { class, .. }) if self.typing.is_some() && typing_ready(class) => {
                let c = self.typing.take().unwrap_or_default();
                let argv: Vec<&str> = c.iter().map(String::as_str).collect();
                if let Err(e) = ctx.launch(&argv) {
                    eprintln!("coquille: launcher: {e}");
                }
            }
            // Super+Q (already hidden by the core) or keyboard gone elsewhere: closed, data freed.
            Event::WindowClosed(id) | Event::WindowLeft(id) if self.ui.as_ref().is_some_and(|(i, _)| i == id) => self.close(ctx),
            Event::Internal(b) => {
                let Some(m) = b.downcast_ref::<Message>() else { return };
                let Some(e) = self.state.as_mut() else { return };
                let a = match m {
                    Message::Edited(t) => e.type_text(t, &self.d),
                    Message::Key(t) => e.key(*t),
                    Message::Click(i) => {
                        e.chosen = e.start + i;
                        e.key(Key::Input)
                    }
                    Message::Tab(i) => Action::ChangeMode(Mode::ALL[(*i).min(Mode::ALL.len() - 1)], String::new()),
                    Message::Second => e.second(),
                };
                if matches!(a, Action::Choose(Element::Power(_))) {
                    self.stop_timer();
                }
                let edited = matches!(m, Message::Edited(_));
                self.execute(a, ctx);
                if edited {
                    self.find_files(ctx);
                }
            }
            _ => {}
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn modes_go_back() {
        assert_eq!(Mode::from_argument(""), Some(Mode::Applications));
        for m in Mode::ALL {
            assert_eq!(Mode::from_argument(m.text()), Some(m));
        }
        assert_eq!(Mode::from_argument("drun"), None);
    }

    #[test]
    fn normal_fixed_size_window() {
        // Normal window (rounded by Hyprland), fixed size = the one ui.slint draws.
        let s = spec();
        assert_eq!(s, SpecWindow::fixed("coquille-lanceur", "Launcher", 720, 528));
        assert_eq!(s.validate(), Ok(()));
    }

    /// The centred floating rule of hyprland.lua aims EXACTLY at the window's class (otherwise: launcher
    /// tiled, fullscreen). Red if one changes without the other.
    #[test]
    fn launcher_hyprland_rule() {
        let lua = std::fs::read_to_string(crate::preview_memory::repo().join("hyprland.lua")).unwrap();
        let rule = lua.lines().find(|l| l.contains(&format!("class = \"^{}$\"", spec().app_id))).expect("launcher rule absent from hyprland.lua");
        assert!(rule.contains("float = true") && rule.contains("center = true"), "{rule}");
    }

    /// The typing of an emoji waits until the active window is NO LONGER the launcher (red if it left on
    /// the `activewindow` of the launcher itself: emoji lost).
    #[test]
    fn typing_only_once_the_keyboard_left_the_launcher() {
        assert!(!typing_ready("coquille-lanceur"));
        assert!(typing_ready("foot"));
        assert!(typing_ready(""), "no active window: the keyboard did leave the launcher");
    }

    #[test]
    fn keys_and_thousands() {
        assert_eq!(key_from(LauncherKey::Enter), Key::Input);
        assert_eq!(key_from(LauncherKey::PageUp), Key::PageTop);
        assert_eq!(thousands(1923), "1\u{A0}923");
        assert_eq!(thousands(100), "100");
    }

    /// VISUAL PREVIEW (not a logic test): renders each mode in SOFTWARE rendering into PPMs.
    /// `APERCU=<folder> cargo test apercu -- --ignored`; then `magick x.ppm x.png`.
    #[test]
    #[ignore]
    fn preview() {
        use slint::platform::software_renderer::{MinimalSoftwareWindow, PremultipliedRgbaColor, RepaintBufferType, TargetPixel};
        #[derive(Clone, Copy)]
        struct Rgb8Pixel {
            r: u8,
            g: u8,
            b: u8,
        }
        impl Rgb8Pixel {
            fn new(r: u8, g: u8, b: u8) -> Self {
                Rgb8Pixel { r, g, b }
            }
        }
        impl TargetPixel for Rgb8Pixel {
            fn blend(&mut self, c: PremultipliedRgbaColor) {
                use crate::bridge::over;
                self.r = over(self.r, c.red, c.alpha);
                self.g = over(self.g, c.green, c.alpha);
                self.b = over(self.b, c.blue, c.alpha);
            }
            fn from_rgb(r: u8, g: u8, b: u8) -> Self {
                Rgb8Pixel { r, g, b }
            }
        }
        struct P(Rc<MinimalSoftwareWindow>);
        impl slint::platform::Platform for P {
            fn create_window_adapter(&self) -> Result<Rc<dyn slint::platform::WindowAdapter>, slint::PlatformError> {
                Ok(self.0.clone())
            }
        }
        let folder = crate::preview_memory::folder().expect("APERCU = folder of the images");
        let f = MinimalSoftwareWindow::new(RepaintBufferType::NewBuffer);
        slint::platform::set_platform(Box::new(P(f.clone()))).unwrap();
        let ui = Launcher::new().unwrap();
        ui.set_modes(names_modes());
        f.set_size(slint::PhysicalSize::new(WIDTH, HEIGHT));
        let root = crate::preview_memory::repo();
        let mut icons = HashMap::new();
        let mut render = |name: &str, e: &State, d: &Data| {
            ui.set_request(e.request.clone().into());
            push_view(&ui, e, d, &mut icons);
            f.request_redraw();
            let mut px = vec![Rgb8Pixel::new(0, 0, 0); (WIDTH * HEIGHT) as usize];
            f.draw_if_needed(|r| {
                r.render(&mut px, WIDTH as usize);
            });
            let mut o = format!("P6\n{WIDTH} {HEIGHT}\n255\n").into_bytes();
            for p in &px {
                o.extend_from_slice(&[p.r, p.g, p.b]);
            }
            std::fs::write(folder.join(format!("piece-lanceur-{name}.ppm")), o).unwrap();
        };
        // Applications: FIXED set (the desktop's packages), Papirus icons if present on the rendering machine.
        let mut d = Data::default();
        let l = apps::languages("en_US");
        let all = |_: &str| true;
        let frame = apps::Frame { languages: &l, desktops: &[], exists: &all };
        for (n, g, i) in [
            ("Thunar File Manager", "File Manager", "org.xfce.thunar"),
            ("Foot", "Terminal", "foot"),
            ("Loupe", "Image Viewer", "org.gnome.Loupe"),
            ("Papers", "Document Viewer", "org.gnome.Papers"),
            ("mpv", "Multimedia Player", "mpv"),
            ("PulseAudio Volume Control", "Sound Settings", "multimedia-volume-control"),
            ("Archive Manager", "Archives", "org.gnome.FileRoller"),
            ("Blueman", "Bluetooth", "blueman"),
            ("Network Connections", "Network", "preferences-system-network"),
        ] {
            let t = format!("[Desktop Entry]\nType=Application\nName={n}\nGenericName={g}\nExec=x\nIcon={i}\n");
            d.apps.push(apps::parse(n, &t, &frame).unwrap());
        }
        let mut e = State::new(Mode::Applications);
        e.filter(&d);
        render("applications", &e, &d);
        // Emojis: « fusée ».
        let d = Data { emojis: sources::parse_emojis(&std::fs::read_to_string(root.join("emojis-fr.txt")).unwrap()), ..Default::default() };
        let mut e = State::new(Mode::Emojis);
        e.type_text("fusée", &d);
        render("emojis", &e, &d);
        // Clipboard: one pinned + fictitious history.
        let mut d = Data { clips_loaded: true, ..Default::default() };
        d.clips = sources::parse_cliphist("12\tgit commit -F message.txt\n11\thttps://wiki.archlinux.org/title/Hyprland\n10\tMeeting Thursday 2 pm, room B\n9\t[[ binary data 48 KiB png 640x480 ]]\n".as_bytes(), 100);
        d.pins.toggle("address@example.org").unwrap();
        let mut e = State::new(Mode::ClipBoard);
        e.filter(&d);
        e.key(Key::Bottom);
        render("presse-papiers", &e, &d);
        // Help: taken from the repository's hyprland.lua.
        let d = Data { help: sources::parse_help(&std::fs::read_to_string(root.join("hyprland.lua")).unwrap()), ..Default::default() };
        let mut e = State::new(Mode::Help);
        e.filter(&d);
        render("aide", &e, &d);
        // Power: countdown on « Shut down ».
        let d = Data::default();
        let mut e = State::new(Mode::Power);
        e.filter(&d);
        e.key(Key::Digit(4));
        render("alimentation", &e, &d);
        // « / » prefix: list of the modes.
        let mut e = State::new(Mode::Applications);
        e.type_text("/", &d);
        render("modes", &e, &d);
    }
}

/// Each fixed argv of the piece goes through the `programmes` door (otherwise the function would break in use, silently).
#[cfg(test)]
mod door_programs {
    use super::*;

    #[test]
    fn programs_declared() {
        for (_, _, argv) in state::POWER {
            assert_eq!(crate::programs::allowed(argv[0]), Ok(()), "{argv:?}");
        }
    }

    /// EXACT leak judge of every window this piece creates (16/12/2026, src/preview_memory.rs): opened and closed
    /// again and again, each one gives back every block, to the block. Guard `every_window_judged_without_leak`.
    #[test]
    fn every_window_of_the_piece_leaks_nothing() {
        crate::preview_memory::window_without_leak("Launcher", crate::Launcher::new, |_| ());
    }

    /// 🛑 Every window of the piece rendered SQUARE (18/12/2026, operator: « every screen square, nothing cut »): real
    /// and pseudo-language texts (+40 %), 1x and 2x, judged by the ONE layout judge. Guard `every_window_judged_square`.
    #[test]
    fn every_window_of_the_piece_is_square() {
        let fill = |l: &crate::Launcher, genre: i32| {
            l.set_prompt("Search applications, files, emojis".into());
            l.set_request("fire".into());
            l.set_modes(slint::ModelRc::new(slint::VecModel::from(vec![slint::SharedString::from("Applications"), slint::SharedString::from("Emojis"), slint::SharedString::from("Clipboard"), slint::SharedString::from("Help"), slint::SharedString::from("Power")])));
            l.set_mode_active(0);
            let line = |title: &str, detail: &str| crate::Line { title: title.into(), detail: detail.into(), glyph: "\u{F0239}".into(), ..Default::default() };
            l.set_lines(slint::ModelRc::new(slint::VecModel::from(vec![
                line("Firefox", "Web browser"),
                crate::Line { pinned: true, ..line("Files", "Browse the file system") },
                line("fire-safety-procedure-for-the-new-office-building-2026-final.pdf", "~/Documents/Work/Health and safety/Procedures/2026"),
                line("Fireworks", "Emoji"),
                line("Firewall", "Settings › Network › Firewall"),
                line("Ask the AI: fire", "Local model"),
            ])));
            l.set_chosen(1);
            l.set_genre(genre);
            l.set_count("6 results".into());
            l.set_foot("Enter: open · Tab: next mode · Esc: close".into());
            l.set_reply(if genre == 4 { "A fire needs heat, fuel and oxygen. Remove any one of the three and it goes out: that is why a fire blanket smothers it and water cools it. Never throw water on burning oil." } else { "" }.into());
        };
        crate::preview_memory::window_judged_square("Launcher", crate::Launcher::new, |l| fill(l, 0), [720, 528]);
        // The AI's answer panel (genre 4), then the power mode (genre 2: its 4 buttons).
        // The AI mode shows at most its 2 action rows (`state.rs`: Ask, Copy the answer); the answer sits under them.
        crate::preview_memory::window_judged_square("Launcher", crate::Launcher::new, |l| {
            fill(l, 4);
            let action = |title: &str, detail: &str| crate::Line { title: title.into(), detail: detail.into(), glyph: "\u{F0239}".into(), ..Default::default() };
            l.set_lines(slint::ModelRc::new(slint::VecModel::from(vec![action("Ask the AI: fire", "Local model"), action("Copy the answer", "")])));
        }, [720, 528]);
        crate::preview_memory::window_judged_square("Launcher", crate::Launcher::new, |l| {
            fill(l, 2);
            let power = |title: &str| crate::Line { title: title.into(), glyph: "\u{F0425}".into(), ..Default::default() };
            l.set_lines(slint::ModelRc::new(slint::VecModel::from(vec![power("Lock"), power("Sign out"), power("Restart"), power("Shut down")])));
        }, [720, 528]);
    }
}
