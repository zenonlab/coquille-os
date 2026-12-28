//! PIECE « capture » (Super+Shift+S, Print, Super+Alt+Print): the equivalent of Win+Shift+S, with nothing in memory at rest.
//!
//! Arguments de `Ouvrir ss capture <arg>` :
//! - `zone` (or empty): FROZEN screen (grim started on demand, PPM read through a non-blocking pipe, it quits), tool
//!   bar at the top (Zone / Window / Whole screen / Cancel), drawn zone, outside darkened by COMPUTATION. Release or
//!   Enter = capture. Called again during a capture = cancel. `fenetre`: same frozen screen, Window mode.
//! - `ecran` (Print): whole active screen, direct (`grim -o`). `fenetre-active` (Super+Alt+Print): active window,
//!   direct (`grim -g`, geometry from `j/activewindow`).
//! Result: PNG in the Pictures folder + `trc!("folder", "Screenshots")` (`~/Images/Captures` in French; dated name, BOUNDED folder: `files::CAPTURES`, eviction of the oldest),
//! COPIED (`wl-copy --type image/png`, file on standard input), notification with thumbnail; click on the
//! notification (action « default ») = edit in satty (official extra repository); button « Copy the text »
//! (29/11/2026, like the Windows Snipping Tool and macOS live text) = tesseract (official extra repository,
//! the session's language then English, `languages_text`) started ON DEMAND, its output read by the loop (`TOKEN_TEXT`), the text copied and SAID
//! (notification: start of the text and number of words; nothing readable = said too). One text at a time.
//! `texte` (Super+Shift+T, PowerToys' « Text Extractor » under Windows): same frozen screen as `zone`, but the
//! capture goes DIRECTLY to tesseract: only the text is copied (`text_after`, consumed by `finish`).
//!
//! 🛑 MEMORY: nothing at rest. The surface of a screen is created at the FIRST capture on that screen (one per screen,
//! bounded by the number of screens); on closing: `ctx.hide` (wl_shm buffer returned), Slint images emptied, frozen
//! image RELEASED right after the capture. Measure: ignored test `preview_and_memory` (PSS before/during/after).
//! 🛑 Why grim and not the screencopy protocol in the shell: screencopy would require a 2nd Wayland path in
//! the bridge (core) and would keep the binding to the protocol alive; grim lives ~0.1 s then quits (its memory is returned
//! by the kernel), and its pixels arrive as PPM, readable without a library. Cost of grim NOT MEASURED on the real
//! machine (no compositor outside the VM): declared.
//! 🛑 No polling, no thread: end of grim by pidfd (`ProcessFinished`), pixels by `Event::Fd`.
//! Started programs (to declare in programs.rs / paquets.txt): grim, wl-copy (wl-clipboard), satty, tesseract.

// Core seen under `crate::` (one crate per piece since 29/11/2026: the paths stay those of before).
// Global import: a `use crate::files;` of the piece masks it without conflict.
#[allow(unused_imports)]
use coquille_foundation::{failure, n_, tr, trc, trf, trn};
use coquille_foundation::*;

// Interface = crate `coquille-capture-ui` (src/capture/ui.rs): never `slint!` here (tests/statique/11-crates-ui.sh).
pub use coquille_capture_ui::{Capture, Targets};
// Traits that `slint!` brought into scope by itself (show, window, get::<Global>, map...): MUST stay here.
#[allow(unused_imports)]
use slint::{ComponentHandle as _, Global as _, ModelExt as _};

pub mod state;
pub mod image;

use crate::capped::Capped;
use std::path::{Path, PathBuf};

use slint::{Rgb8Pixel, SharedPixelBuffer};

use crate::bus::monitors::{self, Monitor};
use crate::bus::notifier;
use crate::bus::{Event, WhichBus};
use crate::files;
use crate::piece::prelude::*;
use crate::bridge::spec::{Anchor, Keyboard, SurfaceLayer, Output, SpecSurface, Zone};
use state::{Action, State, Mode};
use image::Rect;

