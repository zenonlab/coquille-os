//! Settings > every setting BY ITS KEY (goal step 5, 06/12/2026): an agent (MCP `settings_*`) or a command
//! (`coquille reglage`) changes a setting WITHOUT opening the window. PURE: no bus, no I/O.
//! - 🛑 ONE door: a key becomes the `Action`s the CLICK sends (`to_actions`), played by the SAME `internal()` of
//!   the piece. NEVER a second writer of a setting here (a copy would diverge from the window in silence).
//! - 🛑 CLOSED list (`Key::ALL`): every `Action` is the target of a key or a TYPED exception (`NOT_SETTINGS`,
//!   test `every_action_has_a_key_or_a_typed_exception`); a dead exception is red.
//! - A FAMILY key (`vpn:<connection>`) names one member of a list the system holds; `lire vpn` lists them.
//! - Read side: the piece answers from the state its section loaded (`Key::section`), the same the window shows.

use super::{Action, Section};
use crate::switches::Switch;

/// Side of the sound: output (speakers) or input (microphone). Index = the `g` of the sound actions.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Io {
    Output,
    Input,
}

impl Io {
    pub fn g(self) -> i32 {
        match self {
            Io::Output => 0,
            Io::Input => 1,
        }
    }
}

/// Mouse and keyboard (Hyprland options read at the section's entry).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum InputKey {
    /// Pointer speed, -1.00 to 1.00 by 0.05 (`InputCursor(0, …)`).
    Speed,
    /// Key repeat rate, 10 to 60 per second (`InputCursor(1, …)`).
    RepeatRate,
    /// Delay before repeat, 150 to 1000 ms by 50 (`InputCursor(2, …)`).
    RepeatDelay,
    NaturalMouse,
    NaturalTouchpad,
    TapToClick,
    /// Keyboard layout, one of the system's list (`fr`, `fr(bepo)`).
    Layout,
    /// Focus follows the mouse (`InputToggle(3)`).
    FollowMouse,
    /// Wheel scroll speed, 0.2 to 3.0 by 0.1 (`InputCursor(3, …)`).
    ScrollSpeed,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Key {
    /// A feature that is off by default (`switches.rs`): `on` | `off`.
    Switch(Switch),
    /// Wi-Fi radio (NetworkManager `WirelessEnabled`): `on` | `off`.
    Wifi,
    /// Bluetooth adapter (BlueZ `Powered`): `on` | `off`.
    Bluetooth,
    /// power-profiles-daemon profile: one of the profiles the daemon offers.
    PowerProfile,
    /// Automatic time (timedate1 `NTP`): `on` | `off`.
    TimeAuto,
    /// Time zone (timedate1 `SetTimezone`): one of `ListTimezones`, e.g. `Europe/Paris`.
    TimeZone,
    /// Firewall of the private-network page (nftables table `inet coquille`): `on` | `off`.
    Firewall,
    /// System started by default (UEFI BootOrder head, written by demarrage.sh): `windows` | `linux`; known only
    /// when the firmware has a Windows entry (boot_choice.rs).
    DefaultSystem,
    /// Volume of the default device, 0 to 100.
    Volume(Io),
    Mute(Io),
    /// Default device, by the title the window shows.
    SoundDevice(Io),
    Input(InputKey),
    /// Window look in pixels, bounds of `window_look::BOUNDS`: 0 corners, 1 gap between windows, 2 gap at the
    /// screen edges, 3 border (`LookCursor(i, …)`).
    Look(u8),
    /// Delay in seconds among `power::DELAYS` (0 = never): 0 lock, 1 screen off, 2 sleep (`PowerDelay(which, …)`).
    Delay(u8),
    /// System language (locale1), a generated locale such as `fr_FR.UTF-8` (polkit asks the password).
    Language,
    /// Regional format (locale1 LC_TIME and LC_NUMERIC), a generated locale; = the language: no variable written.
    Format,
    /// Accessibility: 0 no animations, 1 high contrast, 2 screen reader, 3 on-screen keyboard (`AccToggle(i)`). Live
    /// captions (`AccToggle(4)`) are `Switch(Switch::LiveCaptions)`.
    Access(u8),
    /// Night light on its schedule (hyprsunset).
    NightLight,
    /// Camera allowed (`on`) or turned off for every program (udev rule).
    Camera,
    /// Wallpaper: an image of the wallpapers folder, by its path.
    Wallpaper,
    /// Dictation model, a code the dictation piece announces.
    DictationModel,
    /// Graphics card of the DESKTOP for the next session (`GpuDesktop(jump)`): `auto` or a card's PCI address
    /// (`cards::desktop_value`), walked by the window's ‹ › by a whole jump.
    DesktopCard,
    /// Computer name (hostname1 `StaticHostname`), checked by `computer_name::check` (polkit asks the password).
    ComputerName,
    /// Update pause (gap 16/21): days among `updates::PAUSES`, 0 = resume (`UpdatePause(days)`).
    UpdatePause,
    /// Colour filter (gap 18/21): a code of `access::FILTERS` (`AccFilter(position)`).
    ColourFilter,
    /// FAMILY `vpn:<connection>`: the private-network connection is up (`on`) or down.
    Vpn,
    /// FAMILY `vpn-always:<connection>`: brought up by itself at every network change.
    VpnAlways,
    /// Automatic login of the session's account (greetd, gap 15/21; polkit asks an administrator): `on` | `off`.
    AutoLogin,
    /// Font (gap 13/21): 0 interface, any installed family; 1 terminal, a monospaced one (`FontNeighbor`).
    Font(u8),
    /// Accessibility steps (`AccNeighbor(i, …)`): 0 text size (`access::TEXTS`), 1 pointer size (`access::POINTERS`),
    /// 2 magnifier zoom (`access::MAGNIFIER`, 1 = off).
    AccessStep(u8),
    /// Night light schedule (`VeiNeighbor(i, …)`): 0 start, 1 end (HH:MM by `nightlight::STEP_MINUTES`), 2 warmth
    /// (`nightlight::WARMTHS`, kelvin).
    NightLightStep(u8),
    /// Hours of the scheduled do not disturb (`DndNeighbor(i, …)`): 0 start, 1 end (HH:MM by `dnd_schedule::STEP_MINUTES`).
    DndHour(u8),
    /// Interval of the wallpaper slideshow in minutes, one of `background::INTERVALS` (`BackgroundSlideNeighbor`).
    SlideshowInterval,
    /// Gesture of a hot corner, a word of `hot_corners::Gesture::ALL` (`CornerNeighbor(i, …)`): 0 top-left,
    /// 1 top-right, 2 bottom-left, 3 bottom-right (order of `hot_corners::Angle::ALL`).
    HotCorner(u8),
}

