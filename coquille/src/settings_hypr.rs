//! SINGLE DOOR of the user's settings kept for Hyprland (mouse, keyboard, displays...), 29/11/2026.
//!
//! File `~/.config/coquille/hyprland.lua`, loaded LAST by `hyprland.lua` (block `io.open` + `require`).
//! Form: BLOCKS, each = a line `-- coquille:<cle>` then ONE Lua line. `set(key, lua)` replaces the block
//! with the same key (or adds it) and rewrites the file in one go (`files::write_atomic`).
//!
//! 🛑 If you keep a Hyprland setting, you MUST go through `set`: a second writer of this file would erase
//! the other's blocks. Immediate application stays `hyprctl eval` of the SAME Lua line (`ctx.launch`), except a setting
//! Hyprland reads at its START only (`Context::keep_hypr`, the desktop's card `bureau-carte`, 08/12/2026): kept, never applied.
//! ⚠️ NEVER write a Lua line coming as is from the user: callers build it from
//! typed values (numbers, booleans, `name_on`), otherwise the file would run anything at startup.

use std::path::PathBuf;

const BRAND: &str = "-- coquille:";

/// Key of the window look line (Settings > Wallpaper > Windows: corners, gaps, border). 🛑 SINGLE copy: the settings
/// piece writes it (`window_look::KEY`), game mode reads it back at its end (`bus::hypr::mode_game(false)`).
pub const KEY_LOOK: &str = "apparence";

/// Path of the file, from `$HOME` (None without HOME: nothing is written).
pub fn path() -> Option<PathBuf> {
    std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".config/coquille/hyprland.lua"))
}

/// Blocks read in the text, in order. A line outside a block is ignored (it will be removed on rewriting).
pub fn read(text: &str) -> Vec<(String, String)> {
    let mut v = Vec::new();
    let mut l = text.lines();
    while let Some(x) = l.next() {
        if let Some(key) = x.strip_prefix(BRAND) {
            if let Some(lua) = l.next() {
                v.push((key.trim().to_string(), lua.to_string()));
            }
        }
    }
    v
}

/// Lua line kept under `key` in `text` (None: no such block). Pure.
pub fn kept(text: &str, key: &str) -> Option<String> {
    read(text).into_iter().find(|(c, _)| c == key).map(|(_, l)| l)
}

/// Lua line kept under `key` in the file (None: no HOME, no file, no block). Read only, never written.
pub fn get(key: &str) -> Option<String> {
    kept(&std::fs::read_to_string(path()?).ok()?, key)
}

/// Text with the `key` block replaced or added. Pure.
pub fn with(text: &str, key: &str, lua: &str) -> Result<String, String> {
    if key.is_empty() || !key.chars().all(|c| c.is_ascii_alphanumeric() || "-_.:".contains(c)) {
        return Err(format!("setting key '{key}' malformed"));
    }
    if lua.contains('\n') {
        return Err(format!("setting {key}: a single Lua line"));
    }
    let mut blocs = read(text);
    match blocs.iter_mut().find(|(c, _)| c == key) {
        Some(b) => b.1 = lua.to_string(),
        None => blocs.push((key.to_string(), lua.to_string())),
    }
    let mut s = String::from("-- Written by the shell (Settings). DO NOT edit by hand: change it in Settings.\n");
    for (c, l) in blocs {
        s.push_str(&format!("{BRAND}{c}\n{l}\n"));
    }
    Ok(s)
}

/// Keeps the `key` block in the file (created if needed, rewritten in one go).
pub fn set(key: &str, lua: &str) -> Result<(), String> {
    let c = path().ok_or("HOME missing: setting not kept")?;
    if let Some(d) = c.parent() {
        std::fs::create_dir_all(d).map_err(|e| format!("create {}: {e}", d.display()))?;
    }
    let old = std::fs::read_to_string(&c).unwrap_or_default();
    coquille_files::write_atomic(&c, with(&old, key, lua)?.as_bytes())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn replaces_or_adds_a_block() {
        let a = with("", "souris", "hl.config({ input = { sensitivity = 0.2 } })").unwrap();
        let b = with(&a, "clavier", "hl.config({ input = { kb_layout = \"fr\" } })").unwrap();
        let c = with(&b, "souris", "hl.config({ input = { sensitivity = -0.4 } })").unwrap();
        let blocs = read(&c);
        assert_eq!(blocs.len(), 2, "the same key replaces, never twice");
        assert_eq!(blocs[0], ("souris".into(), "hl.config({ input = { sensitivity = -0.4 } })".into()));
        assert_eq!(blocs[1].0, "clavier");
        assert_eq!(kept(&c, "souris").as_deref(), Some("hl.config({ input = { sensitivity = -0.4 } })"));
        assert_eq!(kept(&c, KEY_LOOK), None, "absent key: nothing");
    }

    #[test]
    fn refusal_named() {
        assert!(with("", "a b", "x").is_err(), "key out of form");
        assert!(with("", "souris", "x\nos.execute('rm')").is_err(), "two lines");
    }
}
