//! Screen BRIGHTNESS (OS gap, 08/12/2026): Windows « Brightness » slider, macOS brightness keys. ONE copy in the
//! foundation: Settings > Displays (slider per screen) and the gauge (`luminosite:+5|-5`, brightness keys) both use it.
//! Two backends, chosen per screen, nothing running at rest (a program is started only on a change or a reading):
//! - external screen = DDC/CI VCP feature 0x10 through `ddcutil` (`detect --brief` maps an I2C bus to the DRM
//!   connector, the name Hyprland gives the screen: « card1-DP-1 » ⇒ « DP-1 »);
//! - laptop panel = the kernel backlight through `brightnessctl` (logind's SetBrightness: no root, no udev rule).
//! 🛑 Every function here is PURE (text in, text out): the launches go through `Context::launch_reading`, never a
//! `Command` (programs::PROGRAMS filters them). Values are PERCENT for the user, the device's raw scale inside.

/// Where the brightness of one screen is set.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Backend {
    /// DDC/CI over this I2C bus number (`/dev/i2c-N`).
    Ddc(u32),
    /// Kernel backlight device (`/sys/class/backlight/<name>`).
    Backlight(String),
}

/// `ddcutil detect --brief` ⇒ (Hyprland screen name, I2C bus). The connector line « DRM connector: card1-DP-1 »
/// loses its card prefix (Hyprland names the output « DP-1 »). A display without a connector line is skipped.
pub fn ddc_buses(detect: &str) -> Vec<(String, u32)> {
    let mut out = Vec::new();
    let mut bus: Option<u32> = None;
    for l in detect.lines().map(str::trim) {
        if l.starts_with("Display ") || l.starts_with("Invalid display") {
            bus = None;
        } else if let Some(r) = l.strip_prefix("I2C bus:") {
            bus = r.trim().strip_prefix("/dev/i2c-").and_then(|n| n.parse().ok());
        } else if let Some(r) = l.strip_prefix("DRM connector:") {
            let c = r.trim();
            let name = c.split_once('-').filter(|(card, _)| card.starts_with("card")).map_or(c, |(_, n)| n);
            if let Some(b) = bus.take() {
                out.push((name.to_string(), b));
            }
        }
    }
    out
}

/// `ddcutil getvcp 10 --brief` ⇒ (current, max). Answer form: « VCP 10 C 50 100 » (C = continuous feature).
pub fn ddc_reading(text: &str) -> Option<(u32, u32)> {
    let l = text.lines().find(|l| l.starts_with("VCP 10 "))?;
    let w: Vec<&str> = l.split_whitespace().collect();
    match w.as_slice() {
        ["VCP", "10", "C", cur, max] => Some((cur.parse().ok()?, max.parse().ok()?)),
        _ => None,
    }
}

/// `brightnessctl -m -c backlight info` ⇒ (device, current, max). Machine form: « intel_backlight,backlight,240,25%,960 ».
pub fn backlight_reading(text: &str) -> Option<(String, u32, u32)> {
    let f: Vec<&str> = text.lines().next()?.split(',').collect();
    match f.as_slice() {
        [name, "backlight", cur, _, max] => Some((name.to_string(), cur.parse().ok()?, max.parse().ok()?)),
        _ => None,
    }
}

/// Raw value ⇒ percent shown (rounded, 0 when the device says max 0).
pub fn percent(cur: u32, max: u32) -> u32 {
    if max == 0 { 0 } else { ((u64::from(cur.min(max)) * 100 + u64::from(max) / 2) / u64::from(max)) as u32 }
}

/// Percent asked ⇒ raw value of the device (bounded 0..=100 %).
pub fn raw(percent: u32, max: u32) -> u32 {
    ((u64::from(percent.min(100)) * u64::from(max) + 50) / 100) as u32
}

/// A step of the keys or the gauge (`luminosite:+5`): percent after the step, bounded. 🛑 Never 0 on a step down: a
/// black panel is « off », Windows keeps a floor too (the user would lose the screen to a key press).
pub fn stepped(percent: u32, delta: i32) -> u32 {
    (percent as i32 + delta).clamp(1, 100) as u32
}

/// Command that SETS a percent on a backend (argv for `Context::launch`).
pub fn argv_set(b: &Backend, percent: u32, max: u32) -> Vec<String> {
    match b {
        Backend::Ddc(bus) => ["ddcutil", "--bus", &bus.to_string(), "--noverify", "setvcp", "10", &raw(percent, max).to_string()].map(String::from).to_vec(),
        Backend::Backlight(dev) => ["brightnessctl", "-q", "-d", dev, "set", &raw(percent, max).to_string()].map(String::from).to_vec(),
    }
}