const TOKEN_GRIM: u64 = 1;
/// Output of tesseract (text of a capture).
const TOKEN_TEXT: u64 = 2;
/// Text read at most (a screenshot full of text makes a few KiB).
const CAP_TEXT: usize = 1024 * 1024;
/// Language code (ISO 639-1, as `translations/<code>.po` and the locale name it) ⇒ tesseract's data name (ISO 639-2/T,
/// the name of the Arch package `tesseract-data-<name>`). 🛑 A NEW catalog DOIT have its line here AND its
/// `tesseract-data-<name>` in paquets.txt (test `each_shipped_language_reads_its_captures`). A line here WITHOUT a
/// shipped catalog costs nothing: `i18n::current_code` only ever returns a shipped catalog, so its data is never asked.
/// ⚠️ NE JAMAIS map a language whose script needs a region choice (Chinese: chi_sim or chi_tra by zh_CN/zh_TW, Serbian
/// Cyrillic or Latin): the code alone cannot tell, a wrong guess reads nothing; it falls to English until a catalog
/// ships and the region is handled.
const TESSERACT: [(&str, &str); 25] = [
    ("ar", "ara"),
    ("ca", "cat"),
    ("cs", "ces"),
    ("da", "dan"),
    ("de", "deu"),
    ("el", "ell"),
    ("en", "eng"),
    ("es", "spa"),
    ("fi", "fin"),
    ("fr", "fra"),
    ("he", "heb"),
    ("hu", "hun"),
    ("it", "ita"),
    ("ja", "jpn"),
    ("ko", "kor"),
    ("nb", "nor"),
    ("nl", "nld"),
    ("no", "nor"),
    ("pl", "pol"),
    ("pt", "por"),
    ("ro", "ron"),
    ("ru", "rus"),
    ("sv", "swe"),
    ("tr", "tur"),
    ("uk", "ukr"),
];

/// Tesseract's data name of a language code (`fr`, `fr_CA.UTF-8`, `de-AT`, `sr@latin`): the part before the region,
/// encoding and modifier, looked up in `TESSERACT`. PURE (tested). Unknown or empty ⇒ `None`.
fn tesseract_name(code: &str) -> Option<&'static str> {
    let language = code.split(['_', '-', '.', '@']).next().unwrap_or("");
    TESSERACT.iter().find(|(c, _)| *c == language).map(|(_, t)| *t)
}

/// Languages given to tesseract: the session's language first, then English (always installed, its words appear in
/// every screen); never a language written for everyone (05/12/2026: « fra+eng » for an English session). English or
/// unknown session ⇒ `eng` alone (never `eng+eng`, never a data file that is not installed).
fn languages_text(code: &str) -> String {
    match tesseract_name(code) {
        Some(t) if t != "eng" => format!("{t}+eng"),
        _ => "eng".to_string(),
    }
}

/// Output of tesseract ⇒ text to copy: page break removed, trailing spaces removed, runs of empty lines
/// brought down to one. PURE (tested). Empty ⇒ nothing readable.
pub fn clean_text(raw: &str) -> String {
    let own = raw.replace('\u{c}', "");
    let mut r: Vec<&str> = Vec::new();
    for l in own.lines().map(str::trim_end) {
        if l.is_empty() && r.last().is_none_or(|p| p.is_empty()) {
            continue;
        }
        r.push(l);
    }
    while r.last().is_some_and(|l| l.is_empty()) {
        r.pop();
    }
    r.join("\n")
}

/// What the notification of a copied text says: its start (80 characters) and the number of words.
pub fn summary_text(t: &str) -> String {
    let one: String = t.split_whitespace().collect::<Vec<_>>().join(" ");
    let start: String = if one.chars().count() > 80 { one.chars().take(79).chain(['…']).collect() } else { one };
    let n = t.split_whitespace().count();
    trf!("“{}”\n{}", start, trn!("{} word in the clipboard.", "{} words in the clipboard.", n))
}
/// Notifications still waiting for a click (the oldest leave): BOUNDED.
const NOTIFS_FOLLOWED: usize = 16;
/// Folder of the screenshots: the user's Pictures folder (xdg-user-dirs) + a sub-folder named in the session's language.
fn captures_folder() -> Result<PathBuf, String> {
    files::folder(crate::xdg::user_dir(crate::xdg::UserDir::Pictures), trc!("folder", "Screenshots"))
}

/// Bounded-folder policy with the prefix of the session's language (`Capture-…png` in French).
fn captures_cap() -> files::Cap {
    files::Cap { prefix: trc!("folder", "Screenshot"), ..files::CAPTURES }
}

/// Full-screen surface of ONE screen: Overlay layer, opaque, exclusive keyboard, over the bar.
pub fn spec(screen: &str) -> SpecSurface {
    let mut s = SpecSurface::new("coquille-capture", SurfaceLayer::Superposition, Anchor::ALL, 0, 0);
    s.zone = Zone::IgnoreTheOthers;
    s.keyboard = Keyboard::Exclusive;
    s.output = Output::Named(screen.to_string());
    s
}

