//! Hyprland's event socket (`.socket2.sock`) translated into TYPED events, + one-off requests (`.socket.sock`).
//! 🛑 The shell is the ONLY listener of the socket in the whole desktop (it took over the role of mode-jeu.sh):
//! if a piece wants to react to a Hyprland event, it receives it through the bus (`Event::Hypr`), NEVER by
//! opening a second socket nor by starting socat.
//! Official format (Hyprland wiki « IPC »): one line `NAME>>DATA\n` per event.

#[path = "../../commun/hypr.rs"]
#[allow(dead_code)]
pub mod common;

/// Help of the shortcuts read in hyprland.lua (launcher, help mode).
#[path = "hypr_help.rs"]
pub mod help;
#[path = "hypr_shortcuts.rs"]
pub mod shortcuts;
/// Gestures on one window (buttons of the bar, menus, title dragged).
#[path = "hypr_window.rs"]
pub mod window;
/// Where a window is, and how it goes back there after a crash of the desktop.
#[path = "hypr_place.rs"]
pub mod place;
#[path = "hypr_silent.rs"]
pub mod frozen;
#[path = "hypr_front.rs"]
pub mod front;

use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::time::Duration;

/// Hyprland event, typed. `Autre` keeps everything that is not (yet) typed: nothing is lost.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum EventHypr {
    /// `workspacev2>>ID,NAME` : bureau actif.
    Desktop { id: i32, name: String },
    /// `fullscreen>>1` / `fullscreen>>0`.
    FullScreen(bool),
    /// `activewindow>>CLASS,TITLE` (active window; empty = none).
    WindowActive { class: String, title: String },
    /// `openwindow>>ADDRESS,DESKTOP,CLASS,TITLE`.
    WindowOpen { address: String, desktop: String, class: String, title: String },
    /// `closewindow>>ADDRESS`.
    WindowClosed { address: String },
    /// `monitoradded>>NAME` / `monitorremoved>>NAME`.
    ScreenAdded(String),
    ScreenRemoved(String),
    /// `urgent>>ADDRESS`.
    Urgent { address: String },
    Other { name: String, data: String },
}

/// Translates ONE line. PURE function (tested).
pub fn translate(line: &str) -> Option<EventHypr> {
    let (name, data) = line.split_once(">>")?;
    let e = match name {
        "workspacev2" => {
            let (id, n) = data.split_once(',')?;
            EventHypr::Desktop { id: id.trim().parse().ok()?, name: n.to_string() }
        }
        "fullscreen" => EventHypr::FullScreen(data.trim() == "1"),
        "activewindow" => {
            let (c, t) = data.split_once(',').unwrap_or((data, ""));
            EventHypr::WindowActive { class: c.to_string(), title: t.to_string() }
        }
        "openwindow" => {
            // The title may contain commas: 4 pieces at most.
            let mut p = data.splitn(4, ',');
            EventHypr::WindowOpen {
                address: p.next()?.to_string(),
                desktop: p.next()?.to_string(),
                class: p.next()?.to_string(),
                title: p.next().unwrap_or("").to_string(),
            }
        }
        "closewindow" => EventHypr::WindowClosed { address: data.to_string() },
        "monitoradded" => EventHypr::ScreenAdded(data.to_string()),
        "monitorremoved" => EventHypr::ScreenRemoved(data.to_string()),
        "urgent" => EventHypr::Urgent { address: data.to_string() },
        _ => EventHypr::Other { name: name.to_string(), data: data.to_string() },
    };
    Some(e)
}

/// ONE-OFF request on `.socket.sock` (e.g. `j/clients`, `j/activeworkspace`): local socket, Hyprland answers
/// at once. ⚠️ NEVER in a loop nor on a timer: the following changes arrive through the events.
pub fn request(command: &str) -> Option<String> {
    ask(&common::folder_hypr()?, command, ANSWERS_WITHIN).ok()
}

/// A frozen Hyprland never freezes the shell with it. Longer than the wait for a card that restarts (reprise.sh, 10 s).
const ANSWERS_WITHIN: Duration = Duration::from_secs(15);

fn ask(folder: &std::path::Path, command: &str, limit: Duration) -> std::io::Result<String> {
    let mut s = UnixStream::connect(folder.join(".socket.sock"))?;
    s.set_read_timeout(Some(limit))?;
    s.set_write_timeout(Some(limit))?;
    s.write_all(command.as_bytes())?;
    let mut rep = String::new();
    s.read_to_string(&mut rep)?;
    Ok(rep)
}

/// Hyprland address (`0x5a1b` or `5a1b`) in the form WITHOUT `0x`.
pub fn address(a: &str) -> String {
    a.trim().trim_start_matches("0x").to_string()
}

