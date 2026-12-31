//! The dock's STATE, PURE (no disk, Wayland or Hyprland access): open windows, pinned, recent, shown
//! cells, adaptive click, keyboard navigation. Tested; `mod.rs` only links these decisions to the core.
//!
//! Complexity: N windows (tens), M pinned (≤ 32), 3 recent. `cases()` is O(M·N): bounded by the caps
//! (32 × a few tens), never a collection that grows without bound.

use coquille_foundation::trf;
/// Special workspace ignored (drop-down terminal, Super+T): its windows do not count in the dock.
pub const DESKTOP_IGNORE: &str = "special:terminal";

/// The rule of the whole desktop (the bar has the same).
pub use coquille_foundation::apps::transient;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Window {
    /// Hyprland address WITHOUT `0x` (form of the `openwindow` events).
    pub address: String,
    /// The application's key (id of the `.desktop`, see apps.rs).
    pub app: String,
    /// Workspace name (`1`, `special:terminal`...).
    pub desktop: String,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Target {
    App(String),
    Launcher,
    /// Vertical separator line (never selectable).
    Trait,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Case {
    pub target: Target,
    pub windows: usize,
    /// The application has the active window.
    pub active: bool,
    pub pinned: bool,
    pub recent: bool,
}

impl Case {
    fn simple(target: Target) -> Case {
        Case { target, windows: 0, active: false, pinned: false, recent: false }
    }
}

/// What a left click on an application does.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Action {
    /// No window: start the application.
    Launch(String),
    /// Give focus to this window (address without `0x`).
    Show(String),
    /// The application has a single window and it is already active: put away, as on Windows.
    Minimize(String),
}

/// Normalises a Hyprland address: the CORE's (a single rule for the dock and the launcher).
pub use coquille_foundation::bus::hypr::address;

#[derive(Default, Debug)]
pub struct State {
    /// Opening order (stable: serves cycling from one window to the next).
    windows: Vec<Window>,
    /// Addresses, the most recently active first.
    recency: Vec<String>,
    active: Option<String>,
    pub pins: Vec<String>,
    pub recent: crate::capped::Capped<String, { super::files::CAP_RECENT }>,
}

impl State {
    /// `reopens`: the ones the user can open again (`Index::reopens`), asked at both entries of the recent ones.
    pub fn new(pins: Vec<String>, recent: Vec<String>, reopens: impl Fn(&str) -> bool) -> State {
        let mut s = State { pins, ..State::default() };
        // Most recent first, as read: the first `CAP_RECENT` kept, never the oldest pushing the newest out.
        recent.into_iter().filter(|r| reopens(r)).take(s.recent.cap()).for_each(|r| {
            s.recent.push_back(r);
        });
        s
    }

    pub fn open(&mut self, f: Window) {
        self.recent.retain(|r| *r != f.app);
        match self.windows.iter_mut().find(|x| x.address == f.address) {
            Some(x) => *x = f,
            None => self.windows.push(f),
        }
    }

    /// Window closed. Returns `true` if the recent ones changed (the last window of an unpinned application).
    pub fn closed(&mut self, adr: &str, reopens: impl Fn(&str) -> bool) -> bool {
        let Some(i) = self.windows.iter().position(|f| f.address == adr) else { return false };
        let f = self.windows.remove(i);
        self.recency.retain(|a| a != adr);
        if self.active.as_deref() == Some(adr) {
            self.active = None;
        }
        if f.desktop == DESKTOP_IGNORE || self.pins.contains(&f.app) || self.windows.iter().any(|x| x.app == f.app) || !reopens(&f.app) {
            return false;
        }
        self.recent.retain(|r| *r != f.app);
        self.recent.push_front(f.app);
        true
    }

    /// Application of a window.
    pub fn app_at(&self, adr: &str) -> Option<String> {
        self.windows.iter().find(|f| f.address == adr).map(|f| f.app.clone())
    }

    /// Every window, in opening order.
    pub fn windows(&self) -> &[Window] {
        &self.windows
    }

    /// Applications with a window, once each, in opening order.
    pub fn apps_open(&self) -> Vec<String> {
        let mut l: Vec<String> = Vec::new();
        for f in &self.windows {
            if !l.contains(&f.app) {
                l.push(f.app.clone());
            }
        }
        l
    }

    pub fn moved(&mut self, adr: &str, desktop: &str) {
        if let Some(f) = self.windows.iter_mut().find(|f| f.address == adr) {
            f.desktop = desktop.to_string();
        }
    }

    /// The user is in this window.
    pub fn is_active(&self, adr: &str) -> bool {
        self.active.as_deref() == Some(adr)
    }

    /// Active window (`None` = none).
    pub fn activate(&mut self, adr: Option<&str>) {
        self.active = adr.filter(|a| !a.is_empty()).map(str::to_string);
        if let Some(a) = &self.active {
            self.recency.retain(|x| x != a);
            self.recency.insert(0, a.clone());
            // Bound: recency keeps only known windows.
            let known: Vec<&str> = self.windows.iter().map(|f| f.address.as_str()).collect();
            self.recency.retain(|x| known.contains(&x.as_str()) || Some(x) == self.active.as_ref());
        }
    }

    fn visible_items(&self) -> impl Iterator<Item = &Window> {
        self.windows.iter().filter(|f| f.desktop != DESKTOP_IGNORE)
    }

    pub fn windows_of(&self, app: &str) -> Vec<&Window> {
        self.visible_items().filter(|f| f.app == app).collect()
    }

    fn app_active(&self) -> Option<&str> {
        let a = self.active.as_deref()?;
        self.visible_items().find(|f| f.address == a).map(|f| f.app.as_str())
    }

    /// Cells in the shown order: pinned, then open unpinned (opening order), then line +
    /// recent (≤ 3, neither pinned nor open) if there are some, then line + launcher.
    pub fn cases(&self) -> Vec<Case> {
        let active = self.app_active();
        let case = |app: &str, pinned: bool, recent: bool| Case {
            target: Target::App(app.to_string()),
            windows: self.windows_of(app).len(),
            active: active == Some(app),
            pinned,
            recent,
        };
        let mut c: Vec<Case> = self.pins.iter().map(|a| case(a, true, false)).collect();
        let mut open: Vec<&str> = Vec::new();
        for f in self.visible_items() {
            if !self.pins.contains(&f.app) && !open.contains(&f.app.as_str()) {
                open.push(&f.app);
            }
        }
        c.extend(open.iter().map(|a| case(a, false, false)));
        let recent: Vec<&String> =
            self.recent.iter().filter(|r| !self.pins.contains(r) && !open.contains(&r.as_str())).take(3).collect();
        if !recent.is_empty() {
            c.push(Case::simple(Target::Trait));
            c.extend(recent.iter().map(|a| case(a, false, true)));
        }
        c.push(Case::simple(Target::Trait));
        c.push(Case::simple(Target::Launcher));
        c
    }

    /// ADAPTIVE CLICK: no window ⇒ start; windows but none active ⇒ show the most recently used;
    /// active window of the application ⇒ go to the next one (opening order, looping); a single active one ⇒ minimised.
    pub fn click(&self, app: &str) -> Action {
        let fs = self.windows_of(app);
        if fs.is_empty() {
            return Action::Launch(app.to_string());
        }
        if let Some(i) = fs.iter().position(|f| Some(&f.address) == self.active.as_ref()) {
            return if fs.len() == 1 { Action::Minimize(fs[0].address.clone()) } else { Action::Show(fs[(i + 1) % fs.len()].address.clone()) };
        }
        let recent = self.recency.iter().find_map(|a| fs.iter().find(|f| f.address == *a));
        Action::Show(recent.unwrap_or(&fs[0]).address.clone())
    }

    /// Pins or unpins. `Ok(true)` = now pinned. Cap reached ⇒ named refusal.
    pub fn toggle_pinned(&mut self, app: &str) -> Result<bool, String> {
        if let Some(i) = self.pins.iter().position(|e| e == app) {
            self.pins.remove(i);
            return Ok(false);
        }
        if !super::files::key_valid(app) {
            return Err(format!("app key refused: {app:?}"));
        }
        if self.pins.len() >= super::files::CAP_PINS {
            return Err(trf!("{} pinned apps at most", super::files::CAP_PINS));
        }
        self.pins.push(app.to_string());
        self.recent.retain(|r| r != app);
        Ok(true)
    }
}

/// Navigation key (translated by ui.slint).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Key {
    Left,
    Right,
    Start,
    End,
}

