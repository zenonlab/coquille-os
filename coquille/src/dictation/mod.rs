//! PIECE « dictee »: VOICE DICTATION (Super+H, the equivalent of Win+H), LOCAL and private, 0 bytes at rest.
//! Super+H ⇒ pill at the bottom centre (microphone + voice level); each SENTENCE (cut by Silero) is recognised by
//! the CHOSEN model (processor only; Canary-180M by default, Parakeet v3 as an option: `model::Choice`, chosen
//! in Settings > Sound through `Ouvrir dictee modele:<code>`, announced by `Announcement::ChoiceDictation`) and TYPED into the window
//! active (`wtype`) ; commandes vocales de Windows
//! (« arrêter la dictée », « supprime ça », « à la ligne », spoken punctuation): `commands.rs`.
//! Stop: Super+H, Esc (shortcut set by `hyprctl eval` DURING dictation only, removed at the end) or 10 s
//! without speech (`SILENCE_STOP`).
//!
//! 🔑 MEMORY: at rest NOTHING (no PipeWire connection, no thread, no ONNX Runtime, no model). Model loaded on the press by
//! the computation thread (the audio waits in the channel during loading: nothing is lost), returned to the piece at the end,
//! RELEASED `GUARD_MODEL` after (a new press before takes it back warm), library closed (`dlclose`).
//! 🛑 « One thread » exception: `thread.rs` (ONE bounded thread, only during dictation). Microphone = CORE `crate::pw`, never
//! a separate PipeWire FFI. Models = `model.rs` (downloaded once, checksum verified, fixed size).
//! Modules: `ort` (the system's ONNX Runtime, FFI; big models optimised once then MAPPED in memory), `mel`
//! (NeMo log-mel bands), `vad` (Silero + cutting), `asr` (`Recognizer` + Parakeet TDT), `canary` (Canary AED),
//! `thread`, `commands` (French: without effect in another language, everything is typed as is), `modele`.
//!
//! 🔑 LIVE CAPTIONS (OS gap 20/21, Windows 11 « Live captions », Win+Ctrl+L, 08/12/2026): the SAME engine on what the
//! computer PLAYS (`Capture::open_output`, monitor of the default output), each sentence shown in the caption bar
//! `coquille-sous-titres` (readable by name), never typed. Off by default (`Switch::LiveCaptions`, written by Settings >
//! Accessibility then `bus::CAPTIONS_REREAD`, or flipped here by the shortcut `bus::CAPTIONS_TOGGLE`).
//! 🛑 ONE session at a time (the « one bounded thread » law): Super+H during captions stops them, dictates, then the
//!    captions come back (`after_session`); a capture or model failure does not restart them in a loop (`captions_failed`,
//!    cleared by the next switch gesture). Off ⇒ no stream, no thread; the model is released `GUARD_MODEL` after.

// Core seen under `crate::` (one crate per piece since 29/11/2026: the paths stay those of before).
// Global import: a `use crate::files;` of the piece masks it without conflict.
#[allow(unused_imports)]
use coquille_foundation::*;

// Interface = crate `coquille-dictation-ui` (src/dictation/ui.rs): never `slint!` here (tests/statique/11-crates-ui.sh).
pub use coquille_dictation_ui::{Badge, Captions, Targets};
// Traits that `slint!` brought into scope by itself (show, window, get::<Global>, map...): MUST stay here.
#[allow(unused_imports)]
use slint::{ComponentHandle as _, Global as _, ModelExt as _};

mod asr;
mod canary;
mod commands;
mod thread;
mod mel;
mod model;
mod ort;
#[cfg(test)]
mod proof;
mod vad;

use std::collections::VecDeque;
use std::path::PathBuf;
use std::time::{Duration, Instant};

use crate::bus::{Announcement, CAPTIONS_REREAD, CAPTIONS_TOGGLE, CHOOSE_MODEL_DICTATION, Sender, Event, hypr};
use crate::switches::Switch;
use crate::piece::prelude::*;
use crate::bridge::spec::{Anchor, SurfaceLayer, SpecSurface};
use crate::pw::{Capture, BusConnection};

use commands::{Action, Input};
use model::Choice;

const TOKEN_PW: u64 = 1;
const TOKEN_THREAD: u64 = 2;
/// Microphone samples ready (eventfd written by PipeWire's data thread, `Capture::wakeup`).
const TOKEN_MICRO: u64 = 3;
/// Geometry: SAME values as ui.slint (`Badge`).
pub const WIDTH: u32 = 240;
pub const HEIGHT: u32 = 44;
/// A longer message (download, error) widens the pill up to this bound, then is shortened (…).
pub const WIDTH_MAX: u32 = 480;

/// PURE: width of the pill for the width Slint asks (`width-wanted`), bounded.
pub fn width_badge(wanted: f32) -> u32 {
    (wanted.ceil().max(0.0) as u32).clamp(WIDTH, WIDTH_MAX)
}

/// PURE: text of the pill when listening starts (model warm ⇒ speak, else it is loading), in the session's language.
/// ⚠️ NEVER a French literal here (07/12/2026: « Parlez… » shown in every language): English source + fr.po, guard 107.
pub fn badge_state(warm: bool) -> &'static str {
    if warm { tr!("Speak…") } else { tr!("Loading…") }
}
/// Above the dock and the volume gauge (bottom margin 96 px + its height).
const MARGIN_BOTTOM: i32 = 160;
const RATE: u32 = 16_000;
/// Without speech for 10 s ⇒ stop (operator's mandate; Windows does not stop by itself).
pub const SILENCE_STOP: Duration = Duration::from_secs(10);
/// Model kept after the end (a new press takes it back warm), then released.
pub const GUARD_MODEL: Duration = Duration::from_secs(60);
/// Cap of the microphone buffer between two wake-ups (30 s): bounds the memory if the loop falls behind.
const BUFFER_MICRO: usize = RATE as usize * 30;
/// Shown level set again at most every 50 ms of audio, and only if it moves by 2 % (setting of nekora-voix).
const STEP_LEVEL: usize = 800;
const GAP_LEVEL: f32 = 0.02;
const GLYPH_MICRO: &str = "\u{F036C}";
/// Esc shortcut during dictation (written by `bus::hypr::shortcut`, Hyprland dialect isolated). Key and
/// command FIXED: `expect` cannot fail (checked by the tests of this file).
fn lua_escape() -> hypr::Lua {
    hypr::shortcut("Escape", "busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Ouvrir ss dictee arret")
        .expect("fixed key and command")
}
fn lua_without_escape() -> hypr::Lua {
    hypr::without_shortcut("Escape").expect("touche fixe")
}
fn argv_eval(l: &hypr::Lua) -> Vec<String> {
    hypr::argv_eval(l).iter().map(|s| s.to_string()).collect()
}