/// A window as `j/clients` describes it (Hyprland's official JSON).
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Client {
    /// Sans `0x`.
    pub address: String,
    pub class: String,
    pub title: String,
    /// Name of the workspace (`workspace.name`).
    pub desktop: String,
    /// `focusHistoryID`: 0 = the active window, then from the most recent to the oldest.
    pub recency: i64,
    /// `stableId`: identifier of the ext-foreign-toplevel handle, the one `grim -T` expects (measured on 30/11/2026,
    /// Hyprland 0.57.2 + grim 1.5.0: window of another workspace captured without changing the active workspace).
    pub stable: String,
    /// `workspace.id` (`i64::MIN` if absent: no workspace is attached to it).
    pub desktop_id: i64,
    /// `monitor`: number of the screen (`i64::MIN` if absent).
    pub screen: i64,
    /// `hidden` (collapsed group, closed special workspace): covers nothing.
    pub hidden: bool,
    /// `floating`: drawn above every tiled window, whatever has the keyboard.
    pub floating: bool,
    /// `at` and `size`, global pixels; absent ⇒ (0, 0) (null size: covers nothing).
    pub position: (i32, i32),
    pub size: (i32, i32),
    /// The window is FULL SCREEN (game, film, presentation): `fullscreen` of `j/clients`, an integer since
    /// Hyprland 0.42 (bit 1 = maximized, bit 2 = full screen; maximized alone is NOT full screen), a boolean before.
    pub fullscreen: bool,
    /// Maximised (bit 1 of the same field): the bar stays.
    pub maximised: bool,
    /// `pid` of the program that owns the window (0 if absent).
    pub pid: u32,
}

/// `fullscreen` field of `j/clients` ⇒ full screen or not (integer mode or older boolean). PURE.
fn fullscreen_of(v: Option<&crate::json::Json>) -> bool {
    match v {
        Some(j) => j.integer().map(|m| m & 2 != 0).or_else(|| j.boolean()).unwrap_or(false),
        None => false,
    }
}

fn client_of(c: &crate::json::Json) -> Client {
    use crate::json::Json;
    let t = |k: &str| c.field(k).and_then(Json::text).unwrap_or("").to_string();
    let pair = |k: &str| -> (i32, i32) {
        let l = c.field(k).map(|x| x.list()).unwrap_or(&[]);
        (l.first().and_then(Json::number).unwrap_or(0.0) as i32, l.get(1).and_then(Json::number).unwrap_or(0.0) as i32)
    };
    Client {
        address: address(&t("address")),
        class: t("class"),
        title: t("title"),
        desktop: c.field("workspace").and_then(|w| w.field("name")).and_then(Json::text).unwrap_or("").to_string(),
        recency: c.field("focusHistoryID").and_then(Json::integer).unwrap_or(i64::MAX),
        stable: t("stableId"),
        desktop_id: c.field("workspace").and_then(|w| w.field("id")).and_then(Json::integer).unwrap_or(i64::MIN),
        screen: c.field("monitor").and_then(Json::integer).unwrap_or(i64::MIN),
        hidden: c.field("hidden").and_then(Json::boolean).unwrap_or(false),
        floating: c.field("floating").and_then(Json::boolean).unwrap_or(false),
        position: pair("at"),
        size: pair("size"),
        fullscreen: fullscreen_of(c.field("fullscreen")),
        maximised: c.field("fullscreen").and_then(Json::integer) == Some(1),
        pid: c.field("pid").and_then(Json::integer).and_then(|p| p.try_into().ok()).unwrap_or(0),
    }
}

/// `j/clients` => SHOWN windows (`mapped`), from the most recent to the oldest. PURE (tested).
/// `None` = unreadable JSON (Hyprland absent or error reply), never an invented empty list.
pub fn clients(text: &str) -> Option<Vec<Client>> {
    use crate::json::Json;
    let j = Json::read(text).ok()?;
    let mut v: Vec<Client> = j.list().iter().filter(|c| c.field("mapped").and_then(Json::boolean) != Some(false)).map(client_of).collect();
    v.sort_by_key(|c| c.recency);
    Some(v)
}

/// ONE window (`j/activewindow`) ⇒ `Client`; unreadable JSON ⇒ `None`. No window (`{}`) ⇒ empty address.
pub fn client_read(text: &str) -> Option<Client> {
    Some(client_of(&crate::json::Json::read(text).ok()?))
}

/// Workspace (`j/workspaces`): number and screen that holds it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Desktop {
    pub id: i64,
    pub screen: String,
}

/// `j/workspaces` ⇒ workspaces; unreadable ⇒ `None`. PURE (tested).
pub fn desktops_read(text: &str) -> Option<Vec<Desktop>> {
    use crate::json::Json;
    let j = Json::read(text).ok()?;
    Some(j.list().iter().filter_map(|b| Some(Desktop { id: b.field("id").and_then(Json::integer)?, screen: b.field("monitor").and_then(Json::text)?.to_string() })).collect())
}

/// Failed screen reading: Hyprland unreachable or unreadable reply (the capture says which).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ErrorHypr {
    Unreachable,
    Unreadable(String),
}