/// Command that READS a backend (its answer goes to `ddc_reading` / `backlight_reading`).
pub fn argv_read(b: &Backend) -> Vec<String> {
    match b {
        Backend::Ddc(bus) => ["ddcutil", "--bus", &bus.to_string(), "getvcp", "10", "--brief"].map(String::from).to_vec(),
        Backend::Backlight(dev) => ["brightnessctl", "-m", "-d", dev, "info"].map(String::from).to_vec(),
    }
}

/// The backend of a screen: its DDC bus when ddcutil found it, else the laptop panel (eDP/LVDS) on the backlight.
/// `None` = no way to set it (the VM's virtual screens): Settings then says so instead of a dead slider.
pub fn backend_of(screen: &str, ddc: &[(String, u32)], backlight: Option<&str>) -> Option<Backend> {
    if let Some((_, b)) = ddc.iter().find(|(n, _)| n == screen) {
        return Some(Backend::Ddc(*b));
    }
    let panel = screen.starts_with("eDP") || screen.starts_with("LVDS") || screen.starts_with("DSI");
    backlight.filter(|_| panel).map(|d| Backend::Backlight(d.to_string()))
}

/// What the foundation is running for the brightness (one program at a time, in order).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Task {
    /// `ddcutil detect --brief`: which screen is on which I2C bus.
    Detect,
    /// `brightnessctl -m -c backlight info`: the laptop panel, if any.
    Panel,
    /// Read the current value of a screen.
    Read(String),
    /// Set a screen to a percent.
    Set(String, u32),
}

/// One screen whose brightness can be set.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Screen {
    pub name: String,
    pub backend: Backend,
    /// Device scale (DDC max, backlight max); 0 until read.
    pub max: u32,
    /// Percent shown; `None` until read.
    pub percent: Option<u32>,
}

/// Brightness of every screen, read and set by ONE queue of short programs (nothing runs at rest). SINGLE COPY:
/// the gauge (keys) and Settings > Displays (slider) each own one, never a copy of this logic (guard 90).
/// ⚠️ The queue is ORDERED: Detect and Panel first, then the reads they reveal, then the sets asked meanwhile
/// (a key pressed before the probe ended is not lost, it waits for the screen to be known).
#[derive(Default)]
pub struct State {
    pub screens: Vec<Screen>,
    probed: bool,
    ddc: Vec<(String, u32)>,
    panel: Option<String>,
    queue: std::collections::VecDeque<Task>,
    running: Option<crate::output::Launch<Task>>,
    /// Key step asked before its screen was read (screen, delta).
    pending: Option<(String, i32)>,
}

/// Cap of a reading (`detect` of 6 screens ≈ 1 KiB).
const CAP: usize = 16 * 1024;

impl State {
    /// Starts the probe once (first key, first entry in Settings). `screens` = Hyprland's output names.
    pub fn probe(&mut self, ctx: &mut crate::piece::Context, token: u64) {
        if !self.probed {
            self.probed = true;
            self.queue.extend([Task::Detect, Task::Panel]);
            self.next(ctx, token);
        }
    }

    /// Probe done and nothing running: the screen list is final.
    pub fn ready(&self) -> bool {
        self.probed && self.running.is_none() && self.queue.is_empty()
    }

    /// Ask a percent on a screen (slider). Known screen ⇒ queued now; probe running ⇒ queued after it.
    pub fn set(&mut self, ctx: &mut crate::piece::Context, token: u64, screen: &str, percent: u32) {
        let p = percent.min(100);
        // A newer set replaces the older one still waiting (a dragged slider sends many).
        self.queue.retain(|t| !matches!(t, Task::Set(n, _) if n == screen));
        self.queue.push_back(Task::Set(screen.to_string(), p));
        if let Some(s) = self.screens.iter_mut().find(|s| s.name == screen) {
            s.percent = Some(p);
        }
        self.probe(ctx, token);
        self.next(ctx, token);
    }

    /// A key step on a screen. Not read yet => kept and applied right after its reading (the first key press of the
    /// session is not lost). Returns the percent it will have, `None` while unknown.
    pub fn step(&mut self, ctx: &mut crate::piece::Context, token: u64, screen: &str, delta: i32) -> Option<u32> {
        match self.screens.iter().find(|s| s.name == screen).and_then(|s| s.percent) {
            Some(now) => {
                let p = stepped(now, delta);
                self.set(ctx, token, screen, p);
                Some(p)
            }
            // Probe over and still no percent: no DDC/CI, no backlight (VM), or its reading failed. Said, never kept
            // (a pending step would wait forever: nothing reads this screen again).
            None if self.ready() => {
                eprintln!("coquille: brightness: {screen} has no brightness control");
                None
            }
            None => {
                self.pending = Some((screen.to_string(), delta));
                self.probe(ctx, token);
                None
            }
        }
    }

