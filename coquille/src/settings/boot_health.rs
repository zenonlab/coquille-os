//! HEALTH OF THE REAL HARDWARE at every session start (operator, 13/12/2026: « an error on the real PC that you did
//! not detect must not happen »). The bench VM has no amdgpu, no real screens, no sound card: what only the real PC
//! has is checked ON the real PC, every boot, and SAID (doc `coquille-sante-demarrage.md`).
//! - SHORT process `coquille sante`, started by `coquille-sante.service` (user, oneshot), which coquille.service WANTS:
//!   it runs once the shell holds its bus name, and again after a crash restart. 0 process at rest.
//! - Checks (judge `judge`, PURE): Hyprland answers; Hyprland's config has no error; every CONNECTED screen (sysfs
//!   `/sys/class/drm/cardN-<connector>/status`) is known to Hyprland (`monitors all`: a screen the user turned off is
//!   known, never a sickness); Hyprland opened only the cards of `AQ_DRM_DEVICES` (the desktop's card, Settings >
//!   Graphics cards: the AI card must stay free; automatic = not judged); a default sound output that is not
//!   PipeWire's `auto_null`; no failed unit, system or user.
//!   What is PAST but must be known: data a disk returned damaged (btrfs counters in sysfs, fed by every read and by the
//!   monthly check, `btrfs-scrub@-.timer`) and a crash of the kernel (its cause archived by systemd-pstore). Each is said
//!   ONCE (`SAID`), then only kept in the report (`known: …`).
//! - Report: `$XDG_STATE_HOME/coquille/sante` (rewritten ONLY when it changes: the SSD), the journal
//!   (`coquille sante: healthy` / `coquille sante: sick: …`, English, read by the VM route), a notification when sick.
//!   Read from Windows: the Linux disk mounted in WSL (`wsl --mount`), the same file.
//! - After a crash of Hyprland that came back by itself (coquille/reprise.sh), says it ONCE in a small notification.
//! - Writes `share::session_marks::REACHED`: the greeter's backup session (home/greetd.rs `previous_died`).
//! 🛑 NEVER repair from here (no restart, no kill, no setting changed): the check SAYS, the user or Claude decides.

use std::path::Path;

use coquille_foundation::{tr, trf, trn};

use super::updates_auto::{notify, run};

/// State file of the last report (one report, rewritten: bounded).
pub const STATE: &str = "sante";

/// Past facts already told to the user, one per line, beside the report.
pub const SAID: &str = "sante-dit";

/// Error counters of every mounted btrfs disk (`<uuid>/devinfo/<n>/error_stats`), readable by everyone, kept by the
/// file system across reboots.
const BTRFS: &str = "/sys/fs/btrfs";

/// Where systemd-pstore.service (on by default) archives what the kernel wrote as it died; emptied after 14 days.
const CRASHES: &str = "/var/lib/systemd/pstore";

/// What the session start observed. Filled by `observe` (I/O), judged by `judge` (PURE).
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Observed {
    /// Hyprland answered `j/monitors all`.
    pub hyprland: bool,
    /// Errors of the loaded config, empty strings dropped.
    pub config_errors: Vec<String>,
    /// Connectors the kernel says are connected (`DP-1`, `HDMI-A-1`…).
    pub connected: Vec<String>,
    /// Screens Hyprland knows, turned off ones included.
    pub screens: Vec<String>,
    /// `AQ_DRM_DEVICES` resolved to `/dev/dri/cardN`; `None` = automatic (nothing chosen, nothing judged).
    pub cards_wanted: Option<Vec<String>>,
    /// `/dev/dri/cardN` Hyprland holds open.
    pub cards_open: Vec<String>,
    /// `node.name` of the default sound output; `None` = no output at all.
    pub sink: Option<String>,
    /// Failed units (system, then user).
    pub failed: Vec<String>,
    /// Disks that returned damaged data (`damaged_read`).
    pub damaged: Vec<String>,
    /// Reports left by a crash of the kernel.
    pub crashes: Vec<String>,
    /// Past facts the user already knows.
    pub said: Vec<String>,
}

impl Observed {
    /// Past facts, whether told or not. PURE.
    pub fn past(&self) -> Vec<String> {
        [self.damaged.as_slice(), self.crashes.as_slice()].concat()
    }
}

