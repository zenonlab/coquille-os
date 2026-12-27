//! EDITABLE SHORTCUTS: part of Hyprland's DIALECT (module `bus::hypr`).
//! - Defaults = lines `hl.bind(...) -- aide: ...` of hyprland.lua (SINGLE SOURCE, like the help). EVERY one can be
//!   changed: Super alone, the mouse, and the ten digits of the desktops, which move together (one line, `…code:`).
//! - The user's choice = `~/.config/coquille/raccourcis.lua`, table `default ⇒ new` (STRICT format written and read
//!   HERE only), `NONE` = no shortcut, `app:<id>` = a shortcut of the user's own that opens an application. hyprland.lua
//!   applies it, at start and live, by ONE function (`coquille_raccourcis.changer`), ONLY if the switch `raccourcis`
//!   is on: off ⇒ original shortcuts, choices kept for later.
//! - Conflict = same set of modifiers AND same key as ANOTHER effective shortcut ⇒ refusal that NAMES the action.
//! - 🛑 A digit or a sign is kept as `code:N` (the PLACE of the key), never as the sign it types: Hyprland compares the
//!   sign WITHOUT Shift, so `SUPER + 2` never fires on an AZERTY keyboard (measured on 27/12/2026). `Names` (made by
//!   `bridge::keyboard::names` from the system's own keyboard data) says what is written on it.

use crate::{tr, trf};
use std::collections::BTreeMap;

/// Table of choices: default keys (exact string received by `hl.bind`) ⇒ new keys.
pub type Table = BTreeMap<String, String>;

/// Keys of a shortcut the user removed.
pub const NONE: &str = "none";
/// Start of the default of a shortcut created by the user: `app:foot.desktop`.
pub const APP: &str = "app:";
/// End of the default of the ten digits, moved together.
const DIGITS: &str = "code:";
/// XKB codes of the keys 1 to 0 of the top row, on every keyboard (evdev 2 to 11, + 8).
const TOP_ROW: std::ops::RangeInclusive<u32> = 10..=19;

/// What a key types without a modifier: its XKB name (`minus`) and what is written on it (`-`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct KeyName {
    pub name: String,
    pub label: String,
}

/// XKB code ⇒ key, for the keyboard in use. Empty = unknown: codes are shown as they are.
pub type Names = BTreeMap<u32, KeyName>;

/// EDITABLE shortcut: a line of hyprland.lua, or one of the user's own.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Shortcut {
    pub default: String,
    pub help: String,
}

impl Shortcut {
    /// Shortcut of the user's own, that opens an application.
    pub fn of_app(id: &str, name: &str) -> Shortcut {
        Shortcut { default: format!("{APP}{id}"), help: trf!("Open {}", name) }
    }
    pub fn is_own(&self) -> bool {
        self.default.starts_with(APP)
    }
    /// The ten digits of the desktops: only their modifiers change.
    pub fn is_digits(&self) -> bool {
        self.default.ends_with(DIGITS)
    }
}

/// Applications of the table (`foot.desktop`), in order.
pub fn apps(t: &Table) -> impl Iterator<Item = &str> {
    t.keys().filter_map(|d| d.strip_prefix(APP))
}

/// Value of `mod` in hyprland.lua (`local mod = "SUPER"`), read by the test `mod_is_super_and_repo_readable`.
const MOD: &str = "SUPER";

/// Default keys of a line `hl.bind("X", …)` or `hl.bind(mod .. " + X", …)`; a computed one (`… code:" .. (i + 9)`)
/// gives its prefix. `None` = not a shortcut.
fn raw(l: &str) -> Option<String> {
    let r = &l[l.find("hl.bind(")? + "hl.bind(".len()..];
    let (prefix, r) = r.strip_prefix("mod .. ").map_or(("", r), |x| (MOD, x));
    let (key, _) = r.strip_prefix('"')?.split_once('"')?;
    Some(format!("{prefix}{key}"))
}

/// Editable shortcuts of hyprland.lua, in file order.
pub fn read_lua(lua: &str) -> Vec<Shortcut> {
    lua.lines().filter_map(|l| Some(Shortcut { default: raw(l)?, help: super::help::parse_line_help(l)?.1 })).collect()
}

