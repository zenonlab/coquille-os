//! STATE of the launcher, without screen nor input/output: query ⇒ ranked results ⇒ visible window; keys ⇒ `Action`.
//! Everything is PURE and tested; `mod.rs` executes the actions (start, copy, close) and pushes the view into Slint.

use coquille_foundation::{n_, tr, trf, trn};
use super::Mode;
use super::apps::App;
use super::files::{Counters, Pins};
use super::blur::{self, Fields, MAIN, SECONDARY, fold};
use super::computation;
use super::ai::{Exchange, StateAi};
use super::recent::Recent;
use super::sources::{Clip, Emoji};

/// Recent files shown at most under the applications (Spotlight shows a few, never a list).
pub const FILES_VISIBLE: usize = 6;

/// Lines visible at once (height of the surface computed from it, see `mod.rs`).
pub const VISIBLE: usize = 8;
/// Cap of results kept after ranking (only `VISIBLE` are seen; nobody scrolls down to 500).
pub const CAP_RESULTS: usize = 500;
/// Length of the power countdown (seconds): the button counts, Escape cancels, Enter confirms at once.
pub const REVERSE: u32 = 3;

/// The power choices (keys 1 to N). Material Design icons (U+F0000+, never the private area U+E000–F8FF).
/// 🛑 « Restart into Windows » MUST stay LAST: it is shown only when the firmware has a Windows entry
/// (`Data::windows_boot`, `boot_choice::read`), and `power_shown` cuts it off the end.
pub const POWER: [(&str, &str, &[&str]); 5] = [
    ("\u{F033E}", n_!("Lock"), &["sh", "/usr/lib/coquille/verrou.sh"]),
    ("\u{F0343}", n_!("Sign out"), crate::bus::hypr::ARGV_QUIT),
    ("\u{F0709}", n_!("Restart"), crate::share::power::RESTART),
    ("\u{F0425}", n_!("Shut down"), crate::share::power::TURN_OFF),
    ("\u{F05B3}", n_!("Restart into Windows"), crate::share::power::RESTART_WINDOWS),
];

/// Power choices shown: all of them with a Windows boot entry, without the last one otherwise.
pub fn power_shown(d: &Data) -> usize {
    if d.windows_boot { POWER.len() } else { POWER.len() - 1 }
}

/// Names of the modes for the `/` prefix (folded for comparison) and the tabs.
pub fn name_mode(m: Mode) -> &'static str {
    match m {
        Mode::Applications => tr!("Applications"),
        Mode::Emojis => tr!("Emojis"),
        Mode::ClipBoard => tr!("Clipboard"),
        Mode::Help => tr!("Help"),
        Mode::Power => tr!("Power"),
        Mode::Windows => tr!("Windows"),
        Mode::Ai => tr!("AI"),
    }
}

/// An open window as the `fenetres` mode shows it.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct WindowView {
    pub address: String,
    pub title: String,
    /// Name of the application (`.desktop`), otherwise the class.
    pub app: String,
    pub class: String,
    pub icon: String,
    pub desktop: String,
}

/// Hyprland windows (already from the most recent to the oldest) => views, WITHOUT the launcher itself. PURE.
pub fn windows(clients: Vec<crate::bus::hypr::Client>, index: &super::apps::Index, class_launcher: &str) -> Vec<WindowView> {
    clients
        .into_iter()
        .filter(|c| c.class != class_launcher && !c.class.is_empty())
        .map(|c| {
            let a = index.find(&c.class);
            WindowView {
                app: a.map_or_else(|| c.class.clone(), |a| a.name.clone()),
                icon: a.map(|a| a.icon.clone()).unwrap_or_default(),
                title: c.title,
                class: c.class,
                address: c.address,
                desktop: c.desktop,
            }
        })
        .collect()
}

/// Modes whose name starts with `mot` (folded). Empty `mot` ⇒ all.
pub fn modes_for(word: &str) -> Vec<Mode> {
    let m = fold(word);
    Mode::ALL.into_iter().filter(|x| fold(name_mode(*x)).starts_with(&m) || fold(x.text()).starts_with(&m)).collect()
}

