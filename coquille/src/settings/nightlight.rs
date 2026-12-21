//! Settings > Displays > Night light (function 16, 01/12/2026; PURE, tested). Engine = hyprsunset (official repository), already
//! started with the session; contract READ in its official doc (wiki.hypr.land, hyprsunset page, 01/12/2026): file
//! `~/.config/hypr/hyprsunset.conf`, blocks `profile { time = HH:MM ; temperature = N | identity = true }`; the profile
//! whose time has passed applies. The best of both: adjustable schedule (Windows 11) + adjustable warmth (macOS).
//! 🛑 Written by Settings ALONE (the repository only sets a first version); hyprsunset is RESTARTED to read it again
//! (no reload documented). Off = a single `identity` profile (normal colours all day).

pub const FILE: &str = "hypr/hyprsunset.conf";
/// Offered warmths (kelvins; lower = warmer). 6000 = hyprsunset's default, almost neutral.
pub const WARMTHS: [u32; 6] = [3000, 3500, 4000, 4500, 5000, 5500];
pub const STEP_MINUTES: i32 = 30;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Nightlight {
    pub scheduled: bool,
    /// Minutes depuis minuit.
    pub start: u32,
    pub end: u32,
    pub warmth: u32,
}

impl Default for Nightlight {
    fn default() -> Self {
        Nightlight { scheduled: true, start: 20 * 60 + 30, end: 7 * 60, warmth: 4500 }
    }
}

/// The socle's reader of a time written in a file (one copy, shared with the do-not-disturb schedule).
fn minutes(t: &str) -> Option<u32> {
    crate::hour::minutes_of(t)
}

pub fn hour(m: u32) -> String {
    crate::hour::hhmm(m)
}

/// Reads the profiles. A temperature profile ⇒ scheduled (start = its time, warmth); an `identity` profile = end.
/// No temperature profile ⇒ off (default schedule and warmth, offered if turned back on).
pub fn read(conf: &str) -> Nightlight {
    let mut v = Nightlight { scheduled: false, ..Default::default() };
    let (mut end, mut warm) = (None, None);
    for bloc in conf.split("profile").skip(1) {
        let body = bloc.split('}').next().unwrap_or("");
        let field = |n: &str| body.lines().find_map(|l| l.split('#').next().and_then(|l| l.trim().strip_prefix(n)).map(|r| r.trim_start().trim_start_matches('=').trim().to_string()));
        let Some(t) = field("time").and_then(|t| minutes(&t)) else { continue };
        if field("identity").as_deref() == Some("true") {
            end.get_or_insert(t);
        } else if let Some(k) = field("temperature").and_then(|k| k.parse::<u32>().ok()) {
            warm.get_or_insert((t, k));
        }
    }
    if let Some((t, k)) = warm {
        v = Nightlight { scheduled: true, start: t, warmth: k, end: end.unwrap_or(v.end) };
    }
    v
}

pub fn write(v: &Nightlight) -> String {
    let head = "# Night light: written by Settings > Displays of the shell (hyprsunset profiles, wiki.hypr.land).\n";
    if !v.scheduled {
        return format!("{head}profile {{\n  time = 00:00\n  identity = true\n}}\n");
    }
    format!(
        "{head}profile {{\n  time = {}\n  identity = true\n}}\n\nprofile {{\n  time = {}\n  temperature = {}\n}}\n",
        hour(v.end),
        hour(v.start),
        v.warmth
    )
}

/// Time moved by one step (30 min), wrapping around the clock.
pub fn offset(m: u32, direction: i32) -> u32 {
    crate::hour::step(m, direction, STEP_MINUTES as u32)
}

/// Neighbouring warmth in `WARMTHS` (sens -1 = warmer, +1 = cooler), bounded.
pub fn warmth_neighbor(k: u32, direction: i32) -> u32 {
    let i = WARMTHS.iter().position(|c| *c >= k).unwrap_or(WARMTHS.len() - 1) as i32;
    WARMTHS[(i + direction.signum()).clamp(0, WARMTHS.len() as i32 - 1) as usize]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn repo_conf_and_round_trip() {
        let repo = std::fs::read_to_string(crate::preview_memory::repo().join("hyprsunset.conf")).expect("the repository's hyprsunset.conf");
        assert_eq!(read(&repo), Nightlight::default(), "the configuration set by the repository = the default setting");
        for v in [Nightlight::default(), Nightlight { scheduled: true, start: 22 * 60, end: 6 * 60 + 30, warmth: 3000 }] {
            assert_eq!(read(&write(&v)), v);
        }
        let off = Nightlight { scheduled: false, ..Default::default() };
        assert_eq!(read(&write(&off)), off);
        assert!(!write(&off).contains("temperature"), "off: no temperature profile");
    }

    #[test]
    fn step_and_bounds() {
        assert_eq!(hour(offset(23 * 60 + 30, 1)), "00:00");
        assert_eq!(hour(offset(0, -1)), "23:30");
        assert_eq!(warmth_neighbor(4500, -1), 4000);
        assert_eq!(warmth_neighbor(3000, -1), 3000);
        assert_eq!(warmth_neighbor(5500, 1), 5500);
        assert_eq!(warmth_neighbor(4200, 1), 5000, "value outside the list: the neighbour above the closest");
    }
}