/// Help (Super+F1) that FOLLOWS the choices: like `help::parse_help`, with the keys of the table and the names of the
/// user's own keyboard. A shortcut removed, or bound to a sign this keyboard has no key for, is not shown: it does
/// nothing. `app` = name of an application, by its id.
pub fn help_followed(lua: &str, t: &Table, names: &Names, app: &dyn Fn(&str) -> Option<String>) -> Vec<(String, String)> {
    let own = apps(t).filter_map(|id| app(id).map(|n| Shortcut::of_app(id, &n)));
    read_lua(lua)
        .into_iter()
        .chain(own)
        .filter(|s| effectives(s, t) != NONE && typed_here(effectives(s, t), names))
        .map(|s| (readable(effectives(&s, t), names), s.help))
        .collect()
}

/// Can this keyboard type the key, without a modifier? Unknown keyboard, mouse, key code: yes.
fn typed_here(k: &str, names: &Names) -> bool {
    let key = shape(k, names).1;
    names.is_empty() || key.contains(':') || names.values().any(|n| n.name.eq_ignore_ascii_case(&key))
}

/// Characters allowed in written keys (never a quote, a backslash or a line break).
pub fn keys_safe(k: &str) -> bool {
    !k.is_empty() && k.len() <= 128 && k.bytes().all(|c| c.is_ascii_alphanumeric() || matches!(c, b' ' | b'+' | b'_' | b':' | b'.' | b'-'))
}

/// Comparable form: sorted modifiers (SUPER, CTRL, ALT, SHIFT) + key in lower case, a key code by the name of its key.
fn shape(k: &str, names: &Names) -> (u8, String) {
    let mut m = 0u8;
    let mut key = String::new();
    for p in k.split('+').map(str::trim).filter(|p| !p.is_empty()) {
        match p.to_ascii_uppercase().as_str() {
            "SUPER" | "MOD4" => m |= 1,
            "CTRL" | "CONTROL" => m |= 2,
            "ALT" | "MOD1" => m |= 4,
            "SHIFT" => m |= 8,
            _ => key = code(p).and_then(|n| names.get(&n)).map_or(p, |n| &n.name).to_ascii_lowercase(),
        }
    }
    (m, key)
}

/// `code:13` ⇒ 13.
fn code(key: &str) -> Option<u32> {
    key.strip_prefix(DIGITS)?.parse().ok()
}

/// Comparable forms held by these keys: none, one, or the ten digits.
fn held(k: &str, names: &Names) -> Vec<(u8, String)> {
    match k {
        NONE => Vec::new(),
        _ if k.ends_with(DIGITS) => TOP_ROW.map(|n| shape(&format!("{k}{n}"), names)).collect(),
        _ => vec![shape(k, names)],
    }
}

/// Effective keys of a shortcut (the table's choice, otherwise the default; the user's own has no default).
pub fn effectives<'a>(r: &'a Shortcut, t: &'a Table) -> &'a str {
    t.get(&r.default).map_or(if r.is_own() { NONE } else { &r.default }, String::as_str)
}

/// Action that ALREADY holds `new` (other than `default` itself): `Some(help)` = refusal.
pub fn conflict(keys: &[Shortcut], t: &Table, names: &Names, default: &str, new: &str) -> Option<String> {
    let wanted = held(new, names);
    keys.iter().find(|r| r.default != default && held(effectives(r, t), names).iter().any(|k| wanted.contains(k))).map(|r| r.help.clone())
}

/// What the capture gave.
#[derive(Debug, PartialEq, Eq)]
pub enum Input {
    /// Complete keys for `hl.bind` (`NONE` = shortcut removed).
    Keys(String),
    /// Modifier alone: we wait for the key.
    Wait,
    /// Esc: capture abandoned.
    Cancelled,
    /// Named refusal (translated sentence).
    Refusal(&'static str),
}

/// Modifiers held during the capture.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Held {
    pub ctrl: bool,
    pub alt: bool,
    pub shift: bool,
    pub meta: bool,
}

impl Held {
    /// Shift alone is no combination: it types.
    fn any(self) -> bool {
        self.meta || self.ctrl || self.alt
    }
    fn with(self, key: &str) -> Input {
        let held = [(self.meta, MOD), (self.ctrl, "CTRL"), (self.alt, "ALT"), (self.shift, "SHIFT")];
        let words: Vec<&str> = held.into_iter().filter_map(|(yes, m)| yes.then_some(m)).chain([key]).collect();
        Input::Keys(words.join(" + "))
    }
}

/// Number pad (XKB codes, the same on every keyboard): always kept by its place, with or without Num Lock.
const PAD: [(u32, &str); 16] = [
    (63, "*"), (79, "7"), (80, "8"), (81, "9"), (82, "-"), (83, "4"), (84, "5"), (85, "6"), (86, "+"), (87, "1"), (88, "2"), (89, "3"),
    (90, "0"), (91, "."), (104, "\n"), (106, "/"),
];

