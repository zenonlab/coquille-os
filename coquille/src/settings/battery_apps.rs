//! Settings > Power > BATTERY USE PER APPLICATION (OS gap 2/21, 04/12/2026). Windows shows it over
//! 24 h thanks to a service that samples PERMANENTLY; here, by the operator's decision, nothing at rest:
//! - 🛑 OFF by default (switch `Switch::BatteryApps`, the core's door).
//! - 🛑 Sampled ONLY if: on AND Power section visible AND machine ON BATTERY (property
//!   `OnBattery` of the UPower daemon, documented for that). On mains: nothing is read. ⚠️ NEVER the battery state
//!   (`DisplayDevice.State`): UPower does not read it again when mains returns (measured 04/12, test_power: `online=1` in the
//!   kernel, « discharging » still 7 s later; route 60 red).
//! - Measure = processor time of each process of the user (core `processus`) between the first survey on
//!   battery and the last, grouped by program name; share of each program in the total. The processor
//!   is the biggest item we can attribute to a program without a hardware counter (Windows adds screen and
//!   network: known, not done). A process that dies during the window leaves the count (declared).
//! - 10 s timer alive only with the panel open on Power and the switch on; it reads the
//!   `OnBattery` property again (UPower, local), never /proc on mains.

use coquille_foundation::{failure, n_, tr};
use std::collections::HashMap;

use super::{Action, PieceSettings};
use crate::bus::WhichBus;
use crate::switches::Switch;
use crate::piece::Context;

/// Interval between two surveys with the panel open (declared time: `indécidable`, a program's use has no
/// event; panel closed = no timer).
pub const INTERVAL: std::time::Duration = std::time::Duration::from_secs(10);
/// Rows shown (the hungriest first; the rest is under 1 % in practice).
pub const LINES: usize = 8;

/// UPower daemon: its `OnBattery` property says « the machine runs on battery ».
pub const PATH_DAEMON: &str = "/org/freedesktop/UPower";
pub const IFACE_DAEMON: &str = "org.freedesktop.UPower";
/// 🛑 TRANSIENT listening to the mains ⇄ battery change (immediate stop when plugged in, never at the next tick):
/// set by `ba_enter`, removed by `ba_stop`. Never at startup: UPower also signals each percentage,
/// the shell would be woken at rest.
const RULE: &str = "type='signal',sender='org.freedesktop.UPower',path='/org/freedesktop/UPower',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged'";

/// Shares of each program between `start` (pid ⇒ ticks) and `fin` (the core's survey). PURE.
/// A pid absent from the start (started during the window) counts all its ticks; a counter that went back (reused pid)
/// too. Programs grouped by name; shares of the total; sorted, `LINES` at most, < 0.5 % omitted.
pub fn parts(start: &HashMap<u32, u64>, end: &[crate::process::Reading]) -> Vec<(String, f32)> {
    let mut by_name: HashMap<&str, u64> = HashMap::new();
    for (pid, name, tics, _) in end {
        let d = match start.get(pid) {
            Some(&before) if *tics >= before => tics - before,
            _ => *tics,
        };
        *by_name.entry(name.as_str()).or_default() += d;
    }
    let total: u64 = by_name.values().sum();
    if total == 0 {
        return Vec::new();
    }
    let mut v: Vec<(String, f32)> = by_name.into_iter().map(|(n, d)| (n.to_string(), d as f32 / total as f32)).filter(|(_, p)| *p >= 0.005).collect();
    v.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    v.truncate(LINES);
    v
}

/// Sentence under the list. PURE.
pub fn note(active: bool, battery: bool, lines: usize) -> &'static str {
    match (active, battery, lines) {
        (false, _, _) => tr!("Off: nothing is measured."),
        (true, false, _) => tr!("On mains power: nothing is measured."),
        (true, true, 0) => tr!("Measuring, since the panel opened…"),
        (true, true, _) => tr!("Processor share since the panel opened, on battery."),
    }
}

#[derive(Default)]
pub struct BatteryApps {
    timer: Option<slint::Timer>,
    /// `RULE` set on the system bus (to be removed).
    listening: bool,
    /// First survey on battery (pid ⇒ ticks); `None` = no window open.
    start: Option<HashMap<u32, u64>>,
    pub on_battery: bool,
    pub lines: Vec<(String, f32)>,
}