impl Key {
    pub const ALL: [Key; 74] = [
        Key::Switch(Switch::Phone),
        Key::Switch(Switch::Sounds),
        Key::Switch(Switch::BatteryApps),
        Key::Switch(Switch::Cleanup),
        Key::Switch(Switch::RemoteDesktop),
        Key::Switch(Switch::BackBack),
        Key::Switch(Switch::Shortcuts),
        Key::Switch(Switch::Slideshow),
        Key::Switch(Switch::ModeLight),
        Key::Switch(Switch::Tor),
        Key::Switch(Switch::DockAlwaysShown),
        Key::Switch(Switch::DndSchedule),
        Key::Switch(Switch::AutoUpdate),
        Key::Switch(Switch::LiveCaptions),
        Key::Wifi,
        Key::Bluetooth,
        Key::PowerProfile,
        Key::TimeAuto,
        Key::TimeZone,
        Key::Firewall,
        Key::DefaultSystem,
        Key::Volume(Io::Output),
        Key::Mute(Io::Output),
        Key::SoundDevice(Io::Output),
        Key::Volume(Io::Input),
        Key::Mute(Io::Input),
        Key::SoundDevice(Io::Input),
        Key::Input(InputKey::Speed),
        Key::Input(InputKey::RepeatRate),
        Key::Input(InputKey::RepeatDelay),
        Key::Input(InputKey::NaturalMouse),
        Key::Input(InputKey::NaturalTouchpad),
        Key::Input(InputKey::TapToClick),
        Key::Input(InputKey::Layout),
        Key::Input(InputKey::FollowMouse),
        Key::Input(InputKey::ScrollSpeed),
        Key::Look(0),
        Key::Look(1),
        Key::Look(2),
        Key::Look(3),
        Key::Delay(0),
        Key::Delay(1),
        Key::Delay(2),
        Key::Language,
        Key::Format,
        Key::Access(0),
        Key::Access(1),
        Key::Access(2),
        Key::Access(3),
        Key::Access(5),
        Key::NightLight,
        Key::Camera,
        Key::Wallpaper,
        Key::DictationModel,
        Key::DesktopCard,
        Key::ComputerName,
        Key::Font(0),
        Key::Font(1),
        Key::AutoLogin,
        Key::UpdatePause,
        Key::ColourFilter,
        Key::AccessStep(0),
        Key::AccessStep(1),
        Key::AccessStep(2),
        Key::NightLightStep(0),
        Key::NightLightStep(1),
        Key::NightLightStep(2),
        Key::DndHour(0),
        Key::DndHour(1),
        Key::SlideshowInterval,
        Key::HotCorner(0),
        Key::HotCorner(1),
        Key::HotCorner(2),
        Key::HotCorner(3),
    ];

    /// Keys whose name carries a member after `:` (the list is the system's, read at the section's entry).
    pub const FAMILIES: [Key; 2] = [Key::Vpn, Key::VpnAlways];