/// What the launcher knows (loaded when the mode opens, freed when it closes).
#[derive(Default)]
pub struct Data {
    pub apps: Vec<App>,
    pub emojis: Vec<Emoji>,
    pub clips: Vec<Clip>,
    /// `None` = `cliphist list` not finished yet (« Loading… »).
    pub clips_loaded: bool,
    pub pins: Pins,
    pub help: Vec<(String, String)>,
    pub usage_apps: Counters,
    pub usage_emojis: Counters,
    pub windows: Vec<WindowView>,
    pub recent: Vec<Recent>,
    /// Files found by the index (`search.rs`) for the last answered query.
    pub found: Vec<Recent>,
    /// Question asked to the AI and its answer (`ia` mode).
    pub ai: Exchange,
    /// The firmware has a Windows boot entry (read at each opening of the power mode).
    pub windows_boot: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Element {
    App(usize),
    Emoji(usize),
    Pinned(usize),
    Clip(usize),
    Help(usize),
    Power(usize),
    Window(usize),
    /// Result of the typed calculation (`State::computation`).
    Computation,
    File(usize),
    /// File found by the index (`Data::found`).
    Found(usize),
    Mode(Mode),
    /// Ask the query to the local AI (`ia` mode, and LAST under an application search).
    Ask,
    /// Copy the AI's finished answer.
    CopyReply,
}

/// What `mod.rs` must do after a key.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Action {
    Nothing,
    /// Push the view again.
    Redraw,
    Close,
    /// Change mode (load its data), query given.
    ChangeMode(Mode, String),
    Choose(Element),
    /// Pin / unpin the item (clipboard).
    Pin(Element),
    /// Quick preview of a recent file (`apercu` piece, Tab like Quick Look's space bar).
    Preview(Element),
    /// Start the countdown (timer to set) on power choice i.
    Reverse(usize),
    /// Cancel the countdown (timer to stop).
    Cancel,
}

/// Key received from the interface (already filtered by ui.slint: only the launcher's arrive here).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Key {
    Top,
    Bottom,
    PageTop,
    PageBottom,
    Input,
    Escape,
    Tab,
    Digit(u8),
}

pub struct State {
    pub mode: Mode,
    pub request: String,
    pub results: Vec<Element>,
    pub chosen: usize,
    pub start: usize,
    /// (choix d'alimentation, secondes restantes).
    pub reverse: Option<(usize, u32)>,
    /// One-off message (refusal to pin...), erased at the next keystroke.
    pub message: String,
    /// The query is a calculation: its result (applications mode only).
    pub computation: Option<f64>,
}

impl State {
    pub fn new(mode: Mode) -> Self {
        State { mode, request: String::new(), results: Vec::new(), chosen: 0, start: 0, reverse: None, message: String::new(), computation: None }
    }

    /// Effective query of the mode (without the `/` prefix), or `None` if the query is a mode request.
    fn request_of_mode(&self) -> Option<&str> {
        self.request.strip_prefix('/')
    }

    /// New typed query. Returns `ChangeMode` if `/mode rest` names ONE mode without ambiguity.
    pub fn type_text(&mut self, text: &str, d: &Data) -> Action {
        self.request = text.to_string();
        self.message.clear();
        if let Some(r) = self.request_of_mode()
            && let Some((word, suite)) = r.split_once(' ')
            && let [m] = modes_for(word)[..]
            && !word.is_empty()
        {
            return Action::ChangeMode(m, suite.to_string());
        }
        self.filter(d);
        Action::Redraw
    }

