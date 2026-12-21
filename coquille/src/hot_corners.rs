//! CORE — GESTURE OF EACH HOT CORNER (OS gap, 08/12/2026; macOS « Hot Corners » lets each corner take a gesture or
//! « - », Windows has only « Show desktop » at the bottom-right). ONE door for the choice, shared by Settings
//! (writer, Settings > Wallpaper « HOT CORNERS ») and the corners piece (reader).
//! - ONE file `$XDG_CONFIG_HOME/coquille/hot-corners.conf`, lines `<corner> = <gesture>` (`top-left = nothing`).
//!   The SAME words are the values of the setting keys `hot-corner-<corner>` (`coquille reglage`): one vocabulary.
//! - Absent file, unreadable file or broken line ⇒ the DEFAULT of that corner (`DEFAULTS`, the behaviour shipped since
//!   29/11: top-left windows, top-right notifications, bottom-left launcher, bottom-right desktop). Never a half-read
//!   choice, never a guess.
//! - 🛑 CLOSED list `Gesture::ALL` = the existing gestures + `Nothing`. `Nothing` ⇒ the corners piece creates NO
//!   surface for that corner (0 memory, 0 event). Adding a gesture = a variant + its word + its label, nothing else;
//!   the gesture itself MUST be an existing door (corners/mod.rs `act`), never a 2nd implementation.
//! - 🛑 Read on the disk at each use, never kept in memory here: the corners piece reads it at its start and when
//!   Settings sends `Open { argument: REREAD }` after a change. Nothing polls.
//! - ⚠️ NEVER read or write `hot-corners.conf` outside of here (Settings and the corners piece call `load`/`save`).

use std::path::PathBuf;

use crate::n_;

/// `Ouvrir` argument addressed to the corners piece: read the choice again (sent by Settings after a change).
pub const REREAD: &str = "reread";

/// An OUTER corner of a screen.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Angle {
    TopLeft,
    TopRight,
    BottomLeft,
    BottomRight,
}

impl Angle {
    pub const ALL: [Angle; 4] = [Angle::TopLeft, Angle::TopRight, Angle::BottomLeft, Angle::BottomRight];

    /// Word of the file and of the setting key (`hot-corner-top-left`). ⚠️ DO NOT CHANGE a shipped word: a choice
    /// already written would fall back to its default.
    pub fn word(self) -> &'static str {
        match self {
            Angle::TopLeft => "top-left",
            Angle::TopRight => "top-right",
            Angle::BottomLeft => "bottom-left",
            Angle::BottomRight => "bottom-right",
        }
    }

    /// Position in `ALL` (index of `Choices`, `i` of the Settings action).
    pub fn index(self) -> usize {
        Angle::ALL.iter().position(|a| *a == self).unwrap_or(0)
    }
}

/// What a corner does.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Gesture {
    /// Windows overview (Super+Tab): GNOME « Activities », macOS « Mission Control ».
    Windows,
    /// Notification centre (Super+N): macOS « Notification Centre ».
    Notifications,
    /// Application launcher (Super): where Windows puts « Start ».
    Launcher,
    /// Show the desktop (Super+D): Windows' bottom-right corner.
    Desktop,
    /// No gesture: the corner has no surface at all (macOS « - »).
    Nothing,
}

impl Gesture {
    /// Order of the Settings arrows (‹ ›, around).
    pub const ALL: [Gesture; 5] = [Gesture::Windows, Gesture::Notifications, Gesture::Launcher, Gesture::Desktop, Gesture::Nothing];

    /// Word of the file and value of the setting key. ⚠️ DO NOT CHANGE a shipped word (choices and scripts).
    pub fn word(self) -> &'static str {
        match self {
            Gesture::Windows => "windows",
            Gesture::Notifications => "notifications",
            Gesture::Launcher => "launcher",
            Gesture::Desktop => "desktop",
            Gesture::Nothing => "nothing",
        }
    }

    pub fn from_word(w: &str) -> Option<Gesture> {
        Gesture::ALL.into_iter().find(|g| g.word() == w.trim())
    }

    /// English label shown by Settings, UNTRANSLATED here (`n_!`): the display site passes it through `translate`.
    pub fn label(self) -> &'static str {
        match self {
            Gesture::Windows => n_!("Windows overview"),
            Gesture::Notifications => n_!("Notification centre"),
            Gesture::Launcher => n_!("App launcher"),
            Gesture::Desktop => n_!("Show desktop"),
            Gesture::Nothing => n_!("Nothing"),
        }
    }

    /// Position in `ALL`.
    pub fn index(self) -> usize {
        Gesture::ALL.iter().position(|g| *g == self).unwrap_or(0)
    }
}

/// 🛑 Default gesture per corner (SINGLE table, the shipped behaviour of 29/11). Top-left = windows overview (GNOME),
/// bottom-right = desktop (Windows).
pub const DEFAULTS: [(Angle, Gesture); 4] = [
    (Angle::TopLeft, Gesture::Windows),
    (Angle::TopRight, Gesture::Notifications),
    (Angle::BottomLeft, Gesture::Launcher),
    (Angle::BottomRight, Gesture::Desktop),
];