impl std::fmt::Display for ErrorHypr {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            ErrorHypr::Unreachable => write!(f, "Hyprland is not responding"),
            ErrorHypr::Unreadable(e) => write!(f, "Hyprland answered wrongly: {e}"),
        }
    }
}

// ───── TYPED READINGS (02/12/2026): the pieces' only doors (through `Context`), the JSON never leaves here ─────

/// Which screens a reading asks for (`Context::screens_hypr`). 🛑 Never a `bool` again (16/12/2026): a
/// `screens_hypr(false)` neither reads nor mutates; the dock's flipped literal was BLIND to every test.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Which {
    /// The screens lit now (bars, dock, corners, capture, gauge).
    Lit,
    /// Every screen, the off ones included (Settings > Displays turns them back on).
    WithOff,
}

/// Screens: the lit ones, or every one with the off ones.
pub fn screens(which: Which) -> Result<Vec<crate::monitors::Monitor>, ErrorHypr> {
    let reading = match which {
        Which::Lit => Reading::Screens,
        Which::WithOff => Reading::ScreensAll,
    };
    let t = read(reading).ok_or(ErrorHypr::Unreachable)?;
    crate::monitors::read_monitors(&t).map_err(ErrorHypr::Unreadable)
}

/// Shown windows, from the most recent to the oldest.
pub fn windows() -> Option<Vec<Client>> {
    clients(&read(Reading::Windows)?)
}

/// A Hyprland session is DECLARED to this process (`HYPRLAND_INSTANCE_SIGNATURE` + `XDG_RUNTIME_DIR`): only then can
/// « Hyprland does not answer » mean something (the automatic update, coquille/src/settings/updates_auto.rs).
pub fn session() -> bool {
    common::folder_hypr().is_some()
}

/// Program and arguments that check a Hyprland config WITHOUT starting a compositor (`--verify-config`, prints
/// « config ok » when it loads). `program` = the installed binary or a new one unpacked aside (guarded update).
pub fn argv_verify<'a>(program: &'a str, config: &'a str) -> [&'a str; 4] {
    [program, "--verify-config", "-c", config]
}

/// Installed Hyprland binary (package hyprland).
pub const PROGRAM: &str = "Hyprland";

/// `--verify-config` output ⇒ the config loads. PURE.
pub fn verify_ok(output: &str) -> bool {
    output.lines().any(|l| l.trim() == "config ok")
}

/// Active window; none ⇒ `None`.
pub fn window_active() -> Option<Client> {
    client_read(&read(Reading::WindowActive)?).filter(|c| !c.address.is_empty())
}

pub fn desktops() -> Option<Vec<Desktop>> {
    desktops_read(&read(Reading::Desktops)?)
}

// ───── Hyprland's DIALECT: the ONLY place that writes it (operator, 01/12/2026: shell INDEPENDENT of Hyprland) ─────
// 🛑 Everything specific to Hyprland (`hyprctl`, `.socket.sock`, `j/…` requests, Lua `hl.…`) lives HERE or in the settings
// door (`settings_hypr.rs`): replacing Hyprland = rewriting these two modules only. A piece asks for a
// READING (`Reading`) or receives an OPAQUE `Lua` (private field: only this module makes one) that it passes to the Contexte.
// Guard: tests/statique/77-hyprland-isole.sh (seen red on a `"hyprctl"` put in a piece).

/// Hyprland Lua code, OPAQUE: a piece can neither write nor modify it, only pass it on.
#[derive(Clone, Debug, PartialEq)]
pub struct Lua(String);

impl Lua {
    pub fn text(&self) -> &str {
        &self.0
    }
}

/// READING a `Lua` is free (journal, tests); only its MAKING is reserved to this module.
impl std::ops::Deref for Lua {
    type Target = str;
    fn deref(&self) -> &str {
        &self.0
    }
}
impl PartialEq<&str> for Lua {
    fn eq(&self, other: &&str) -> bool {
        self.0 == *other
    }
}

/// The ONLY readings asked of Hyprland.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Reading {
    /// Screens on.
    Screens,
    /// Screens, OFF ones included (Settings > Displays: without them, a screen turned off disappears from the page and never comes back on).
    ScreensAll,
    Windows,
    WindowActive,
    Desktops,
    /// Errors of the loaded config (`[""]` when there is none, measured on 13/12/2026): the boot health check.
    ConfigErrors,
    /// Value of an option: CLOSED list `OptionHypr` (the dialect's name only lives here).
    Option(OptionHypr),
}