enum Msg {
    Mode(i32),
    Cancel,
    Input,
    Press(i32, i32),
    Moved(i32, i32),
    Released(i32, i32),
}

/// grim writing the frozen screen.
struct Reading {
    /// Output of grim (door `output.rs`, all or nothing: a cut image would be wrong).
    output: crate::output::Output,
    cap: usize,
    monitor: Monitor,
    mode: Mode,
    windows: Vec<Rect>,
}

/// Frozen screen shown.
struct Session {
    surface: usize,
    state: State,
    /// Frozen pixels (RGB): serve the clear image AND the cropping (a single copy, reference-counted).
    light: SharedPixelBuffer<Rgb8Pixel>,
}

#[derive(Default)]
pub struct PieceCapture {
    /// (screen, surface, component): created at the first capture on that screen.
    surfaces: Vec<(String, IdSurface, Win<Capture>)>,
    reading: Option<Reading>,
    session: Option<Session>,
    /// Direct grim (screen, active window) in progress: pid ⇒ file.
    directs: Vec<(u32, PathBuf)>,
    /// `Notify` call number ⇒ file; then notification identifier ⇒ file. BOUNDED.
    calls: Capped<(u32, PathBuf), NOTIFS_FOLLOWED>,
    notifs: Capped<(u32, PathBuf), NOTIFS_FOLLOWED>,
    rule_action: bool,
    /// tesseract in progress: its output (bounded to `CAP_TEXT`).
    text: Option<crate::output::Output>,
    /// Capture asked by `texte` (Super+Shift+T): the next finished capture goes to tesseract, not to the clipboard.
    text_after: bool,
}

/// End (pidfd) of the frozen screen's grim: `true` = failure, stop reading and say so; `false` = success, wait for the
/// end of its output (`lisible`), which may arrive AFTER. 🛑 PURE and tested: the order of the two events is not
/// guaranteed, a route cannot judge it (automatic sabotage BLIND on 01/12).
fn grim_frozen_failed(code: Option<i32>) -> bool {
    code != Some(0)
}

/// Slint image of an RGB image (single copy, reference-counted).
fn buffer_rgb(bytes: &[u8], l: u32, h: u32) -> SharedPixelBuffer<Rgb8Pixel> {
    let mut t = SharedPixelBuffer::<Rgb8Pixel>::new(l, h);
    t.make_mut_bytes().copy_from_slice(bytes);
    t
}

impl PieceCapture {
    fn ui(&self, i: usize) -> &Capture {
        &self.surfaces[i].2
    }

    /// Error SAID in the session's language (notification); the technical detail goes to the journal.
    /// Failure SAID: the translated sentence in a notification, the detail in the journal (socle porte `failure`).
    fn say(&mut self, ctx: &mut Context, english: &'static str, detail: &str) {
        let phrase = failure("capture", english, &detail);
        if let Ok(c) = ctx.dbus(WhichBus::Session) {
            let _ = notifier::notifier(c, tr!("Screenshot failed"), phrase, None, &[]);
        }
    }

    fn monitor(&mut self, ctx: &mut Context) -> Option<Monitor> {
        match ctx.screens_hypr(crate::piece::Which::Lit) {
            Ok(v) => match monitors::monitor_active(&v) {
                Some(m) => Some(m.clone()),
                None => {
                    self.say(ctx, n_!("no display found"), "displays: empty reply");
                    None
                }
            },
            Err(crate::bus::hypr::ErrorHypr::Unreadable(e)) => {
                self.say(ctx, n_!("Hyprland answered wrongly"), &e);
                None
            }
            Err(crate::bus::hypr::ErrorHypr::Unreachable) => {
                self.say(ctx, n_!("Hyprland is not responding"), "displays");
                None
            }
        }
    }

    fn busy(&self) -> bool {
        self.reading.is_some() || self.session.is_some()
    }

