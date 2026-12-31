//! What a crash of the desktop closes, and where each window was: one line per window in `$XDG_RUNTIME_DIR` (memory, never
//! the disk), `CAP_OPEN` lines, written when it changes. hyprland-lancer.sh hands it back under another name
//! (coquille/reprise.sh) and the dock TAKES it: applications opened again, each window put back in its place.
//! A terminal is opened by terminal-garde.sh, with its work; only its place comes from here, found by its tmux.

use super::files::key_valid;
use coquille_foundation::bus::hypr::place::Place;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

pub const CAP_OPEN: usize = 32;
/// After that, a window that opens is the user's, and goes nowhere.
const WAITED: Duration = Duration::from_secs(120);

/// `REPRISE_OUVERTES` and `REPRISE_ROUVRIR` of coquille/reprise.sh (same names: test below).
const OPEN: &str = "coquille-hyprland-ouvertes";
const TO_REOPEN: &str = "coquille-hyprland-rouvrir";

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Entry {
    pub app: String,
    /// Name of its tmux, or its beginning; empty for anything but a terminal.
    pub terminal: String,
    /// The user was in this window.
    pub active: bool,
    pub place: Option<Place>,
}

pub fn path_open() -> Option<PathBuf> {
    crate::xdg::execution().map(|d| d.join(OPEN))
}

pub fn write(path: &Path, l: &[Entry]) -> Result<(), String> {
    coquille_foundation::files::write_atomic(path, text(l).as_bytes())
}

fn text(l: &[Entry]) -> String {
    let line = |e: &Entry| format!("{}\t{}\t{}\t{}\n", e.app, e.terminal, u8::from(e.active), e.place.as_ref().map(Place::text).unwrap_or_default());
    l.iter().filter(|e| key_valid(&e.app)).take(CAP_OPEN).map(line).collect()
}

fn read(t: &str) -> Vec<Entry> {
    let entry = |l: &str| {
        let mut f = l.split('\t');
        let app = f.next().filter(|a| key_valid(a))?.to_string();
        Some(Entry { app, terminal: f.next().unwrap_or_default().into(), active: f.next() == Some("1"), place: f.next().and_then(Place::read) })
    };
    t.lines().filter_map(entry).take(CAP_OPEN).collect()
}

/// What a crash of the desktop closed. TAKEN: the file goes, a later restart of the coquille opens nothing.
pub fn take_to_reopen(runtime: &Path) -> Vec<Entry> {
    let f = runtime.join(TO_REOPEN);
    let l = std::fs::read_to_string(&f).map(|t| read(&t)).unwrap_or_default();
    // Not removed = not taken: opening them again at each restart would be worse than not at all.
    if std::fs::remove_file(&f).is_ok() { l } else { Vec::new() }
}

/// The tmux of a terminal window: named on its command line once reopened (`reprendre coquille-<shell>-<time>`), else by
/// its first child, the shell of terminal-garde.sh. Empty = unknown.
pub fn terminal_of(pid: u32) -> String {
    let read = |f: &str| std::fs::read_to_string(format!("/proc/{pid}/{f}")).unwrap_or_default();
    terminal_named(&read("cmdline"), &read(&format!("task/{pid}/children")))
}

fn terminal_named(command: &str, children: &str) -> String {
    let named = |a: &&str| a.strip_prefix("coquille-").is_some_and(|r| r.starts_with(|c: char| c.is_ascii_digit()));
    let child = || children.split_whitespace().next().map(|c| format!("coquille-{c}-"));
    command.split('\0').find(named).map(str::to_string).or_else(child).unwrap_or_default()
}

/// The windows still expected after a crash.
#[derive(Default)]
pub struct Returning {
    list: Vec<(Entry, bool)>,
    until: Option<Instant>,
}

impl Returning {
    pub fn start(&mut self, l: Vec<Entry>, now: Instant) {
        self.until = (!l.is_empty()).then(|| now + WAITED);
        self.list = l.into_iter().map(|e| (e, false)).collect();
    }

    /// Asked for each window that opens: `false`, and nothing is read, as soon as nobody is expected.
    pub fn expects(&mut self, app: &str, now: Instant) -> bool {
        if self.until.is_some_and(|u| now > u) {
            *self = Returning::default();
        }
        self.list.iter().any(|(e, _)| e.app == app)
    }