/// One reason the session is not healthy.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Sickness {
    HyprlandSilent,
    ConfigErrors(Vec<String>),
    ScreensUnknown(Vec<String>),
    CardsUnwanted(Vec<String>),
    NoSound,
    FailedUnits(Vec<String>),
    DamagedData(Vec<String>),
    KernelCrash(Vec<String>),
}

impl Sickness {
    /// The sentence SHOWN in the notification (translated); the journal and the report keep `word`.
    pub fn shown(&self) -> String {
        match self {
            Sickness::HyprlandSilent => tr!("The desktop (Hyprland) does not answer.").into(),
            Sickness::ConfigErrors(e) => trf!("The desktop configuration has errors: {}", e.join(" | ")),
            Sickness::ScreensUnknown(s) => trf!("Screens connected but not used by the desktop: {}", s.join(", ")),
            Sickness::CardsUnwanted(c) => trf!("The desktop holds graphics cards it should leave free: {}", c.join(", ")),
            Sickness::NoSound => tr!("No sound output.").into(),
            Sickness::FailedUnits(u) => trf!("Services that failed: {}", u.join(", ")),
            Sickness::DamagedData(d) => trf!("A disk returned damaged files, take them back from a backup: {}.", d.join(", ")),
            Sickness::KernelCrash(_) => trf!("The computer crashed; the cause is kept in {}.", CRASHES),
        }
    }

    /// Journal words (English, read by the VM route and by Claude in the report).
    pub fn word(&self) -> String {
        match self {
            Sickness::HyprlandSilent => "Hyprland does not answer".into(),
            Sickness::ConfigErrors(e) => format!("Hyprland config errors: {}", e.join(" | ")),
            Sickness::ScreensUnknown(s) => format!("connected screens unknown to Hyprland: {}", s.join(",")),
            Sickness::CardsUnwanted(c) => format!("Hyprland holds cards outside AQ_DRM_DEVICES: {}", c.join(",")),
            Sickness::NoSound => "no sound output".into(),
            Sickness::FailedUnits(u) => format!("failed units: {}", u.join(",")),
            Sickness::DamagedData(d) => format!("damaged data returned by {}", d.join(",")),
            Sickness::KernelCrash(c) => format!("kernel crash reports: {}", c.join(",")),
        }
    }
}

/// THE verdict: empty = healthy. 🛑 Hyprland silent ⇒ its screens and cards are not judged (they would only repeat
/// it). PURE.
pub fn judge(o: &Observed) -> Vec<Sickness> {
    let mut s = vec![];
    if !o.hyprland {
        s.push(Sickness::HyprlandSilent);
    } else {
        if !o.config_errors.is_empty() {
            s.push(Sickness::ConfigErrors(o.config_errors.clone()));
        }
        let unknown: Vec<String> = o.connected.iter().filter(|c| !o.screens.contains(c)).cloned().collect();
        if !unknown.is_empty() {
            s.push(Sickness::ScreensUnknown(unknown));
        }
        if let Some(w) = &o.cards_wanted {
            let extra: Vec<String> = o.cards_open.iter().filter(|c| !w.contains(c)).cloned().collect();
            if !extra.is_empty() {
                s.push(Sickness::CardsUnwanted(extra));
            }
        }
    }
    if o.sink.as_deref().is_none_or(|n| n == "auto_null") {
        s.push(Sickness::NoSound);
    }
    // ⚠️ NEVER count the check's OWN unit: sick ⇒ `coquille sante` exits 1 ⇒ its unit is failed ⇒ every later check
    // said « failed units: coquille-sante.service », forever, hiding the first cause (17/12/2026, profile trois-ecrans).
    let failed: Vec<String> = o.failed.iter().filter(|u| u.as_str() != SELF_UNIT).cloned().collect();
    if !failed.is_empty() {
        s.push(Sickness::FailedUnits(failed));
    }
    let new = |facts: &[String]| -> Vec<String> { facts.iter().filter(|f| !o.said.contains(f)).cloned().collect() };
    let damaged = new(&o.damaged);
    if !damaged.is_empty() {
        s.push(Sickness::DamagedData(damaged));
    }
    let crashes = new(&o.crashes);
    if !crashes.is_empty() {
        s.push(Sickness::KernelCrash(crashes));
    }
    s
}