/// Hyprland option read by a piece. 🛑 CLOSED list: the NAME (`input:sensitivity`…) only exists in `name()`,
/// never in a piece (guard 77). New need = a variant here + its case in the test `options_typed`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OptionHypr {
    Sensitivity,
    ScrollNatural,
    BlockNatural,
    TouchClick,
    Layout,
    Variant,
    /// XKB options (`grp:…`, sticky keys).
    Options,
    RepetitionSpeed,
    RepetitionDelay,
    ZoomCursor,
    Animations,
    /// Focus follows the pointer (0 = click to focus).
    FollowMouse,
    /// Wheel scroll multiplier.
    ScrollFactor,
    /// Window corner radius.
    Rounding,
    /// Gap between windows (a CSS gap: `getoption` answers `custom` « 6 6 6 6 »).
    GapsIn,
    /// Gap at the screen edges (CSS gap, same reply).
    GapsOut,
    BorderSize,
    /// Screen shader file (colour filters of Settings > Accessibility, gap 18/21); empty = none.
    ScreenShader,
}

impl OptionHypr {
    pub const fn name(self) -> &'static str {
        match self {
            OptionHypr::Sensitivity => "input:sensitivity",
            OptionHypr::ScrollNatural => "input:natural_scroll",
            OptionHypr::BlockNatural => "input:touchpad:natural_scroll",
            OptionHypr::TouchClick => "input:touchpad:tap-to-click",
            OptionHypr::Layout => "input:kb_layout",
            OptionHypr::Variant => "input:kb_variant",
            OptionHypr::Options => "input:kb_options",
            OptionHypr::RepetitionSpeed => "input:repeat_rate",
            OptionHypr::RepetitionDelay => "input:repeat_delay",
            OptionHypr::ZoomCursor => "cursor:zoom_factor",
            OptionHypr::Animations => "animations:enabled",
            OptionHypr::FollowMouse => "input:follow_mouse",
            OptionHypr::ScrollFactor => "input:scroll_factor",
            OptionHypr::Rounding => "decoration:rounding",
            OptionHypr::GapsIn => "general:gaps_in",
            OptionHypr::GapsOut => "general:gaps_out",
            OptionHypr::BorderSize => "general:border_size",
            OptionHypr::ScreenShader => "decoration:screen_shader",
        }
    }
}

/// TYPED option value (`getoption` reply read here only: `float`, `int`, `bool`, `str`).
#[derive(Clone, Debug, PartialEq)]
pub enum ValueHypr {
    Number(f64),
    Yes(bool),
    Text(String),
}

impl ValueHypr {
    pub fn number(&self) -> Option<f64> {
        match self {
            ValueHypr::Number(n) => Some(*n),
            _ => None,
        }
    }
    /// Boolean: `bool`, or non-zero `int` (Hyprland returns either depending on the option).
    pub fn yes(&self) -> Option<bool> {
        match self {
            ValueHypr::Yes(b) => Some(*b),
            ValueHypr::Number(n) => Some(*n != 0.0),
            ValueHypr::Text(_) => None,
        }
    }
    pub fn text(&self) -> Option<&str> {
        match self {
            ValueHypr::Text(t) => Some(t),
            _ => None,
        }
    }
}

/// JSON reply of `getoption` ⇒ typed value; unreadable ⇒ `None`.
pub fn value_option(json: &str) -> Option<ValueHypr> {
    use crate::json::Json;
    let v = Json::read(json).ok()?;
    v.field("float").and_then(Json::number).map(ValueHypr::Number)
        .or_else(|| v.field("int").and_then(Json::number).map(ValueHypr::Number))
        .or_else(|| v.field("bool").and_then(Json::boolean).map(ValueHypr::Yes))
        .or_else(|| v.field("str").and_then(Json::text).map(|t| ValueHypr::Text(t.to_string())))
        // CSS gaps (`general:gaps_in`…): older Hyprland answered « custom » « top right bottom left » (kept as text); 0.57.2
        // answers « css » with the four sides GLUED (« 7777 », « 14141414 », measured 08/12): unreadable, NOT read here;
        // Settings reads its KEPT line instead (window_look::read_kept).
        .or_else(|| v.field("custom").and_then(Json::text).map(|t| ValueHypr::Text(t.to_string())))
}

impl Reading {
    pub fn command(self) -> String {
        match self {
            Reading::Screens => "j/monitors".into(),
            Reading::ScreensAll => "j/monitors all".into(),
            Reading::Windows => "j/clients".into(),
            Reading::WindowActive => "j/activewindow".into(),
            Reading::Desktops => "j/workspaces".into(),
            Reading::ConfigErrors => "j/configerrors".into(),
            Reading::Option(o) => format!("j/getoption {}", o.name()),
        }
    }
}

/// ONE-OFF reading (same rule as `request`).
pub fn read(l: Reading) -> Option<String> {
    request(&l.command())
}

/// Transient gesture through the SOCKET (`dispatch <Lua>`, the bar's form since 28/11): no process started.
pub fn gesture(l: &Lua) -> Option<()> {
    request(&format!("dispatch {}", l.text())).map(|_| ())
}