    /// Frozen screen: starts grim (PPM on its standard output). Its end arrives through TWO events WITHOUT guaranteed order:
    /// end of its output (`lisible`) and pidfd (`ProcessFinished`); the decision of the latter = `grim_frozen_failed`.
    fn freeze(&mut self, mode: Mode, ctx: &mut Context) {
        let Some(m) = self.monitor(ctx) else { return };
        let windows = ctx.windows_hypr().map(|c| image::windows_visible(&c, &m)).unwrap_or_default();
        let cap = image::cap_ppm(m.width, m.height);
        match crate::output::Output::launch_with(ctx, &["grim", "-t", "ppm", "-o", &m.name, "-"], TOKEN_GRIM, cap, crate::output::Cap::Refuse) {
            Ok(mut output) => {
                output.reserve(cap);
                self.reading = Some(Reading { output, cap, monitor: m, mode, windows });
            }
            Err(e) => self.say(ctx, n_!("grim could not be started"), &e),
        }
    }

    fn stop_reading(&mut self, ctx: &mut Context) {
        if let Some(l) = self.reading.take() {
            let pid = l.output.pid;
            l.output.close(ctx);
            // SAFETY: pid of a child started by us, still watched by its pidfd.
            unsafe { libc::kill(pid as i32, libc::SIGTERM) };
        }
    }

    /// Reads ALL that grim wrote (level-triggered watching: until WouldBlock), bounded by `plafond`.
    fn readable(&mut self, ctx: &mut Context) {
        let Some(l) = self.reading.as_mut() else { return };
        if !l.output.read() {
            return;
        }
        if l.output.overflows() {
            let p = l.cap;
            self.stop_reading(ctx);
            return self.say(ctx, n_!("the screen image is larger than expected"), &format!("plafond {p} octets"));
        }
        if let Some(e) = l.output.error().map(str::to_string) {
            self.stop_reading(ctx);
            return self.say(ctx, n_!("screen reading interrupted"), &e);
        }
        let Some(l) = self.reading.take() else { return };
        let bytes = l.output.close_bytes(ctx);
        match image::read_ppm(&bytes) {
            Ok(rgb) => {
                drop(bytes);
                self.show(l.monitor, l.mode, l.windows, rgb, ctx);
            }
            Err(e) => self.say(ctx, n_!("grim returned no image"), &e),
        }
    }

    fn surface(&mut self, screen: &str, ctx: &mut Context) -> Result<usize, String> {
        if let Some(i) = self.surfaces.iter().position(|(e, _, _)| e == screen) {
            return Ok(i);
        }
        let ui = ctx.create_surface(spec(screen), Capture::new)?;
        let id = ui.id();
        // Toolbar BY NAME (AT-SPI, `coquille ordi`, guard 130): collected on request while the frozen screen is shown.
        ui.global::<Targets>().on_note(coquille_foundation::targets::callback("coquille-capture", id));
        let env = std::rc::Rc::new(ctx.sender());
        let e = env.clone();
        ui.on_mode_chosen(move |i| e.send(Msg::Mode(i)));
        ui.on_digit_of(|t, shift| coquille_foundation::bridge::keyboard::digit_key(&t, shift));
        let e = env.clone();
        ui.on_cancel(move || e.send(Msg::Cancel));
        let e = env.clone();
        ui.on_input(move || e.send(Msg::Input));
        let e = env.clone();
        ui.on_press(move |x, y| e.send(Msg::Press(x, y)));
        let e = env.clone();
        ui.on_moved(move |x, y| e.send(Msg::Moved(x, y)));
        let e = env;
        ui.on_released(move |x, y| e.send(Msg::Released(x, y)));
        self.surfaces.push((screen.to_string(), id, ui));
        Ok(self.surfaces.len() - 1)
    }

    fn show(&mut self, m: Monitor, mode: Mode, windows: Vec<Rect>, rgb: image::Rgb, ctx: &mut Context) {
        let i = match self.surface(&m.name, ctx) {
            Ok(i) => i,
            Err(e) => return self.say(ctx, n_!("capture surface refused"), &e),
        };
        let (l, h) = (rgb.width, rgb.height);
        let mut dark = SharedPixelBuffer::<Rgb8Pixel>::new(l, h);
        image::dim_inside(&rgb.bytes, dark.make_mut_bytes());
        let light = buffer_rgb(&rgb.bytes, l, h);
        drop(rgb);
        let ui = self.ui(i);
        ui.set_dark(slint::Image::from_rgb8(dark));
        ui.set_light(slint::Image::from_rgb8(light.clone()));
        ui.set_mode(mode.index());
        ui.set_a_salt(false);
        let id = self.surfaces[i].1;
        if let Err(e) = ctx.show(id) {
            self.empty(i);
            return self.say(ctx, n_!("the frozen screen could not be shown"), &e);
        }
        self.ui(i).invoke_take_focus();
        self.session = Some(Session { surface: i, state: State::new(mode, (l as i32, h as i32), windows), light });
    }