    /// The key an agent writes. ⚠️ DO NOT CHANGE a shipped name: scripts and agents already call it.
    pub fn name(self) -> &'static str {
        match self {
            Key::Switch(Switch::Phone) => "phone",
            Key::Switch(Switch::Sounds) => "system-sounds",
            Key::Switch(Switch::BatteryApps) => "battery-use-by-app",
            Key::Switch(Switch::Cleanup) => "automatic-cleanup",
            Key::Switch(Switch::RemoteDesktop) => "remote-desktop",
            Key::Switch(Switch::BackBack) => "snapshot-rollback",
            Key::Switch(Switch::Shortcuts) => "custom-shortcuts",
            Key::Switch(Switch::Slideshow) => "wallpaper-slideshow",
            Key::Switch(Switch::ModeLight) => "light-mode",
            Key::Switch(Switch::Tor) => "tor",
            Key::Switch(Switch::DockAlwaysShown) => "dock-always-visible",
            Key::Switch(Switch::DndSchedule) => "do-not-disturb-schedule",
            Key::Switch(Switch::AutoUpdate) => "automatic-updates",
            Key::Switch(Switch::LiveCaptions) => "live-captions",
            Key::Wifi => "wifi",
            Key::Bluetooth => "bluetooth",
            Key::PowerProfile => "power-profile",
            Key::TimeAuto => "automatic-time",
            Key::TimeZone => "time-zone",
            Key::Firewall => "firewall",
            Key::DefaultSystem => "default-system",
            Key::Volume(Io::Output) => "volume",
            Key::Mute(Io::Output) => "mute",
            Key::SoundDevice(Io::Output) => "sound-output",
            Key::Volume(Io::Input) => "microphone-volume",
            Key::Mute(Io::Input) => "microphone-mute",
            Key::SoundDevice(Io::Input) => "sound-input",
            Key::Input(InputKey::Speed) => "mouse-speed",
            Key::Input(InputKey::RepeatRate) => "key-repeat-rate",
            Key::Input(InputKey::RepeatDelay) => "key-repeat-delay",
            Key::Input(InputKey::NaturalMouse) => "mouse-natural-scroll",
            Key::Input(InputKey::NaturalTouchpad) => "touchpad-natural-scroll",
            Key::Input(InputKey::TapToClick) => "tap-to-click",
            Key::Input(InputKey::Layout) => "keyboard-layout",
            Key::Input(InputKey::FollowMouse) => "focus-follows-mouse",
            Key::Input(InputKey::ScrollSpeed) => "scroll-speed",
            Key::Look(0) => "window-corners",
            Key::Look(1) => "window-gaps",
            Key::Look(2) => "screen-edge-gaps",
            Key::Look(_) => "window-border",
            Key::Delay(0) => "lock-delay",
            Key::Delay(1) => "screen-off-delay",
            Key::Delay(_) => "sleep-delay",
            Key::Language => "language",
            Key::Format => "regional-format",
            Key::Access(0) => "no-animations",
            Key::Access(1) => "high-contrast",
            Key::Access(3) => "on-screen-keyboard",
            Key::Access(5) => "sticky-keys",
            Key::Access(_) => "screen-reader",
            Key::NightLight => "night-light",
            Key::Camera => "camera",
            Key::Wallpaper => "wallpaper",
            Key::DictationModel => "dictation-model",
            Key::DesktopCard => "desktop-card",
            Key::ComputerName => "computer-name",
            Key::UpdatePause => "updates-pause",
            Key::ColourFilter => "colour-filter",
            Key::Vpn => "vpn",
            Key::VpnAlways => "vpn-always",
            Key::AutoLogin => "automatic-login",
            Key::Font(0) => "interface-font",
            Key::Font(_) => "terminal-font",
            Key::AccessStep(0) => "text-size",
            Key::AccessStep(1) => "pointer-size",
            Key::AccessStep(_) => "magnifier",
            Key::NightLightStep(0) => "night-light-start",
            Key::NightLightStep(1) => "night-light-end",
            Key::NightLightStep(_) => "night-light-warmth",
            Key::DndHour(0) => "do-not-disturb-start",
            Key::DndHour(_) => "do-not-disturb-end",
            Key::SlideshowInterval => "wallpaper-slideshow-interval",
            Key::HotCorner(0) => "hot-corner-top-left",
            Key::HotCorner(1) => "hot-corner-top-right",
            Key::HotCorner(2) => "hot-corner-bottom-left",
            Key::HotCorner(_) => "hot-corner-bottom-right",
        }
    }

    /// The values it accepts, as an agent reads them in `liste`.
    pub fn values(self) -> &'static str {
        match self {
            Key::PowerProfile => "power-saver|balanced|performance",
            Key::TimeZone => "<Area/City>",
            Key::Volume(_) => "0-100",
            Key::SoundDevice(_) => "<device title>",
            Key::Input(InputKey::Speed) => "-1.00-1.00 (by 0.05)",
            Key::Input(InputKey::RepeatRate) => "10-60",
            Key::Input(InputKey::RepeatDelay) => "150-1000 (by 50)",
            Key::Input(InputKey::Layout) => "<fr|fr(bepo)|…>",
            Key::Input(InputKey::ScrollSpeed) => "0.2-3.0 (by 0.1)",
            Key::Look(0) | Key::Look(1) => "0-20 (pixels)",
            Key::Look(2) => "0-40 (pixels)",
            Key::Look(_) => "0-4 (pixels)",
            Key::Delay(_) => "0|60|120|300|600|900|1800|3600|7200 (seconds, 0 = never)",
            Key::DefaultSystem => "windows|linux",
            Key::Language | Key::Format => "<a generated language tag>",
            Key::Wallpaper => "<image path of the wallpapers folder>",
            Key::DictationModel => "<model code>",
            Key::DesktopCard => "auto|<PCI address of a card> (next session)",
            Key::ComputerName => "<letters, digits, hyphens, dots; 64 at most>",
            Key::Font(_) => "<installed font family>",
            Key::UpdatePause => "0|7|14|35 (days, 0 = resume)",
            Key::ColourFilter => "none|greyscale|deuteranopia|protanopia|tritanopia",
            // ⚠️ Each list below MUST start with `fixed_offered(k)` joined by « | » (test `fixed_lists_said_as_offered`).
            Key::AccessStep(0) => "1|1.25|1.5|1.75|2 (text scale)",
            Key::AccessStep(1) => "24|32|48|64|96 (pixels)",
            Key::AccessStep(_) => "1|1.5|2|3|4|6 (zoom, 1 = off)",
            Key::NightLightStep(2) => "3000|3500|4000|4500|5000|5500 (kelvin)",
            Key::NightLightStep(_) | Key::DndHour(_) => "HH:MM (by 30 minutes)",
            Key::SlideshowInterval => "1|10|30|60|360|1440 (minutes)",
            Key::HotCorner(_) => "windows|notifications|launcher|desktop|nothing",
            _ => "on|off",
        }
    }

    /// The section whose loading fills the state this key is read from; `None` = read on the disk at each use
    /// (a switch file, the wallpaper link) or kept by the piece from its start (Wi-Fi radio, Bluetooth adapter,
    /// dictation models announced): nothing to load, and no section side effect (the phone page starts its daemon).
    pub fn section(self) -> Option<Section> {
        match self {
            Key::PowerProfile | Key::Delay(_) | Key::DefaultSystem => Some(Section::Power),
            Key::Firewall | Key::Vpn | Key::VpnAlways => Some(Section::NetworkPrivate),
            Key::TimeAuto | Key::TimeZone | Key::Language | Key::Format => Some(Section::Date),
            Key::Volume(_) | Key::Mute(_) | Key::SoundDevice(_) => Some(Section::Sound),
            Key::Input(_) => Some(Section::Input),
            Key::Look(_) => Some(Section::Background),
            Key::NightLight => Some(Section::Screens),
            Key::Camera => Some(Section::Privacy),
            Key::ComputerName => Some(Section::Accounts),
            Key::DesktopCard => Some(Section::Cards),
            Key::Font(_) => Some(Section::Background),
            Key::AutoLogin => Some(Section::Accounts),
            Key::Access(_) | Key::ColourFilter | Key::AccessStep(_) => Some(Section::Accessibility),
            Key::NightLightStep(_) => Some(Section::Screens),
            Key::Switch(_) | Key::Wifi | Key::Bluetooth | Key::Wallpaper | Key::DictationModel | Key::UpdatePause => None,
            // Read on the disk at each use (dnd_schedule::load, the slideshow's drop-in file).
            Key::DndHour(_) | Key::SlideshowInterval => None,
            // Read on the disk at each use (hot_corners::load).
            Key::HotCorner(_) => None,
        }
    }

    /// Values a key takes from a FIXED list of the code (the window's arrows walk it); `None` = no fixed list.
    pub fn fixed_offered(self) -> Option<Vec<String>> {
        let decimals = |v: &[f64]| -> Vec<String> { v.iter().map(f64::to_string).collect() };
        let whole = |v: &[u32]| -> Vec<String> { v.iter().map(u32::to_string).collect() };
        Some(match self {
            Key::AccessStep(0) => decimals(&super::access::TEXTS),
            Key::AccessStep(1) => whole(&super::access::POINTERS),
            Key::AccessStep(_) => decimals(&super::access::MAGNIFIER),
            Key::NightLightStep(2) => whole(&super::nightlight::WARMTHS),
            Key::SlideshowInterval => whole(&super::background::INTERVALS),
            Key::HotCorner(_) => crate::hot_corners::Gesture::ALL.iter().map(|g| g.word().to_string()).collect(),
            _ => return None,
        })
    }

    pub fn from_name(n: &str) -> Option<Key> {
        Key::ALL.into_iter().chain(Key::FAMILIES).find(|k| k.name() == n)
    }

    pub fn family(self) -> bool {
        Key::FAMILIES.contains(&self)
    }
}

