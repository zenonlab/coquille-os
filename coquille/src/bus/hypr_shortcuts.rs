//! EDITABLE SHORTCUTS (OS gap 6/21, 04/12/2026): part of Hyprland's DIALECT (module `bus::hypr`).
//! - Defaults = lines `hl.bind(...) -- aide: ...` of hyprland.lua (SINGLE SOURCE, like the help); only LITERAL
//!   keys can be changed (not the workspaces' `.. key`, nor the mouse, nor Super alone).
//! - The user's choice = `~/.config/coquille/raccourcis.lua`, table `default ⇒ new` (STRICT format written and read
//!   HERE only). hyprland.lua reads it BEFORE its `hl.bind` and wraps `hl.bind` (measured in the VM on 04/12:
//!   the wrapper redirects, `hl.unbind` removes, `hyprctl reload` gives back the original state) ONLY if the switch
//!   `raccourcis` is on: off ⇒ original shortcuts, choices kept for later.
//! - Conflict = same set of modifiers AND same key as ANOTHER effective shortcut (workspaces included) ⇒ refusal
//!   that NAMES the action holding it.

use crate::tr;
use std::collections::BTreeMap;

/// Table of choices: default keys (exact string received by `hl.bind`) ⇒ new keys.
pub type Table = BTreeMap<String, String>;

/// EDITABLE shortcut of hyprland.lua.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Shortcut {
    pub default: String,
    pub help: String,
}

/// COMPUTED shortcut (workspaces: `mod .. " + " .. key`): never editable, but it HOLDS its keys (conflict).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Family {
    /// Prefix of the keys (`SUPER + `, `SUPER + SHIFT + `), followed by a digit from 0 to 9.
    pub prefix: String,
    pub help: String,
}

/// Value of `mod` in hyprland.lua (`local mod = "SUPER"`), read by the test `mod_worth_super`.
const MOD: &str = "SUPER";

/// Raw keys of a line `hl.bind("X", …)` or `hl.bind(mod .. " + X", …)`: `Ok(keys)` literal, `Err(prefix)`
/// for a computed family (`mod .. " + " .. key`); `None` otherwise (not a shortcut, mouse, Super alone).
fn raw(l: &str) -> Option<Result<String, String>> {
    let b = l.find("hl.bind(")?;
    let r = &l[b + "hl.bind(".len()..];
    let (prefix, r) = match r.strip_prefix("mod .. ") {
        Some(x) => (format!("{MOD}"), x),
        None => (String::new(), r),
    };
    let x = r.strip_prefix('"')?;
    let end = x.find('"')?;
    let key = format!("{prefix}{}", &x[..end]);
    if x[end + 1..].trim_start().starts_with("..") {
        return Some(Err(key));
    }
    (!key.contains("mouse:") && key != "Super_L").then_some(Ok(key))
}

/// Editable shortcuts and computed families of hyprland.lua, in file order.
pub fn read_lua(lua: &str) -> (Vec<Shortcut>, Vec<Family>) {
    let (mut r, mut f) = (Vec::new(), Vec::new());
    for l in lua.lines() {
        let (Some(b), Some((_, help))) = (raw(l), super::help::parse_line_help(l)) else { continue };
        match b {
            Ok(default) => r.push(Shortcut { default, help }),
            Err(prefix) => f.push(Family { prefix, help }),
        }
    }
    (r, f)
}

/// Help (Super+F1) that FOLLOWS the choices: like `help::parse_help`, keys replaced by those of the table.
/// Empty `t` (switch off) ⇒ identical to the original help.
pub fn help_followed(lua: &str, t: &Table) -> Vec<(String, String)> {
    lua.lines()
        .filter_map(|l| {
            let (keys, help) = super::help::parse_line_help(l)?;
            let new = match raw(l) {
                Some(Ok(k)) => t.get(&k),
                _ => None,
            };
            Some((new.map(|n| readable(n)).unwrap_or(keys), help))
        })
        .collect()
}

/// Characters allowed in written keys (never a quote, a backslash or a line break).
pub fn keys_safe(k: &str) -> bool {
    !k.is_empty() && k.len() <= 64 && k.bytes().all(|c| c.is_ascii_alphanumeric() || matches!(c, b' ' | b'+' | b'_'))
}

/// Comparable form: sorted modifiers (SUPER, CTRL, ALT, SHIFT) + key in lower case.
fn shape(k: &str) -> (u8, String) {
    let mut m = 0u8;
    let mut key = String::new();
    for p in k.split('+').map(str::trim).filter(|p| !p.is_empty()) {
        match p.to_ascii_uppercase().as_str() {
            "SUPER" | "MOD4" => m |= 1,
            "CTRL" | "CONTROL" => m |= 2,
            "ALT" | "MOD1" => m |= 4,
            "SHIFT" => m |= 8,
            _ => key = p.to_ascii_lowercase(),
        }
    }
    (m, key)
}