    /// Slint images emptied: the memory of the frozen screen is returned.
    fn empty(&self, i: usize) {
        let ui = self.ui(i);
        ui.set_dark(slint::Image::default());
        ui.set_light(slint::Image::default());
        ui.set_a_salt(false);
    }

    fn close(&mut self, ctx: &mut Context) -> Option<Session> {
        let s = self.session.take()?;
        // 🛑 Empty BEFORE `hide`: the bridge then makes the component drop the images (`bridge::release`).
        self.empty(s.surface);
        ctx.hide(self.surfaces[s.surface].1);
        Some(s)
    }

    fn display(&self) {
        let Some(s) = &self.session else { return };
        let ui = self.ui(s.surface);
        match s.state.salt {
            Some(r) => {
                ui.set_sx(r.x);
                ui.set_sy(r.y);
                ui.set_sl(r.l);
                ui.set_sh(r.h);
                ui.set_a_salt(true);
            }
            None => ui.set_a_salt(false),
        }
        ui.set_mode(s.state.mode.index());
    }

    fn act(&mut self, a: Action, ctx: &mut Context) {
        match a {
            Action::Nothing => {}
            Action::Redraw => self.display(),
            Action::Cancel => {
                self.close(ctx);
            }
            Action::Capture(r) => {
                let Some(s) = self.close(ctx) else { return };
                let (l, h) = (s.light.width(), s.light.height());
                let off = image::crop(s.light.as_bytes(), l, h, r);
                // Frozen image RELEASED before encoding: only the zone remains.
                drop(s);
                let written = image::encoder_png(&off).and_then(|p| self.write(&p));
                drop(off);
                match written {
                    Ok(path) => self.finish(&path, ctx),
                    Err(e) => self.say(ctx, n_!("the screenshot could not be saved"), &e),
                }
            }
        }
    }

    /// Writes a PNG into the bounded folder (eviction first, measured in the journal).
    fn write(&self, png: &[u8]) -> Result<PathBuf, String> {
        let (d, cap) = (captures_folder()?, captures_cap());
        let gone = files::evict(&d, &cap, png.len() as u64);
        if !gone.is_empty() {
            eprintln!("coquille: capture: folder ceiling reached, {} old capture(s) removed", gone.len());
        }
        let c = files::path_new(&d, &cap, &chrono::Local::now());
        files::write_atomic(&c, png)?;
        Ok(c)
    }

    /// Path of a DIRECT capture (grim writes itself): eviction first (unknown size: counted 0, the folder
    /// may exceed its byte cap by ONE capture at most, declared).
    fn path_direct(&self) -> Result<PathBuf, String> {
        let (d, cap) = (captures_folder()?, captures_cap());
        if self.directs.is_empty() {
            // No grim in progress: a leftover temporary file comes from a shell killed during the write.
            files::remove_temporary(&d, &cap);
        }
        files::evict(&d, &cap, 0);
        Ok(files::path_new(&d, &cap, &chrono::Local::now()))
    }

    fn direct(&mut self, argv_before: &[&str], ctx: &mut Context) {
        let path = match self.path_direct() {
            Ok(c) => c,
            Err(e) => return self.say(ctx, n_!("the screenshots folder is not accessible"), &e),
        };
        // 🛑 grim writes the TEMPORARY file (format imposed by `-t png`: the `.part` extension does not say it), renamed at its end
        // (`ProcessFinished`, code 0): never a dated file half written.
        let text = files::temporary(&path).display().to_string();
        let mut argv = argv_before.to_vec();
        argv.extend_from_slice(&["-t", "png"]);
        argv.push(&text);
        match ctx.launch(&argv) {
            Ok(pid) => self.directs.push((pid, path)),
            Err(e) => self.say(ctx, n_!("grim could not be started"), &e),
        }
    }