/// Next gesture of the typing (ONE process at a time: wtype OR hyprctl eval).
/// 🛑 Esc is REMOVED while wtype types, then set again. Reason measured on 29/11 (busctl monitor): wtype sets its
/// own virtual keyboard whose 1st key has evdev code 1; Hyprland translates the shortcuts through the layout of the
/// main keyboard (wiki « Keyboard layouts »: 1st layout, unless `resolve_binds_by_sym`), so code 1 = Escape:
/// the 1st typed letter TRIGGERED `dictee arret` (dictation cut after the 1st sentence, 1st letter eaten: « nsuite »).
/// ⚠️ DO NOT set `resolve_binds_by_sym` instead: global, it changes ALL shortcuts to AZERTY.
/// Declared cost: a real Esc during the milliseconds of typing is lost.
#[derive(Debug, PartialEq, Clone, Copy)]
enum Typing {
    Nothing,
    Set,
    Remove,
    TypeText,
}

/// PURE: `busy` = a typing process runs (its order is guaranteed by its end); `set` = Esc set.
fn typing_next(busy: bool, file_empty: bool, set: bool, listening: bool) -> Typing {
    if busy {
        Typing::Nothing
    } else if set && (!file_empty || !listening) {
        Typing::Remove
    } else if !file_empty {
        Typing::TypeText
    } else if listening && !set {
        Typing::Set
    } else {
        Typing::Nothing
    }
}
/// `Ouvrir` argument that STOPS (Esc); any other argument TOGGLES (Super+H).
pub const STOP: &str = "arret";

pub fn spec() -> SpecSurface {
    let mut s = SpecSurface::new("coquille-dictee", SurfaceLayer::Superposition, Anchor::BOTTOM, WIDTH, HEIGHT);
    s.margins = [0, 0, MARGIN_BOTTOM, 0];
    s
}

/// Caption bar geometry: SAME values as ui.slint (`Captions`).
pub const CAPTION_WIDTH: u32 = 720;
pub const CAPTION_HEIGHT: u32 = 72;
/// Characters kept on the bar (two lines of 18 px text in 720 px): the oldest WORDS leave first.
pub const CAPTION_MAX: usize = 140;
/// Name of the caption bar (layer namespace, AT-SPI window name read by route 87).
pub const CAPTIONS_NAME: &str = "coquille-sous-titres";

/// Caption bar: bottom centre, at the pill's place (never both at once: one session at a time), OPAQUE, never
/// the keyboard (the user keeps typing in their window).
pub fn captions_spec() -> SpecSurface {
    let mut s = SpecSurface::new(CAPTIONS_NAME, SurfaceLayer::Superposition, Anchor::BOTTOM, CAPTION_WIDTH, CAPTION_HEIGHT);
    s.margins = [0, 0, MARGIN_BOTTOM, 0];
    s
}

/// What the running (or last) session of the engine serves.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Use {
    /// Super+H: microphone, sentences TYPED into the active window.
    Dictation,
    /// Live captions: sound output, sentences SHOWN on the caption bar.
    Captions,
}

/// Decision on a captions switch gesture.
#[derive(Clone, Copy, Debug, PartialEq)]
enum CaptionsStep {
    Start,
    Stop,
    Nothing,
}

/// PURE: switch read `wanted`, engine `idle`, `captioning` = a captions session listens. A DICTATION in progress is
/// never cut by the switch: the captions start after it (`after_session`).
fn captions_step(wanted: bool, idle: bool, captioning: bool) -> CaptionsStep {
    if wanted && idle {
        CaptionsStep::Start
    } else if !wanted && captioning {
        CaptionsStep::Stop
    } else {
        CaptionsStep::Nothing
    }
}

/// What the silence timer does (10 s without speech, or the end of an error display).
#[derive(Debug, PartialEq)]
enum OnSilence {
    /// Dictation listening: stop it.
    Stop,
    /// Nothing running: the error display ends, pill and bar leave.
    HideAll,
    /// Captions restarted after an error: the error pill leaves, the caption bar stays.
    DropPill,
    Nothing,
}

/// PURE (tested: `silence_decides_each_case`; mutation of 10/12 was BLIND on the captions branch).
fn on_silence(listening: bool, idle: bool, dictating: bool) -> OnSilence {
    if listening && dictating {
        OnSilence::Stop
    } else if idle {
        OnSilence::HideAll
    } else if listening {
        OnSilence::DropPill
    } else {
        OnSilence::Nothing
    }
}

/// PURE: the silence decision read from the piece's OWN state (11/12/2026: the inline `state == Listening`
/// mutated to `!=` was seen by no route; a test now holds the wiring, not only `on_silence`).
fn silence_action(state: &State, using: &Use) -> OnSilence {
    on_silence(*state == State::Listening, *state == State::Idle, *using == Use::Dictation)
}

/// PURE: what starts when a session ended. `restart` = Super+H pressed meanwhile (dictation first, always);
/// `captions` = switch on AND no failure of the captions since the last switch gesture (never a restart loop).
fn after_session(restart: bool, captions: bool) -> Option<Use> {
    if restart {
        Some(Use::Dictation)
    } else if captions {
        Some(Use::Captions)
    } else {
        None
    }
}

