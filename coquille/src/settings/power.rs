//! Settings > Power (feature 4, 29/11/2026): energy profile, sleep, battery.
//! - Profiles = `power-profiles-daemon` (official repositories, 142 KiB), system bus `org.freedesktop.UPower.PowerProfile`,
//!   properties `ActiveProfile` (s, written by `Properties.Set`) and `Profiles` (aa{sv}, key « Profile »). Contract MEASURED
//!   in the VM (introspection, 29/11). Polkit `switch-profile`: `allow_active = yes` (no password).
//!   🛑 Daemon ACTIVATED ON DEMAND (D-Bus service file), NEVER at startup: 1.1 MiB PSS measured once started.
//!   At the shell's startup, it is woken ONLY if the saved profile is not « balanced » (it then puts it back
//!   in place): whoever keeps the balanced profile pays 0. Pareto law: table in the doc `coquille-power.md`.
//! - Sleep = `hypridle`: its config `~/.config/hypr/hypridle.conf` is WRITTEN WHOLE by `conf_hypridle` (SINGLE
//!   SOURCE: the repository's `hypridle.conf` MUST be its default output, test `repo_hypridle_generated`). 🛑 Never a
//!   `source =` towards a separate file: hyprlang refuses the WHOLE config if the file is missing (measured on 29/11).
//! - Batterie = UPower `DisplayDevice` (`IsPresent`, `Percentage`, `State`, `TimeToEmpty`, `TimeToFull`).
//!   Health = `Capacity` of each REAL battery (`EnumerateDevices`, then `GetAll` per device), worst one shown.
//! PURE and tested functions; D-Bus calls and files in `mod.rs`.

pub const PPD: &str = "org.freedesktop.UPower.PowerProfiles";
pub const PATH_PPD: &str = "/org/freedesktop/UPower/PowerProfiles";
pub const PATH_BATTERY: &str = "/org/freedesktop/UPower/devices/DisplayDevice";
pub const IFACE_DEVICE: &str = "org.freedesktop.UPower.Device";
/// UPower daemon object (`UPOWER_PATH`): `EnumerateDevices() -> ao` lists the REAL devices. 🛑 The battery HEALTH (`Capacity`) is read
/// on a real battery, NEVER on `DisplayDevice`: the composite device has no meaningful `Capacity` (UPower doc,
/// « DisplayDevice »: only Type, State, Percentage, Energy*, TimeTo*, IsPresent, IconName, WarningLevel).
/// UPower `Type` of a battery (enum UpDeviceKind: 2 = battery); `PowerSupply` = it powers THIS computer (a mouse or
/// headset battery is Type 5, 6…, and a UPS is 3: never counted as the laptop's health).
pub const TYPE_BATTERY: u32 = 2;
/// Below this capacity UPower's doc says the battery « should be renewed » (`Capacity` property, < 75%).
pub const HEALTH_RENEW: f64 = 75.0;
/// Profile saved by power-profiles-daemon (readable by all, measured: folder 755).
pub const STATE_PPD: &str = "/var/lib/power-profiles-daemon/state.ini";

/// Offered profiles, in Windows' order (the least hungry first). A profile the machine does not have is refused
/// by the daemon (error said in the user's language): the real list is read only if the daemon ALREADY runs (never woken
/// for a mere display).
pub const PROFILES: [&str; 3] = ["power-saver", "balanced", "performance"];
/// The daemon's profile when nothing is saved (its documented default): starting it for that is useless.
pub const PROFILE_DEFAULT: &str = "balanced";

/// State of the section, read again at each entry.
#[derive(Clone, Debug, PartialEq)]
pub struct Power {
    pub profile: String,
    /// Profiles the machine offers (daemon running); empty = `PROFILES` shown.
    pub profiles: Vec<String>,
    pub sleep: Sleep,
    pub battery: String,
    /// Battery health (UPower `Capacity`, % of the design capacity) of the computer's batteries, the WORST kept when
    /// there are several (`health_merge`); `None` = no battery of the computer read (desktop, UPower absent).
    pub health: Option<f64>,
    /// Firmware boot entries (`boot_choice::read`, read again at each entry and after each change).
    pub boot: crate::boot_choice::Boot,
    /// `demarrage.sh defaut …` running (its pid), at most one at a time.
    pub boot_pid: Option<u32>,
    /// Last refusal of the startup choice (empty = nothing to say).
    pub boot_message: String,
}

impl Default for Power {
    fn default() -> Self {
        Power { profile: PROFILE_DEFAULT.into(), profiles: Vec::new(), sleep: SLEEP_DEFAULT, battery: String::new(), health: None, boot: Default::default(), boot_pid: None, boot_message: String::new() }
    }
}