fn on_pad(code: u32) -> Option<&'static str> {
    PAD.iter().find(|(c, _)| *c == code).map(|(_, l)| *l)
}

/// Key typed in Settings (Slint text, its XKB code, held modifiers) ⇒ keys for `hl.bind`. Slint's private codes:
/// i-slint-common 1.19.1 `key_codes.rs` (F1 = U+F704 … F12 = U+F70F, arrows U+F700…F703, SysReq = Print screen).
/// A letter or a named key keeps its name (it follows the keyboard); any other key keeps its place (`code:N`).
pub fn from_input(shortcut: &Shortcut, text: &str, code: u32, held: Held) -> Input {
    let mut cs = text.chars();
    let (Some(c), None) = (cs.next(), cs.next()) else { return Input::Refusal(tr!("key not supported")) };
    let placed = || format!("{DIGITS}{code}");
    let key: String = match c {
        '\u{1b}' => return Input::Cancelled,
        '\u{10}'..='\u{17}' => return Input::Wait,
        '\u{8}' if held == Held::default() => return Input::Keys(NONE.into()),
        _ if on_pad(code).is_some() => placed(),
        'a'..='z' | 'A'..='Z' => c.to_ascii_uppercase().to_string(),
        '\u{F704}'..='\u{F70F}' => format!("F{}", c as u32 - 0xF704 + 1),
        ' ' => "space".into(),
        '\n' => "Return".into(),
        '\t' => "Tab".into(),
        '\u{7f}' => "Delete".into(),
        '\u{8}' => "BackSpace".into(),
        '\u{F700}' => "up".into(),
        '\u{F701}' => "down".into(),
        '\u{F702}' => "left".into(),
        '\u{F703}' => "right".into(),
        '\u{F727}' => "Insert".into(),
        '\u{F729}' => "Home".into(),
        '\u{F72B}' => "End".into(),
        '\u{F72C}' => "Page_Up".into(),
        '\u{F72D}' => "Page_Down".into(),
        '\u{F731}' => "Print".into(),
        _ if code > 8 && !c.is_control() => placed(),
        _ => return Input::Refusal(tr!("key not supported")),
    };
    let alone = key.starts_with('F') && key.len() > 1 || key == "Print";
    if !held.any() && !alone {
        return Input::Refusal(tr!("add Super, Ctrl or Alt"));
    }
    if shortcut.is_digits() {
        return if TOP_ROW.contains(&code) { held.with(DIGITS) } else { Input::Refusal(tr!("type a digit of the top row: the ten digits move together")) };
    }
    held.with(&key)
}

/// Mouse button pressed during the capture (Linux code, 272 = left). Left, right and middle serve every window: they
/// need a modifier; the side buttons do not.
pub fn from_mouse(shortcut: &Shortcut, button: u32, held: Held) -> Input {
    if shortcut.is_digits() {
        return Input::Refusal(tr!("type a digit of the top row: the ten digits move together"));
    }
    if button <= 274 && !held.any() {
        return Input::Refusal(tr!("add Super, Ctrl or Alt"));
    }
    held.with(&format!("mouse:{button}"))
}

/// Readable keys in the session's language (same translation as the help): `SUPER + SHIFT + left` ⇒ `Super + Shift + ←`,
/// `SUPER + code:11` ⇒ `Super + É` on a French keyboard.
pub fn readable(k: &str, names: &Names) -> String {
    if k == NONE {
        return tr!("No shortcut").into();
    }
    let line = match k.strip_prefix(MOD) {
        Some(rest) => format!("hl.bind(mod .. \"{rest}\", x) -- aide: -"),
        None => format!("hl.bind(\"{k}\", x) -- aide: -"),
    };
    let shown = super::help::parse_line_help(&line).map_or_else(|| k.to_string(), |(t, _)| t);
    let (before, last) = shown.rsplit_once(" + ").map_or(("", shown.as_str()), |(a, b)| (a, b));
    let Some(n) = code(last) else { return shown };
    let label = match (on_pad(n), names.get(&n)) {
        (Some(l), _) => trf!("Num {}", if l == "\n" { tr!("Enter") } else { l }),
        (None, Some(k)) if !k.label.is_empty() => k.label.clone(),
        _ => trf!("Key {}", n),
    };
    if before.is_empty() { label } else { format!("{before} + {label}") }
}