/// What the caller asks (D-Bus `Reglage(as)`, the same words as the command). The member of a family key is the
/// text after the first `:` (`vpn:Office`); `lire <family>` without member lists the members.
#[derive(Debug, PartialEq, Eq)]
pub enum Request {
    /// `liste`: answered at once, values of the keys read without a section, `?` for the others.
    List,
    /// `tout` (`coquille reglage` without argument): every key WITH its value, each section entered once.
    All,
    Read(Key, Option<String>),
    Set(Key, Option<String>, String),
}

pub fn request(args: &[String]) -> Result<Request, String> {
    let key = |n: &str| -> Result<(Key, Option<String>), String> {
        let (name, member) = match n.split_once(':') {
            Some((k, m)) => (k, Some(m.to_string())),
            None => (n, None),
        };
        let k = Key::from_name(name).ok_or_else(|| format!("unknown setting '{name}' (list: coquille reglage liste)"))?;
        match (k.family(), &member) {
            (false, Some(_)) => Err(format!("{name} has no member (write it without ':')")),
            (true, Some(m)) if m.is_empty() => Err(format!("{name}: member empty (read the members: coquille reglage lire {name})")),
            _ => Ok((k, member)),
        }
    };
    match args.iter().map(String::as_str).collect::<Vec<_>>().as_slice() {
        ["liste"] => Ok(Request::List),
        ["tout"] => Ok(Request::All),
        ["lire", k] => key(k).map(|(k, m)| Request::Read(k, m)),
        ["regler", k, v] => {
            let (k, m) = key(k)?;
            if k.family() && m.is_none() {
                return Err(format!("{} needs a member: {}:<name> (read them: coquille reglage lire {})", k.name(), k.name(), k.name()));
            }
            Ok(Request::Set(k, m, (*v).to_string()))
        }
        _ => Err("usage: liste | tout | lire <key> | regler <key> <value>".into()),
    }
}