/// `error_stats` of one btrfs disk (`corruption_errs 3`…) ⇒ `<disk> (corruption_errs 3)`, `None` = never an error. The
/// counts are part of the fact: a count that grows is a new fact, said again. PURE.
pub fn damaged_read(disk: &str, stats: &str) -> Option<String> {
    let bad: Vec<&str> = stats.lines().map(str::trim).filter(|l| l.split_once(' ').is_some_and(|(_, n)| n.trim().parse::<u64>().is_ok_and(|n| n > 0))).collect();
    (!bad.is_empty()).then(|| format!("{disk} ({})", bad.join(" ")))
}

/// The unit that runs this check (coquille-sante.service, shipped by the PKGBUILD).
pub const SELF_UNIT: &str = "coquille-sante.service";

/// `j/configerrors` ⇒ the errors (`[""]` = none, measured 13/12/2026). PURE.
pub fn config_errors_read(json: &str) -> Vec<String> {
    crate::json::Json::read(json)
        .ok()
        .map(|j| j.list().iter().filter_map(|e| e.text().map(str::trim).filter(|t| !t.is_empty()).map(String::from)).collect())
        .unwrap_or_default()
}

/// Given up, or falling again and again (pannes/relance.conf starts the essential ones for ever: never « failed »).
const BROKEN: &str = "--state=failed,auto-restart";

/// `systemctl list-units --state=… --plain --no-legend` ⇒ unit names. PURE.
pub fn failed_read(output: &str) -> Vec<String> {
    output.lines().filter_map(|l| l.split_whitespace().next()).map(String::from).collect()
}

/// Target whose activation starts THIS graphical session (Hyprland 0.57 starts it, then stops it at its end).
pub const SESSION_TARGET: &str = "graphical-session.target";

/// `systemctl --user show -p Id,PartOf,ActiveEnterTimestampMonotonic,InactiveEnterTimestampMonotonic <SESSION_TARGET> <failed…>`
/// ⇒ the user units that failed DURING this session. PURE. ⚠️ OBLIGATORY: a unit that failed BEFORE (killed with the
/// previous session's display: Thunar, a portal) belongs to a closed session; the user manager outlives a logout by
/// `UserStopDelaySec` (10 s), so a quick login again would read it as sick forever (measured 15/12/2026, route 54).
/// Start unknown (target never active, unreadable) ⇒ every unit kept: never a sickness hidden by a missing clock.
/// ⚠️ OBLIGATORY: `compositor` = start of the LIVING Hyprland (`started_monotonic_us`, 0 = unknown). A crash of Hyprland
/// never stops the target (measured 31/12/2026: same start before and after), so what died WITH the desktop was said to
/// the user as a sickness of the desktop that came back. The LATER of the two starts opens this session.
/// ⚠️ OBLIGATORY: a unit bound to the session (`PartOf=graphical-session.target`: every startup app) and started before
/// the living Hyprland belonged to the desktop that fell, WHENEVER it finishes dying: the new Hyprland is up in 0.2 s, a
/// terminal ends later (rehearsal of the real disk, 31/12/2026). A time alone is a race.
pub fn failed_this_session(show: &str, compositor: u64) -> Vec<String> {
    let blocks: Vec<(String, u64, u64, bool)> = show
        .split("\n\n")
        .filter_map(|b| {
            let get = |k: &str| b.lines().find_map(|l| l.strip_prefix(k)?.strip_prefix('=')).map(str::trim);
            let id = get("Id")?.to_string();
            let num = |k| get(k).and_then(|v| v.parse::<u64>().ok()).unwrap_or(0);
            let bound = get("PartOf").is_some_and(|p| p.split_whitespace().any(|t| t == SESSION_TARGET));
            Some((id, num("ActiveEnterTimestampMonotonic"), num("InactiveEnterTimestampMonotonic"), bound))
        })
        .collect();
    let start = blocks.iter().find(|(id, ..)| id == SESSION_TARGET).map_or(0, |b| b.1).max(compositor);
    let of_this_desktop = |started: u64, failed_at: u64, bound: bool| (start == 0 || failed_at >= start) && !(bound && started < compositor);
    blocks.into_iter().filter(|(id, started, failed_at, bound)| id != SESSION_TARGET && of_this_desktop(*started, *failed_at, *bound)).map(|b| b.0).collect()
}