impl PieceSettings {
    /// Entering Power (or switch turned on inside): timer set if on, power source read at once
    /// (the survey follows in `ba_ac`).
    pub(super) fn ba_enter(&mut self, ctx: &mut Context) {
        self.ba_stop(ctx);
        if !Switch::BatteryApps.active() {
            return;
        }
        let t = slint::Timer::default();
        let e = ctx.sender();
        t.start(slint::TimerMode::Repeated, INTERVAL, move || e.send(Action::BaTick));
        self.ba.timer = Some(t);
        match ctx.dbus(WhichBus::System).and_then(|c| c.add_rule(RULE)) {
            Ok(()) => self.ba.listening = true,
            Err(e) => eprintln!("coquille: settings: battery per app: listening to UPower refused: {e}"),
        }
        self.ba_tic(ctx);
    }

    /// Leaving the section, panel closed or switch off: no more timer or listening, window forgotten.
    pub(super) fn ba_stop(&mut self, ctx: &mut Context) {
        if self.ba.listening {
            if let Err(e) = ctx.dbus(WhichBus::System).and_then(|c| c.remove_rule(RULE)) {
                eprintln!("coquille: settings: battery per app: listening to UPower not removed: {e}");
            }
        }
        self.ba = BatteryApps::default();
    }

    /// Timer tick: reads `OnBattery` again (UPower); the survey follows in `ba_ac`.
    pub(super) fn ba_tic(&mut self, ctx: &mut Context) {
        self.get_all(ctx, super::power::UPOWER, PATH_DAEMON, IFACE_DAEMON, super::Wait::OnBattery);
    }

    /// `OnBattery` received: on battery and timer alive ⇒ /proc survey; otherwise window closed again.
    pub(super) fn ba_ac(&mut self, on_battery: bool) {
        self.ba.on_battery = on_battery;
        if self.ba.timer.is_none() {
            return;
        }
        // Journal lines read by VM route 60 (survey done, window closed again on mains).
        if !self.ba.on_battery {
            if self.ba.start.take().is_some() {
                eprintln!("coquille: settings: battery per app: on mains, measurement stopped");
            }
            self.ba.lines.clear();
            return;
        }
        let r = crate::process::read_process(crate::process::uid());
        match &self.ba.start {
            None => {
                self.ba.start = Some(r.iter().map(|(p, _, t, _)| (*p, *t)).collect());
                eprintln!("coquille: settings: battery per app: on battery, measurement started");
            }
            Some(d) => {
                self.ba.lines = parts(d, &r);
                let head: Vec<String> = self.ba.lines.iter().take(3).map(|(n, p)| format!("{n} {}%", (p * 100.0).round())).collect();
                eprintln!("coquille: settings: battery per app: {}", head.join(", "));
            }
        }
    }

    pub(super) fn ba_toggle(&mut self, ctx: &mut Context) {
        let i = Switch::BatteryApps;
        if let Err(e) = i.set(!i.active()) {
            return self.say(failure("settings", n_!("The battery use setting could not be saved."), &e));
        }
        eprintln!("coquille: settings: battery usage per app {}", if i.active() { "on" } else { "off" });
        if i.active() {
            self.ba_enter(ctx);
        } else {
            self.ba_stop(ctx);
        }
        self.display();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn shares_grouped_by_program() {
        let start = HashMap::from([(1, 100), (2, 50), (3, 10)]);
        let end = vec![
            (1, "firefox".to_string(), 400, 1),
            (2, "firefox".to_string(), 150, 1),
            (3, "foot".to_string(), 110, 1),
            (4, "neuf".to_string(), 100, 1),
            (5, "infime".to_string(), 1, 1),
        ];
        let p = parts(&start, &end);
        assert_eq!(p.iter().map(|(n, _)| n.as_str()).collect::<Vec<_>>(), ["firefox", "foot", "neuf"], "< 0,5 % omis");
        assert!((p[0].1 - 400.0 / 601.0).abs() < 1e-6);
        assert!(parts(&start, &[(1, "x".into(), 100, 1)]).is_empty(), "no tick: nothing to show");
        assert_eq!(parts(&HashMap::from([(9, 500)]), &[(9, "recycle".into(), 20, 1)])[0].1, 1.0, "reused pid: ticks counted");
    }

    #[test]
    fn phrases() {
        assert_eq!(note(false, true, 3), "Off: nothing is measured.");
        assert_eq!(note(true, false, 3), "On mains power: nothing is measured.");
    }
}