pub fn default_gesture(a: Angle) -> Gesture {
    DEFAULTS.iter().find(|(x, _)| *x == a).map_or(Gesture::Nothing, |(_, g)| *g)
}

/// The gesture of each corner, indexed by `Angle::index`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Choices {
    gestures: [Gesture; 4],
}

impl Default for Choices {
    fn default() -> Self {
        Choices { gestures: Angle::ALL.map(default_gesture) }
    }
}

impl Choices {
    pub fn get(&self, a: Angle) -> Gesture {
        self.gestures[a.index()]
    }

    pub fn set(&mut self, a: Angle, g: Gesture) {
        self.gestures[a.index()] = g;
    }

    /// The corner's gesture moved by `steps` in `Gesture::ALL`, AROUND (‹ from the first = the last). A whole jump
    /// (`to - from`, the setting key) lands exactly on the asked gesture.
    pub fn neighbor(&mut self, a: Angle, steps: i32) {
        let n = Gesture::ALL.len() as i32;
        let i = (self.get(a).index() as i32 + steps).rem_euclid(n);
        self.set(a, Gesture::ALL[i as usize]);
    }
}

/// Reads the file's text; an unknown corner or gesture keeps that corner's default.
pub fn read(text: &str) -> Choices {
    let mut c = Choices::default();
    for (k, v) in text.lines().filter_map(|l| l.split_once('=')) {
        if let (Some(a), Some(g)) = (Angle::ALL.into_iter().find(|a| a.word() == k.trim()), Gesture::from_word(v)) {
            c.set(a, g);
        }
    }
    c
}

/// Content written for `c` (every corner, so the file says the whole choice).
pub fn text(c: &Choices) -> String {
    let mut t = String::from("# Hot corners: written by Settings > Wallpaper (windows|notifications|launcher|desktop|nothing).\n");
    for a in Angle::ALL {
        t.push_str(&format!("{} = {}\n", a.word(), c.get(a).word()));
    }
    t
}

fn path() -> Option<PathBuf> {
    Some(crate::xdg::config()?.join("coquille").join("hot-corners.conf"))
}

/// The choice, read on the disk at each call (absent ⇒ defaults).
pub fn load() -> Choices {
    path().and_then(|p| std::fs::read_to_string(p).ok()).map(|t| read(&t)).unwrap_or_default()
}

/// Writes the choice (atomic). Error = technical detail, said by the caller through `failure`.
pub fn save(c: &Choices) -> Result<(), String> {
    let p = path().ok_or_else(|| "neither XDG_CONFIG_HOME nor HOME: hot corners not saved".to_string())?;
    crate::files::write_atomic(&p, text(c).as_bytes())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn defaults_are_the_shipped_behaviour() {
        let c = Choices::default();
        assert_eq!(c.get(Angle::TopLeft), Gesture::Windows);
        assert_eq!(c.get(Angle::TopRight), Gesture::Notifications);
        assert_eq!(c.get(Angle::BottomLeft), Gesture::Launcher);
        assert_eq!(c.get(Angle::BottomRight), Gesture::Desktop);
        assert_eq!(read(""), c, "absent file = the shipped corners");
    }

    #[test]
    fn round_trip_and_broken_lines_keep_the_default() {
        let mut c = Choices::default();
        c.set(Angle::TopLeft, Gesture::Nothing);
        c.set(Angle::BottomRight, Gesture::Launcher);
        assert_eq!(read(&text(&c)), c);
        for g in Gesture::ALL {
            let mut one = Choices::default();
            one.set(Angle::TopRight, g);
            assert_eq!(read(&text(&one)).get(Angle::TopRight), g, "{g:?}");
            assert_eq!(Gesture::from_word(g.word()), Some(g));
        }
        let r = read("top-left = nothing\nbottom-right = fly\nmiddle = desktop\n");
        assert_eq!(r.get(Angle::TopLeft), Gesture::Nothing);
        assert_eq!(r.get(Angle::BottomRight), Gesture::Desktop, "an unknown gesture keeps the default");
        assert_eq!(r.get(Angle::TopRight), Gesture::Notifications);
    }

    #[test]
    fn neighbor_goes_around_and_a_jump_lands_on_the_asked_gesture() {
        let mut c = Choices::default();
        c.neighbor(Angle::TopLeft, -1);
        assert_eq!(c.get(Angle::TopLeft), Gesture::Nothing, "‹ from the first = the last");
        c.neighbor(Angle::TopLeft, 1);
        assert_eq!(c.get(Angle::TopLeft), Gesture::Windows);
        c.neighbor(Angle::BottomLeft, Gesture::Nothing.index() as i32 - Gesture::Launcher.index() as i32);
        assert_eq!(c.get(Angle::BottomLeft), Gesture::Nothing);
        assert_eq!(c.get(Angle::TopRight), Gesture::Notifications, "only the asked corner moves");
    }

    #[test]
    fn words_unique() {
        let w: std::collections::BTreeSet<_> = Gesture::ALL.iter().map(|g| g.word()).collect();
        assert_eq!(w.len(), Gesture::ALL.len());
        let a: std::collections::BTreeSet<_> = Angle::ALL.iter().map(|a| a.word()).collect();
        assert_eq!(a.len(), Angle::ALL.len());
    }
}