/// `wpctl inspect @DEFAULT_AUDIO_SINK@` ⇒ `node.name`. PURE.
pub fn sink_read(output: &str) -> Option<String> {
    output.lines().find_map(|l| {
        let v = l.trim().trim_start_matches('*').trim().strip_prefix("node.name")?.trim().strip_prefix('=')?;
        Some(v.trim().trim_matches('"').to_string())
    })
}

/// The report kept on disk and in the journal: one line per sickness, or `healthy`. PURE.
pub fn report(sick: &[Sickness]) -> String {
    if sick.is_empty() { "healthy".into() } else { sick.iter().map(|s| format!("sick: {}", s.word())).collect::<Vec<_>>().join("\n") }
}

/// File of the hardware report (`coquille sante --rapport`), beside the health report. Written ON DEMAND only, never
/// sent anywhere: the user carries it (a new PC teaches the hardware matrix what to add).
pub const HARDWARE: &str = "sante-rapport";

/// `coquille sante [--rapport]` ⇒ is the hardware report wanted; any other word = `None` (usage). PURE.
pub fn wants_report(args: &[String]) -> Option<bool> {
    match args {
        [] => Some(false),
        [a] if a == "--rapport" => Some(true),
        _ => None,
    }
}

/// Kernel id of a device (`/sys/…/device/modalias`) ⇒ `<bus> <vendor>:<device>`, lower case. Every other field of the
/// modalias is dropped: the report names WHAT hardware, never WHOSE (no serial, no address, no host name). PURE.
pub fn device_id(modalias: &str) -> Option<String> {
    let (bus, rest) = modalias.trim().split_once(':')?;
    let hex = |s: &str, n: usize| (s.len() >= n && s[..n].chars().all(|c| c.is_ascii_hexdigit())).then(|| s[..n].to_ascii_lowercase());
    let r = rest.strip_prefix('v')?;
    match bus {
        // pci:v<8 hex>d<8 hex>…: the vendor and device are the last 4 digits of each.
        "pci" => Some(format!("pci {}:{}", &hex(r, 8)?[4..], &hex(r[8..].strip_prefix('d')?, 8)?[4..])),
        "usb" => Some(format!("usb {}:{}", hex(r, 4)?, hex(r[4..].strip_prefix('p')?, 4)?)),
        _ => None,
    }
}

/// The hardware report: the health report, then one line per device (`device <kind>: <id>`). PURE.
pub fn hardware_report(sick: &[Sickness], devices: &[(&str, String)]) -> String {
    let mut s = format!("{}\n", report(sick));
    for (kind, id) in devices {
        s.push_str(&format!("device {kind}: {id}\n"));
    }
    s
}

/// The ids of the graphics, sound and network devices the kernel sees (every entry's `device/modalias`; a connector
/// points to its card: deduplicated).
fn devices() -> Vec<(&'static str, String)> {
    let mut v = vec![];
    for (kind, class) in [("graphics", crate::bus::gpu::DRM), ("sound", "/sys/class/sound"), ("network", "/sys/class/net")] {
        let mut ids: Vec<String> = std::fs::read_dir(class)
            .map(|d| d.flatten().filter_map(|e| std::fs::read_to_string(e.path().join("device/modalias")).ok()).filter_map(|m| device_id(&m)).collect())
            .unwrap_or_default();
        ids.sort();
        ids.dedup();
        v.extend(ids.into_iter().map(|i| (kind, i)));
    }
    v
}

/// `coquille sante --rapport`: the health report plus the hardware ids, written to `HARDWARE` and printed.
fn hardware_main() -> i32 {
    let text = hardware_report(&judge(&observe()), &devices());
    let Some(f) = state_file(HARDWARE) else {
        eprintln!("coquille sante: no state folder (XDG_STATE_HOME, HOME): report not written");
        return 1;
    };
    keep(&f, &text);
    println!("{}", f.display());
    print!("{text}");
    0
}

/// `coquille sante [--rapport]` (line of `WORDS`, main.rs).
pub fn main_args(args: &[String]) -> i32 {
    match wants_report(args) {
        Some(true) => hardware_main(),
        Some(false) => main(),
        None => {
            eprintln!("usage: coquille sante [--rapport]");
            2
        }
    }
}