/// Log out (launcher, power mode: table of commands started after the launcher closes).
pub const ARGV_QUIT: &[&str] = &["hyprctl", "dispatch", "hl.dsp.exit()"];

/// Start of a `Lua`: `eval` = setting (kept or tried), `dispatch` = transient gesture.
pub fn argv_eval(l: &Lua) -> [&str; 3] {
    ["hyprctl", "eval", l.text()]
}
pub fn argv_gesture(l: &Lua) -> [&str; 3] {
    ["hyprctl", "dispatch", l.text()]
}
/// Theme and size of the pointer applied at once.
pub fn argv_pointer(theme: &str, size: &str) -> [String; 4] {
    ["hyprctl".into(), "setcursor".into(), theme.into(), size.into()]
}
/// SHELL commands that turn the screens off and on (hypridle.conf, written by Settings > Power and read again
/// by it: a constant, not a function, to recognise it when reading again).
pub const COMMAND_SCREENS_OFF: &str = "hyprctl dispatch 'hl.dsp.dpms({ action = \"off\" })'";
pub const COMMAND_SCREENS_ON: &str = "hyprctl dispatch 'hl.dsp.dpms({ action = \"on\" })'";

/// Value of an option of `hl.config`.
#[derive(Clone, Debug, PartialEq)]
pub enum Value {
    Yes(bool),
    Integer(i64),
    /// Number written with N decimals.
    Decimal(f64, usize),
    /// Text from a CLOSED list of the caller (never a received text): quotes and `\` refused.
    Text(String),
}

/// `hl.config({ a = { b = 1, c = { d = true } } })` from dotted paths (`"input.touchpad.tap_to_click"`),
/// in the given order. PURE (tested). Text with `"` or `\` ⇒ `None` (nothing enters the executed Lua).
pub fn config(options: &[(&str, Value)]) -> Option<Lua> {
    #[derive(Default)]
    struct Node(Vec<(String, Result<String, Node>)>);
    fn set(n: &mut Node, path: &[&str], v: String) {
        let (head, rest) = (path[0], &path[1..]);
        if rest.is_empty() {
            n.0.push((head.into(), Ok(v)));
            return;
        }
        if !n.0.iter().any(|(k, x)| k == head && x.is_err()) {
            n.0.push((head.into(), Err(Node::default())));
        }
        if let Some((_, Err(f))) = n.0.iter_mut().find(|(k, x)| k == head && x.is_err()) {
            set(f, rest, v);
        }
    }
    fn write(n: &Node) -> String {
        let p: Vec<String> = n.0.iter().map(|(k, v)| format!("{k} = {}", match v { Ok(s) => s.clone(), Err(f) => write(f) })).collect();
        format!("{{ {} }}", p.join(", "))
    }
    let mut root = Node::default();
    for (path, v) in options {
        let c: Vec<&str> = path.split('.').collect();
        if c.iter().any(|m| m.is_empty() || !m.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_')) {
            return None;
        }
        let t = match v {
            Value::Yes(b) => b.to_string(),
            Value::Integer(i) => i.to_string(),
            Value::Decimal(x, d) => format!("{x:.d$}"),
            Value::Text(s) if s.contains(['"', '\\', '\n']) => return None,
            Value::Text(s) => format!("\"{s}\""),
        };
        set(&mut root, &c, t);
    }
    Some(Lua(format!("hl.config({})", write(&root))))
}

/// What a Settings page KEEPS (30/12/2026): of the page's options, only those the user changed, now (`after` differs from
/// `before`) or earlier (already in the `kept` line). 🛑 A page of several options MUST go through here, never `config`:
/// writing the whole page froze every shipped default of the day, so a default corrected later never reached the user
/// (`follow_mouse = 1` kept with a mouse speed: every panel went on closing). Nothing chosen ⇒ `None`. Guard 62.
pub fn config_chosen(before: &[(&str, Value)], after: &[(&str, Value)], kept: Option<&str>) -> Option<Lua> {
    let chosen: Vec<_> = after.iter().filter(|o| !before.contains(o) || kept.is_some_and(|k| kept_value(k, o.0).is_some())).cloned().collect();
    if chosen.is_empty() { None } else { config(&chosen) }
}

/// Environment variable of the session: CLOSED list.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Env {
    SizePointer,
}
pub fn env(e: Env, value: u32) -> Lua {
    let name = match e { Env::SizePointer => "XCURSOR_SIZE" };
    Lua(format!("hl.env(\"{name}\", \"{value}\")"))
}

/// Several environment variables in ONE line (proxy, Settings > Private network). Name = letters, digits, `_`;
/// value without `"`, `\` nor line break; empty allowed (erases for the following applications, measured on 04/12/2026).
pub fn envs(pairs: &[(&str, &str)]) -> Result<Lua, String> {
    if pairs.is_empty() {
        return Err("no variable".into());
    }
    let mut l = Vec::with_capacity(pairs.len());
    for (name, v) in pairs {
        if name.is_empty() || !name.chars().all(|c| c.is_ascii_alphanumeric() || c == '_') || v.contains(['"', '\\', '\n']) {
            return Err(format!("variable '{name}' malformed, nothing applied"));
        }
        l.push(format!("hl.env(\"{name}\", \"{v}\")"));
    }
    Ok(Lua(l.join("; ")))
}