    /// Computes the results again (and puts the selection back at the top).
    pub fn filter(&mut self, d: &Data) {
        self.chosen = 0;
        self.start = 0;
        self.computation = None;
        if let Some(r) = self.request_of_mode() {
            self.results = modes_for(r).into_iter().map(Element::Mode).collect();
            return;
        }
        let q = self.request.as_str();
        self.results = match self.mode {
            Mode::Applications => {
                let fields: Vec<Fields> = d
                    .apps
                    .iter()
                    .map(|a| {
                        let mut c = vec![(fold(&a.name), MAIN), (fold(&a.generic), 7)];
                        c.extend(a.words.iter().map(|m| (fold(m), SECONDARY)));
                        if let Some(p) = a.argv.first() {
                            c.push((fold(p.rsplit('/').next().unwrap_or(p)), 5));
                        }
                        c
                    })
                    .collect();
                let u: Vec<u32> = d.apps.iter().map(|a| d.usage_apps.number(&a.id)).collect();
                self.computation = computation::compute(q);
                let mut r: Vec<Element> = self.computation.map(|_| Element::Computation).into_iter().collect();
                r.extend(blur::sort(q, &fields, &u, CAP_RESULTS).into_iter().map(Element::App));
                if !q.trim().is_empty() {
                    let f: Vec<Fields> = d.recent.iter().map(|f| vec![(fold(&f.name), MAIN), (fold(&f.folder), 4)]).collect();
                    let recent = blur::sort(q, &f, &[], FILES_VISIBLE);
                    // Files of the index: after the recent ones, without repeating them; filtered again by the CURRENT query
                    // (plocate's answer may come from a previous keystroke).
                    let already: Vec<&std::path::Path> = recent.iter().map(|&i| d.recent[i].path.as_path()).collect();
                    let t: Vec<Fields> = d.found.iter().map(|f| if already.contains(&f.path.as_path()) { Vec::new() } else { vec![(fold(&f.name), MAIN)] }).collect();
                    r.extend(recent.into_iter().map(Element::File));
                    r.extend(blur::sort(q, &t, &[], FILES_VISIBLE).into_iter().map(Element::Found));
                    // Nothing else fits? « Ask the AI » stays at the end (Raycast's Ask AI).
                    r.push(Element::Ask);
                }
                r
            }
            Mode::Ai => {
                // New question typed ⇒ « Ask »; finished answer ⇒ « Copy the answer ».
                let mut r = Vec::new();
                if !q.trim().is_empty() && (q.trim() != d.ai.question || d.ai.state == StateAi::Error) && d.ai.state != StateAi::InProgress {
                    r.push(Element::Ask);
                }
                if d.ai.state == StateAi::Finished && !d.ai.reply.trim().is_empty() {
                    r.push(Element::CopyReply);
                }
                r
            }
            Mode::Emojis => {
                let fields: Vec<Fields> = d
                    .emojis
                    .iter()
                    .map(|e| {
                        let mut c = vec![(fold(&e.name), MAIN)];
                        c.extend(e.words.iter().map(|m| (fold(m), SECONDARY)));
                        c
                    })
                    .collect();
                let u: Vec<u32> = d.emojis.iter().map(|e| d.usage_emojis.number(&e.character)).collect();
                blur::sort(q, &fields, &u, CAP_RESULTS).into_iter().map(Element::Emoji).collect()
            }
            Mode::ClipBoard => {
                // Pinned first (outside the cap), then the history, filtered by the same search, order kept.
                let ep: Vec<Fields> = d.pins.0.iter().map(|e| vec![(fold(e), MAIN)]).collect();
                let cl: Vec<Fields> = d.clips.iter().map(|c| vec![(fold(&c.preview), MAIN)]).collect();
                let keep = |fields: &[Fields]| -> Vec<usize> {
                    if q.trim().is_empty() { (0..fields.len()).collect() } else { (0..fields.len()).filter(|&i| blur::score(&fold(q), &fields[i]) > 0).collect() }
                };
                keep(&ep).into_iter().map(Element::Pinned).chain(keep(&cl).into_iter().map(Element::Clip)).collect()
            }
            Mode::Help => {
                let fields: Vec<Fields> = d.help.iter().map(|(t, desc)| vec![(fold(desc), MAIN), (fold(t), 8)]).collect();
                if q.trim().is_empty() {
                    (0..fields.len()).map(Element::Help).collect()
                } else {
                    blur::sort(q, &fields, &[], CAP_RESULTS).into_iter().map(Element::Help).collect()
                }
            }
            Mode::Power => (0..power_shown(d)).map(Element::Power).collect(),
            Mode::Windows => {
                if q.trim().is_empty() {
                    // Recency order; the PREVIOUS one chosen at once: Super+Tab then Enter = go back.
                    self.chosen = usize::from(d.windows.len() > 1);
                    (0..d.windows.len()).map(Element::Window).collect()
                } else {
                    let fields: Vec<Fields> = d
                        .windows
                        .iter()
                        .map(|f| vec![(fold(&f.title), MAIN), (fold(&f.app), MAIN), (fold(&f.class), SECONDARY)])
                        .collect();
                    blur::sort(q, &fields, &[], CAP_RESULTS).into_iter().map(Element::Window).collect()
                }
            }
        };
    }