/// PURE: text of the bar once sentence `new` is recognised: the words of `previous` then of `new`, the OLDEST words
/// dropped until it fits `max` characters (a single longer word keeps its end). O(words) of the two texts, both
/// bounded (`previous` ≤ `max`).
pub fn caption_text(previous: &str, new: &str, max: usize) -> String {
    let words: Vec<&str> = previous.split_whitespace().chain(new.split_whitespace()).collect();
    let mut kept: Vec<&str> = Vec::new();
    let mut length = 0;
    for w in words.iter().rev() {
        let l = w.chars().count() + usize::from(!kept.is_empty());
        if length + l > max {
            break;
        }
        length += l;
        kept.push(w);
    }
    if kept.is_empty() {
        let Some(w) = words.last() else { return String::new() };
        let n = w.chars().count();
        return w.chars().skip(n.saturating_sub(max)).collect();
    }
    kept.reverse();
    kept.join(" ")
}

/// PURE: text of the bar before the first sentence (model loading, then listening).
pub fn captions_waiting(ready: bool) -> &'static str {
    if ready { tr!("Live captions: waiting for sound…") } else { tr!("Live captions: loading…") }
}

/// PURE: sentence shown when the sound cannot be captured (`pipewire` = the connection itself failed).
fn phrase_unreachable(using: Use, pipewire: bool) -> &'static str {
    match (using, pipewire) {
        (Use::Dictation, true) => tr!("Microphone unreachable (PipeWire)"),
        (Use::Dictation, false) => tr!("Microphone unreachable"),
        (Use::Captions, true) => tr!("Sound output unreachable (PipeWire)"),
        (Use::Captions, false) => tr!("Sound output unreachable"),
    }
}

/// PURE: shown level (0..1) of a piece of audio: RMS in dBFS brought from [-50, -10] to [0, 1] (nekora-voix).
pub fn level_affiche(sound: &[f32]) -> f32 {
    if sound.is_empty() {
        return 0.0;
    }
    let rms = (sound.iter().map(|x| x * x).sum::<f32>() / sound.len() as f32).sqrt();
    let db = 20.0 * rms.max(1e-9).log10();
    ((db + 50.0) / 40.0).clamp(0.0, 1.0)
}

#[derive(Debug, PartialEq)]
enum State {
    Idle,
    /// Installation of the chosen model (first time): stage, pid of the running program, installed model.
    Installation(model::Step, u32, Choice),
    Listening,
    /// Stop asked: the thread finishes the current sentence and returns the model.
    Stop,
}

enum Message {
    Silence,
    Free,
}

pub struct PieceDictation {
    state: State,
    badge: Option<(IdSurface, Win<Badge>)>,
    // ⚠️ Order: the capture BEFORE the connection (stream attached to the core).
    capture: Option<Capture>,
    connection: Option<BusConnection>,
    link: Option<thread::Link>,
    engine: Option<thread::Engine>,
    folder: Option<PathBuf>,
    input: Input,
    wtype: VecDeque<Vec<String>>,
    /// Typing process in progress (wtype or hyprctl eval) and what it does.
    typing_pid: Option<(u32, Typing)>,
    /// Dictation's Esc set in Hyprland (last eval STARTED; the order is guaranteed by `typing_pid`).
    escape_set: bool,
    restart: bool,
    level: f32,
    samples_level: Vec<f32>,
    perdus_dits: bool,
    timer_silence: slint::Timer,
    timer_release: slint::Timer,
    sender: Option<Sender>,
    start: Option<Instant>,
    /// Chosen model (Settings), read again from the choice file at start.
    choice: Choice,
    /// Caption bar: created when shown, DESTROYED when hidden (like the pill: nothing at rest, route 20).
    captions: Option<(IdSurface, Win<Captions>)>,
    /// What the running or last session serves.
    using: Use,
    /// Text on the caption bar (bounded: `CAPTION_MAX`).
    caption: String,
    /// The captions stopped on a failure (capture lost, model unreadable): not restarted until the next switch gesture.
    captions_failed: bool,
}

/// PURE: `Ouvrir` argument ⇒ model to choose (`modele:<code>`); any other argument ⇒ `None`.
pub fn choice_request(argument: &str) -> Option<Option<Choice>> {
    argument.strip_prefix(CHOOSE_MODEL_DICTATION).map(Choice::from_code)
}

/// Public announcement of the choice (contract `bus::Announcement::ChoiceDictation`). `d` = folder of the models (installed: label
/// without size to download).
fn announcement(c: Choice, d: Option<&std::path::Path>) -> Announcement {
    let list = Choice::ALL.iter().map(|x| (x.code(), x.label(d.is_some_and(|d| model::installed(d, x.model()))))).collect();
    Announcement::ChoiceDictation { list, chosen: c.code() }
}

impl Default for PieceDictation {
    fn default() -> Self {
        PieceDictation {
            state: State::Idle,
            badge: None,
            capture: None,
            connection: None,
            link: None,
            engine: None,
            folder: None,
            input: Input::new(commands::for_language("")), // replaced at `start` (language of the chosen model)
            wtype: VecDeque::new(),
            typing_pid: None,
            escape_set: false,
            restart: false,
            level: 0.0,
            samples_level: Vec::new(),
            perdus_dits: false,
            timer_silence: slint::Timer::default(),
            timer_release: slint::Timer::default(),
            sender: None,
            start: None,
            // Replaced at `start` by the saved choice or the session's language (`Choice::default`).
            choice: Choice::Parakeet,
            captions: None,
            using: Use::Dictation,
            caption: String::new(),
            captions_failed: false,
        }
    }
}

fn journal(e: &str) {
    eprintln!("coquille: dictation: {e}");
}

impl PieceDictation {
    fn badge(&self, f: impl FnOnce(&Badge)) {
        if let Some((_, p)) = &self.badge {
            f(p);
        }
    }

    /// 🛑 The pill and the caption bar exist ONLY while shown (10/12/2026, measured by heaptrack on a fresh coquille:
    /// both components and their bridge held ~13 KiB at rest, route 20 red at 3,408 KiB for 3,400). Created here,
    /// destroyed by `drop_badge`/`drop_captions`; NEVER created in `start` again. Test `surfaces_only_while_shown`.
    fn badge_ensure(&mut self, ctx: &mut Context) {
        if self.badge.is_some() {
            return;
        }
        match ctx.create_surface(spec(), Badge::new) {
            Ok(p) => {
                let id = p.id();
                p.set_micro(GLYPH_MICRO.into());
                self.badge = Some((id, p));
            }
            Err(e) => journal(&e),
        }
    }