/// « Automatic » desktop card: a COMMENT only (Hyprland takes every card). 🛑 NEVER `hl.env("AQ_DRM_DEVICES", "")`: an EMPTY
/// list would leave aquamarine without any card (black screen); a kept block cannot be removed, hence this line.
pub const DESKTOP_AUTOMATIC: &str = "-- AQ_DRM_DEVICES: automatic (Hyprland takes every card)";

/// DESKTOP's card (Settings > Graphics cards, 08/12/2026). `AQ_DRM_DEVICES` = card paths separated by `:`, the FIRST is
/// Hyprland's primary GPU (wiki 0.57 « Environment variables » > Aquamarine and « Multi-GPU », read on 08/12/2026), set by
/// `hl.env` « before the display server initializes » ⇒ taken at the NEXT session start only (`Context::keep_hypr`).
/// 🛑 Paths RESOLVED AT EACH START from the PCI address (`/sys/class/drm/cardN/device/uevent`, `PCI_SLOT_NAME=`): `cardN`
/// changes between boots and the `by-path` links carry « : », unusable in the list (wiki « Multi-GPU »). NEVER write a
/// `/dev/dri/cardN` measured now. No card found at start ⇒ NOTHING set (Hyprland takes every card: never a black screen).
/// `f:read("*a")`: accepted by Lua 5.1 to 5.4. Empty list = `DESKTOP_AUTOMATIC`.
pub fn desktop_cards(addresses: &[String]) -> Result<Lua, String> {
    if addresses.is_empty() {
        return Ok(Lua(DESKTOP_AUTOMATIC.into()));
    }
    if let Some(a) = addresses.iter().find(|a| !crate::gpu::address_valid(a)) {
        return Err(format!("card '{a}': malformed PCI address, nothing kept"));
    }
    let list = addresses.iter().map(|a| format!("\"{a}\"")).collect::<Vec<_>>().join(", ");
    Ok(Lua(format!(
        "do local l = {{}}; for _, a in ipairs({{ {list} }}) do for n = 0, 63 do \
         local f = io.open(\"/sys/class/drm/card\" .. n .. \"/device/uevent\"); if f then local t = f:read(\"*a\") or \"\"; f:close(); \
         if t:find(\"PCI_SLOT_NAME=\" .. a, 1, true) then l[#l + 1] = \"/dev/dri/card\" .. n; break end end end end; \
         if #l > 0 then hl.env(\"AQ_DRM_DEVICES\", table.concat(l, \":\")) end end"
    )))
}

/// PCI addresses of a kept `desktop_cards` line, in order (first = the desktop's card); automatic or broken ⇒ empty. Pure.
pub fn desktop_cards_read(line: &str) -> Vec<String> {
    let Some(i) = line.find("ipairs({") else { return Vec::new() };
    let rest = &line[i + "ipairs({".len()..];
    let Some(j) = rest.find('}') else { return Vec::new() };
    rest[..j].split(',').map(|s| s.trim().trim_matches('"').to_string()).filter(|a| crate::gpu::address_valid(a)).collect()
}

/// Name of a screen or a key: letters, digits, `-`, `_` only (otherwise named refusal, nothing applied). SINGLE SOURCE
/// (guard 90: Settings > Displays copied it before 03/12/2026).
pub fn name_on(name: &str) -> Result<(), String> {
    if name.is_empty() || !name.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_') {
        return Err(format!("display '{name}': malformed name, nothing applied"));
    }
    Ok(())
}

/// Rule of ONE screen, WHOLE state (each field written, default included: an absent field KEEPS the value in place).
#[derive(Clone, Debug, PartialEq)]
pub struct RuleScreen<'a> {
    pub name: &'a str,
    pub off: bool,
    /// Width, height, refresh rate.
    pub mode: (u32, u32, f64),
    pub x: i32,
    pub y: i32,
    pub scale: f64,
    /// 0 landscape, 1 portrait, 2 landscape flipped, 3 portrait flipped.
    pub rotation: u8,
    /// Copied screen, `""` = none.
    pub copy_of: &'a str,
    /// 0 no, 1 yes, 2 fullscreen only.
    pub variable: u8,
    pub ten_bits: bool,
    /// HDR (`cm = "hdr"`, EXPERIMENTAL in the Hyprland wiki): forces `bitdepth = 10`; off = `cm = "srgb"`, the
    /// wiki's default (Monitors page, read on 07/12/2026), always WRITTEN so leaving HDR resets it.
    pub hdr: bool,
}