/// STRICT reading of the file (`return {` then `  ["A"] = "B",` then `}`); any line out of form or with unsafe keys
/// is ignored (never an error that would break Hyprland: Lua would refuse to load it anyway).
pub fn read(text: &str) -> Table {
    text
        .lines()
        .filter_map(|l| {
            let l = l.trim().strip_prefix("[\"")?.strip_suffix("\",")?;
            let (a, b) = l.split_once("\"] = \"")?;
            (keys_safe(a) && keys_safe(b)).then(|| (a.to_string(), b.to_string()))
        })
        .collect()
}

/// Text of the file: valid Lua (a table returned by `dofile`).
pub fn write(t: &Table) -> String {
    let mut s = String::from("-- Shortcuts chosen in Settings > Keyboard (written by the shell: do not edit by hand).\nreturn {\n");
    for (a, b) in t.iter().filter(|(a, b)| keys_safe(a) && keys_safe(b)) {
        s.push_str(&format!("  [\"{a}\"] = \"{b}\",\n"));
    }
    s.push_str("}\n");
    s
}

#[cfg(test)]
mod tests {
    use super::*;

    fn s(default: &str, help: &str) -> Shortcut {
        Shortcut { default: default.into(), help: help.into() }
    }

    /// The keys of a French keyboard these tests need.
    fn french() -> Names {
        [(10, "ampersand", "&"), (11, "eacute", "É"), (15, "minus", "-"), (20, "parenright", ")"), (21, "equal", "="), (59, "semicolon", ";"), (26, "e", "E")]
            .map(|(c, name, label)| (c, KeyName { name: name.into(), label: label.into() }))
            .into()
    }

    #[test]
    fn hyprland_lua_lines() {
        let lua = "hl.bind(mod .. \" + E\",      hl.dsp.exec_cmd(\"thunar\"))  -- aide: Open files\n\
                   hl.bind(\"ALT + F4\", hl.dsp.window.close()) -- aide: Close the window\n\
                   hl.bind(\"Super_L\", x, { release = true }) -- aide: Launch (key alone)\n\
                   hl.bind(mod .. \" + mouse:272\", d) -- aide: Move with the mouse (Super + left click)\n\
                   \x20 hl.bind(mod .. \" + code:\" .. (i + 9), hl.dsp.focus({ workspace = i })) -- aide: Go to desktop 1 to 10 (Super + digit)\n\
                   hl.bind(mod .. \" + Q\", x)\n";
        assert_eq!(
            read_lua(lua),
            [
                s("SUPER + E", "Open files"),
                s("ALT + F4", "Close the window"),
                s("Super_L", "Launch (key alone)"),
                s("SUPER + mouse:272", "Move with the mouse"),
                s("SUPER + code:", "Go to desktop 1 to 10"),
            ],
            "every shortcut can be changed"
        );
    }

    #[test]
    fn input_and_refusal() {
        let any = s("SUPER + E", "Open files");
        let none = Held::default();
        let meta = Held { meta: true, ..none };
        let i = |text: &str, code: u32, h: Held| from_input(&any, text, code, h);
        let keys = |k: &str| Input::Keys(k.into());
        assert_eq!(i("f", 41, meta), keys("SUPER + F"));
        assert_eq!(i("T", 28, Held { ctrl: true, shift: true, ..meta }), keys("SUPER + CTRL + SHIFT + T"));
        assert_eq!(i("\u{F704}", 67, none), keys("F1"));
        assert_eq!(i("\u{F702}", 113, Held { alt: true, ..meta }), keys("SUPER + ALT + left"));
        assert_eq!(i("\u{F731}", 107, none), keys("Print"));
        assert_eq!(i("\u{17}", 133, meta), Input::Wait);
        assert_eq!(i("\u{1b}", 9, none), Input::Cancelled);
        assert_eq!(i("a", 38, Held { shift: true, ..none }), Input::Refusal("add Super, Ctrl or Alt"));
        assert_eq!(i("é", 11, meta), keys("SUPER + code:11"), "a digit key, whatever it types");
        assert_eq!(i("я", 52, meta), keys("SUPER + code:52"), "a letter Hyprland has no Latin name for");
        assert_eq!(i("1", 87, meta), keys("SUPER + code:87"), "the number pad is not the top row");
        assert_eq!(i("\u{F72B}", 87, meta), keys("SUPER + code:87"), "same key without Num Lock");
        assert_eq!(i("é", 0, meta), Input::Refusal("key not supported"), "no key known for this text");
        assert_eq!(i("ab", 38, meta), Input::Refusal("key not supported"));
        assert_eq!(i("\u{8}", 22, none), keys(NONE), "Backspace alone removes the shortcut");
        assert_eq!(i("\u{8}", 22, meta), keys("SUPER + BackSpace"));
        let digits = s("SUPER + code:", "Go to desktop 1 to 10");
        assert_eq!(from_input(&digits, "'", 13, Held { alt: true, ..meta }), keys("SUPER + ALT + code:"), "one digit moves the ten");
        assert!(matches!(from_input(&digits, "f", 41, meta), Input::Refusal(m) if m.contains("digit")));
        assert_eq!(from_input(&digits, "\u{8}", 22, none), keys(NONE));
    }