/// « System started by default » shown: the head of the firmware BootOrder.
pub fn boot_name(b: &crate::boot_choice::Boot) -> &'static str {
    if b.default_windows { "Windows" } else { "Linux" }
}

/// An arrow on the choice ⇒ argument of `demarrage.sh defaut` (two systems: either arrow switches).
pub fn boot_other(b: &crate::boot_choice::Boot) -> &'static str {
    if b.default_windows { "linux" } else { "windows" }
}

/// How `demarrage.sh defaut` ended.
#[derive(Debug, PartialEq, Eq)]
pub enum BootEnd {
    Done,
    /// pkexec 126 (password window cancelled) or 127 (not authorized).
    Cancelled,
    Failed,
}

pub fn boot_end(code: Option<i32>) -> BootEnd {
    match code {
        Some(0) => BootEnd::Done,
        Some(126 | 127) => BootEnd::Cancelled,
        _ => BootEnd::Failed,
    }
}

/// Capacity of one UPower device merged into the health shown: only a battery that powers the computer
/// (`Type` 2 and `PowerSupply`) with a capacity above 0 (0 = the driver does not know); several ⇒ the worst.
pub fn health_merge(now: Option<f64>, kind: u32, power_supply: bool, capacity: f64) -> Option<f64> {
    if kind != TYPE_BATTERY || !power_supply || capacity.is_nan() || capacity <= 0.0 {
        return now;
    }
    let c = capacity.min(100.0);
    Some(now.map_or(c, |n| n.min(c)))
}

/// Health sentence; empty when no battery of the computer was read (the line is then hidden).
pub fn text_health(health: Option<f64>) -> String {
    match health {
        None => String::new(),
        Some(h) if h < HEALTH_RENEW => trf!("Battery health: {}% of its original capacity. Consider replacing the battery.", h.round() as u32),
        Some(h) => trf!("Battery health: {}% of its original capacity.", h.round() as u32),
    }
}

impl Power {
    /// Profiles shown: the daemon's if it said them, otherwise the fixed list.
    pub fn shown(&self) -> Vec<String> {
        if self.profiles.is_empty() { PROFILES.iter().map(|p| p.to_string()).collect() } else { self.profiles.clone() }
    }
}

/// Delay of row `which` (0 lock, 1 screens, 2 sleep) shifted by one step; other index = unchanged.
pub fn offset(v: &Sleep, which: i32, direction: i32) -> Sleep {
    let mut n = *v;
    match which {
        0 => n.lock = delay_neighbor(v.lock, direction),
        1 => n.screen = delay_neighbor(v.screen, direction),
        2 => n.sleep = delay_neighbor(v.sleep, direction),
        _ => {}
    }
    n
}

/// Offered delays (seconds; 0 = never), like Windows and macOS: a few steps, never a free field.
pub const DELAYS: [u32; 9] = [0, 60, 120, 300, 600, 900, 1800, 3600, 7200];

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Sleep {
    /// Lock the session after (s, 0 = never).
    pub lock: u32,
    /// Turn the screens off after.
    pub screen: u32,
    /// Put the computer to sleep after.
    pub sleep: u32,
}

/// Factory settings (= the repository's `hypridle.conf`): lock 10 min, screens 15 min, sleep never (AI machine: a
/// long generation must not be cut by a sleep).
pub const SLEEP_DEFAULT: Sleep = Sleep { lock: 600, screen: 900, sleep: 0 };

use coquille_foundation::{tr, trf};
use crate::bus::hypr::{COMMAND_SCREENS_ON as SCREEN_ON, COMMAND_SCREENS_OFF as SCREEN_OFF};
const LOCK: &str = "loginctl lock-session";
const SUSPEND: &str = "systemctl suspend";

/// "10 min", "1 h", "2 h", "Never".
pub fn text_delay(s: u32) -> String {
    match s {
        0 => tr!("Never").into(),
        s if s % 3600 == 0 => trf!("{} h", s / 3600),
        s => trf!("{} min", s / 60),
    }
}

/// Neighbouring step in `DELAYS` (arrows), bounded at the ends; a value outside the steps starts from the closest step.
pub fn delay_neighbor(s: u32, direction: i32) -> u32 {
    let i = DELAYS.iter().enumerate().min_by_key(|(_, d)| d.abs_diff(s)).map_or(0, |(i, _)| i);
    DELAYS[(i as i64 + direction as i64).clamp(0, DELAYS.len() as i64 - 1) as usize]
}