pub fn on_off(v: &str) -> Result<bool, String> {
    match v {
        "on" => Ok(true),
        "off" => Ok(false),
        _ => Err(format!("'{v}': expected on or off")),
    }
}

pub fn text_on_off(b: bool) -> &'static str {
    if b { "on" } else { "off" }
}

/// What the piece knows NOW about the key, read from the state its section loaded.
#[derive(Default)]
pub struct Now<'a> {
    /// The value it has (`None` = not known yet).
    pub value: Option<&'a str>,
    /// Values the system offers for a choice (profiles, zones, devices, layouts, languages, images, models).
    pub offered: &'a [String],
    /// Number the click's action carries: default device's node id (volume, mute), node id of the device asked
    /// (sound-output), position of the member (vpn), position now (language).
    pub target: Option<i32>,
}

/// The actions the click sends to give `k` the value `value`, and the value the window will then show (compared
/// with the one read back). Empty list = already at that value: nothing is played (a toggle played twice would
/// undo itself).
pub fn to_actions(k: Key, value: &str, now: &Now) -> Result<(Vec<Action>, String), String> {
    let choice = |v: &str| -> Result<usize, String> {
        now.offered.iter().position(|o| o == v).ok_or_else(|| format!("'{v}' is not offered for {} ({} known)", k.name(), now.offered.len()))
    };
    let target = || now.target.ok_or_else(|| format!("{} is not known yet (its service is absent)", k.name()));
    let number = |lo: f32, hi: f32, step: f32| -> Result<f32, String> {
        let n: f32 = value.parse().map_err(|_| format!("'{value}': expected a number for {}", k.name()))?;
        let on_step = ((n - lo) / step).round() * step + lo;
        if !(lo..=hi).contains(&n) || (n - on_step).abs() > 1e-4 {
            return Err(format!("'{value}': {} takes {}", k.name(), k.values()));
        }
        Ok(n)
    };
    let expected = |e: String, a: Vec<Action>| Ok((if now.value == Some(e.as_str()) { Vec::new() } else { a }, e));
    match k {
        Key::PowerProfile => {
            choice(value)?;
            expected(value.into(), vec![Action::PowerProfile(value.into())])
        }
        Key::TimeZone => {
            choice(value)?;
            expected(value.into(), vec![Action::DateTimezone(value.into())])
        }
        Key::Volume(io) => {
            let n = number(0.0, 100.0, 1.0)?;
            let id = target()?;
            expected(format!("{}", n as i32), vec![Action::Volume(io.g(), id, n / 100.0)])
        }
        Key::SoundDevice(io) => {
            choice(value)?;
            expected(value.into(), vec![Action::Default(io.g(), target()?)])
        }
        Key::Input(InputKey::Speed) => {
            let n = number(-1.0, 1.0, 0.05)?;
            expected(format!("{n:.2}"), vec![Action::InputCursor(0, (n + 1.0) / 2.0)])
        }
        Key::Input(InputKey::RepeatRate) => {
            let n = number(10.0, 60.0, 1.0)?;
            expected(format!("{}", n as i32), vec![Action::InputCursor(1, (n - 10.0) / 50.0)])
        }
        Key::Input(InputKey::RepeatDelay) => {
            let n = number(150.0, 1000.0, 50.0)?;
            expected(format!("{}", n as i32), vec![Action::InputCursor(2, (n - 150.0) / 850.0)])
        }
        Key::Input(InputKey::Layout) => {
            choice(value)?;
            expected(value.into(), vec![Action::InputLayout(value.into())])
        }
        Key::Input(InputKey::ScrollSpeed) => {
            let n = number(0.2, 3.0, 0.1)?;
            expected(format!("{n:.1}"), vec![Action::InputCursor(3, (n - 0.2) / 2.8)])
        }
        Key::Look(i) => {
            let (lo, hi) = super::window_look::BOUNDS[usize::from(i.min(3))];
            let n = number(lo as f32, hi as f32, 1.0)?;
            expected(format!("{}", n as i32), vec![Action::LookCursor(i32::from(i.min(3)), (n - lo as f32) / (hi - lo) as f32)])
        }
        Key::Delay(which) => {
            let to = choice(value)? as i32;
            let from = now.value.and_then(|v| now.offered.iter().position(|o| o == v)).ok_or_else(|| format!("{} is not known yet", k.name()))? as i32;
            expected(value.into(), vec![Action::PowerDelay(which as i32, to - from)])
        }
        Key::Language => {
            let to = choice(value)? as i32;
            expected(value.into(), vec![Action::DateLanguageNeighbor(to - target()?), Action::DateLanguageApply])
        }
        Key::Format => {
            let to = choice(value)? as i32;
            expected(value.into(), vec![Action::DateFormatNeighbor(to - target()?), Action::DateFormatApply])
        }
        Key::Wallpaper => {
            choice(value)?;
            expected(value.into(), vec![Action::BackgroundChoose(value.into())])
        }
        Key::DictationModel => {
            choice(value)?;
            expected(value.into(), vec![Action::DictationChoose(value.into())])
        }
        Key::DesktopCard => {
            let to = choice(value)? as i32;
            expected(value.into(), vec![Action::GpuDesktop(to - target()?)])
        }
        Key::ComputerName => {
            // The SAME check as the window's (computer_name.rs): a refused name never reaches hostname1.
            let n = super::computer_name::check(value).map_err(|r| format!("'{value}': {} ({})", r.why(), k.values()))?;
            expected(n.clone(), vec![Action::ComputerName(n)])
        }
        Key::Font(which) => {
            // The window's arrows by a whole jump; a family in place but absent from the list counts as « before the
            // first » (fonts::neighbor), so the jump still lands on the value asked.
            let to = choice(value)? as i32;
            let from = now.value.and_then(|v| now.offered.iter().position(|o| o == v)).map_or(-1, |p| p as i32);
            expected(value.into(), vec![Action::FontNeighbor(which as i32, to - from)])
        }
        Key::AccessStep(_) | Key::NightLightStep(2) | Key::SlideshowInterval => {
            // The window's arrows by a whole jump from the value in place (like the delays): one action, one apply.
            let to = choice(value)? as i32;
            let from = now.value.and_then(|v| now.offered.iter().position(|o| o == v)).ok_or_else(|| format!("{} is not known yet", k.name()))? as i32;
            let a = match k {
                Key::AccessStep(i) => Action::AccNeighbor(i32::from(i.min(2)), to - from),
                Key::NightLightStep(_) => Action::VeiNeighbor(2, to - from),
                _ => Action::BackgroundSlideNeighbor(to - from),
            };
            expected(value.into(), vec![a])
        }
        Key::NightLightStep(which) | Key::DndHour(which) => {
            let refused = || format!("'{value}': {} takes {}", k.name(), k.values());
            let to = crate::hour::minutes_of(value).ok_or_else(refused)?;
            let from = now.value.and_then(crate::hour::minutes_of).ok_or_else(|| format!("{} is not known yet", k.name()))?;
            // The step of the file that keeps the hours (both 30 minutes today, each read from its own owner).
            let step = if matches!(k, Key::DndHour(_)) { crate::dnd_schedule::STEP_MINUTES } else { super::nightlight::STEP_MINUTES.unsigned_abs() };
            let n = clock_steps(from, to, step).ok_or_else(|| format!("'{value}': {} moves by 30 minutes from {}", k.name(), crate::hour::hhmm(from)))?;
            let which = i32::from(which.min(1));
            let a = if matches!(k, Key::DndHour(_)) { Action::DndNeighbor(which, n) } else { Action::VeiNeighbor(which, n) };
            expected(crate::hour::hhmm(to), vec![a])
        }
        Key::HotCorner(i) => {
            // The window's ‹ › by a whole jump from the gesture in place (the arrows go around: the jump lands exactly).
            use crate::hot_corners::Gesture;
            let to = Gesture::from_word(value).ok_or_else(|| format!("'{value}': {} takes {}", k.name(), k.values()))?;
            let from = now.value.and_then(Gesture::from_word).ok_or_else(|| format!("{} is not known yet", k.name()))?;
            expected(to.word().into(), vec![Action::CornerNeighbor(i32::from(i.min(3)), to.index() as i32 - from.index() as i32)])
        }
        Key::UpdatePause => {
            let refused = || format!("'{value}': {} takes {}", k.name(), k.values());
            let d: u32 = value.parse().map_err(|_| refused())?;
            if d != 0 && !super::updates::PAUSES.contains(&d) {
                return Err(refused());
            }
            expected(d.to_string(), vec![Action::UpdatePause(d as i32)])
        }
        Key::DefaultSystem => {
            // Two systems: the window's arrow switches; the same value again = nothing to do.
            if value != "windows" && value != "linux" {
                return Err(format!("'{value}': {} takes {}", k.name(), k.values()));
            }
            let from = now.value.ok_or_else(|| format!("{} is not known (no Windows boot entry)", k.name()))?;
            expected(value.into(), if from == value { vec![] } else { vec![Action::PowerBoot] })
        }
        Key::ColourFilter => {
            let i = super::access::FILTERS.iter().position(|(c, _)| *c == value).ok_or_else(|| format!("'{value}': {} takes {}", k.name(), k.values()))?;
            expected(value.into(), vec![Action::AccFilter(i as i32)])
        }
        _ => {
            let b = on_off(value)?;
            let a = match k {
                Key::Switch(Switch::Phone) => Action::PhoneActivate(b),
                Key::Switch(Switch::Sounds) => Action::SoundsToggle,
                Key::Switch(Switch::BatteryApps) => Action::BaToggle,
                Key::Switch(Switch::Cleanup) => Action::EspAuto,
                Key::Switch(Switch::RemoteDesktop) => Action::RdToggle,
                Key::Switch(Switch::BackBack) => Action::UpdateBackToggle,
                Key::Switch(Switch::Shortcuts) => Action::KeysToggle,
                Key::Switch(Switch::Slideshow) => Action::BackgroundSlide,
                Key::Switch(Switch::ModeLight) => Action::BackgroundModeLight,
                Key::Switch(Switch::Tor) => Action::TorToggle,
                Key::Switch(Switch::DockAlwaysShown) => Action::DockAlwaysToggle,
                Key::Switch(Switch::DndSchedule) => Action::DndToggle,
                Key::Switch(Switch::AutoUpdate) => Action::UpdateAutoToggle,
                Key::Switch(Switch::LiveCaptions) => Action::AccToggle(super::access::TOGGLE_CAPTIONS),
                Key::Wifi => Action::WifiTurnOn(b),
                Key::Bluetooth => Action::BtTurnOn(b),
                Key::TimeAuto => Action::DateNtp(b),
                Key::Firewall => Action::PnFirewall,
                Key::Mute(io) => Action::Mute(io.g(), target()?),
                Key::Input(InputKey::NaturalMouse) => Action::InputToggle(0),
                Key::Input(InputKey::NaturalTouchpad) => Action::InputToggle(1),
                Key::Input(InputKey::TapToClick) => Action::InputToggle(2),
                Key::Input(InputKey::FollowMouse) => Action::InputToggle(3),
                Key::Access(i) => Action::AccToggle(i as i32),
                Key::NightLight => Action::VeiToggle,
                Key::Camera => Action::ConfCamera,
                Key::Vpn => Action::PnConnect(target()?),
                Key::VpnAlways => Action::PnAlways(target()?),
                Key::AutoLogin => Action::AcctAutologin(b),
                Key::PowerProfile
                | Key::TimeZone
                | Key::Volume(_)
                | Key::SoundDevice(_)
                | Key::Input(InputKey::Speed | InputKey::RepeatRate | InputKey::RepeatDelay | InputKey::Layout | InputKey::ScrollSpeed)
                | Key::Look(_)
                | Key::Delay(_)
                | Key::Language
                | Key::Format
                | Key::Wallpaper
                | Key::DictationModel
                | Key::DesktopCard
                | Key::ComputerName
                | Key::Font(_)
                | Key::UpdatePause
                | Key::ColourFilter
                | Key::AccessStep(_)
                | Key::NightLightStep(_)
                | Key::DndHour(_)
                | Key::SlideshowInterval
                | Key::HotCorner(_)
                | Key::DefaultSystem => unreachable!("handled above"),
            };
            expected(text_on_off(b).into(), vec![a])
        }
    }
}