    /// Percent of a screen, once read.
    pub fn percent_of(&self, screen: &str) -> Option<u32> {
        self.screens.iter().find(|s| s.name == screen)?.percent
    }

    /// What Settings > Displays shows for a screen (`LineScreen.brightness`): its percent once read, `-2` while the
    /// probe or a reading still runs (« Reading the brightness… »), `-1` = no control (no DDC/CI, no backlight, or
    /// its reading failed). 🛑 The two codes are the ui.slint contract: never another negative value.
    pub fn brightness_level(&self, screen: &str) -> i32 {
        match self.percent_of(screen) {
            Some(p) => p.min(100) as i32,
            None if !self.ready() => -2,
            None => -1,
        }
    }

    /// `Event::Fd` of `token`: reads what is ready.
    pub fn readable(&mut self, ctx: &mut crate::piece::Context) {
        if let Some(l) = self.running.as_mut() {
            l.read(ctx);
        }
    }

    /// `Event::ProcessFinished`: `true` = it was ours and the screen list or a percent changed.
    pub fn finished(&mut self, ctx: &mut crate::piece::Context, token: u64, pid: u32, code: Option<i32>) -> bool {
        if self.running.as_ref().is_none_or(|l| l.pid != pid) {
            return false;
        }
        let Some(mut l) = self.running.take() else { return false };
        l.finish(code, ctx);
        let ok = code == Some(0);
        match l.task {
            Task::Detect => self.ddc = if ok { ddc_buses(&l.text) } else { Vec::new() },
            Task::Panel => self.panel = backlight_reading(&l.text).filter(|_| ok).map(|(d, _, _)| d),
            Task::Read(ref n) => {
                let r = match self.screens.iter().find(|s| &s.name == n).map(|s| &s.backend) {
                    Some(Backend::Ddc(_)) => ddc_reading(&l.text),
                    _ => backlight_reading(&l.text).map(|(_, c, m)| (c, m)),
                };
                if let Some(s) = self.screens.iter_mut().find(|s| &s.name == n) {
                    match r.filter(|_| ok) {
                        Some((c, m)) => {
                            s.max = m;
                            s.percent = Some(percent(c, m));
                            if let Some((_, d)) = self.pending.take_if(|(p, _)| p == n) {
                                let p = stepped(percent(c, m), d);
                                s.percent = Some(p);
                                self.queue.push_front(Task::Set(n.clone(), p));
                            }
                        }
                        None => eprintln!("coquille: brightness: reading of {n} failed ({})", l.text.trim()),
                    }
                }
            }
            Task::Set(ref n, _) if !ok => eprintln!("coquille: brightness: setting {n} failed ({})", l.text.trim()),
            Task::Set(..) => {}
        }
        if matches!(l.task, Task::Panel) {
            self.discover(ctx);
        }
        self.next(ctx, token);
        true
    }

    /// After Detect and Panel: one `Screen` per Hyprland output that has a backend, each read first.
    fn discover(&mut self, ctx: &mut crate::piece::Context) {
        let names: Vec<String> = ctx.screens_hypr(crate::piece::Which::Lit).map(|v| v.into_iter().map(|m| m.name).collect()).unwrap_or_default();
        self.screens = names
            .into_iter()
            .filter_map(|n| backend_of(&n, &self.ddc, self.panel.as_deref()).map(|backend| Screen { name: n, backend, max: 0, percent: None }))
            .collect();
        // A key pressed during the probe on a screen without control: said once here, the step is dropped.
        if let Some((n, _)) = self.pending.take_if(|(n, _)| !self.screens.iter().any(|s| s.name == **n)) {
            eprintln!("coquille: brightness: {n} has no brightness control");
        }
        // Reads go BEFORE the sets asked during the probe (a set needs the device's max).
        for s in self.screens.iter().rev() {
            self.queue.push_front(Task::Read(s.name.clone()));
        }
    }