/// `inhibit_sleep = 3`: the PC sleeps only once LOCKED. 🛑 Never left out: hypridle then guesses it from the word
/// « hyprlock » in `lock_cmd`, and the desktop shows at wake-up (31/12/2026, route 103).
/// WHOLE hypridle config. A delay at 0 = its listener is not written.
pub fn conf_hypridle(v: &Sleep) -> String {
    let mut s = format!(
        "# Sleep, written by Settings > Power (single source: coquille/src/settings/power.rs).\n\
         # Lock: {}, displays off: {}, sleep: {}. The displays come back on at the slightest gesture.\n\
         general {{\n  lock_cmd = /usr/lib/coquille/verrou.sh\n  inhibit_sleep = 3\n  before_sleep_cmd = {LOCK}\n}}\n",
        text_delay(v.lock),
        text_delay(v.screen),
        text_delay(v.sleep),
    );
    if v.lock > 0 {
        s += &format!("\nlistener {{\n  timeout = {}\n  on-timeout = {LOCK}\n}}\n", v.lock);
    }
    if v.screen > 0 {
        s += &format!("\nlistener {{\n  timeout = {}\n  on-timeout = {SCREEN_OFF}\n  on-resume = {SCREEN_ON}\n}}\n", v.screen);
    }
    if v.sleep > 0 {
        s += &format!("\nlistener {{\n  timeout = {}\n  on-timeout = {SUSPEND}\n}}\n", v.sleep);
    }
    s
}

/// Reads a hypridle config again: each listener is recognised by ITS command (lock, screen, sleep). Absent = 0.
pub fn read_hypridle(t: &str) -> Sleep {
    let mut v = Sleep { lock: 0, screen: 0, sleep: 0 };
    for bloc in t.split("listener").skip(1) {
        let delay = bloc.lines().find_map(|l| l.trim().strip_prefix("timeout =")).and_then(|x| x.trim().parse().ok()).unwrap_or(0);
        let action = bloc.lines().find_map(|l| l.trim().strip_prefix("on-timeout =")).map(str::trim).unwrap_or("");
        match action {
            LOCK => v.lock = delay,
            SCREEN_OFF => v.screen = delay,
            SUSPEND => v.sleep = delay,
            _ => {}
        }
    }
    v
}

/// Translated name of a power-profiles-daemon profile (unknown ⇒ its name).
pub fn name_profile(p: &str) -> String {
    match p {
        "power-saver" => tr!("Power saver").into(),
        "balanced" => tr!("Balanced").into(),
        "performance" => tr!("Performance").into(),
        p => p.into(),
    }
}

/// Profile saved in `state.ini`: key `Profile=` of the `[State]` section (form MEASURED on 29/11, ppd 0.30:
/// `[State]` battery_aware, PlatformDriver, Profile; `[Actions]` afterwards). A key of another section is ignored.
pub fn profile_saved(ini: &str) -> Option<String> {
    let mut inside_state = false;
    for l in ini.lines().map(str::trim) {
        if l.starts_with('[') {
            inside_state = l == "[State]";
        } else if let (true, Some(p)) = (inside_state, l.strip_prefix("Profile=")) {
            return Some(p.trim().to_string()).filter(|p| !p.is_empty());
        }
    }
    None
}

fn duration(s: i64) -> String {
    let m = (s.max(0) + 30) / 60;
    match (m / 60, m % 60) {
        (0, m) => trf!("{} min", m),
        (h, 0) => trf!("{} h", h),
        (h, m) => trf!("{} h {} min", h, format!("{m:02}")),
    }
}