/// Signed number of `step`-minute steps from `from` to `to` around the clock, the SHORT way (12 h exactly = forward);
/// `None` = `to` is not on the grid of `step` from `from` (the arrows of the window would never land on it).
pub fn clock_steps(from: u32, to: u32, step: u32) -> Option<i32> {
    let day = 24 * 60;
    let d = (i64::from(to) - i64::from(from)).rem_euclid(day);
    if step == 0 || d % i64::from(step) != 0 {
        return None;
    }
    let (n, per_day) = (d / i64::from(step), day / i64::from(step));
    let signed = if n > per_day / 2 { n - per_day } else { n };
    i32::try_from(signed).ok()
}

/// One line of `liste` / `tout`: key, value (`?` = not known), accepted values.
pub fn list_line(name: &str, value: Option<&str>, values: &str) -> String {
    format!("{name} {} {values}\n", value.unwrap_or("?"))
}

/// The sections whose loading fills the keys' state, each ONCE, in the order of `Key::ALL` (`tout` enters them all).
pub fn sections() -> Vec<Section> {
    let mut v: Vec<Section> = Vec::new();
    for s in Key::ALL.into_iter().filter_map(Key::section) {
        if !v.contains(&s) {
            v.push(s);
        }
    }
    v
}

/// Why an `Action` has no key: CLOSED list of kinds (rule « a door + typed exceptions »).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[cfg(test)]
pub enum NotASetting {
    /// Moves inside the window (section, list position, search text): no state of the system changes.
    Navigation,
    /// Timer of the piece (countdown, slideshow tick): nobody asks it.
    Tick,
    /// A step of a dialog the window leads (password, shortcut capture, trial to keep or revert): it exists only
    /// while the window shows it.
    Dialog,
    /// A one-shot ACT, not a value (search, install, clean, remove, connect a chosen network, import a file):
    /// an agent does it through the window by name (`ordi_activer`), never as a setting.
    Act,
    /// A setting whose value is a whole FORM (proxy server and port, hotspot name and password): set through
    /// the window's fields by name (`ordi_taper`). Known, not done as a key: one value per form.
    Form,
    /// A setting played as a TRIAL the user keeps on screen within 15 s (display mode, scale, options, main
    /// display, like Windows): an agent cannot see the screen it would break.
    Trial,
    /// A setting per member of a list held by another owner (notifications per app, graphics card per app,
    /// default app per kind, backup per disk): known, not done as a key.
    PerMember,
}