    fn captions_ensure(&mut self, ctx: &mut Context) {
        if self.captions.is_some() {
            return;
        }
        match ctx.create_surface(captions_spec(), Captions::new) {
            Ok(c) => {
                let id = c.id();
                // Readable by name while shown (AT-SPI, route 87).
                c.global::<Targets>().on_note(coquille_foundation::targets::callback(CAPTIONS_NAME, id));
                self.captions = Some((id, c));
            }
            Err(e) => journal(&e),
        }
    }

    /// Nothing at rest: dropping the `Win` destroys the window at the end of the turn (src/bridge/mod.rs).
    fn drop_badge(&mut self) {
        self.badge = None;
    }

    fn drop_captions(&mut self) {
        self.captions = None;
    }

    fn show(&mut self, ctx: &mut Context, listening: bool, state: &str) {
        self.badge_ensure(ctx);
        let mut width = WIDTH;
        self.badge(|p| {
            p.set_listening(listening);
            p.set_state(state.into());
            p.set_level(0.0);
            width = width_badge(p.get_width_wanted());
            p.set_box_width(width as f32);
        });
        if let Some((id, _)) = &self.badge {
            // Size of the surface = size of the component (single geometry door of the core).
            if let Err(e) = ctx.adjust(*id, |s| s.width = width) {
                journal(&e);
            }
            if let Err(e) = ctx.show(*id) {
                journal(&e);
            }
        }
    }

    /// Hides the pill AND the caption bar (one session at a time: whichever was shown).
    fn hide(&mut self) {
        self.drop_badge();
        self.drop_captions();
    }

    fn captions_ui(&self, f: impl FnOnce(&Captions)) {
        if let Some((_, c)) = &self.captions {
            f(c);
        }
    }

    /// Shows the caption bar: the captioned words, or the waiting sentence before the first one.
    fn show_captions(&mut self, ctx: &mut Context, ready: bool) {
        let text = if self.caption.is_empty() { captions_waiting(ready).to_string() } else { self.caption.clone() };
        self.captions_ensure(ctx);
        self.captions_ui(|c| {
            c.set_listening(ready);
            c.set_text(text.into());
        });
        if let Some((id, _)) = &self.captions
            && let Err(e) = ctx.show(*id)
        {
            journal(&e);
        }
    }

    /// The captions switch was written (Settings or shortcut): read it AGAIN and apply (`captions_step`, pure).
    fn captions_apply(&mut self, ctx: &mut Context) {
        let wanted = Switch::LiveCaptions.active();
        journal(&format!("live captions {}", if wanted { "on" } else { "off" }));
        match captions_step(wanted, self.state == State::Idle, self.state == State::Listening && self.using == Use::Captions) {
            CaptionsStep::Start => {
                self.using = Use::Captions;
                self.caption.clear();
                self.begin(ctx);
            }
            CaptionsStep::Stop => self.stop(ctx),
            CaptionsStep::Nothing => {}
        }
    }

    fn toggle(&mut self, ctx: &mut Context) {
        match self.state {
            State::Idle => {
                self.using = Use::Dictation;
                self.begin(ctx);
            }
            // Super+H during the captions: they stop, the dictation starts once the thread handed back, the captions
            // come back after it (`after_session`).
            State::Listening if self.using == Use::Captions => {
                self.stop(ctx);
                self.restart = true;
            }
            State::Listening => self.stop(ctx),
            // Stop in progress: dictation will resume as soon as the thread has handed back.
            State::Stop => self.restart = true,
            // Installation: a press cancels it (and cleans up).
            State::Installation(..) => {
                if let Some(d) = &self.folder {
                    let _ = std::fs::remove_dir_all(d.join(".partiel"));
                }
                self.state = State::Idle;
                self.hide();
            }
        }
    }

    fn begin(&mut self, ctx: &mut Context) {
        let folder = match model::folder() {
            Ok(d) => d,
            Err(e) => return journal(&e),
        };
        self.folder = Some(folder.clone());
        // 🔑 Only the CHOSEN model is downloaded, and only at its first use.
        let m = self.choice.model();
        if !model::installed(&folder, m) {
            if let Err(e) = std::fs::create_dir_all(&folder).map_err(|e| e.to_string()).and_then(|_| model::prepare(&folder, m)) {
                return self.error(ctx, tr!("Dictation unavailable: models folder"), &e);
            }
            let choice = self.choice;
            return self.step(ctx, model::Step::first(&folder), choice);
        }
        self.listen(ctx, folder);
    }

    /// Starts the installation stage of `choix` (system program, end through `ProcessFinished`).
    fn step(&mut self, ctx: &mut Context, e: model::Step, choice: Choice) {
        let Some(d) = self.folder.clone() else { return };
        let argv = e.argv(&d, choice.model());
        let refs: Vec<&str> = argv.iter().map(String::as_str).collect();
        match ctx.launch(&refs) {
            Ok(pid) => {
                self.state = State::Installation(e, pid, choice);
                self.show(ctx, false, &e.phrase(choice.model()));
            }
            Err(err) => self.error(ctx, tr!("Dictation could not be installed"), &err),
        }
    }

    fn error(&mut self, ctx: &mut Context, phrase: &str, detail: &str) {
        journal(detail);
        self.state = State::Idle;
        // The sentence stays visible 3 s (timer asked), then the pill disappears.
        self.show(ctx, false, phrase);
        if let Some(env) = self.sender.clone() {
            self.timer_silence.start(slint::TimerMode::SingleShot, Duration::from_secs(3), move || env.send(Message::Silence));
        }
    }

