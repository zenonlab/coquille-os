//! Time and date in the session's language (PURE functions, tested). SOCLE (29/11: moved up from the bar, shared
//! with Settings > Date and language; a piece never imports another). The clock (12/24 h) is the system's regional
//! format (`sizes::Formats`, LC_TIME), never written here.
//! ⚠️ DO NOT go through chrono's locale (`unstable-locales`): it pulls the `pure-rust-locales` library, forbidden
//! (rule « a feature adds no library »). Twelve months and seven days fit here, translated by the catalogue; the
//! word order of a full date is the catalogue's too (one template per language, never a glued sentence).

use crate::{n_, trf};
use chrono::{Datelike, Timelike};

const DAYS: [&str; 7] = [n_!("Monday"), n_!("Tuesday"), n_!("Wednesday"), n_!("Thursday"), n_!("Friday"), n_!("Saturday"), n_!("Sunday")];
const MONTH: [&str; 12] = [
    n_!("January"),
    n_!("February"),
    n_!("March"),
    n_!("April"),
    n_!("May"),
    n_!("June"),
    n_!("July"),
    n_!("August"),
    n_!("September"),
    n_!("October"),
    n_!("November"),
    n_!("December"),
];

/// « 09:05 », « 09:05 AM »: the regional clock of the system (`sizes::Formats`).
pub fn hour(h: u32, m: u32) -> String {
    crate::sizes::formats().clock(h, m)
}

/// « HH:MM » of a FILE (hyprsunset, scheduled do not disturb) ⇒ minutes since midnight; anything else ⇒ `None`.
/// ONE copy for every reader of a time of day written on disk (night light, do-not-disturb schedule).
pub fn minutes_of(t: &str) -> Option<u32> {
    let (h, m) = t.trim().split_once(':')?;
    let (h, m): (u32, u32) = (h.trim().parse().ok()?, m.trim().parse().ok()?);
    (h < 24 && m < 60).then_some(h * 60 + m)
}

/// Minutes since midnight ⇒ « HH:MM » 24 h, the format WRITTEN in a file (never shown as is: the screen uses `hour`).
pub fn hhmm(m: u32) -> String {
    format!("{:02}:{:02}", m / 60 % 24, m % 60)
}

/// A time of day moved by ONE step of `step` minutes around the clock (`direction` -1 / +1; its sign only counts).
pub fn step(m: u32, direction: i32, step: u32) -> u32 {
    (m as i32 + direction.signum() * step as i32).rem_euclid(24 * 60) as u32
}

/// "Saturday, November 28, 2026"; the first of the month has its own template (French writes « 1er », never « 01 »).
/// `day_week`: 0 = Monday; `month`: 1 to 12. Out of bounds ⇒ empty string (never a panic in the bar).
pub fn date_long(day_week: u32, day: u32, month: u32, year: i32) -> String {
    let (Some(j), Some(m)) = (DAYS.get(day_week as usize), MONTH.get((month as usize).wrapping_sub(1))) else {
        return String::new();
    };
    let (j, m) = (crate::i18n::translate(j), crate::i18n::translate(m));
    if day == 1 { trf!("{}, {} 1, {}", j, m, year) } else { trf!("{}, {} {}, {}", j, m, day, year) }
}

/// (heure, date) de maintenant, heure locale.
pub fn now() -> (String, String) {
    let t = chrono::Local::now();
    (hour(t.hour(), t.minute()), date_long(t.weekday().num_days_from_monday(), t.day(), t.month(), t.year()))
}

/// "Monday, November 30, 2026 at 01:05" from UNIX seconds (local time); out of range ⇒ empty string.
pub fn moment(seconds: i64) -> String {
    use chrono::TimeZone as _;
    let Some(t) = chrono::Local.timestamp_opt(seconds, 0).single() else { return String::new() };
    trf!("{} at {}", date_long(t.weekday().num_days_from_monday(), t.day(), t.month(), t.year()), hour(t.hour(), t.minute()))
}

/// Timestamp for a file name (« 2026-11-30 01-05-33 », local time: sorting = chronological order, no « : »).
pub fn timestamp_file() -> String {
    chrono::Local::now().format("%Y-%m-%d %H-%M-%S").to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sortable_timestamp_without_colons() {
        let h = timestamp_file();
        assert_eq!(h.len(), 19, "{h}");
        assert!(!h.contains(':') && h.starts_with("20"), "{h}");
    }

    #[test]
    fn moment_readable() {
        let m = moment(1_795_998_516);
        assert!(m.contains(", 2026 at ") && m.len() > 20, "{m}");
        assert_eq!(moment(i64::MAX), "");
    }

    #[test]
    fn hour_on_two_digits() {
        assert_eq!(hour(9, 5), "09:05");
        assert_eq!(hour(23, 59), "23:59");
    }

    #[test]
    fn long_date_by_template() {
        assert_eq!(date_long(5, 28, 11, 2026), "Saturday, November 28, 2026");
        assert_eq!(date_long(0, 1, 12, 2025), "Monday, December 1, 2025");
        assert_eq!(date_long(6, 15, 8, 2027), "Sunday, August 15, 2027");
        assert_eq!(date_long(2, 3, 2, 2027), "Wednesday, February 3, 2027");
    }

    #[test]
    fn out_of_bounds_empty_without_panic() {
        assert_eq!(date_long(7, 1, 1, 2026), "");
        assert_eq!(date_long(0, 1, 0, 2026), "");
        assert_eq!(date_long(0, 1, 13, 2026), "");
    }

    /// The 12 months and 7 days are all reachable (no hole in the tables).
    #[test]
    fn tables_complete() {
        for m in 1..=12 {
            assert!(!date_long(0, 2, m, 2026).is_empty());
        }
        for j in 0..7 {
            assert!(!date_long(j, 2, 1, 2026).is_empty());
        }
    }
}