    fn relocate(&mut self, delta: isize) {
        if self.results.is_empty() {
            return;
        }
        let max = self.results.len() as isize - 1;
        self.chosen = (self.chosen as isize + delta).clamp(0, max) as usize;
        let (visible_items, power) = if self.mode == Mode::Power && self.request_of_mode().is_none() { (self.results.len(), true) } else { (VISIBLE, false) };
        if !power {
            if self.chosen < self.start {
                self.start = self.chosen;
            } else if self.chosen >= self.start + visible_items {
                self.start = self.chosen + 1 - visible_items;
            }
        }
    }

    pub fn element_chosen(&self) -> Option<Element> {
        self.results.get(self.chosen).copied()
    }

    /// Launcher key ⇒ action.
    pub fn key(&mut self, t: Key) -> Action {
        let power = self.mode == Mode::Power && self.request_of_mode().is_none();
        match t {
            Key::Escape => {
                if self.reverse.take().is_some() {
                    Action::Cancel
                } else {
                    Action::Close
                }
            }
            Key::Top | Key::Bottom | Key::PageTop | Key::PageBottom => {
                let step = if power { 1 } else { VISIBLE as isize };
                self.relocate(match t {
                    Key::Top => -1,
                    Key::Bottom => 1,
                    Key::PageTop => -step,
                    _ => step,
                });
                Action::Redraw
            }
            Key::Tab => match (self.mode, self.element_chosen()) {
                (Mode::ClipBoard, Some(e @ (Element::Clip(_) | Element::Pinned(_)))) => Action::Pin(e),
                (Mode::Applications, Some(e @ (Element::File(_) | Element::Found(_)))) => Action::Preview(e),
                _ => Action::Nothing,
            },
            Key::Digit(n) if power && (1..=self.results.len() as u8).contains(&n) => {
                self.chosen = n as usize - 1;
                self.power(n as usize - 1)
            }
            Key::Digit(_) => Action::Nothing,
            Key::Input => match self.element_chosen() {
                Some(Element::Mode(m)) => Action::ChangeMode(m, String::new()),
                Some(Element::Power(i)) => self.power(i),
                Some(e) => Action::Choose(e),
                None => Action::Nothing,
            },
        }
    }

    /// Power choice i: Lock = at once (harmless); the others count `REVERSE` seconds;
    /// choosing the SAME again during the count = at once; choosing another = the count starts again on it.
    fn power(&mut self, i: usize) -> Action {
        if i == 0 || self.reverse.is_some_and(|(j, _)| j == i) {
            self.reverse = None;
            return Action::Choose(Element::Power(i));
        }
        self.reverse = Some((i, REVERSE));
        Action::Reverse(i)
    }

    /// One second elapsed (timer set by `mod.rs`). Returns `Choose` at zero.
    pub fn second(&mut self) -> Action {
        match self.reverse {
            Some((i, n)) if n <= 1 => {
                self.reverse = None;
                Action::Choose(Element::Power(i))
            }
            Some((i, n)) => {
                self.reverse = Some((i, n - 1));
                Action::Redraw
            }
            None => Action::Nothing,
        }
    }
}

/// A line as the interface shows it.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct LineView {
    pub title: String,
    pub detail: String,
    /// Emoji or icon (glyph) shown on the left; empty ⇒ application image (`icon`) or nothing.
    pub glyph: String,
    pub icon: String,
    pub pinned: bool,
    /// Neon text (countdown running on this button).
    pub bright: bool,
}