/// Battery sentence (UPower `State`: 1 charging, 2 discharging, 3 empty, 4 full, 5 pending charge,
/// 6 pending discharge). Absent ⇒ « No battery: computer on mains power. »
pub fn text_battery(present: bool, percent: f64, state: u32, empty_inside: i64, full_inside: i64) -> String {
    if !present {
        return tr!("No battery: computer on mains power.").into();
    }
    let p = percent.round().clamp(0.0, 100.0) as u32;
    match state {
        1 if full_inside > 0 => trf!("{}%, charging, full in {}", p, duration(full_inside)),
        1 => trf!("{}%, charging", p),
        2 | 6 if empty_inside > 0 => trf!("{}%, on battery, {} left", p, duration(empty_inside)),
        2 | 6 => trf!("{}%, on battery", p),
        3 => trf!("{}%, empty", p),
        4 => trf!("{}%, full", p),
        _ => trf!("{}%, plugged in", p),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn startup_choice_switches_and_ends_by_code() {
        let w = crate::boot_choice::Boot { windows: true, default_windows: true };
        let l = crate::boot_choice::Boot { windows: true, default_windows: false };
        assert_eq!((boot_name(&w), boot_other(&w)), ("Windows", "linux"));
        assert_eq!((boot_name(&l), boot_other(&l)), ("Linux", "windows"));
        assert_eq!(boot_end(Some(0)), BootEnd::Done);
        assert_eq!(boot_end(Some(126)), BootEnd::Cancelled);
        assert_eq!(boot_end(Some(127)), BootEnd::Cancelled);
        assert_eq!(boot_end(Some(3)), BootEnd::Failed, "no entry");
        assert_eq!(boot_end(None), BootEnd::Failed, "killed");
    }

    #[test]
    fn repo_hypridle_generated() {
        // 🛑 SINGLE SOURCE: the shipped file MUST be the factory config generated here (otherwise two truths diverge).
        let repo = std::fs::read_to_string(crate::preview_memory::repo().join("hypridle.conf")).unwrap();
        assert_eq!(repo, conf_hypridle(&SLEEP_DEFAULT), "the repository's hypridle.conf ≠ conf_hypridle(SLEEP_DEFAULT)");
    }

    #[test]
    fn hypridle_go_back() {
        for v in [SLEEP_DEFAULT, Sleep { lock: 0, screen: 300, sleep: 3600 }, Sleep { lock: 60, screen: 0, sleep: 0 }] {
            assert_eq!(read_hypridle(&conf_hypridle(&v)), v);
        }
        assert!(!conf_hypridle(&SLEEP_DEFAULT).contains("suspend"), "sleep never = no sleep listener");
    }

    #[test]
    fn delays_translated_and_neighbors_bounded() {
        assert_eq!(text_delay(0), "Never");
        assert_eq!(text_delay(300), "5 min");
        assert_eq!(text_delay(7200), "2 h");
        assert_eq!(delay_neighbor(600, 1), 900);
        assert_eq!(delay_neighbor(0, -1), 0);
        assert_eq!(delay_neighbor(7200, 1), 7200);
        assert_eq!(delay_neighbor(700, -1), 300, "outside the steps: starts from the closest");
        let v = offset(&SLEEP_DEFAULT, 2, 1);
        assert_eq!((v.lock, v.screen, v.sleep), (600, 900, 60));
        assert_eq!(offset(&SLEEP_DEFAULT, 1, -1).screen, 600);
        assert_eq!(offset(&SLEEP_DEFAULT, 7, 1), SLEEP_DEFAULT);
        let mut a = Power::default();
        assert_eq!(a.shown().len(), 3);
        a.profiles = vec!["power-saver".into(), "balanced".into()];
        assert_eq!(a.shown().len(), 2);
    }

    #[test]
    fn profiles_translated_and_state_saved() {
        assert_eq!(name_profile("power-saver"), "Power saver");
        assert_eq!(name_profile("performance"), "Performance");
        // REAL file taken in the VM on 29/11 (ppd 0.30).
        let real = "[State]\nbattery_aware=true\nPlatformDriver=placeholder\nProfile=power-saver\n\n[Actions]\ntrickle_charge=true\n";
        assert_eq!(profile_saved(real).as_deref(), Some("power-saver"));
        assert_eq!(profile_saved("[Autre]\nProfile=performance\n[State]\n"), None, "key of another section ignored");
        assert_eq!(profile_saved("[State]\n"), None);
    }

    #[test]
    fn battery_en_french() {
        assert_eq!(text_battery(false, 0.0, 0, 0, 0), "No battery: computer on mains power.");
        assert_eq!(text_battery(true, 49.6, 2, 7800, 0), "50%, on battery, 2 h 10 min left");
        assert_eq!(text_battery(true, 80.0, 1, 0, 1200), "80%, charging, full in 20 min");
        assert_eq!(text_battery(true, 100.0, 4, 0, 0), "100%, full");
        assert_eq!(text_battery(true, 50.0, 2, 0, 0), "50%, on battery");
    }

    #[test]
    fn health_of_the_computer_batteries_only() {
        assert_eq!(health_merge(None, TYPE_BATTERY, true, 91.6), Some(91.6));
        assert_eq!(health_merge(None, 5, true, 50.0), None, "a mouse battery is not the computer's");
        assert_eq!(health_merge(None, TYPE_BATTERY, false, 50.0), None, "a battery that does not power the computer");
        assert_eq!(health_merge(None, TYPE_BATTERY, true, 0.0), None, "capacity 0 = unknown");
        assert_eq!(health_merge(Some(91.6), TYPE_BATTERY, true, 70.0), Some(70.0), "two batteries: the worst");
        assert_eq!(health_merge(Some(70.0), TYPE_BATTERY, true, 95.0), Some(70.0));
        assert_eq!(health_merge(None, TYPE_BATTERY, true, 104.0), Some(100.0), "bounded to 100");
        assert_eq!(text_health(None), "");
        assert_eq!(text_health(Some(91.6)), "Battery health: 92% of its original capacity.");
        assert_eq!(text_health(Some(74.4)), "Battery health: 74% of its original capacity. Consider replacing the battery.");
        assert_eq!(text_health(Some(75.0)), "Battery health: 75% of its original capacity.");
    }
}