    #[test]
    fn mouse_buttons() {
        let any = s("SUPER + mouse:272", "Move with the mouse");
        let none = Held::default();
        assert_eq!(from_mouse(&any, 274, Held { ctrl: true, ..none }), Input::Keys("CTRL + mouse:274".into()));
        assert_eq!(from_mouse(&any, 272, Held { shift: true, ..none }), Input::Refusal("add Super, Ctrl or Alt"), "a plain click serves every window");
        assert_eq!(from_mouse(&any, 274, none), Input::Refusal("add Super, Ctrl or Alt"));
        assert_eq!(from_mouse(&any, 275, none), Input::Keys("mouse:275".into()), "a side button alone");
        assert!(matches!(from_mouse(&s("SUPER + code:", "x"), 275, none), Input::Refusal(_)));
    }

    #[test]
    fn conflicts_named() {
        let r = [s("SUPER + E", "Open files"), s("SUPER + Q", "Close the window"), s("SUPER + code:", "Go to desktop 1 to 10"), s("SUPER + semicolon", "Emoji"), s("app:foot.desktop", "Open Foot")];
        let mut t = Table::new();
        let names = french();
        let c = |t: &Table, d: &str, n: &str| conflict(&r, t, &names, d, n);
        assert_eq!(c(&t, "SUPER + E", "SUPER + Q").as_deref(), Some("Close the window"));
        assert_eq!(c(&t, "SUPER + E", "SUPER + code:12").as_deref(), Some("Go to desktop 1 to 10"));
        assert_eq!(c(&t, "SUPER + E", "SUPER + code:20"), None, "not a digit");
        assert_eq!(c(&t, "SUPER + E", "SUPER + code:59").as_deref(), Some("Emoji"), "same key by its place and by its sign");
        assert_eq!(c(&t, "SUPER + E", "SUPER + E"), None, "the shortcut itself is no obstacle");
        assert_eq!(c(&t, "SUPER + E", "SUPER + SHIFT + Q"), None);
        assert_eq!(c(&t, "SUPER + E", NONE), None);
        t.insert("SUPER + Q".into(), "SUPER + W".into());
        t.insert("SUPER + E".into(), "SUPER + ALT + code:13".into());
        assert_eq!(c(&t, "SUPER + code:", "SUPER + ALT + code:").as_deref(), Some("Open files"), "the ten digits are checked");
        assert_eq!(c(&t, "SUPER + E", "SUPER + Q"), None, "Q freed by the choice");
        assert_eq!(c(&t, "SUPER + E", "SUPER + w").as_deref(), Some("Close the window"), "case and order ignored");
        t.insert("SUPER + Q".into(), NONE.into());
        assert_eq!(c(&t, "SUPER + E", "SUPER + W"), None, "a removed shortcut holds nothing");
        t.insert("app:foot.desktop".into(), "SUPER + F6".into());
        assert_eq!(c(&t, "SUPER + E", "SUPER + F6").as_deref(), Some("Open Foot"));
    }

    #[test]
    fn file_round_trip_and_refusals() {
        let mut t = Table::new();
        t.insert("SUPER + E".into(), "SUPER + CTRL + F".into());
        t.insert("app:org.xfce.ristretto-2.desktop".into(), "SUPER + code:59".into());
        let text = write(&t);
        assert!(text.contains("return {\n  [\"SUPER + E\"] = \"SUPER + CTRL + F\",\n"));
        assert_eq!(read(&text), t);
        assert_eq!(apps(&t).collect::<Vec<_>>(), ["org.xfce.ristretto-2.desktop"]);
        assert!(read("return {\n  [\"A\\\"\"] = \"B\",\n}").is_empty(), "quote refused");
        t.insert("X\"".into(), "Y".into());
        assert!(!write(&t).contains("X\""), "never written");
        for bad in ["a'b", "a\\b", "a\nb", "", "a;b", "$(x)"] {
            assert!(!keys_safe(bad), "{bad:?}");
        }
    }