/// Visible lines (window `start..start+VISIBLE`, or the 4 power choices).
pub fn lines_visible(e: &State, d: &Data) -> Vec<LineView> {
    let n = if e.mode == Mode::Power && e.request_of_mode().is_none() { e.results.len() } else { VISIBLE };
    e.results
        .iter()
        .skip(e.start)
        .take(n)
        .map(|el| match *el {
            Element::App(i) => {
                let a = &d.apps[i];
                let detail = if !a.generic.is_empty() && a.generic != a.name { a.generic.clone() } else { a.comment.clone() };
                LineView { title: a.name.clone(), detail, icon: a.icon.clone(), ..Default::default() }
            }
            Element::Emoji(i) => {
                let x = &d.emojis[i];
                LineView { title: x.name.clone(), detail: x.words.join(", "), glyph: x.character.clone(), ..Default::default() }
            }
            Element::Pinned(i) => LineView { title: one_line(&d.pins.0[i]), detail: tr!("Pinned").into(), glyph: "\u{F0403}".into(), pinned: true, ..Default::default() },
            Element::Clip(i) => LineView { title: one_line(&d.clips[i].preview), ..Default::default() },
            Element::Help(i) => LineView { title: d.help[i].0.clone(), detail: d.help[i].1.clone(), ..Default::default() },
            Element::Power(i) => {
                let (g, name, _) = POWER[i];
                let name = crate::i18n::translate(name);
                let (title, bright) = match e.reverse {
                    Some((j, s)) if j == i => (trf!("{} in {} s", name, s), true),
                    _ => (name.to_string(), false),
                };
                LineView { title, detail: format!("{}", i + 1), glyph: g.into(), bright, ..Default::default() }
            }
            Element::Computation => {
                let v = e.computation.map(computation::display).unwrap_or_default();
                LineView { title: format!("= {v}"), detail: tr!("Calculation  ·  Enter: copy the result").into(), glyph: "\u{F00EC}".into(), ..Default::default() }
            }
            Element::File(i) => {
                let f = &d.recent[i];
                LineView { title: f.name.clone(), detail: trf!("Recent file  ·  {}", f.folder), glyph: "\u{F0214}".into(), ..Default::default() }
            }
            Element::Found(i) => {
                let f = &d.found[i];
                LineView { title: f.name.clone(), detail: trf!("File  ·  {}", f.folder), glyph: "\u{F0214}".into(), ..Default::default() }
            }
            Element::Window(i) => {
                let f = &d.windows[i];
                let title = if f.title.trim().is_empty() { f.app.clone() } else { one_line(&f.title) };
                let ou = if f.desktop.starts_with("special") { tr!("hidden desktop").to_string() } else { trf!("desktop {}", f.desktop) };
                LineView { title, detail: format!("{}  ·  {ou}", f.app), icon: f.icon.clone(), ..Default::default() }
            }
            Element::Mode(m) => LineView { title: name_mode(m).into(), detail: format!("/{}", m.text()), ..Default::default() },
            Element::Ask => LineView { title: tr!("Ask the AI").into(), detail: trf!("“{}”", one_line(e.request.trim())), glyph: "\u{F06A9}".into(), ..Default::default() },
            Element::CopyReply => {
                let n = d.ai.reply.split_whitespace().count();
                LineView { title: tr!("Copy the answer").into(), detail: trn!("{} word", "{} words", n as u64), glyph: "\u{F018F}".into(), ..Default::default() }
            }
        })
        .collect()
}

/// Preview on one line, capped at 200 characters (a 1 MB paste is never drawn whole).
pub fn one_line(s: &str) -> String {
    let t: String = s.split_whitespace().collect::<Vec<_>>().join(" ");
    if t.chars().count() > 200 { t.chars().take(199).chain(['…']).collect() } else { t }
}

/// Prompt text and footer per mode.
pub fn prompt(m: Mode) -> &'static str {
    match m {
        Mode::Applications => tr!("App, file or calculation  ·  / to change mode"),
        Mode::Emojis => tr!("Emoji: a word (heart, laugh, fire…)"),
        Mode::ClipBoard => tr!("Search the clipboard"),
        Mode::Help => tr!("Shortcuts: type a word"),
        Mode::Power => tr!("Power: a number key  ·  / to change mode"),
        Mode::Windows => tr!("Search an open window"),
        Mode::Ai => tr!("Ask the local AI your question"),
    }
}

/// What the answer area of the `ia` mode shows.
pub fn text_reply(x: &Exchange) -> String {
    match x.state {
        StateAi::Nothing => tr!("Type your question then Enter: this PC's AI answers here, nothing goes out to the Internet.").into(),
        StateAi::InProgress if x.reply.is_empty() => "…".into(),
        _ => x.reply.clone(),
    }
}

pub fn foot(e: &State) -> String {
    if !e.message.is_empty() {
        return e.message.clone();
    }
    if e.request_of_mode().is_some() {
        return tr!("Enter: open this mode   ·   Esc: close").into();
    }
    match e.mode {
        Mode::Applications => tr!("Enter: open   ·   Tab: preview a file   ·   Esc: close"),
        Mode::Emojis => tr!("Enter: type and copy   ·   ↑ ↓: choose   ·   Esc: close"),
        Mode::ClipBoard => tr!("Enter: copy   ·   Tab: pin   ·   Esc: close"),
        Mode::Help => tr!("↑ ↓: browse   ·   Esc: close"),
        Mode::Power => {
            if e.reverse.is_some() {
                tr!("Enter: right now   ·   Esc: cancel")
            } else {
                // The number of choices shown (4, or 5 with « Restart into Windows »).
                return trf!("1 to {} or Enter: choose   ·   Esc: close", e.results.len()).into();
            }
        }
        Mode::Windows => tr!("Enter: go to the window   ·   ↑ ↓: choose   ·   Esc: close"),
        Mode::Ai => tr!("Enter: ask, then copy the answer   ·   Esc: close"),
    }
    .into()
}