/// Names in a folder, sorted; missing or unreadable = none.
fn names_in(folder: &Path) -> Vec<String> {
    let mut v: Vec<String> = std::fs::read_dir(folder).map(|d| d.flatten().map(|e| e.file_name().to_string_lossy().into_owned()).collect()).unwrap_or_default();
    v.sort();
    v
}

/// Every btrfs disk under `root` (`BTRFS`) that ever returned an error.
fn damaged(root: &Path) -> Vec<String> {
    let mut v = vec![];
    for fs in names_in(root) {
        let disks = names_in(&root.join(&fs).join("devices")).join("+");
        let info = root.join(&fs).join("devinfo");
        v.extend(names_in(&info).into_iter().filter_map(|n| damaged_read(&disks, &std::fs::read_to_string(info.join(n).join("error_stats")).ok()?)));
    }
    v
}

/// `$XDG_STATE_HOME/coquille/<name>`.
fn state_file(name: &str) -> Option<std::path::PathBuf> {
    crate::xdg::state().map(|s| s.join("coquille").join(name))
}

/// Connected connectors read from sysfs.
fn connected() -> Vec<String> {
    crate::bus::gpu::connected().into_iter().map(|(_, name)| name).collect()
}

/// `/dev/dri/cardN` held open by the process `pid`.
fn cards_open(pid: u32) -> Vec<String> {
    let Ok(d) = std::fs::read_dir(format!("/proc/{pid}/fd")) else { return vec![] };
    let mut v: Vec<String> = d
        .flatten()
        .filter_map(|e| std::fs::read_link(e.path()).ok())
        .map(|p| p.to_string_lossy().into_owned())
        .filter(|p| p.strip_prefix("/dev/dri/card").is_some_and(|n| !n.is_empty() && n.chars().all(|c| c.is_ascii_digit())))
        .collect();
    v.sort();
    v.dedup();
    v
}

/// Longest wait for a sound output at session start (see `output_within`): reached on a computer without sound only.
const SOUND_BOUND: std::time::Duration = std::time::Duration::from_secs(10);

/// Everything the judge needs, read once.
fn observe() -> Observed {
    let monitors = crate::bus::hypr::screens(crate::bus::hypr::Which::WithOff).ok();
    let hyprland_pid = crate::process::read_process(crate::process::uid()).into_iter().find(|(_, name, _, _)| name == "Hyprland").map(|(p, ..)| p);
    let wanted = std::env::var("AQ_DRM_DEVICES").ok().filter(|v| !v.trim().is_empty()).map(|v| {
        v.split(':').map(|p| std::fs::canonicalize(p).map(|c| c.to_string_lossy().into_owned()).unwrap_or_else(|_| p.to_string())).collect()
    });
    Observed {
        hyprland: monitors.is_some(),
        config_errors: crate::bus::hypr::read(crate::bus::hypr::Reading::ConfigErrors).map(|j| config_errors_read(&j)).unwrap_or_default(),
        connected: connected(),
        screens: monitors.unwrap_or_default().into_iter().map(|m| m.name).collect(),
        cards_wanted: wanted,
        cards_open: hyprland_pid.map(cards_open).unwrap_or_default(),
        sink: crate::pw::sound::output_within(SOUND_BOUND).then(|| run(&["wpctl", "inspect", "@DEFAULT_AUDIO_SINK@"]).1).and_then(|o| sink_read(&o)),
        failed: [failed_read(&run(&["systemctl", "list-units", BROKEN, "--plain", "--no-legend"]).1), user_failed(hyprland_pid)].concat(),
        damaged: damaged(Path::new(BTRFS)),
        crashes: names_in(Path::new(CRASHES)),
        said: state_file(SAID).and_then(|f| std::fs::read_to_string(f).ok()).map(|t| t.lines().map(String::from).collect()).unwrap_or_default(),
    }
}

/// Failed user units, those of THIS session only (`failed_this_session`): one `show` for all of them.
fn user_failed(hyprland: Option<u32>) -> Vec<String> {
    let failed = failed_read(&run(&["systemctl", "--user", "list-units", BROKEN, "--plain", "--no-legend"]).1);
    if failed.is_empty() {
        return failed;
    }
    let mut argv = vec!["systemctl", "--user", "show", "-p", "Id,PartOf,ActiveEnterTimestampMonotonic,InactiveEnterTimestampMonotonic", SESSION_TARGET];
    argv.extend(failed.iter().map(String::as_str));
    failed_this_session(&run(&argv).1, hyprland.and_then(crate::process::started_monotonic_us).unwrap_or(0))
}