    fn listen(&mut self, ctx: &mut Context, folder: PathBuf) {
        self.timer_release.stop();
        let captions = self.using == Use::Captions;
        let (connection, fd) = match BusConnection::open() {
            Ok(c) => c,
            Err(e) => return self.error(ctx, phrase_unreachable(self.using, true), &e),
        };
        // Captions: the monitor of the default OUTPUT (what the computer plays), never the microphone.
        let opened = if captions {
            Capture::open_output(&connection, c"coquille-sous-titres", RATE, BUFFER_MICRO)
        } else {
            Capture::open(&connection, c"coquille-dictee", RATE, BUFFER_MICRO)
        };
        let capture = match opened {
            Ok(c) => c,
            Err(e) => return self.error(ctx, phrase_unreachable(self.using, false), &e),
        };
        if let Err(e) = ctx.watch_fd(fd, TOKEN_PW) {
            return self.error(ctx, phrase_unreachable(self.using, false), &e);
        }
        if let Err(e) = capture.wakeup().and_then(|r| ctx.watch_fd(r, TOKEN_MICRO)) {
            ctx.forget_fd(TOKEN_PW);
            return self.error(ctx, phrase_unreachable(self.using, false), &e);
        }
        let warm = self.engine.as_ref().is_some_and(|m| m.choice == self.choice);
        let (link, efd) = match thread::launch(self.engine.take(), folder, self.choice) {
            Ok(l) => l,
            Err(e) => {
                ctx.forget_fd(TOKEN_PW);
                ctx.forget_fd(TOKEN_MICRO);
                return self.error(ctx, tr!("Dictation unavailable"), &e);
            }
        };
        if let Err(e) = ctx.watch_fd(efd, TOKEN_THREAD) {
            journal(&e);
        }
        self.capture = Some(capture);
        self.connection = Some(connection);
        self.link = Some(link);
        self.input = Input::new(commands::for_language(self.choice.commands_language(crate::i18n::current_code())));
        self.perdus_dits = false;
        self.start = Some(Instant::now());
        self.state = State::Listening;
        if captions {
            // Nothing typed, no Esc: the captions only SHOW (the user keeps their keyboard).
            self.show_captions(ctx, warm);
            journal("live captions listening to the sound output");
            return;
        }
        self.show(ctx, warm, badge_state(warm));
        self.type_text(ctx); // sets Esc (after the typing of a previous dictation, if one is left)
    }

    fn stop(&mut self, ctx: &mut Context) {
        if self.state != State::Listening {
            return;
        }
        self.state = State::Stop;
        self.timer_silence.stop();
        ctx.forget_fd(TOKEN_PW);
        ctx.forget_fd(TOKEN_MICRO);
        self.capture = None; // stream destroyed BEFORE the connection
        self.connection = None;
        if let Some(l) = &self.link {
            let _ = l.send.send(thread::ToThread::End);
        }
        self.hide();
        self.caption.clear();
        self.type_text(ctx); // removes Esc (after the typing process in progress: never two evals racing)
    }

    fn arm_silence(&mut self) {
        if let Some(env) = self.sender.clone() {
            self.timer_silence.start(slint::TimerMode::SingleShot, SILENCE_STOP, move || env.send(Message::Silence));
        }
    }

    fn micro(&mut self, ctx: &mut Context) {
        let Some(c) = self.connection.as_mut() else { return };
        c.iterate();
        let mut lost = c.error();
        let Some(cap) = self.capture.as_mut() else { return };
        lost = lost.or_else(|| cap.error());
        let a = cap.take();
        if cap.perdus() > 0 && !self.perdus_dits {
            self.perdus_dits = true;
            journal(&format!("{} microphone samples dropped (loop late)", cap.perdus()));
        }
        if let Some(e) = lost {
            journal(&e);
            if self.using == Use::Captions {
                self.captions_failed = true; // never restarted in a loop on a broken stream
            }
            return self.stop(ctx);
        }
        if a.is_empty() {
            return;
        }
        // The voice level is the pill's (dictation); the caption bar shows words only.
        if self.using == Use::Dictation {
            self.samples_level.extend_from_slice(&a);
        }
        if self.samples_level.len() >= STEP_LEVEL {
            let n = level_affiche(&self.samples_level);
            self.samples_level.clear();
            if (n - self.level).abs() >= GAP_LEVEL {
                self.level = n;
                self.badge(|p| p.set_level(n));
            }
        }
        if let Some(l) = &self.link
            && let Err(std::sync::mpsc::TrySendError::Full(_)) = l.send.try_send(thread::ToThread::Audio(a))
            && !self.perdus_dits
        {
            self.perdus_dits = true;
            journal("computation late: audio dropped (channel full)");
        }
    }

    fn results(&mut self, ctx: &mut Context) {
        let Some(l) = self.link.as_mut() else { return };
        for m in l.messages() {
            match m {
                thread::OfThread::Ready { cold, ms } => {
                    journal(&format!("model ready {} in {ms} ms", if cold { "cold" } else { "warm" }));
                    if self.state == State::Listening && self.using == Use::Captions {
                        self.show_captions(ctx, true);
                    } else if self.state == State::Listening {
                        self.badge(|p| {
                            p.set_listening(true);
                            p.set_state(tr!("Speak…").into());
                        });
                        self.arm_silence();
                    }
                }
                thread::OfThread::Speech(true) => self.timer_silence.stop(),
                thread::OfThread::Speech(false) => {
                    // Captions never stop on silence (a film has quiet scenes): only their switch stops them.
                    if self.state == State::Listening && self.using == Use::Dictation {
                        self.arm_silence();
                    }
                }
                thread::OfThread::Text(t, ms, duration) if self.using == Use::Captions => {
                    // 🛑 The captioned words go to the SCREEN only, never to the journal (a call, a private video).
                    journal(&format!("captions: sentence of {duration} ms recognised in {ms} ms, {} words shown", t.split_whitespace().count()));
                    if self.state == State::Listening {
                        self.caption = caption_text(&self.caption, &t, CAPTION_MAX);
                        let text = self.caption.clone();
                        self.captions_ui(|c| c.set_text(text.into()));
                    }
                }
                thread::OfThread::Text(t, ms, duration) => {
                    journal(&format!("phrase de {duration} ms reconnue en {ms} ms"));
                    for a in self.input.phrase(&t) {
                        match a {
                            Action::Stop => self.stop(ctx),
                            other => {
                                if let Some(argv) = commands::argv_wtype(&other) {
                                    self.wtype.push_back(argv);
                                }
                            }
                        }
                    }
                    self.type_text(ctx);
                }
                thread::OfThread::Error(e) => {
                    journal(&e);
                    if self.state == State::Listening {
                        self.badge(|p| p.set_state(tr!("Model error").into()));
                    }
                }
                thread::OfThread::Finished(m) => {
                    ctx.forget_fd(TOKEN_THREAD);
                    if let Some(mut l) = self.link.take() {
                        l.join();
                    }
                    self.engine = m;
                    // Thread stopped by itself (unreadable model, missing library): dictation stops and SAYS so for 3 s.
                    let only = self.state == State::Listening;
                    self.stop(ctx);
                    self.state = State::Idle;
                    if only {
                        if self.using == Use::Captions {
                            self.captions_failed = true; // never restarted in a loop on an unreadable model
                        }
                        self.error(ctx, tr!("Dictation unavailable: unreadable model"), "computation thread stopped");
                    }
                    if let Some(d) = self.start.take() {
                        journal(&format!("dictation ended after {} s", d.elapsed().as_secs()));
                    }
                    if self.engine.is_some()
                        && let Some(env) = self.sender.clone()
                    {
                        self.timer_release.start(slint::TimerMode::SingleShot, GUARD_MODEL, move || env.send(Message::Free));
                    }
                    let captions = !self.captions_failed && Switch::LiveCaptions.active();
                    if let Some(next) = after_session(std::mem::take(&mut self.restart), captions) {
                        self.using = next;
                        self.caption.clear();
                        self.begin(ctx);
                    }
                    return;
                }
            }
        }
    }