#[cfg(test)]
mod tests {
    use super::*;
    use super::super::sources::parse_emojis;

    /// AI mode: a typed question ⇒ « Ask »; during the answer, nothing to choose; finished answer ⇒ « Copy »;
    /// a NEW question typed over it ⇒ « Ask » comes back; an error lets the same one be asked again.
    #[test]
    fn ai_mode_ask_then_copy() {
        let mut d = Data::default();
        let mut e = State::new(Mode::Ai);
        assert!(e.results.is_empty() && text_reply(&d.ai).contains("nothing goes out to the Internet"));
        e.type_text("capitale du Pérou ?", &d);
        assert_eq!(e.key(Key::Input), Action::Choose(Element::Ask));
        assert_eq!(lines_visible(&e, &d)[0].detail, "“capitale du Pérou ?”");
        d.ai = Exchange { question: "capitale du Pérou ?".into(), reply: String::new(), state: StateAi::InProgress };
        e.filter(&d);
        assert!(e.results.is_empty(), "during the answer: nothing to start again");
        assert_eq!(text_reply(&d.ai), "…");
        d.ai.reply = "Lima.".into();
        d.ai.state = StateAi::Finished;
        e.filter(&d);
        assert_eq!(e.results, vec![Element::CopyReply]);
        assert_eq!(lines_visible(&e, &d)[0].detail, "1 word");
        e.type_text("et du Chili ?", &d);
        assert_eq!(e.results, vec![Element::Ask, Element::CopyReply]);
        d.ai = Exchange { question: "et du Chili ?".into(), reply: "The local AI does not answer".into(), state: StateAi::Error };
        e.filter(&d);
        assert_eq!(e.results, vec![Element::Ask], "error: the same question is asked again, nothing to copy");
        assert_eq!(Mode::from_argument("ia"), Some(Mode::Ai));
    }

    /// Spotlight: a calculation answers AT THE TOP (Enter = copy it), recent files follow the applications and
    /// only appear on a query; a number alone is not a calculation.
    #[test]
    fn calculation_and_recent_files_like_spotlight() {
        let r = |name: &str, folder: &str| Recent { path: format!("/home/arch/{name}").into(), name: name.into(), folder: folder.into() };
        let d = Data { recent: vec![r("devis été.pdf", "~/Documents"), r("photo.png", "~")], ..Default::default() };
        let mut e = State::new(Mode::Applications);
        e.type_text("12*3", &d);
        assert_eq!(e.results.first(), Some(&Element::Computation));
        assert_eq!(lines_visible(&e, &d)[0].title, "= 36");
        assert_eq!(e.key(Key::Input), Action::Choose(Element::Computation));
        e.type_text("devis", &d);
        assert_eq!(e.results, vec![Element::File(0), Element::Ask], "found without accent, the AI last");
        assert_eq!(e.key(Key::Tab), Action::Preview(Element::File(0)), "Tab = quick preview of the file");
        assert_eq!(lines_visible(&e, &d)[0].detail, "Recent file  ·  ~/Documents");
        e.type_text("", &d);
        assert!(!e.results.iter().any(|x| matches!(x, Element::File(_) | Element::Computation | Element::Ask)), "empty query: no files, no calculation, no AI");
        e.type_text("42", &d);
        assert_eq!(e.computation, None);
        e.type_text("/em", &d);
        assert_eq!(e.computation, None, "mode request: no calculation");
        // Index of the files: after the recent ones, the recent one already shown is not repeated; Tab = preview too.
        let d = Data { found: vec![r("devis été.pdf", "~/Documents"), r("devis mars.odt", "~/Travail")], ..d };
        e.type_text("devis", &d);
        assert_eq!(e.results, vec![Element::File(0), Element::Found(1), Element::Ask]);
        e.chosen = 1;
        assert_eq!(e.key(Key::Tab), Action::Preview(Element::Found(1)));
        assert_eq!(lines_visible(&e, &d)[1].detail, "File  ·  ~/Travail");
    }

