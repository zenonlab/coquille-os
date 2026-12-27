//! Shortcut HELP read in hyprland.lua (lines `hl.bind(...)  -- aide: ...`): part of Hyprland's DIALECT
//! (module `bus::hypr`, 02/12/2026), moved from lanceur/sources.rs which re-exports it. Same translation as aide.sh.

use crate::{tr, trf};

/// Replaces the FIRST occurrence (like `sed s/a/b/` without `g`).
fn one_times(s: &str, a: &str, b: &str) -> String {
    s.replacen(a, b, 1)
}

/// Une ligne `hl.bind(...)  -- aide: ...` ⇒ (touches, description), traduites EXACTEMENT comme aide.sh
/// (test `same_output_as_aide_sh`: the script's output is the oracle). Line without `hl.bind(` or without `-- aide:` ⇒ None.
pub fn parse_line_help(l: &str) -> Option<(String, String)> {
    // grep 'hl\.bind(.*-- aide:'
    let b = l.find("hl.bind(")?;
    l[b..].find("-- aide:")?;
    // sed -E 's/.*hl\.bind\((mod \.\. )?"([^"]*)".*-- aide: (.*)/\1\2|\3/': greedy `.*` ⇒ the LAST hl.bind( that
    // matches, the LAST « -- aide: ». No match ⇒ sed leaves the line as it is.
    let mut line = l.to_string();
    for (start, _) in l.match_indices("hl.bind(").collect::<Vec<_>>().into_iter().rev() {
        let mut r = &l[start + "hl.bind(".len()..];
        let mut prefix = "";
        if let Some(x) = r.strip_prefix("mod .. ") {
            prefix = "mod .. ";
            r = x;
        }
        let Some(x) = r.strip_prefix('"') else { continue };
        let Some(end) = x.find('"') else { continue };
        let key = &x[..end];
        let after = &x[end + 1..];
        let Some(a) = after.rfind("-- aide: ") else { continue };
        line = format!("{prefix}{key}|{}", &after[a + "-- aide: ".len()..]);
        break;
    }
    // s/^mod \.\. /Super/
    if let Some(x) = line.strip_prefix("mod .. ") {
        line = format!("Super{x}");
    }
    line = one_times(&line, " + code:|", tr!(" + 1 to 0|"));
    // s/ \((Super|digit)[^)]*\)$//
    if line.ends_with(')')
        && let Some(p) = line.rfind(" (")
    {
        let inside = &line[p + 2..line.len() - 1];
        if (inside.starts_with("Super") || inside.starts_with("digit")) && !inside.contains(')') {
            line.truncate(p);
        }
    }
    for (a, b) in [
        ("Super_L|", "Super|"),
        ("CTRL", "Ctrl"),
        ("+ Print", tr!("+ Print Screen")),
        ("SHIFT", tr!("Shift")),
        ("ALT", "Alt"),
        ("Return", tr!("Enter")),
        ("space", tr!("Space")),
        ("period", tr!("Period")),
        ("Escape", tr!("Esc")),
        ("+ left", "+ ←"),
        ("+ right", "+ →"),
        ("+ up", "+ ↑"),
        ("+ down", "+ ↓"),
        ("+ equal", "+ ="),
        ("+ minus", "+ -"),
        ("+ semicolon", "+ ;"),
    ] {
        line = one_times(&line, a, b);
    }
    if let Some(x) = line.strip_prefix("Print") {
        line = trf!("Print Screen{}", x);
    }
    line = one_times(&line, "mouse:272", tr!("left click"));
    line = one_times(&line, "mouse:273", tr!("right click"));
    line = one_times(&line, "mouse:274", tr!("middle click"));
    line = one_times(&line, "mouse:275", tr!("back button"));
    line = one_times(&line, "mouse:276", tr!("forward button"));
    // Hardware keys read by family, never by raw XF86 name (s/XF86Audio[A-Za-z]*/Media key/).
    for (family, shown) in [("XF86Audio", tr!("Media key")), ("XF86MonBrightness", tr!("Brightness key"))] {
        if let Some(p) = line.find(family) {
            let end = p + family.len() + line[p + family.len()..].chars().take_while(char::is_ascii_alphabetic).count();
            line.replace_range(p..end, shown);
        }
    }
    // awk -F'|' '{ ... $1, $2 }'
    let mut fields = line.split('|');
    let keys = fields.next().unwrap_or("").to_string();
    // The text is ENGLISH in hyprland.lua (the source), shown in the session language: its msgid is extracted from
    // hyprland.lua by outils/traductions.sh (suffix « (Super ...) » already removed, as here), guard 100 judges it.
    let desc = crate::i18n::current().translate(fields.next().unwrap_or("")).to_string();
    Some((keys, desc))
}

pub fn parse_help(lua: &str) -> Vec<(String, String)> {
    lua.lines().filter_map(parse_line_help).collect()
}