/// Every `Action` variant without a key, with its kind. 🛑 A variant added to `Action` MUST get a key or a line
/// here (test `every_action_has_a_key_or_a_typed_exception`); a line whose variant is gone or keyed is red.
#[cfg(test)]
pub const NOT_SETTINGS: &[(&str, NotASetting)] = &[
    ("Section", NotASetting::Navigation),
    ("Close", NotASetting::Navigation),
    ("BtRunSearch", NotASetting::Act),
    ("BtEndSearch", NotASetting::Tick),
    ("BtAct", NotASetting::Act),
    ("BtAnswer", NotASetting::Dialog),
    ("WifiRefresh", NotASetting::Act),
    ("WifiChoose", NotASetting::Act),
    ("WifiValidate", NotASetting::Dialog),
    ("ShareToggle", NotASetting::Form),
    ("ProxyToggle", NotASetting::Form),
    ("WifiCancel", NotASetting::Dialog),
    ("WifiForget", NotASetting::Act),
    ("ScreenMode", NotASetting::Trial),
    ("ScreenScale", NotASetting::Trial),
    ("ScreenApply", NotASetting::Trial),
    ("ScreenOption", NotASetting::Trial),
    ("ScreenMoved", NotASetting::Navigation),
    ("ScreenIdentifier", NotASetting::Act),
    ("ScreenIdentifierEnd", NotASetting::Tick),
    ("ScreenMain", NotASetting::Trial),
    ("ScreenBrightness", NotASetting::PerMember),
    ("ScreenBrightnessStep", NotASetting::PerMember),
    ("ScreenKeep", NotASetting::Dialog),
    ("ScreenRevert", NotASetting::Dialog),
    ("ScreenSecond", NotASetting::Tick),
    ("BackgroundNext", NotASetting::Tick),
    ("GpuChoice", NotASetting::PerMember),
    ("GpuSignOut", NotASetting::Act),
    ("PhoneAct", NotASetting::Act),
    ("PhoneSend", NotASetting::Act),
    ("PhoneResend", NotASetting::Tick),
    ("DateSearch", NotASetting::Navigation),
    ("InputSearch", NotASetting::Navigation),
    ("InputLogin", NotASetting::Act),
    ("UpdateRunSearch", NotASetting::Act),
    ("UpdateInstaller", NotASetting::Act),
    ("UpdateRevert", NotASetting::Act),
    ("UpdateBackCancel", NotASetting::Dialog),
    ("UpdateBackSecond", NotASetting::Tick),
    ("UpdateRestart", NotASetting::Act),
    ("KeysModifier", NotASetting::Dialog),
    ("KeysDefault", NotASetting::Act),
    ("KeysKey", NotASetting::Dialog),
    ("KeysMouse", NotASetting::Dialog),
    ("KeysFind", NotASetting::Navigation),
    ("KeysAdd", NotASetting::Act),
    ("LogRunSearch", NotASetting::Act),
    ("LogPackage", NotASetting::Act),
    ("LogDefault", NotASetting::PerMember),
    ("LogStartup", NotASetting::Act),
    ("GamesInstall", NotASetting::Act),
    ("GamesOpen", NotASetting::Act),
    ("GamesCard", NotASetting::PerMember),
    ("EspClean", NotASetting::Act),
    ("SaveRefresh", NotASetting::Act),
    ("SaveDiskNeighbor", NotASetting::Navigation),
    ("SaveToggle", NotASetting::PerMember),
    ("SaveNow", NotASetting::Act),
    ("ConfRemove", NotASetting::Act),
    ("ConfWipeClipboard", NotASetting::Act),
    ("PnImport", NotASetting::Act),
    ("PnIdValidate", NotASetting::Dialog),
    ("PnIdCancel", NotASetting::Dialog),
    ("IkAdd", NotASetting::Form),
    ("ImpFind", NotASetting::Act),
    ("ImpAct", NotASetting::Act),
    ("AcctChangePwd", NotASetting::Form),
    ("AcctAdd", NotASetting::Form),
    ("AcctNameChange", NotASetting::Form),
    ("AcctAct", NotASetting::Act),
    ("AcctFingerprint", NotASetting::Act),
    ("NotifToggle", NotASetting::PerMember),
    ("BaTick", NotASetting::Tick),
];

#[cfg(test)]
mod tests;