/// Rewrites `file` only when its text changes (the SSD).
fn keep(file: &Path, text: &str) {
    if std::fs::read_to_string(file).is_ok_and(|t| t == text) {
        return;
    }
    if let Err(e) = crate::files::write_atomic(file, text.as_bytes()) {
        eprintln!("coquille sante: report not kept in {}: {e}", file.display());
        return;
    }
}

/// `REPRISE_ANNONCE` of coquille/reprise.sh, written by hyprland-lancer.sh (same name: test below).
const CRASH_TO_SAY: &str = "coquille-hyprland-annonce";

/// Did the desktop crash and come back, and was it not said yet? The mark is TAKEN: said once, whatever restarts later.
fn crash_to_say(runtime: &Path) -> bool {
    std::fs::remove_file(runtime.join(CRASH_TO_SAY)).is_ok()
}

/// `coquille sante`: observe, judge, say. Code 0 healthy, 1 sick (the unit stays clean either way: `-` in ExecStart is
/// not used, a sick code is the truth the route reads).
pub fn main() -> i32 {
    if let Err(e) = std::fs::write(crate::share::session_marks::REACHED, b"") {
        eprintln!("coquille sante: {} not written: {e}", crate::share::session_marks::REACHED);
    }
    if crate::xdg::execution().is_some_and(|d| crash_to_say(&d)) {
        eprintln!("coquille sante: Hyprland crashed and came back by itself");
        notify(tr!("The display stopped and came back by itself"), tr!("Some applications may have to be opened again."));
    }
    let seen = observe();
    let sick = judge(&seen);
    let text = report(&sick);
    for l in text.lines() {
        eprintln!("coquille sante: {l}");
    }
    let lines = |prefix: &str| seen.past().iter().map(|p| format!("{prefix}{p}\n")).collect::<String>();
    if let Some(f) = state_file(STATE) {
        keep(&f, &format!("{text}\n{}", lines("known: ")));
    }
    if let Some(f) = state_file(SAID)
        && (f.exists() || !seen.past().is_empty())
    {
        keep(&f, &lines(""));
    }
    if sick.is_empty() {
        return 0;
    }
    let found = trn!("{} problem found at startup", "{} problems found at startup", sick.len());
    notify(tr!("Something does not work on this computer"), &trf!("{}: {}", found, sick.iter().map(Sickness::shown).collect::<Vec<_>>().join(" ")));
    1
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_crash_is_said_once_under_the_name_the_launcher_writes() {
        let d = std::env::temp_dir().join(format!("coquille-crash-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        assert!(!crash_to_say(&d), "nothing crashed");
        std::fs::write(d.join(CRASH_TO_SAY), b"").unwrap();
        assert_eq!([crash_to_say(&d), crash_to_say(&d)], [true, false]);
        std::fs::remove_dir_all(&d).unwrap();
        let named = format!("REPRISE_ANNONCE=${{XDG_RUNTIME_DIR:-}}/{CRASH_TO_SAY} ");
        assert!(include_str!("../../reprise.sh").contains(&named), "reprise.sh writes another name");
    }

    fn healthy() -> Observed {
        Observed {
            hyprland: true,
            connected: vec!["DP-1".into(), "HDMI-A-1".into()],
            screens: vec!["DP-1".into(), "HDMI-A-1".into()],
            cards_wanted: Some(vec!["/dev/dri/card1".into()]),
            cards_open: vec!["/dev/dri/card1".into()],
            sink: Some("alsa_output.pci-0000_03_00.1.hdmi-stereo".into()),
            ..Default::default()
        }
    }

    #[test]
    fn healthy_session_says_healthy() {
        assert_eq!(judge(&healthy()), vec![]);
        assert_eq!(report(&[]), "healthy");
    }

    #[test]
    fn every_sickness_is_seen() {
        let mut o = healthy();
        o.config_errors = vec!["line 3: bad".into()];
        assert_eq!(judge(&o), vec![Sickness::ConfigErrors(vec!["line 3: bad".into()])]);
        let mut o = healthy();
        o.connected.push("DP-2".into());
        assert_eq!(judge(&o), vec![Sickness::ScreensUnknown(vec!["DP-2".into()])], "connected screen Hyprland never lit");
        let mut o = healthy();
        o.cards_open.push("/dev/dri/card0".into());
        assert_eq!(judge(&o), vec![Sickness::CardsUnwanted(vec!["/dev/dri/card0".into()])], "the AI card held by the desktop");
        let mut o = healthy();
        o.sink = Some("auto_null".into());
        assert_eq!(judge(&o), vec![Sickness::NoSound]);
        o.sink = None;
        assert_eq!(judge(&o), vec![Sickness::NoSound]);
        let mut o = healthy();
        o.failed = vec!["NetworkManager.service".into()];
        assert_eq!(judge(&o), vec![Sickness::FailedUnits(vec!["NetworkManager.service".into()])]);
        o.failed = vec![SELF_UNIT.into()];
        assert_eq!(judge(&o), vec![], "its own unit failed by its last verdict is never a sickness");
        o.failed = vec![SELF_UNIT.into(), "NetworkManager.service".into()];
        assert_eq!(judge(&o), vec![Sickness::FailedUnits(vec!["NetworkManager.service".into()])]);
    }

    #[test]
    fn a_past_fact_is_said_once_and_again_when_it_grows() {
        let mut o = healthy();
        o.damaged = vec!["sda2 (corruption_errs 3)".into()];
        o.crashes = vec!["1798700000".into()];
        assert_eq!(judge(&o), vec![Sickness::DamagedData(o.damaged.clone()), Sickness::KernelCrash(o.crashes.clone())]);
        o.said = o.past();
        assert_eq!(judge(&o), vec![], "already told");
        o.damaged = vec!["sda2 (corruption_errs 4)".into()];
        assert_eq!(judge(&o), vec![Sickness::DamagedData(o.damaged.clone())], "one more damaged block");
    }

    #[test]
    fn damaged_disks_read_in_sysfs() {
        let clean = "write_errs 0\nread_errs 0\nflush_errs 0\ncorruption_errs 0\ngeneration_errs 0\n";
        assert_eq!(damaged_read("sda2", clean), None);
        assert_eq!(damaged_read("sda2", &clean.replace("read_errs 0", "read_errs 2")), Some("sda2 (read_errs 2)".into()));
        let d = std::env::temp_dir().join(format!("coquille-btrfs-{}", std::process::id()));
        for (fs, stats) in [("a", clean), ("b", "corruption_errs 7\n")] {
            std::fs::create_dir_all(d.join(fs).join("devices/loop0")).unwrap();
            std::fs::create_dir_all(d.join(fs).join("devinfo/1")).unwrap();
            std::fs::write(d.join(fs).join("devinfo/1/error_stats"), stats).unwrap();
        }
        assert_eq!(damaged(&d), ["loop0 (corruption_errs 7)"]);
        std::fs::remove_dir_all(&d).unwrap();
        assert_eq!(damaged(&d), Vec::<String>::new(), "no btrfs disk");
    }

    #[test]
    fn the_own_unit_is_the_shipped_one() {
        let shipped = include_str!("../../PKGBUILD");
        assert!(shipped.contains(&format!("{SELF_UNIT} \"$pkgdir/usr/lib/systemd/user/{SELF_UNIT}\"")), "SELF_UNIT names the unit the PKGBUILD installs");
    }

    #[test]
    fn a_unit_failed_with_the_previous_session_is_not_this_sessions_sickness() {
        let show = "Id=graphical-session.target\nActiveEnterTimestampMonotonic=500\nInactiveEnterTimestampMonotonic=400\n\n\
                    Id=thunar.service\nActiveEnterTimestampMonotonic=100\nInactiveEnterTimestampMonotonic=450\n\n\
                    Id=pipewire.service\nActiveEnterTimestampMonotonic=510\nInactiveEnterTimestampMonotonic=500\n\n\
                    Id=late.service\nActiveEnterTimestampMonotonic=510\nInactiveEnterTimestampMonotonic=900\n";
        assert_eq!(failed_this_session(show, 0), ["pipewire.service", "late.service"]);
        // Hyprland crashed and came back at 550: what died with it is no sickness of the desktop back on screen.
        assert_eq!(failed_this_session(show, 550), ["late.service"]);
        assert_eq!(failed_this_session(show, 1), ["pipewire.service", "late.service"], "the later of the two starts");
        // Bound to the desktop that fell, dead only after the new one was up (600 > 550): still not its sickness. Started
        // under the living desktop, or bound to nothing: its sickness.
        let app = |bound: &str, started: u32| {
            format!(
                "Id=graphical-session.target\nActiveEnterTimestampMonotonic=500\n\nId=app.service\nPartOf={bound}\n\
                 ActiveEnterTimestampMonotonic={started}\nInactiveEnterTimestampMonotonic=600\n"
            )
        };
        assert_eq!(failed_this_session(&app("graphical-session.target", 510), 550), Vec::<String>::new());
        assert_eq!(failed_this_session(&app("graphical-session.target", 550), 550), ["app.service"]);
        assert_eq!(failed_this_session(&app("graphical-session.target", 510), 0), ["app.service"], "compositor unknown: nothing hidden");
        assert_eq!(failed_this_session(&app("other.target", 510), 550), ["app.service"]);
        let unknown = "Id=graphical-session.target\nActiveEnterTimestampMonotonic=0\n\nId=thunar.service\nInactiveEnterTimestampMonotonic=450\n";
        assert_eq!(failed_this_session(unknown, 0), ["thunar.service"]);
        assert_eq!(failed_this_session("Id=thunar.service\nInactiveEnterTimestampMonotonic=450\n", 0), ["thunar.service"]);
    }

    #[test]
    fn what_is_not_a_sickness() {
        let mut o = healthy();
        o.screens.push("Virtual-9".into());
        assert_eq!(judge(&o), vec![], "a screen Hyprland knows but the kernel no longer reports (unplugged) is fine");
        let mut o = healthy();
        o.cards_wanted = None;
        o.cards_open = vec!["/dev/dri/card0".into(), "/dev/dri/card1".into()];
        assert_eq!(judge(&o), vec![], "automatic card choice: nothing judged");
    }

    #[test]
    fn silent_hyprland_hides_its_own_consequences() {
        let mut o = healthy();
        o.hyprland = false;
        o.screens.clear();
        o.cards_open.clear();
        assert_eq!(judge(&o), vec![Sickness::HyprlandSilent]);
    }

    #[test]
    fn readers_of_the_measured_outputs() {
        assert_eq!(config_errors_read("[\n\t\"\"\n]\n"), Vec::<String>::new(), "VM, 13/12: no error");
        assert_eq!(config_errors_read(r#"["Config error in file x at line 3: bad"]"#), vec!["Config error in file x at line 3: bad".to_string()]);
        assert_eq!(sink_read("id 31, type PipeWire:Interface:Node\n  * media.class = \"Audio/Sink\"\n  * node.name = \"sortie-vm\"\n"), Some("sortie-vm".into()));
        assert_eq!(sink_read("Object not found\n"), None);
        assert_eq!(failed_read("a.service loaded failed failed A\nb.socket loaded failed failed B\n"), vec!["a.service".to_string(), "b.socket".to_string()]);
        assert_eq!(failed_read(""), Vec::<String>::new());
    }

    #[test]
    fn hardware_report_names_what_never_whose() {
        assert_eq!(device_id("pci:v00001002d00007480sv00001DA2sd0000E491bc03sc00i00\n"), Some("pci 1002:7480".into()));
        assert_eq!(device_id("usb:v0BDAp8179d0200dc00dsc00dp00icFFiscFFipFFin00"), Some("usb 0bda:8179".into()));
        assert_eq!(device_id("platform:regulatory"), None, "a bus without vendor ids");
        assert_eq!(device_id("pci:v1002"), None, "cut id");
        assert_eq!(device_id("pci:v00001002x00007480"), None, "no device field");
        assert_eq!(device_id("usb:v0bda"), None);
        let r = hardware_report(&[Sickness::NoSound], &[("graphics", "pci 1002:7480".into()), ("network", "usb 0bda:8179".into())]);
        assert_eq!(r, "sick: no sound output\ndevice graphics: pci 1002:7480\ndevice network: usb 0bda:8179\n");
        assert_eq!(hardware_report(&[], &[]), "healthy\n");
        assert_eq!(wants_report(&[]), Some(false), "the unit's call: the health check");
        assert_eq!(wants_report(&["--rapport".into()]), Some(true));
        assert_eq!(wants_report(&["--x".into()]), None);
        assert_eq!(wants_report(&["--rapport".into(), "x".into()]), None);
    }
}