    /// Saved capture: copied, then notified (thumbnail, click = edit).
    fn finish(&mut self, path: &Path, ctx: &mut Context) {
        if std::mem::take(&mut self.text_after) {
            return self.read_text(path, ctx);
        }
        if let Err(e) = ctx.launch_input(&["wl-copy", "--type", "image/png"], path) {
            eprintln!("coquille: capture: copy: {e}");
        }
        let name = path.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default();
        let body = trf!("{}\nIn Pictures › Screenshots. Click to edit it.", name);
        let Ok(c) = ctx.dbus(WhichBus::Session) else { return };
        if !self.rule_action {
            self.rule_action = c.add_rule(notifier::RULE_ACTION).is_ok();
        }
        match notifier::notifier(c, tr!("Screenshot copied"), &body, Some(path), &[("default", tr!("Touch up")), ("texte", tr!("Copy text"))]) {
            Ok(n) => {
                self.calls.push_back((n, path.to_path_buf()));
            }
            Err(e) => eprintln!("coquille: capture: notification: {e}"),
        }
    }

    fn message_dbus(&mut self, m: &crate::bus::Message, ctx: &mut Context) {
        if let Some((num, id)) = notifier::reply_notify(m) {
            if let Some(i) = self.calls.iter().position(|(n, _)| *n == num) {
                let (_, path) = self.calls.remove(i).unwrap_or_default();
                self.notifs.push_back((id, path));
            }
        } else if let Some((id, key)) = notifier::action_invoked(m) {
            let Some(i) = self.notifs.iter().position(|(n, _)| *n == id) else { return };
            let (_, path) = self.notifs.remove(i).unwrap_or_default();
            if key == "default" || key == "retoucher" {
                let p = path.display().to_string();
                if let Err(e) = ctx.launch_app(&["satty", "--filename", &p, "--output-filename", &p], "com.gabm.satty") {
                    self.say(ctx, n_!("satty could not open"), &e);
                }
            } else if key == "texte" {
                self.read_text(&path, ctx);
            }
        }
    }

    /// « Copy the text »: tesseract started on demand, output read by the loop (never a wait).
    fn read_text(&mut self, path: &Path, ctx: &mut Context) {
        if self.text.is_some() {
            return;
        }
        let p = path.display().to_string();
        let languages = languages_text(crate::i18n::current_code());
        match crate::output::Output::launch_with(ctx, &["tesseract", &p, "-", "-l", &languages],TOKEN_TEXT, CAP_TEXT, crate::output::Cap::KeepStart) {
            Ok(s) => self.text = Some(s),
            Err(e) => self.say(ctx, n_!("text reading could not start"), &e),
        }
    }

    /// Readable output of tesseract: consume everything; at the end, text copied and SAID.
    fn text_readable(&mut self, ctx: &mut Context) {
        if !self.text.as_mut().is_some_and(|s| s.read()) {
            return;
        }
        let Some(s) = self.text.take() else { return };
        if let Some(e) = s.error() {
            eprintln!("coquille: capture: text: {e}");
        }
        let t = clean_text(&s.close(ctx));
        let (title, body) = if t.is_empty() {
            (tr!("No text found"), tr!("The screenshot holds no readable text.").to_string())
        } else {
            if let Err(e) = ctx.launch(&["wl-copy", "--", &t]) {
                eprintln!("coquille: capture: copying the text: {e}");
            }
            (tr!("Text copied"), summary_text(&t))
        };
        eprintln!("coquille: capture: text read ({} words)", t.split_whitespace().count());
        if let Ok(c) = ctx.dbus(WhichBus::Session) {
            let _ = notifier::notifier(c, title, &body, None, &[]);
        }
    }
}

impl Piece for PieceCapture {
    fn name(&self) -> NamePiece {
        NamePiece::Capture
    }

    // `start` = the contract's default: Nothing at start: no surface, no component (zero memory as long as nothing is captured).

    fn event(&mut self, ev: &Event, ctx: &mut Context) {
        match ev {
            Event::Open { argument } => {
                // 🛑 The flag follows EACH request: a cancelled Super+Shift+T (Esc) must never send the next
                // capture (Print...) to tesseract.
                self.text_after = argument == "texte" && !self.busy();
                self.open(argument, ctx)
            }
            Event::Fd { token: TOKEN_GRIM } => self.readable(ctx),
            Event::CollectTargets => {
                for (_, id, ui) in &self.surfaces {
                    coquille_foundation::collect_targets!(ctx, *id, ui);
                }
            }
            Event::Fd { token: TOKEN_TEXT } => self.text_readable(ctx),
            _ => self.other_event(ev, ctx),
        }
    }
}

