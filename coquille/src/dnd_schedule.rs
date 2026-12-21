//! CORE — SCHEDULED « Do not disturb » (OS gap, 07/12/2026; Windows 11 « Turn on do not disturb automatically »,
//! macOS scheduled Focus). ONE door for its hours, shared by Settings (writer) and the notifications piece (reader).
//! - On/off = the switch `Switch::DndSchedule` (`switches.rs`, off by default: nothing changes at rest).
//! - Hours = ONE file `$XDG_CONFIG_HOME/coquille/ne-pas-deranger-heures.conf`, lines `debut = HH:MM` / `fin = HH:MM`
//!   (data, kept in French like the other files of the user). Absent or unreadable ⇒ `Hours::default()` (22:00-07:00).
//! - 🛑 Read again at EACH use, never kept in memory (rule of `switches.rs`): Settings writes, the notifications piece
//!   reads it on the core's ALIGNED minute (`Event::Minute`), never its own timer, never a loop.
//! - 🛑 The schedule only FLIPS the existing do-not-disturb at a BOUNDARY (`transition`): a manual change inside the
//!   window is kept until the next boundary, like Windows. NEVER force the state at every minute (the user could not
//!   turn it off at 23:00), NEVER compare `minute == start` (a minute missed by a sleep would skip the boundary).
//! - ⚠️ NEVER read or write `ne-pas-deranger-heures.conf` outside of here.

use std::path::PathBuf;

/// Step of the « ‹ 22:00 › » choosers of Settings, in minutes.
pub const STEP_MINUTES: u32 = 30;
const DAY: u32 = 24 * 60;

/// Start and end of the window, in minutes since midnight (local time). `end < start` = the window crosses midnight.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Hours {
    pub start: u32,
    pub end: u32,
}

impl Default for Hours {
    fn default() -> Self {
        Hours { start: 22 * 60, end: 7 * 60 }
    }
}

use crate::hour::{hhmm, minutes_of as minutes};

/// Reads the file's text; a missing or broken line keeps its default (never a half-read window).
pub fn read(text: &str) -> Hours {
    let mut h = Hours::default();
    for (k, v) in text.lines().filter_map(|l| l.split_once('=')) {
        match (k.trim(), minutes(v)) {
            ("debut", Some(m)) => h.start = m,
            ("fin", Some(m)) => h.end = m,
            _ => {}
        }
    }
    h
}

pub fn text(h: &Hours) -> String {
    format!("# Scheduled do not disturb: written by Settings > Notifications.\ndebut = {}\nfin = {}\n", hhmm(h.start), hhmm(h.end))
}

/// Inside the window at `minute` (0..1440)? Start included, end excluded; `start == end` = an empty window.
pub fn active_at(h: &Hours, minute: u32) -> bool {
    let m = minute % DAY;
    match h.start.cmp(&h.end) {
        std::cmp::Ordering::Less => h.start <= m && m < h.end,
        std::cmp::Ordering::Greater => m >= h.start || m < h.end,
        std::cmp::Ordering::Equal => false,
    }
}

/// What the notifications piece does when the schedule says `now` and said `last` at its previous look (`None` =
/// first look, or schedule just turned on): `Some(b)` = set do-not-disturb to `b`; `None` = leave it as it is.
/// First look INSIDE the window ⇒ on (session opened at 23:00); first look outside ⇒ nothing (a manual « on »
/// stays). Then only a CHANGE of side flips it (boundary crossed, even across a sleep).
pub fn transition(last: Option<bool>, now: bool) -> Option<bool> {
    match last {
        None => now.then_some(true),
        Some(l) if l != now => Some(now),
        Some(_) => None,
    }
}

/// A time moved by one step, around the clock (`direction` -1 / +1).
pub fn offset(m: u32, direction: i32) -> u32 {
    crate::hour::step(m, direction, STEP_MINUTES)
}

/// Minutes since local midnight, now.
pub fn minute_now() -> u32 {
    use chrono::Timelike;
    let t = chrono::Local::now();
    t.hour() * 60 + t.minute()
}

fn path() -> Option<PathBuf> {
    Some(crate::xdg::config()?.join("coquille").join("ne-pas-deranger-heures.conf"))
}

/// The hours, read on the disk at each call.
pub fn load() -> Hours {
    path().and_then(|p| std::fs::read_to_string(p).ok()).map(|t| read(&t)).unwrap_or_default()
}

/// Writes the hours (atomic). Error = technical detail, said by the caller through `failure`.
pub fn save(h: &Hours) -> Result<(), String> {
    let p = path().ok_or_else(|| "neither XDG_CONFIG_HOME nor HOME: hours not saved".to_string())?;
    crate::files::write_atomic(&p, text(h).as_bytes())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn read_write_round_trip_and_defaults() {
        for h in [Hours::default(), Hours { start: 13 * 60 + 30, end: 14 * 60 }, Hours { start: 0, end: 23 * 60 + 30 }] {
            assert_eq!(read(&text(&h)), h);
        }
        assert_eq!(read(""), Hours::default(), "absent file = 22:00-07:00");
        assert_eq!(read("debut = 25:00\nfin = 06:30"), Hours { start: 22 * 60, end: 6 * 60 + 30 }, "a broken line keeps its default");
        assert_eq!(hhmm(7 * 60 + 5), "07:05");
    }

    #[test]
    fn window_across_midnight_and_inside_a_day() {
        let night = Hours::default();
        assert!(active_at(&night, 22 * 60), "start included");
        assert!(active_at(&night, 23 * 60 + 59));
        assert!(active_at(&night, 0));
        assert!(active_at(&night, 6 * 60 + 59));
        assert!(!active_at(&night, 7 * 60), "end excluded");
        assert!(!active_at(&night, 12 * 60));
        let lunch = Hours { start: 12 * 60, end: 14 * 60 };
        assert!(active_at(&lunch, 13 * 60));
        assert!(!active_at(&lunch, 11 * 60 + 59));
        assert!(!active_at(&lunch, 14 * 60));
        assert!(!active_at(&Hours { start: 600, end: 600 }, 600), "start == end = empty window");
    }

    #[test]
    fn only_a_boundary_flips_the_state() {
        assert_eq!(transition(None, true), Some(true), "session opened inside the window");
        assert_eq!(transition(None, false), None, "first look outside: a manual « on » stays");
        assert_eq!(transition(Some(false), true), Some(true), "start crossed");
        assert_eq!(transition(Some(true), false), Some(false), "end crossed");
        assert_eq!(transition(Some(true), true), None, "inside: a manual « off » stays");
        assert_eq!(transition(Some(false), false), None);
    }

    #[test]
    fn step_wraps_around_the_clock() {
        assert_eq!(offset(23 * 60 + 30, 1), 0);
        assert_eq!(offset(0, -1), 23 * 60 + 30);
        assert_eq!(offset(600, 5), 630, "a direction counts as one step");
    }
}