    #[test]
    fn readable_on_this_keyboard() {
        let (f, unknown) = (french(), Names::new());
        assert_eq!(readable("SUPER + SHIFT + left", &f), "Super + Shift + ←");
        assert_eq!(readable("ALT + F4", &f), "Alt + F4");
        assert_eq!(readable("SUPER + code:11", &f), "Super + É");
        assert_eq!(readable("SUPER + code:11", &unknown), "Super + Key 11");
        assert_eq!(readable("SUPER + code:86", &f), "Super + Num +");
        assert_eq!(readable("SUPER + ALT + code:", &f), "Super + Alt + 1 to 0");
        assert_eq!(readable("CTRL + mouse:274", &f), "Ctrl + middle click");
        assert_eq!(readable("mouse:275", &f), "back button");
        assert_eq!(readable("Super_L", &f), "Super");
        assert_eq!(readable(NONE, &f), "No shortcut");
    }

    #[test]
    fn mod_is_super_and_repo_readable() {
        let lua = std::fs::read_to_string(coquille_files::repo().join("hyprland.lua")).expect("hyprland.lua");
        assert!(lua.contains("local mod = \"SUPER\""), "MOD follows hyprland.lua");
        let r = read_lua(&lua);
        for d in ["SUPER + E", "Super_L", "SUPER + mouse:272", "SUPER + mouse:273", "SUPER + code:", "SUPER + SHIFT + code:"] {
            assert!(r.iter().any(|r| r.default == d), "{d} cannot be changed");
        }
        assert_eq!(r.len(), super::super::help::parse_help(&lua).len(), "a shortcut shown by the help cannot be changed");
        assert!(r.iter().all(|r| keys_safe(&r.default)), "an unsafe default");
        let nobody = |_: &str| None;
        let foot = |id: &str| (id == "foot.desktop").then(|| "Foot".to_string());
        assert_eq!(help_followed(&lua, &Table::new(), &Names::new(), &nobody).len(), r.len(), "empty table = the whole help");
        for (k, d) in help_followed(&lua, &Table::new(), &french(), &nobody) {
            assert!(!k.contains("code:") && !k.contains("Key "), "raw key code shown on a French keyboard: {k} ({d})");
        }
        let t: Table = [("SUPER + E", "SUPER + CTRL + F"), ("SUPER + Q", NONE), ("app:foot.desktop", "SUPER + F6"), ("app:gone.desktop", "SUPER + F7")]
            .map(|(a, b)| (a.to_string(), b.to_string()))
            .into();
        let a = help_followed(&lua, &t, &Names::new(), &foot);
        assert!(a.iter().any(|(k, d)| k == "Super + Ctrl + F" && d == "Open files"), "help not followed");
        assert!(!a.iter().any(|(k, _)| k == "Super + Q" || k == "No shortcut"), "a removed shortcut is shown");
        assert!(a.contains(&("Super + F6".into(), "Open Foot".into())), "the user's own is shown");
        assert_eq!(a.len(), r.len(), "one removed, one added, an application no longer installed left out");
    }

    /// 🛑 A digit or a sign bound by what it types is dead on some keyboards (`SUPER + 2` in AZERTY, 27/12/2026).
    #[test]
    fn no_default_bound_to_a_digit_or_a_sign_alone() {
        let lua = std::fs::read_to_string(coquille_files::repo().join("hyprland.lua")).expect("hyprland.lua");
        let by_sign = |r: &[Shortcut]| -> Vec<String> {
            let signs = ["equal", "minus", "comma", "slash", "period", "plus"];
            let last = |k: &str| shape(k, &Names::new()).1;
            let other_key = |r: &[Shortcut], x: &Shortcut| r.iter().any(|y| y.help == x.help && y.default != x.default && !signs.contains(&last(&y.default).as_str()));
            r.iter().filter(|x| { let k = last(&x.default); k.parse::<u32>().is_ok() || signs.contains(&k.as_str()) && !other_key(r, x) }).map(|x| x.default.clone()).collect()
        };
        assert_eq!(by_sign(&read_lua(&lua)), Vec::<String>::new());
        assert_eq!(by_sign(&[s("SUPER + 2", "a"), s("SUPER + minus", "b"), s("SUPER + E", "c")]), ["SUPER + 2", "SUPER + minus"], "sabotage seen");
    }
}