impl PieceCapture {
    fn open(&mut self, argument: &str, ctx: &mut Context) {
        match argument {
                "" | "zone" | "fenetre" | "texte" if self.busy() => {
                    self.stop_reading(ctx);
                    self.close(ctx);
                }
                "" | "zone" | "texte" => self.freeze(Mode::Zone, ctx),
                "fenetre" => self.freeze(Mode::Window, ctx),
                "ecran" => {
                    if let Some(m) = self.monitor(ctx) {
                        let name = m.name.clone();
                        self.direct(&["grim", "-o", &name], ctx);
                    }
                }
                "fenetre-active" => match ctx.window_active_hypr().as_ref().and_then(image::geometry_active) {
                    Some(g) => self.direct(&["grim", "-g", &g], ctx),
                    None => self.say(ctx, n_!("no active window to capture"), "active window: empty reply"),
                },
                other => eprintln!("coquille: capture: unknown argument « {other} » (zone, fenetre, ecran, fenetre-active, texte)"),
        }
    }

    fn other_event(&mut self, ev: &Event, ctx: &mut Context) {
        match ev {
            Event::ProcessFinished { pid, code } => {
                if let Some(i) = self.directs.iter().position(|(p, _)| p == pid) {
                    let (_, path) = self.directs.remove(i);
                    let t = files::temporary(&path);
                    if *code == Some(0) && std::fs::rename(&t, &path).is_ok() {
                        self.finish(&path, ctx);
                    } else {
                        let _ = std::fs::remove_file(&t);
                        self.say(ctx, n_!("grim could not capture the screen"), &format!("code {code:?}"));
                    }
                } else if self.reading.as_ref().is_some_and(|l| l.output.pid == *pid) && grim_frozen_failed(*code) {
                    self.stop_reading(ctx);
                    self.say(ctx, n_!("grim could not freeze the screen"), &format!("code {code:?}"));
                }
            }
            Event::MessageDBus { bus: WhichBus::Session, message } => self.message_dbus(message, ctx),
            Event::Internal(b) => {
                let Some(m) = b.downcast_ref::<Msg>() else { return };
                let Some(s) = self.session.as_mut() else { return };
                let a = match m {
                    Msg::Mode(i) => s.state.choose(Mode::ALL[(*i).clamp(0, 2) as usize]),
                    Msg::Cancel => Action::Cancel,
                    Msg::Input => s.state.input(),
                    Msg::Press(x, y) => s.state.press(*x, *y),
                    Msg::Moved(x, y) => s.state.moved(*x, *y),
                    Msg::Released(x, y) => s.state.released(*x, *y),
                };
                self.act(a, ctx);
            }
            _ => {}
        }
    }
}

#[cfg(test)]
pub(crate) mod preview;

#[cfg(test)]
mod tests {
    use super::*;
    use crate::bridge::spec::Corners;

    #[test]
    fn grim_end_frozen_success_waits_output_failure_stops() {
        assert!(!grim_frozen_failed(Some(0)), "grim succeeded: wait for the end of its output, never stop it");
        assert!(grim_frozen_failed(Some(1)), "grim failed: stop reading and say so");
        assert!(grim_frozen_failed(None), "grim killed by a signal: failure");
    }

    #[test]
    fn opaque_fullscreen_surface_per_screen() {
        let s = spec("DP-1");
        assert_eq!(s.corners, Corners::Opaques, "Pareto law: opaque, the shade is COMPUTED");
        assert_eq!(s.keyboard, Keyboard::Exclusive, "Esc and Enter");
        assert_eq!(s.zone, Zone::IgnoreTheOthers, "over the bar");
        assert_eq!(s.output, Output::Named("DP-1".into()));
        assert_eq!(s.validate(), Ok(()));
    }

    /// Preview (images looked at) + PSS before / during / after, WITHOUT a compositor:
    /// `PREVIEW=<captures folder> cargo test capture::tests::preview_and_memory -- --ignored --exact`
    #[test]
    #[ignore]
    fn preview_and_memory() {
        preview::capture();
    }
}

#[cfg(test)]
mod tests_text {
    use super::*;

    #[test]
    fn capture_text_clean_and_summary() {
        assert_eq!(clean_text("Facture n° 12  \n\n\n\nTotal : 45,00 €\n\n\u{c}"), "Facture n° 12\n\nTotal : 45,00 €");
        assert_eq!(clean_text(" \n\u{c}\n"), "", "nothing readable");
        assert_eq!(summary_text("Bonjour"), "“Bonjour”\n1 word in the clipboard.");
        let long = "mot ".repeat(40);
        assert!(summary_text(&long).starts_with("“mot mot") && summary_text(&long).contains("…") && summary_text(&long).contains("40 words"));
    }