    /// Super+Tab: the launcher itself left out, the PREVIOUS window chosen at once (Enter = go back),
    /// a lone window chosen as is, the search finds by title AND by application name, Enter = that window.
    #[test]
    fn windows_view_like_alt_tab() {
        use crate::bus::hypr::Client;
        let c = |a: &str, class: &str, title: &str, desktop: &str| Client { address: a.into(), class: class.into(), title: title.into(), desktop: desktop.into(), recency: 0, stable: String::new(), ..Default::default() };
        let index = super::super::apps::Index::default();
        let clients = vec![c("1", "coquille-lanceur", "Lanceur", "1"), c("2", "foot", "~/projets", "1"), c("3", "thunar", "Documents", "special:bureau-cache"), c("4", "loupe", "", "3")];
        let d = Data { windows: windows(clients, &index, "coquille-lanceur"), ..Default::default() };
        assert_eq!(d.windows.iter().map(|f| f.address.as_str()).collect::<Vec<_>>(), ["2", "3", "4"], "launcher left out, order kept");
        let mut e = State::new(Mode::Windows);
        e.filter(&d);
        assert_eq!(e.element_chosen(), Some(Element::Window(1)), "the previous one at once");
        let l = lines_visible(&e, &d);
        assert_eq!((l[1].title.as_str(), l[1].detail.as_str()), ("Documents", "thunar  ·  hidden desktop"));
        assert_eq!(l[2].title, "loupe", "empty title: the application's name");
        e.type_text("docu", &d);
        assert_eq!(e.results, vec![Element::Window(1)]);
        assert_eq!(e.key(Key::Input), Action::Choose(Element::Window(1)));
        let only = Data { windows: d.windows[..1].to_vec(), ..Default::default() };
        let mut e = State::new(Mode::Windows);
        e.filter(&only);
        assert_eq!(e.element_chosen(), Some(Element::Window(0)), "a single window: that one");
        assert_eq!(modes_for("fen"), vec![Mode::Windows]);
    }

    fn data_emojis() -> Data {
        let t = std::fs::read_to_string(crate::preview_memory::repo().join("emojis-fr.txt")).unwrap();
        Data { emojis: parse_emojis(&t), usage_emojis: Counters::new(10), ..Default::default() }
    }

    fn first_emoji(e: &State, d: &Data) -> String {
        match e.results.first() {
            Some(Element::Emoji(i)) => d.emojis[*i].character.clone(),
            other => panic!("{other:?}"),
        }
    }

    /// 🛑 Measured trap: the astronaut 🧑‍🚀 CONTAINS 🚀 and has « fusée » as keyword. EXACT equality, never « contains ».
    #[test]
    fn rocket_gives_the_rocket_first() {
        let d = data_emojis();
        let mut e = State::new(Mode::Emojis);
        for q in ["fusée", "fusee", "Fusée"] {
            e.type_text(q, &d);
            assert!(first_emoji(&e, &d) == "🚀", "« {q} » ⇒ {}", first_emoji(&e, &d));
        }
        // Even with the astronaut heavily used: the usage bonus is capped below the gap between tiers.
        let mut d = d;
        for _ in 0..1000 {
            d.usage_emojis.count("🧑\u{200d}🚀");
        }
        e.type_text("fusée", &d);
        assert!(first_emoji(&e, &d) == "🚀");
    }

    #[test]
    fn empty_query_most_used_first() {
        let mut d = data_emojis();
        d.usage_emojis.count("🚀");
        let mut e = State::new(Mode::Emojis);
        e.type_text("", &d);
        assert!(first_emoji(&e, &d) == "🚀");
        assert_eq!(e.results.len(), 500, "cap of results");
    }