/// Next keyboard selection: skips the lines, stops at the edges (no loop: we know where we are).
/// `None` if no selectable cell.
pub fn navigate(cases: &[Case], salt: usize, t: Key) -> Option<usize> {
    let ok = |i: &usize| cases.get(*i).is_some_and(|c| c.target != Target::Trait);
    let first = (0..cases.len()).find(ok)?;
    let last = (0..cases.len()).rev().find(ok)?;
    let salt = if ok(&salt) { salt } else { first };
    Some(match t {
        Key::Start => first,
        Key::End => last,
        Key::Left => (0..salt).rev().find(ok).unwrap_or(salt),
        Key::Right => (salt + 1..cases.len()).find(ok).unwrap_or(salt),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn f(a: &str, app: &str) -> Window {
        Window { address: a.into(), app: app.into(), desktop: "1".into() }
    }

    fn state() -> State {
        State::new(vec!["thunar".into(), "foot".into()], vec![], |_| true)
    }

    #[test]
    fn open_applications_once_each_in_order() {
        let mut e = State::default();
        for (a, app) in [("1", "firefox"), ("2", "discord"), ("3", "firefox")] {
            e.open(f(a, app));
        }
        assert_eq!(e.apps_open(), ["firefox", "discord"]);
        assert_eq!([e.app_at("2").as_deref(), e.app_at("9").as_deref()], [Some("discord"), None]);
        e.closed("2", |_| true);
        assert_eq!(e.apps_open(), ["firefox"]);
    }

    #[test]
    fn click_adaptive() {
        let mut e = state();
        assert_eq!(e.click("foot"), Action::Launch("foot".into()));
        e.open(f("a1", "foot"));
        assert_eq!(e.click("foot"), Action::Show("a1".into()), "one inactive window: show it");
        e.activate(Some("a1"));
        assert_eq!(e.click("foot"), Action::Minimize("a1".into()), "a single one, already active: put away");
        e.open(f("a2", "foot"));
        e.open(f("a3", "foot"));
        assert_eq!(e.windows_of("foot").iter().map(|w| w.address.as_str()).collect::<Vec<_>>(), ["a1", "a2", "a3"]);
        assert!(e.windows_of("thunar").is_empty());
        assert_eq!(e.click("foot"), Action::Show("a2".into()), "go to the next one");
        e.activate(Some("a3"));
        assert_eq!(e.click("foot"), Action::Show("a1".into()), "en boucle");
        e.activate(Some("a2"));
        e.open(f("b1", "thunar"));
        e.activate(Some("b1"));
        assert_eq!(e.click("foot"), Action::Show("a2".into()), "back to the most recently used");
        e.open(Window { address: "t1".into(), app: "loupe".into(), desktop: DESKTOP_IGNORE.into() });
        assert_eq!(e.click("loupe"), Action::Launch("loupe".into()), "special terminal workspace ignored");
    }

    #[test]
    fn pinned_open_recent_cells() {
        let mut e = state();
        e.open(f("a1", "foot"));
        e.open(f("a2", "foot"));
        e.open(f("c1", "mpv"));
        e.activate(Some("c1"));
        let c = e.cases();
        let targets: Vec<Target> = c.iter().map(|c| c.target.clone()).collect();
        assert_eq!(targets, vec![Target::App("thunar".into()), Target::App("foot".into()), Target::App("mpv".into()), Target::Trait, Target::Launcher]);
        assert_eq!((c[1].windows, c[1].active), (2, false));
        assert_eq!((c[2].windows, c[2].active, c[2].pinned), (1, true, false));
        // The last window of an unpinned application that closes ⇒ recent; a pinned one ⇒ no.
        assert!(e.closed("c1", |_| true));
        assert!(!e.closed("a1", |_| true));
        assert!(!e.closed("a2", |_| true));
        for (i, a) in ["v", "w", "x", "y"].iter().enumerate() {
            e.open(f(&format!("r{i}"), a));
            assert!(e.closed(&format!("r{i}"), |_| true));
        }
        assert_eq!(*e.recent, vec!["y", "x", "w"], "3 at most, the most recent first");
        let c = e.cases();
        assert_eq!(c[2].target, Target::Trait);
        assert!(c[3].recent && c[3].target == Target::App("y".into()));
        assert_eq!(c.len(), 2 + 1 + 3 + 2);
        // What the user cannot open again (file chooser, uninstalled) never enters, neither by a window nor by the file.
        e.open(f("p", "portal"));
        assert!(!e.closed("p", |a| a != "portal"));
        assert_eq!(*e.recent, vec!["y", "x", "w"]);
        assert_eq!(*State::new(vec![], vec!["portal".into(), "y".into()], |a| a != "portal").recent, vec!["y"]);
        // Reopened ⇒ leaves the recent ones.
        e.open(f("z", "x"));
        assert_eq!(*e.recent, vec!["y", "w"]);
    }

    #[test]
    fn pin_unpin_and_ceiling() {
        let mut e = state();
        e.recent.clear();
        e.recent.push_back("mpv".into());
        assert_eq!(e.toggle_pinned("mpv"), Ok(true));
        assert!(e.recent.is_empty());
        assert_eq!(e.toggle_pinned("thunar"), Ok(false));
        assert_eq!(e.pins, vec!["foot", "mpv"]);
        assert!(e.toggle_pinned("a\nb").is_err());
        for i in 0..30 {
            assert_eq!(e.toggle_pinned(&format!("x{i}")), Ok(true));
        }
        assert!(e.toggle_pinned("de-trop").unwrap_err().contains("32"));
    }

    #[test]
    fn navigation_skips_separators() {
        let mut e = state();
        e.recent.clear();
        e.recent.push_back("mpv".into());
        let c = e.cases(); // thunar foot | mpv | lanceur
        assert_eq!(navigate(&c, 1, Key::Right), Some(3));
        assert_eq!(navigate(&c, 3, Key::Left), Some(1));
        assert_eq!(navigate(&c, 0, Key::Left), Some(0));
        assert_eq!(navigate(&c, 5, Key::Right), Some(5));
        assert_eq!(navigate(&c, 2, Key::End), Some(5));
        assert_eq!(navigate(&c, 4, Key::Start), Some(0));
        assert_eq!(navigate(&[], 0, Key::Right), None);
    }

    #[test]
    fn coquille_transient_windows() {
        assert!(transient("coquille-lanceur", false));
        assert!(transient("coquille-historique", false));
        assert!(!transient("coquille-reglages", true));
        assert!(!transient("thunar", false));
    }

    #[test]
    fn addresses_normalized() {
        assert_eq!(address("0x5a1b"), "5a1b");
        assert_eq!(address("5a1b"), "5a1b");
    }
}