    /// Starts the next task if none runs. A set on an unknown or unread screen is dropped (said in the journal).
    fn next(&mut self, ctx: &mut crate::piece::Context, token: u64) {
        while self.running.is_none() {
            let Some(t) = self.queue.pop_front() else { return };
            let argv = match &t {
                Task::Detect => ["ddcutil", "detect", "--brief"].map(String::from).to_vec(),
                Task::Panel => ["brightnessctl", "-m", "-c", "backlight", "info"].map(String::from).to_vec(),
                Task::Read(n) | Task::Set(n, _) => {
                    let Some(s) = self.screens.iter().find(|s| &s.name == n) else {
                        // Detect and Panel always run before any set: unknown here = truly no control.
                        eprintln!("coquille: brightness: {n} has no brightness control");
                        continue;
                    };
                    match &t {
                        Task::Set(_, p) if s.max == 0 => {
                            eprintln!("coquille: brightness: {n} not read yet, {p} % dropped");
                            continue;
                        }
                        Task::Set(_, p) => argv_set(&s.backend, *p, s.max),
                        _ => argv_read(&s.backend),
                    }
                }
            };
            let refs: Vec<&str> = argv.iter().map(String::as_str).collect();
            match crate::output::Launch::launch(ctx, t, &refs, token, CAP) {
                Ok(l) => self.running = Some(l),
                Err(e) => eprintln!("coquille: brightness: {e}"),
            }
        }
    }

}

#[cfg(test)]
mod tests {
    use super::*;

    /// Shapes copied from ddcutil 2.x `detect --brief` and `getvcp --brief`, brightnessctl 0.5 `-m info`.
    #[test]
    fn readings_of_the_two_backends() {
        let detect = "Display 1\n   I2C bus:  /dev/i2c-5\n   DRM connector:  card1-DP-1\n   Monitor:  DEL:DELL U2720Q:ABC\n\nDisplay 2\n   I2C bus:  /dev/i2c-7\n   DRM connector:  card1-HDMI-A-1\n\nInvalid display\n   I2C bus:  /dev/i2c-9\n";
        assert_eq!(ddc_buses(detect), vec![("DP-1".to_string(), 5), ("HDMI-A-1".to_string(), 7)]);
        assert_eq!(ddc_reading("VCP 10 C 50 100\n"), Some((50, 100)));
        assert_eq!(ddc_reading("VCP 10 ERR\n"), None);
        assert_eq!(backlight_reading("intel_backlight,backlight,240,25%,960\n"), Some(("intel_backlight".into(), 240, 960)));
        assert_eq!(backlight_reading("input0::capslock,leds,0,0%,1\n"), None);
    }

    #[test]
    fn percent_raw_and_steps() {
        assert_eq!(percent(240, 960), 25);
        assert_eq!(percent(5, 0), 0);
        assert_eq!(raw(25, 960), 240);
        assert_eq!(raw(150, 100), 100);
        assert_eq!(stepped(3, -5), 1, "never black on a key press");
        assert_eq!(stepped(98, 5), 100);
        assert_eq!(percent(raw(37, 255), 255), 37, "round trip");
    }

    #[test]
    fn backend_per_screen_and_its_commands() {
        let ddc = vec![("DP-1".to_string(), 5)];
        assert_eq!(backend_of("DP-1", &ddc, None), Some(Backend::Ddc(5)));
        assert_eq!(backend_of("eDP-1", &ddc, Some("amdgpu_bl0")), Some(Backend::Backlight("amdgpu_bl0".into())));
        assert_eq!(backend_of("Virtual-1", &ddc, Some("amdgpu_bl0")), None, "a VM screen has no brightness");
        assert_eq!(argv_set(&Backend::Ddc(5), 50, 100), ["ddcutil", "--bus", "5", "--noverify", "setvcp", "10", "50"]);
        assert_eq!(argv_set(&Backend::Backlight("b".into()), 25, 960), ["brightnessctl", "-q", "-d", "b", "set", "240"]);
        assert_eq!(argv_read(&Backend::Ddc(5)), ["ddcutil", "--bus", "5", "getvcp", "10", "--brief"]);
    }

    /// Settings > Displays contract: percent once read, -2 while probing or reading, -1 = no control.
    #[test]
    fn level_shown_by_settings() {
        let fresh = State::default();
        assert_eq!(fresh.brightness_level("DP-1"), -2, "never probed: still reading");
        let screen = |name: &str, percent| Screen { name: name.into(), backend: Backend::Ddc(5), max: 100, percent };
        let mut s = State { probed: true, screens: vec![screen("DP-1", Some(40)), screen("DP-2", None)], ..State::default() };
        assert_eq!(s.brightness_level("DP-1"), 40);
        assert_eq!(s.brightness_level("Virtual-1"), -1, "probe over, unknown screen: no control");
        assert_eq!(s.brightness_level("DP-2"), -1, "reading failed: no control");
        s.queue.push_back(Task::Read("DP-2".into()));
        assert_eq!(s.brightness_level("DP-2"), -2, "reading queued: still reading");
        assert_eq!(s.brightness_level("Virtual-1"), -2);
        assert_eq!(s.brightness_level("DP-1"), 40, "a known percent shows even while the queue runs");
    }
}