    #[test]
    fn each_shipped_language_reads_its_captures() {
        assert_eq!(languages_text(""), "eng", "English session: English only");
        assert_eq!(languages_text("fr"), "fra+eng");
        assert_eq!(languages_text("fr_CA.UTF-8"), "fra+eng");
        assert_eq!(languages_text("klingon"), "eng", "unknown language: English, never a missing data file");
        assert_eq!(languages_text("en_US.UTF-8"), "eng", "English session: never eng+eng");
        assert_eq!(languages_text("de_AT.UTF-8"), "deu+eng");
        assert_eq!(languages_text("es"), "spa+eng");
        let repo = crate::preview_memory::repo();
        let packages = std::fs::read_to_string(repo.join("paquets.txt")).unwrap();
        let installed = |t: &str| packages.lines().any(|l| l.trim() == format!("tesseract-data-{t}"));
        assert!(installed("eng"));
        for e in std::fs::read_dir(repo.join("coquille/translations")).unwrap().flatten() {
            let name = e.file_name().to_string_lossy().into_owned();
            let Some(code) = name.strip_suffix(".po") else { continue };
            assert!(tesseract_name(code).is_some_and(installed), "translations/{name}: no tesseract data (TESSERACT + paquets.txt)");
        }
    }

    #[test]
    fn language_code_gives_tesseract_name() {
        assert_eq!(tesseract_name("fr"), Some("fra"));
        assert_eq!(tesseract_name("en"), Some("eng"));
        assert_eq!(tesseract_name("de"), Some("deu"));
        assert_eq!(tesseract_name("es"), Some("spa"));
        assert_eq!(tesseract_name("pt_BR.UTF-8"), Some("por"), "region and encoding cut");
        assert_eq!(tesseract_name("nl-BE"), Some("nld"), "BCP 47 dash cut");
        assert_eq!(tesseract_name("ca@valencia"), Some("cat"), "modifier cut");
        assert_eq!(tesseract_name("nb_NO"), Some("nor"));
        assert_eq!(tesseract_name(""), None, "English source: no catalog code");
        assert_eq!(tesseract_name("zh_CN"), None, "script needs the region: never guessed");
        assert_eq!(tesseract_name("frx"), None, "whole code compared, never a prefix");
        assert_eq!(tesseract_name("FR"), None, "catalog codes are lower case");
        // The table: strictly sorted by code (so each code once), each name a 3-letter lower-case ISO 639-2/T (the
        // Arch package suffix).
        assert!(TESSERACT.windows(2).all(|w| w[0].0 < w[1].0), "TESSERACT: codes sorted, each once");
        for (c, t) in TESSERACT {
            assert!(t.len() == 3 && t.bytes().all(|x| x.is_ascii_lowercase()), "{c}: {t} is no tesseract name");
        }
    }

    /// EXACT leak judge of every window this piece creates (16/12/2026, src/preview_memory.rs): opened and closed
    /// again and again, each one gives back every block, to the block. Guard `every_window_judged_without_leak`.
    #[test]
    fn every_window_of_the_piece_leaks_nothing() {
        crate::preview_memory::window_without_leak("Capture", crate::Capture::new, |_| ());
    }

    /// 🛑 Every window of the piece rendered SQUARE (18/12/2026, operator: « every screen square, nothing cut »): real
    /// and pseudo-language texts (+40 %), 1x and 2x, judged by the ONE layout judge. Guard `every_window_judged_square`.
    #[test]
    fn every_window_of_the_piece_is_square() {
        let fill = |c: &crate::Capture, x: i32, y: i32| {
            let screen = slint::Image::from_rgb8(slint::SharedPixelBuffer::<slint::Rgb8Pixel>::new(1920, 1080));
            c.set_dark(screen.clone());
            c.set_light(screen);
            c.set_mode(0);
            c.set_a_salt(true);
            c.set_sx(x);
            c.set_sy(y);
            c.set_sl(640);
            c.set_sh(360);
        };
        crate::preview_memory::window_judged_square("Capture", crate::Capture::new, |c| fill(c, 640, 360), [1920, 1080]);
        // Adversarial: the selection against the bottom-right corner of the screen.
        crate::preview_memory::window_judged_square("Capture", crate::Capture::new, |c| fill(c, 1280, 720), [1920, 1080]);
    }
}