    /// New model chosen (Settings): saved, announced; a warm model of another choice is RELEASED at
    /// once (never kept 60 s for nothing). During a dictation, the change counts for the next one.
    fn choose(&mut self, ctx: &mut Context, c: Choice) {
        if let Err(e) = model::file_choice().and_then(|f| model::write_choice(&f, c)) {
            journal(&e);
        }
        self.choice = c;
        ctx.announce(announcement(c, model::folder().ok().as_deref()));
        if self.engine.as_ref().is_some_and(|m| m.choice != c) {
            self.timer_release.stop();
            drop(self.engine.take());
            journal("previous model released (other choice)");
        }
    }

    /// Advances the typing: ONE process at a time (wtype or hyprctl eval), the order is guaranteed by the end of the previous one.
    /// 🛑 MANDATORY: any gesture on Esc goes through here (never a `hyprctl eval` started on the side: two evals racing
    /// may leave Esc set after the stop). Decision: `typing_next` (pure, tested).
    fn type_text(&mut self, ctx: &mut Context) {
        loop {
            // Esc belongs to the DICTATION only: the captions never capture a key.
            let listening = self.state == State::Listening && self.using == Use::Dictation;
            let what = typing_next(self.typing_pid.is_some(), self.wtype.is_empty(), self.escape_set, listening);
            let argv: Vec<String> = match what {
                Typing::Nothing => return,
                Typing::Set => argv_eval(&lua_escape()),
                Typing::Remove => argv_eval(&lua_without_escape()),
                Typing::TypeText => self.wtype.pop_front().unwrap_or_default(),
            };
            match what {
                Typing::Set => self.escape_set = true,
                Typing::Remove => self.escape_set = false,
                _ => {}
            }
            let refs: Vec<&str> = argv.iter().map(String::as_str).collect();
            match ctx.launch(&refs) {
                Ok(pid) => {
                    self.typing_pid = Some((pid, what));
                    return;
                }
                // Start failure: nothing runs, we go to the next gesture (never stuck).
                Err(e) => journal(&format!("{what:?} impossible: {e}")),
            }
        }
    }
}

impl Piece for PieceDictation {
    fn name(&self) -> NamePiece {
        NamePiece::Dictation
    }

    fn start(&mut self, ctx: &mut Context) -> Result<(), String> {
        self.sender = Some(ctx.sender());
        // Read here once (one byte); never read again afterwards: the piece is the only one to write it (`choose`).
        let default = Choice::default(crate::i18n::current_code());
        self.choice = model::file_choice().map_or(default, |f| model::read_choice(&f, default));
        ctx.announce(announcement(self.choice, model::folder().ok().as_deref()));
        // 🛑 Esc undone at START: a shell killed during listening (crash, kill -9, update) left
        // `hl.bind("Escape")` set; without this, Esc would stay captured by Hyprland in ALL applications until
        // the end of the session (vim, games, dialog boxes). Without effect if nothing was set.
        if let Err(e) = ctx.transient_hypr(&lua_without_escape()) {
            journal(&format!("Escape not removed at start: {e}"));
        }
        // Pill and caption bar: created when shown (`badge_ensure`, `captions_ensure`), never here.
        // Captions left ON by the user: they come back with the session (their switch IS the choice).
        if Switch::LiveCaptions.active() {
            self.captions_apply(ctx);
        }
        Ok(())
    }