/// Effective keys of a shortcut (the table's choice, otherwise the default).
pub fn effectives<'a>(r: &'a Shortcut, t: &'a Table) -> &'a str {
    t.get(&r.default).map(String::as_str).unwrap_or(&r.default)
}

/// Action that ALREADY holds `nouveau` (other than `default` itself): `Some(help)` = refusal.
pub fn conflict(keys: &[Shortcut], families: &[Family], t: &Table, default: &str, new: &str) -> Option<String> {
    let n = shape(new);
    if let Some(r) = keys.iter().find(|r| r.default != default && shape(effectives(r, t)) == n) {
        return Some(r.help.clone());
    }
    families.iter().find(|f| n.1.len() == 1 && n.1.as_bytes()[0].is_ascii_digit() && shape(&format!("{}{}", f.prefix, n.1)) == n).map(|f| f.help.clone())
}

/// What the capture gave.
#[derive(Debug, PartialEq, Eq)]
pub enum Input {
    /// Complete keys for `hl.bind`.
    Keys(String),
    /// Modifier alone: we wait for the key.
    Wait,
    /// Esc: capture abandoned.
    Cancelled,
    /// Named refusal (translated sentence).
    Refusal(&'static str),
}

/// Key typed in Settings (Slint text, held modifiers) ⇒ keys for `hl.bind`. Slint's private codes:
/// i-slint-common 1.19.1 `key_codes.rs` (F1 = U+F704 … F12 = U+F70F, arrows U+F700…F703, SysReq = Print screen).
pub fn from_input(text: &str, ctrl: bool, alt: bool, shift: bool, meta: bool) -> Input {
    let mut cs = text.chars();
    let (Some(c), None) = (cs.next(), cs.next()) else { return Input::Refusal(tr!("key not supported")) };
    let key: String = match c {
        '\u{1b}' => return Input::Cancelled,
        '\u{10}'..='\u{17}' => return Input::Wait,
        'a'..='z' | 'A'..='Z' => c.to_ascii_uppercase().to_string(),
        '0'..='9' => c.to_string(),
        '\u{F704}'..='\u{F70F}' => format!("F{}", c as u32 - 0xF704 + 1),
        _ => match c {
            ' ' => "space",
            '\n' => "Return",
            '\t' => "Tab",
            '\u{7f}' => "Delete",
            '\u{8}' => "BackSpace",
            '\u{F700}' => "up",
            '\u{F701}' => "down",
            '\u{F702}' => "left",
            '\u{F703}' => "right",
            '\u{F727}' => "Insert",
            '\u{F729}' => "Home",
            '\u{F72B}' => "End",
            '\u{F72C}' => "Page_Up",
            '\u{F72D}' => "Page_Down",
            '\u{F731}' => "Print",
            '=' => "equal",
            '-' => "minus",
            '.' => "period",
            ',' => "comma",
            ';' => "semicolon",
            '/' => "slash",
            _ => return Input::Refusal(tr!("key not supported")),
        }
        .to_string(),
    };
    let only_allowed = key.starts_with('F') && key.len() > 1 || key == "Print";
    if !(meta || ctrl || alt) && !only_allowed {
        return Input::Refusal(tr!("add Super, Ctrl or Alt"));
    }
    let mut k = String::new();
    for (yes, m) in [(meta, MOD), (ctrl, "CTRL"), (alt, "ALT"), (shift, "SHIFT")] {
        if yes {
            k.push_str(m);
            k.push_str(" + ");
        }
    }
    k.push_str(&key);
    Input::Keys(k)
}

/// Readable keys in the session's language (same translation as the help): `SUPER + SHIFT + left` ⇒ `Super + Shift + ←`.
pub fn readable(k: &str) -> String {
    let line = match k.strip_prefix(MOD) {
        Some(rest) => format!("hl.bind(mod .. \"{rest}\", x) -- aide: -"),
        None => format!("hl.bind(\"{k}\", x) -- aide: -"),
    };
    super::help::parse_line_help(&line).map(|(t, _)| t).unwrap_or_else(|| k.to_string())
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

    #[test]
    fn hyprland_lua_lines() {
        let lua = "hl.bind(mod .. \" + E\",      hl.dsp.exec_cmd(\"thunar\"))  -- aide: Open files\n\
                   hl.bind(\"ALT + F4\", hl.dsp.window.close()) -- aide: Close the window\n\
                   hl.bind(\"Super_L\", x, { release = true }) -- aide: Launch (key alone)\n\
                   hl.bind(mod .. \" + mouse:272\", d) -- aide: Move with the mouse (Super + left click)\n\
                   \x20 hl.bind(mod .. \" + \" .. key, hl.dsp.focus({ workspace = i })) -- aide: Go to desktop 1 to 10 (Super + digit)\n\
                   hl.bind(mod .. \" + Q\", x)\n";
        let (r, f) = read_lua(lua);
        assert_eq!(r, [
            Shortcut { default: "SUPER + E".into(), help: "Open files".into() },
            Shortcut { default: "ALT + F4".into(), help: "Close the window".into() },
        ]);
        assert_eq!(f, [Family { prefix: "SUPER + ".into(), help: "Go to desktop 1 to 10".into() }]);
    }

    #[test]
    fn input_and_refusal() {
        assert_eq!(from_input("f", false, false, false, true), Input::Keys("SUPER + F".into()));
        assert_eq!(from_input("T", true, false, true, true), Input::Keys("SUPER + CTRL + SHIFT + T".into()));
        assert_eq!(from_input("\u{F704}", false, false, false, false), Input::Keys("F1".into()));
        assert_eq!(from_input("\u{F702}", false, true, false, true), Input::Keys("SUPER + ALT + left".into()));
        assert_eq!(from_input("\u{F731}", false, false, false, false), Input::Keys("Print".into()));
        assert_eq!(from_input("\u{17}", false, false, false, true), Input::Wait);
        assert_eq!(from_input("\u{1b}", false, false, false, false), Input::Cancelled);
        assert_eq!(from_input("a", false, false, true, false), Input::Refusal("add Super, Ctrl or Alt"));
        assert_eq!(from_input("é", false, false, false, true), Input::Refusal("key not supported"));
    }

    #[test]
    fn conflicts_named() {
        let r = vec![
            Shortcut { default: "SUPER + E".into(), help: "Open files".into() },
            Shortcut { default: "SUPER + Q".into(), help: "Close the window".into() },
        ];
        let f = vec![Family { prefix: "SUPER + ".into(), help: "Go to desktop 1 to 10".into() }];
        let mut t = Table::new();
        assert_eq!(conflict(&r, &f, &t, "SUPER + E", "SUPER + Q").as_deref(), Some("Close the window"));
        assert_eq!(conflict(&r, &f, &t, "SUPER + E", "SUPER + 3").as_deref(), Some("Go to desktop 1 to 10"));
        assert_eq!(conflict(&r, &f, &t, "SUPER + E", "SUPER + E"), None, "the shortcut itself is no obstacle");
        assert_eq!(conflict(&r, &f, &t, "SUPER + E", "SUPER + SHIFT + Q"), None);
        t.insert("SUPER + Q".into(), "SUPER + W".into());
        assert_eq!(conflict(&r, &f, &t, "SUPER + E", "SUPER + Q"), None, "Q freed by the choice");
        assert_eq!(conflict(&r, &f, &t, "SUPER + E", "SUPER + w").as_deref(), Some("Close the window"), "case and order ignored");
    }

    #[test]
    fn file_round_trip_and_refusals() {
        let mut t = Table::new();
        t.insert("SUPER + E".into(), "SUPER + CTRL + F".into());
        let s = write(&t);
        assert!(s.contains("return {\n  [\"SUPER + E\"] = \"SUPER + CTRL + F\",\n}"));
        assert_eq!(read(&s), t);
        assert!(read("return {\n  [\"A\\\"\"] = \"B\",\n}").is_empty(), "quote refused");
        t.insert("X\"".into(), "Y".into());
        assert!(!write(&t).contains("X\""), "never written");
        assert_eq!(readable("SUPER + SHIFT + left"), "Super + Shift + ←");
        assert_eq!(readable("ALT + F4"), "Alt + F4");
    }

    #[test]
    fn mod_is_super_and_repo_readable() {
        let lua = std::fs::read_to_string(crate::preview_memory::repo().join("hyprland.lua")).expect("hyprland.lua");
        assert!(lua.contains("local mod = \"SUPER\""), "MOD doit suivre hyprland.lua");
        let (r, f) = read_lua(&lua);
        assert!(r.len() >= 40 && r.iter().any(|r| r.default == "SUPER + E") && f.len() == 2, "{} raccourcis, {} familles", r.len(), f.len());
        assert!(r.iter().all(|r| keys_safe(&r.default)), "an unsafe default");
        assert_eq!(help_followed(&lua, &Table::new()), super::super::help::parse_help(&lua), "empty table = original help");
        let t = Table::from([("SUPER + E".to_string(), "SUPER + CTRL + F".to_string())]);
        let a = help_followed(&lua, &t);
        assert!(a.iter().any(|(k, d)| k == "Super + Ctrl + F" && d == "Open files"), "help not followed");
    }
}