    /// The place of this window. The k-th window of an application takes the k-th place; one more takes the last again (a
    /// start-up picture came first), without calling the user back a second time.
    pub fn next(&mut self, app: &str, terminal: &str) -> Option<Entry> {
        let mine = |e: &Entry| e.app == app && (e.terminal.is_empty() || (terminal.starts_with(&e.terminal)));
        if let Some((e, used)) = self.list.iter_mut().find(|(e, used)| !used && mine(e)) {
            *used = true;
            return Some(e.clone());
        }
        self.list.iter().rev().find(|(e, _)| mine(e) && e.terminal.is_empty()).map(|(e, _)| Entry { active: false, ..e.clone() })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn entry(app: &str, terminal: &str, active: bool, place: &str) -> Entry {
        Entry { app: app.into(), terminal: terminal.into(), active, place: Place::read(place) }
    }

    #[test]
    fn what_a_crash_closed_is_taken_once_under_the_names_of_reprise() {
        let d = std::env::temp_dir().join(format!("coquille-reopen-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        assert!(take_to_reopen(&d).is_empty(), "nothing crashed");
        let l = vec![entry("firefox", "", true, "2 DP-1 0 0 800 600 0 1"), entry("foot", "coquille-7-", false, ""), entry("firefox", "", false, "3 DP-1 1 2 3 4 1 0")];
        write(&d.join(TO_REOPEN), &l).unwrap();
        assert_eq!(take_to_reopen(&d), l);
        assert!(take_to_reopen(&d).is_empty(), "opened twice");
        std::fs::remove_dir_all(&d).unwrap();
        for (var, name) in [("REPRISE_OUVERTES", OPEN), ("REPRISE_ROUVRIR", TO_REOPEN)] {
            let named = format!("{var}=${{XDG_RUNTIME_DIR:-}}/{name} ");
            assert!(include_str!("../../reprise.sh").contains(&named), "reprise.sh writes another name than {name}");
        }
    }

    #[test]
    fn the_file_is_bounded_and_a_line_of_before_is_still_read() {
        assert_eq!(read("discord\n\n"), [entry("discord", "", false, "")], "written by the version before");
        let many: Vec<Entry> = (0..50).map(|i| entry(&i.to_string(), "", false, "")).collect();
        assert_eq!((text(&many).lines().count(), read(&"a\n".repeat(50)).len()), (CAP_OPEN, CAP_OPEN));
        assert_eq!(text(&[entry("a\tb", "", false, "")]), "");
    }

    #[test]
    fn a_terminal_is_known_by_its_tmux_before_and_after() {
        assert_eq!(terminal_named("foot\0", "812 900 "), "coquille-812-");
        assert_eq!(terminal_named("foot\0/usr/lib/coquille/terminal-garde.sh\0reprendre\0coquille-812-55\0", "990 "), "coquille-812-55");
        assert_eq!(terminal_named("foot\0--title=coquille-x\0", ""), "");
    }

    #[test]
    fn each_window_takes_its_own_place_once() {
        let (now, mut r) = (Instant::now(), Returning::default());
        assert!(!r.expects("firefox", now), "no crash: nothing expected");
        let (a, b) = (entry("firefox", "", true, "2 DP-1 0 0 1 1 0 0"), entry("firefox", "", false, "3 DP-1 0 0 1 1 0 0"));
        let t = entry("foot", "coquille-812-", true, "4 DP-1 0 0 1 1 0 0");
        r.start(vec![a.clone(), b.clone(), t.clone()], now);
        assert!(r.expects("firefox", now + WAITED) && !r.expects("thunar", now));
        assert_eq!([r.next("firefox", ""), r.next("firefox", ""), r.next("firefox", "")], [Some(a), Some(b.clone()), Some(b)]);
        assert_eq!(r.next("foot", "coquille-990-3"), None, "another terminal");
        assert_eq!([r.next("foot", "coquille-812-55"), r.next("foot", "coquille-812-55")], [Some(t), None]);
        // The picture shown while it starts takes the only place, the real window takes it too, the user is called once.
        let d = entry("discord", "", true, "5 DP-1 0 0 1 1 0 0");
        r.start(vec![d.clone()], now);
        assert_eq!([r.next("discord", ""), r.next("discord", "")], [Some(d.clone()), Some(Entry { active: false, ..d })]);
        assert!(!r.expects("discord", now + WAITED + Duration::from_secs(1)), "later, a window is the user's");
        assert_eq!(r.next("discord", ""), None);
    }
}