    fn event(&mut self, ev: &Event, ctx: &mut Context) {
        match ev {
            // Esc stops the DICTATION only (its shortcut exists only while dictating).
            Event::Open { argument } if argument == STOP => {
                if self.using == Use::Dictation {
                    self.stop(ctx);
                }
            }
            // Shortcut Super+Ctrl+L: the switch flipped HERE (one door, `switches.rs`), then applied.
            Event::Open { argument } if argument == CAPTIONS_TOGGLE => {
                let s = Switch::LiveCaptions;
                if let Err(e) = s.set(!s.active()) {
                    journal(&format!("live captions switch not written: {e}"));
                }
                self.captions_failed = false;
                self.captions_apply(ctx);
            }
            // Settings wrote the switch: read it again.
            Event::Open { argument } if argument == CAPTIONS_REREAD => {
                self.captions_failed = false;
                self.captions_apply(ctx);
            }
            Event::CollectTargets => {
                if let Some((id, c)) = &self.captions {
                    coquille_foundation::collect_targets!(ctx, *id, c);
                }
            }
            Event::Open { argument } if choice_request(argument).is_some() => match choice_request(argument).flatten() {
                Some(c) => self.choose(ctx, c),
                None => journal(&format!("unknown model '{argument}'")),
            },
            Event::Open { .. } => self.toggle(ctx),
            Event::Fd { token: TOKEN_PW | TOKEN_MICRO } => self.micro(ctx),
            Event::Fd { token: TOKEN_THREAD } => self.results(ctx),
            Event::ProcessFinished { pid, code } => {
                if let Some((p, what)) = self.typing_pid
                    && p == *pid
                {
                    self.typing_pid = None;
                    if *code != Some(0) {
                        journal(&format!("{what:?} failed (code {code:?})"));
                    }
                    self.type_text(ctx);
                } else if let State::Installation(e, p, choice) = self.state
                    && p == *pid
                {
                    let Some(d) = self.folder.clone() else { return };
                    if *code != Some(0) {
                        let phrase = model::failure(e, &d, *code);
                        return self.error(ctx, &phrase, &format!("installation: step {e:?}, code {code:?}"));
                    }
                    if let Err(err) = model::after(e, &d, choice.model()) {
                        return self.error(ctx, tr!("Dictation could not be installed"), &err);
                    }
                    match e.next() {
                        Some(s) => self.step(ctx, s, choice),
                        None => {
                            journal(&format!("model {} installed", choice.code()));
                            self.state = State::Idle;
                            // Settings label: « installed » in place of the size to download.
                            ctx.announce(announcement(self.choice, Some(&d)));
                            // `begin` and not `listen`: if the choice changed during installation, it is the
                            // model chosen NOW that serves (installed in turn if it is missing).
                            self.begin(ctx);
                        }
                    }
                }
            }
            Event::Internal(m) => match m.downcast_ref::<Message>() {
                Some(Message::Silence) => {
                    match silence_action(&self.state, &self.using) {
                        OnSilence::Stop => {
                            journal("10 s without speech: stop");
                            self.stop(ctx);
                        }
                        OnSilence::HideAll => self.hide(),
                        OnSilence::DropPill => self.drop_badge(),
                        OnSilence::Nothing => {}
                    }
                }
                Some(Message::Free) => {
                    if self.state == State::Idle
                        && let Some(m) = self.engine.take()
                    {
                        let t = Instant::now();
                        drop(m);
                        journal(&format!("model released in {} ms", t.elapsed().as_millis()));
                    }
                }
                None => {}
            },
            _ => {}
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Each branch of the silence timer (listening, idle, dictating): stop only a DICTATION; idle = error display
    /// over (everything leaves); captions listening = only the error pill leaves; installing or stopping = nothing.
    #[test]
    fn silence_decides_each_case() {
        assert_eq!(on_silence(true, false, true), OnSilence::Stop);
        assert_eq!(silence_action(&State::Listening, &Use::Dictation), OnSilence::Stop, "dictation listening: stop");
        assert_eq!(silence_action(&State::Idle, &Use::Dictation), OnSilence::HideAll, "idle: hide all");
        assert_eq!(silence_action(&State::Listening, &Use::Captions), OnSilence::DropPill, "captions listening: badge only");
        assert_eq!(on_silence(false, true, false), OnSilence::HideAll);
        assert_eq!(on_silence(false, true, true), OnSilence::HideAll);
        assert_eq!(on_silence(true, false, false), OnSilence::DropPill);
        assert_eq!(on_silence(false, false, true), OnSilence::Nothing);
        assert_eq!(on_silence(false, false, false), OnSilence::Nothing);
    }

    /// Esc REMOVED before any wtype typing (otherwise its 1st key, evdev code 1, triggers `dictee arret`: measured on
    /// 29/11), set again after if listening goes on, removed at the stop; never two typing processes at once.
    #[test]
    fn escape_unbound_while_typing_and_never_two_evals_in_flight() {
        use Typing::*;
        // (occupe, file_vide, pose, ecoute)
        assert_eq!(typing_next(false, false, true, true), Remove, "text to type, Esc set: remove it FIRST");
        assert_eq!(typing_next(false, false, false, true), TypeText);
        assert_eq!(typing_next(false, true, false, true), Set, "typing finished, listening in progress: set Esc again");
        assert_eq!(typing_next(false, true, true, true), Nothing);
        assert_eq!(typing_next(false, true, true, false), Remove, "stop: Esc removed");
        assert_eq!(typing_next(false, false, false, false), TypeText, "the text recognised before the stop is typed");
        assert_eq!(typing_next(false, true, false, false), Nothing);
        for f in [false, true] {
            for p in [false, true] {
                for e in [false, true] {
                    assert_eq!(typing_next(true, f, p, e), Nothing, "a process runs: we wait for its end");
                }
            }
        }
    }

    #[test]
    fn opaque_spec_valid_bottom_center() {
        let s = spec();
        assert_eq!(s.validate(), Ok(()));
        assert_eq!(s.corners, crate::bridge::spec::Corners::Opaques);
        assert_eq!(s.keyboard, crate::bridge::spec::Keyboard::None, "the pill NEVER takes the keyboard: wtype types into the active window");
        assert_eq!((s.width, s.height), (WIDTH, HEIGHT));
    }

    /// The badge speaks the session's language: English sources (no `install` in a crate test ⇒ English), French
    /// from fr.po, never a French literal handed to `show`.
    #[test]
    fn badge_state_translated() {
        assert_eq!(badge_state(true), "Speak…");
        assert_eq!(badge_state(false), "Loading…");
        let fr = crate::i18n::parse(include_str!("../../translations/fr.po")).unwrap();
        assert_eq!(fr.get(badge_state(true)), Some("Parlez…"));
        assert_eq!(fr.get(badge_state(false)), Some("Chargement…"));
    }

    #[test]
    fn pill_width_bounded() {
        assert_eq!(width_badge(0.0), WIDTH, "never narrower than listening");
        assert_eq!(width_badge(300.2), 301);
        assert_eq!(width_badge(5000.0), WIDTH_MAX, "a giant message is shortened");
        assert_eq!(width_badge(f32::NAN), WIDTH);
    }

    #[test]
    fn nekora_displayed_level() {
        assert_eq!(level_affiche(&[]), 0.0);
        assert_eq!(level_affiche(&[0.0; 100]), 0.0);
        assert_eq!(level_affiche(&[1.0; 100]), 1.0);
        let a = 10f32.powf(-30.0 / 20.0); // -30 dBFS ⇒ milieu
        assert!((level_affiche(&[a; 100]) - 0.5).abs() < 1e-3);
    }

    #[test]
    fn choice_by_open_and_full_announcement() {
        assert_eq!(choice_request("modele:parakeet"), Some(Some(Choice::Parakeet)));
        assert_eq!(choice_request("modele:canary-de"), Some(Some(Choice::Canary("de"))));
        assert_eq!(choice_request("modele:inconnu"), Some(None), "prefix recognised, code refused (said in the journal)");
        assert_eq!(choice_request(""), None, "Super+H bascule toujours");
        assert_eq!(choice_request(STOP), None);
        let Announcement::ChoiceDictation { list, chosen } = announcement(Choice::Parakeet, None) else { panic!("mauvaise annonce") };
        assert_eq!(chosen, "parakeet");
        assert_eq!(list.len(), Choice::ALL.len(), "the Settings list comes from dictation, whole");
        assert!(list.iter().all(|(c, _)| choice_request(&format!("{CHOOSE_MODEL_DICTATION}{c}")).flatten().is_some()), "each offered line is choosable");
    }

    /// Live captions: the bar keeps the NEWEST words within its bound, whole words first.
    #[test]
    fn caption_text_keeps_the_newest_whole_words() {
        assert_eq!(caption_text("", "Pensez à l'itinéraire", 140), "Pensez à l'itinéraire");
        assert_eq!(caption_text("un deux", "trois", 140), "un deux trois");
        assert_eq!(caption_text("un deux", "trois", 11), "deux trois", "the oldest word leaves first");
        assert_eq!(caption_text("un", "  trois  quatre ", 140), "un trois quatre", "spaces normalised");
        assert_eq!(caption_text("", "anticonstitutionnellement", 6), "lement", "one longer word keeps its end");
        assert_eq!(caption_text("", "", 10), "");
        assert_eq!(caption_text("é à", "ô", 5), "é à ô", "counted in characters, not bytes");
        let long = "mot ".repeat(200);
        assert!(caption_text(&long, "fin", CAPTION_MAX).chars().count() <= CAPTION_MAX);
        assert!(caption_text(&long, "fin", CAPTION_MAX).ends_with("fin"));
    }

    /// Switch gestures: a dictation is never cut by the captions switch; captions come back after a session unless
    /// they failed (no restart loop); Super+H pressed meanwhile always wins.
    #[test]
    fn captions_switch_and_sessions() {
        assert_eq!(captions_step(true, true, false), CaptionsStep::Start);
        assert_eq!(captions_step(true, false, false), CaptionsStep::Nothing, "dictation running: captions after it");
        assert_eq!(captions_step(true, false, true), CaptionsStep::Nothing, "already captioning");
        assert_eq!(captions_step(false, false, true), CaptionsStep::Stop);
        assert_eq!(captions_step(false, false, false), CaptionsStep::Nothing, "a dictation is never stopped by the switch");
        assert_eq!(captions_step(false, true, false), CaptionsStep::Nothing);
        assert_eq!(after_session(true, true), Some(Use::Dictation));
        assert_eq!(after_session(false, true), Some(Use::Captions));
        assert_eq!(after_session(false, false), None);
        assert_ne!(phrase_unreachable(Use::Captions, false), phrase_unreachable(Use::Dictation, false), "captions name the sound output");
        assert_ne!(captions_waiting(true), captions_waiting(false));
    }

    #[test]
    fn captions_spec_opaque_valid_without_keyboard() {
        let s = captions_spec();
        assert_eq!(s.validate(), Ok(()));
        assert_eq!(s.corners, crate::bridge::spec::Corners::Opaques);
        assert_eq!(s.keyboard, crate::bridge::spec::Keyboard::None, "the user keeps typing in their window");
        assert_eq!((s.width, s.height), (CAPTION_WIDTH, CAPTION_HEIGHT));
        assert_eq!(s.name, CAPTIONS_NAME);
    }

    /// hyprland.lua writes the shortcut's argument as is: the constant and the file move together; no other argument of
    /// the piece is taken for it.
    #[test]
    fn captions_arguments_known_to_hyprland_and_distinct() {
        let lua = std::fs::read_to_string(crate::preview_memory::repo().join("hyprland.lua")).expect("hyprland.lua");
        assert!(lua.contains(&format!("coquille(\"dictee\", \"{CAPTIONS_TOGGLE}\")")), "Super+Ctrl+L no longer sends {CAPTIONS_TOGGLE}");
        for a in [CAPTIONS_TOGGLE, CAPTIONS_REREAD] {
            assert_ne!(a, STOP);
            assert_eq!(choice_request(a), None);
        }
        assert_ne!(CAPTIONS_TOGGLE, CAPTIONS_REREAD);
    }

    #[test]
    fn escape_binds_and_unbinds_the_same_key() {
        assert!(lua_escape().text().starts_with("hl.bind(\"Escape\"") && lua_escape().text().contains(&format!("Ouvrir ss dictee {STOP}")));
        assert_eq!(lua_without_escape().text(), "hl.unbind(\"Escape\")", "same case as the bind (hl.unbind is case-sensitive)");
    }

    /// EXACT leak judge of every window this piece creates (16/12/2026, src/preview_memory.rs): opened and closed
    /// again and again, each one gives back every block, to the block. Guard `every_window_judged_without_leak`.
    #[test]
    fn every_window_of_the_piece_leaks_nothing() {
        crate::preview_memory::window_without_leak("Badge", crate::Badge::new, |_| ());
        crate::preview_memory::window_without_leak("Captions", crate::Captions::new, |_| ());
    }

    /// 🛑 Every window of the piece rendered SQUARE (18/12/2026, operator: « every screen square, nothing cut »): real
    /// and pseudo-language texts (+40 %), 1x and 2x, judged by the ONE layout judge. Guard `every_window_judged_square`.
    #[test]
    fn every_window_of_the_piece_is_square() {
        crate::preview_memory::window_judged_square("Badge", crate::Badge::new, |b| {
            b.set_micro("\u{F036C}".into()); // the microphone GLYPH (Material Design), never a name
            b.set_level(0.6);
            b.set_listening(true);
            b.set_state("Listening… speak now".into());
        }, [0, 0]);
        crate::preview_memory::window_judged_square("Captions", crate::Captions::new, |c| {
            c.set_text("This is what you just said, written live while you speak, in the language of the session.".into());
            c.set_listening(true);
        }, [0, 0]);
    }
}