    #[test]
    fn slash_prefix_changes_mode() {
        let d = Data::default();
        let mut e = State::new(Mode::Applications);
        assert_eq!(e.type_text("/", &d), Action::Redraw);
        assert_eq!(e.results.len(), Mode::ALL.len(), "all modes offered");
        e.type_text("/em", &d);
        assert_eq!(e.results, vec![Element::Mode(Mode::Emojis)]);
        assert_eq!(e.key(Key::Input), Action::ChangeMode(Mode::Emojis, String::new()));
        assert_eq!(e.type_text("/emo fusée", &d), Action::ChangeMode(Mode::Emojis, "fusée".into()));
        assert_eq!(e.type_text("/a x", &d), Action::Redraw, "/a: Applications, Help, Power ⇒ ambiguous, no jump");
        assert_eq!(e.type_text("/pr", &d), Action::Redraw);
        assert_eq!(e.results, vec![Element::Mode(Mode::ClipBoard)]);
    }

    #[test]
    fn power_keys_and_countdown() {
        let d = Data::default();
        let mut e = State::new(Mode::Power);
        e.filter(&d);
        assert_eq!(e.key(Key::Digit(1)), Action::Choose(Element::Power(0)), "Lock: at once");
        assert_eq!(e.key(Key::Digit(4)), Action::Reverse(3));
        assert_eq!(lines_visible(&e, &d)[3].title, "Shut down in 3 s");
        assert_eq!(e.second(), Action::Redraw);
        assert_eq!(e.key(Key::Escape), Action::Cancel, "Escape cancels the count, does not close");
        assert_eq!(e.second(), Action::Nothing);
        assert_eq!(e.key(Key::Escape), Action::Close);
        assert_eq!(e.key(Key::Digit(3)), Action::Reverse(2));
        assert_eq!(e.key(Key::Input), Action::Choose(Element::Power(2)), "Enter during the count: at once");
        assert_eq!(e.key(Key::Digit(2)), Action::Reverse(1));
        assert_eq!(e.second(), Action::Redraw);
        assert_eq!(e.second(), Action::Redraw);
        assert_eq!(e.second(), Action::Choose(Element::Power(1)), "at zero: executed");
        assert_eq!(e.key(Key::Digit(7)), Action::Nothing);
    }

    #[test]
    fn restart_into_windows_only_with_a_windows_entry() {
        let mut d = Data::default();
        let mut e = State::new(Mode::Power);
        e.filter(&d);
        assert_eq!(e.results.len(), 4, "no Windows entry: the 4 usual choices");
        assert_eq!(e.key(Key::Digit(5)), Action::Nothing, "key 5 does nothing without Windows");
        assert_eq!(lines_visible(&e, &d).len(), 4);
        d.windows_boot = true;
        e.filter(&d);
        assert_eq!(e.results.len(), 5);
        assert_eq!(POWER[4].2, crate::share::power::RESTART_WINDOWS, "Windows is the LAST choice");
        assert_eq!(e.key(Key::Digit(5)), Action::Reverse(4), "counts like Restart, never at once");
        assert_eq!(lines_visible(&e, &d).len(), 5);
        assert_eq!(foot(&e), "Enter: right now   ·   Esc: cancel");
        assert_eq!(e.key(Key::Escape), Action::Cancel);
        assert_eq!(foot(&e), "1 to 5 or Enter: choose   ·   Esc: close");
    }

    #[test]
    fn arrows_and_visible_window() {
        let d = data_emojis();
        let mut e = State::new(Mode::Emojis);
        e.type_text("", &d);
        for _ in 0..10 {
            e.key(Key::Bottom);
        }
        assert_eq!((e.chosen, e.start), (10, 3));
        e.key(Key::PageTop);
        assert_eq!((e.chosen, e.start), (2, 2));
        e.key(Key::Top);
        e.key(Key::Top);
        e.key(Key::Top);
        assert_eq!((e.chosen, e.start), (0, 0), "capped at the top");
        assert_eq!(lines_visible(&e, &d).len(), VISIBLE);
    }

    #[test]
    fn clipboard_pinned_first_and_tab() {
        let mut d = Data::default();
        d.clips = super::super::sources::parse_cliphist(b"2\tbonjour\n1\tau revoir\n", 100);
        d.pins.toggle("adresse").unwrap();
        let mut e = State::new(Mode::ClipBoard);
        e.filter(&d);
        assert_eq!(e.results, vec![Element::Pinned(0), Element::Clip(0), Element::Clip(1)]);
        e.key(Key::Bottom);
        assert_eq!(e.key(Key::Tab), Action::Pin(Element::Clip(0)));
        e.type_text("revoir", &d);
        assert_eq!(e.results, vec![Element::Clip(1)]);
        assert_eq!(one_line("a\n  b"), "a b");
    }
}