/// `hl.monitor({...})`. Screen off = `disabled` ALONE (Hyprland ignores the rest); copy of itself = named refusal.
/// 🛑 `mirror` ALWAYS written: `hl.monitor` starts again from the existing rule (LuaBindingsConfigRules.cpp, v0.57.2:
/// `parser.rule() = *existing`), an absent field KEEPS the copy. `mirror = ""` names no screen ⇒
/// `CMonitor::setMirror` disables it (Monitor.cpp, v0.57.2). Without it, « Extend » after « Copy » stayed copied.
pub fn screen(r: &RuleScreen) -> Result<Lua, String> {
    let name = r.name;
    name_on(name)?;
    if r.off {
        return Ok(Lua(format!(r#"hl.monitor({{ output = "{name}", disabled = true }})"#)));
    }
    if !r.copy_of.is_empty() {
        name_on(r.copy_of)?;
        if r.copy_of == name {
            return Err(format!("display '{name}': it cannot mirror itself"));
        }
    }
    let (l, h, f) = r.mode;
    Ok(Lua(format!(
        r#"hl.monitor({{ output = "{name}", mode = "{l}x{h}@{f:.2}", position = "{}x{}", scale = {}, disabled = false, transform = {}, mirror = "{}", vrr = {}, bitdepth = {}, cm = "{}" }})"#,
        r.x,
        r.y,
        r.scale,
        r.rotation.min(7),
        r.copy_of,
        r.variable.min(3),
        if r.ten_bits || r.hdr { 10 } else { 8 },
        if r.hdr { "hdr" } else { "srgb" }
    )))
}

/// Main screen = screen of workspace 1, through the workspace rule `default = true` (wiki « Workspace Rules », read on
/// 02/12/2026). `hl.workspace_rule` REPLACES the rule of the same workspace (`replaceOrAdd`, v0.57.2): nothing piles up.
pub fn screen_main(name: &str) -> Result<Lua, String> {
    name_on(name)?;
    Ok(Lua(format!(r#"hl.workspace_rule({{ workspace = "1", monitor = "{name}", default = true }})"#)))
}
/// TRANSIENT gesture: workspace 1 brought at once to the screen (the rule only counts at its creation).
pub fn desktop_1_to(name: &str) -> Result<Lua, String> {
    name_on(name)?;
    Ok(Lua(format!(r#"hl.dsp.workspace.move({{ workspace = "1", monitor = "{name}" }})"#)))
}
/// Game mode (fullscreen) or back to the desktop (mode-jeu, tableau).
/// 🛑 Values of the return = those of hyprland.lua (gaps_in, gaps_out, border_size), checked by tests/statique/16-mode-jeu.sh.
/// 🛑 The END (`false`) puts back the gaps and border KEPT in Settings > Wallpaper > Windows (line
/// `settings_hypr::KEY_LOOK`), never fixed values: the fixed 6 / 14 / 1 erased the user's choice until the next
/// start (fixed 07/12/2026). Nothing kept ⇒ hyprland.lua's values. The file is read only at the end (one read).
pub fn mode_game(active: bool) -> Lua {
    let kept = if active { None } else { crate::settings_hypr::get(crate::settings_hypr::KEY_LOOK) };
    mode_game_with(active, kept.as_deref())
}

/// PURE form of `mode_game`: `kept` = the kept look line (or None). Only the INTEGERS written after `gaps_in = `,
/// `gaps_out = `, `border_size = ` are taken from it (digits only: the kept text never enters the Lua as is);
/// missing or unreadable integer ⇒ hyprland.lua's value (6 / 14 / 1).
pub fn mode_game_with(active: bool, kept: Option<&str>) -> Lua {
    if active {
        return Lua("hl.config({ animations = { enabled = false }, general = { gaps_in = 0, gaps_out = 0, border_size = 0 } })".into());
    }
    let n = |name: &str, default: u32| kept.and_then(|k| kept_integer(k, name)).unwrap_or(default);
    Lua(format!(
        "hl.config({{ animations = {{ enabled = true }}, general = {{ gaps_in = {}, gaps_out = {}, border_size = {} }} }})",
        n("gaps_in", 6),
        n("gaps_out", 14),
        n("border_size", 1)
    ))
}

/// Integer written right after `<name> = ` in a kept line (digits only, `u32`). None: absent or not an integer.
/// Value at the dotted `path` (`"input.touchpad.natural_scroll"`) of a KEPT line written by `config`, text without
/// its quotes. The ONE reader of that form (nested tables, same leaf name twice: never a substring search).
/// 🛑 Settings reads its kept line OVER `getoption` (route 75, 08/12): `eval` returns before Hyprland applies.
pub fn kept_value(line: &str, path: &str) -> Option<String> {
    let mut rest = line.strip_prefix("hl.config(")?.strip_suffix(')')?.trim_start().strip_prefix('{')?;
    let mut stack: Vec<&str> = Vec::new();
    loop {
        rest = rest.trim_start();
        if let Some(r) = rest.strip_prefix('}') {
            stack.pop()?;
            rest = r.trim_start();
            rest = rest.strip_prefix(',').unwrap_or(rest);
            continue;
        }
        let end = rest.find(|c: char| !(c.is_ascii_alphanumeric() || c == '_'))?;
        let (key, r) = rest.split_at(end);
        if key.is_empty() {
            return None;
        }
        rest = r.trim_start().strip_prefix('=')?.trim_start();
        if let Some(r) = rest.strip_prefix('{') {
            stack.push(key);
            rest = r;
            continue;
        }
        let value = match rest.strip_prefix('"') {
            Some(r) => {
                let q = r.find('"')?;
                rest = &r[q + 1..];
                r[..q].to_string()
            }
            None => {
                let e = rest.find([',', '}'])?;
                let v = rest[..e].trim().to_string();
                rest = &rest[e..];
                v
            }
        };
        if stack.len() + 1 == path.split('.').count() && path.split('.').eq(stack.iter().copied().chain([key])) {
            return Some(value);
        }
        rest = rest.trim_start();
        rest = rest.strip_prefix(',').unwrap_or(rest);
    }
}

pub fn kept_integer(line: &str, name: &str) -> Option<u32> {
    let mark = format!("{name} = ");
    let rest = &line[line.find(&mark)? + mark.len()..];
    let digits: String = rest.chars().take_while(char::is_ascii_digit).collect();
    digits.parse().ok()
}
/// Show the desktop (bottom-right corner): function `coquille_gestures.show_desktop` of hyprland.lua.
pub fn show_desktop() -> Lua {
    Lua("coquille_gestes.montrer_bureau()".into())
}
/// Go to workspace N.
pub fn go_desktop(n: i32) -> Lua {
    Lua(format!("hl.dsp.focus({{ workspace = {n} }})"))
}
/// Shortcut WITHOUT modifier that starts a command (key from a closed list of the caller).
pub fn shortcut(key: &str, command: &str) -> Option<Lua> {
    (name_on(key).is_ok() && !command.contains(['"', '\\', '\n'])).then(|| Lua(format!("hl.bind(\"{key}\", hl.dsp.exec_cmd(\"{command}\"))")))
}
/// Shortcuts CHANGED LIVE: the WHOLE table in force (empty = original shortcuts) given to `coquille_raccourcis.changer`
/// of hyprland.lua, which removes and binds only what differs. Unsafe entry (quote, backslash...) ⇒ `None`, nothing applied.
pub fn remapper(t: &shortcuts::Table) -> Option<Lua> {
    let safe = shortcuts::keys_safe;
    t.iter().all(|(d, n)| safe(d) && safe(n)).then(|| {
        let pairs: Vec<String> = t.iter().map(|(d, n)| format!("[\"{d}\"] = \"{n}\"")).collect();
        Lua(format!("coquille_raccourcis.changer({{ {} }})", pairs.join(", ")))
    })
}
/// Capture of a shortcut (Settings > Keyboard): submap `coquille-saisie` of hyprland.lua, WITHOUT shortcut (the
/// keys go to the window), or back to the normal map.
pub fn input_shortcut(yes: bool) -> Lua {
    Lua(format!("hl.dsp.submap(\"{}\")", if yes { "coquille-saisie" } else { "reset" }))
}
pub fn without_shortcut(key: &str) -> Option<Lua> {
    name_on(key).is_ok().then(|| Lua(format!("hl.unbind(\"{key}\")")))
}

/// How the Lua names a window. 🛑 ONE copy, for every gesture on a window: address in hexadecimal ONLY, nothing else enters
/// the sent Lua (`None` otherwise, named refusal by the caller).
fn target(a: &str) -> Option<String> {
    let a = address(a);
    (!a.is_empty() && a.len() <= 16 && a.bytes().all(|b| b.is_ascii_hexdigit())).then(|| format!("window = \"address:0x{a}\""))
}

/// Lua that gives the focus to a window (Hyprland changes workspace if needed), for `hyprctl dispatch`.
/// ONLY maker of this Lua: the dock and the launcher go through it.
pub fn lua_focus(a: &str) -> Option<Lua> {
    target(a).map(|w| Lua(format!("hl.dsp.focus({{ {w} }})")))
}

/// Lua that moves a window to a workspace without following it. Same refusal as `lua_focus`: only a hexadecimal address
/// and a plain workspace name enter the Lua.
pub fn lua_move(window: &str, desktop: &str) -> Option<Lua> {
    let safe = !desktop.is_empty() && desktop.chars().all(|c| c.is_alphanumeric() || ":-_ ".contains(c));
    target(window).filter(|_| safe).map(|w| Lua(format!("hl.dsp.window.move({{ {w}, workspace = \"{desktop}\", follow = false }})")))
}

#[cfg(test)]
mod tests;
