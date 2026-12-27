//! The launcher's SOURCES of truth, READ AGAIN at each opening (never copied): `emojis-<code>.txt`, the
//! `-- aide:` comments of hyprland.lua, the output of `cliphist list`. PURE parsing functions (tested).

use std::path::PathBuf;

/// Folder of the desktop's config (`~/.config/hypr`), where vm_theme.sh / the installation lay the files.
pub fn folder_hypr() -> Option<PathBuf> {
    Some(crate::xdg::config()?.join("hypr"))
}

// ---------- Emojis ----------

/// The emoji list of the session's language (`i18n::current_code`, "" = English): `emojis-<code>.txt`, CLDR names
/// written by outils/generer-emojis.py, one file per language of translations/ (guard 08). A language without
/// its file ⇒ the English list, never an empty picker.
pub fn emojis_file(code: &str, exists: impl Fn(&str) -> bool) -> String {
    let own = format!("emojis-{}.txt", if code.is_empty() { "en" } else { code });
    if exists(&own) { own } else { "emojis-en.txt".to_string() }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Emoji {
    pub character: String,
    pub name: String,
    pub words: Vec<String>,
}

/// Line `🚀  fusée  · décollage, espace` (format of outils/generer-emojis.py): emoji, TWO spaces, name, then
/// optionally `  · ` and the keywords separated by `, `. Malformed line ⇒ ignored.
pub fn parse_emojis(text: &str) -> Vec<Emoji> {
    text
        .lines()
        .filter_map(|l| {
            let (character, rest) = l.trim_end_matches('\r').split_once("  ")?;
            let (name, words) = match rest.split_once("  · ") {
                Some((n, m)) => (n, m.split(", ").map(str::trim).filter(|s| !s.is_empty()).map(String::from).collect()),
                None => (rest, Vec::new()),
            };
            (!character.is_empty() && !name.trim().is_empty()).then(|| Emoji { character: character.to_string(), name: name.trim().to_string(), words })
        })
        .collect()
}

// ---------- Help: `bus::hypr::help` (Hyprland's dialect isolated, 02/12/2026) ----------
pub use crate::bus::hypr::help::{parse_help, parse_line_help};

// ---------- Presse-papiers (cliphist) ----------

/// Cap of the history SHOWN (doc hyprland-coquille-ux.md); pinned entries are outside the cap.
pub const CAP_HISTORY: usize = 100;
/// 🛑 Cap of bytes read on the output of `cliphist list` (750 entries × ~100 bytes ≈ 75 KiB in practice):
/// beyond, reading stops (the rest would not have been shown).
pub const CAP_READING: usize = 4 * 1024 * 1024;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Clip {
    /// Full line (`id\tpreview`), given as is to `cliphist decode`.
    pub line: String,
    pub preview: String,
}

/// Output of `cliphist list` (most recent first) ⇒ at most `plafond` entries. Line without a tab ⇒ ignored.
pub fn parse_cliphist(bytes: &[u8], cap: usize) -> Vec<Clip> {
    String::from_utf8_lossy(bytes)
        .lines()
        .filter_map(|l| {
            let (id, preview) = l.split_once('\t')?;
            (!id.is_empty() && id.bytes().all(|b| b.is_ascii_digit())).then(|| Clip { line: l.to_string(), preview: crate::cliphist::preview(preview.trim()) })
        })
        .take(cap)
        .collect()
}

// ---------- Icons (SVG only: slint without the `image` library) ----------

#[cfg(test)]
mod tests {
    use super::*;

    fn root() -> PathBuf {
        crate::preview_memory::repo()
    }

    #[test]
    fn emojis_of_the_session_language_else_english() {
        let shipped = |f: &str| ["emojis-en.txt", "emojis-fr.txt"].contains(&f);
        assert_eq!(emojis_file("fr", shipped), "emojis-fr.txt");
        assert_eq!(emojis_file("", shipped), "emojis-en.txt", "English session");
        assert_eq!(emojis_file("de", shipped), "emojis-en.txt", "no German list: English, never nothing");
        let en = parse_emojis(&std::fs::read_to_string(root().join("emojis-en.txt")).unwrap());
        let fr = parse_emojis(&std::fs::read_to_string(root().join("emojis-fr.txt")).unwrap());
        assert_eq!(en.iter().map(|e| &e.character).collect::<Vec<_>>(), fr.iter().map(|e| &e.character).collect::<Vec<_>>(), "same emojis, same order");
        assert_eq!(en.iter().find(|x| x.character == "🚀").unwrap().name, "rocket");
    }

    #[test]
    fn emojis_of_repo() {
        let t = std::fs::read_to_string(root().join("emojis-fr.txt")).unwrap();
        let e = parse_emojis(&t);
        assert_eq!(e.len(), 1923, "emojis-fr.txt: 1,923 emojis");
        let f = e.iter().find(|x| x.character == "🚀").unwrap();
        assert_eq!(f.name, "fusée");
        assert!(f.words.contains(&"décollage".to_string()));
    }

    #[test]
    fn emoji_without_keywords() {
        assert_eq!(parse_emojis("😀  visage rieur\nmauvais\n"), vec![Emoji { character: "😀".into(), name: "visage rieur".into(), words: vec![] }]);
    }

    #[test]
    fn help_lines_types() {
        let l = |s: &str| parse_line_help(s).unwrap();
        assert_eq!(l(r#"hl.bind(mod .. " + Return", hl.dsp.exec_cmd(terminal))   -- aide: Open a terminal"#), ("Super + Enter".into(), "Open a terminal".into()));
        assert_eq!(
            l(r#"  hl.bind(mod .. " + SHIFT + code:" .. (i + 9), hl.dsp.window.move({ workspace = i }))  -- aide: Send the window to desktop 1 to 10 (Super + Shift + digit)"#),
            ("Super + Shift + 1 to 0".into(), "Send the window to desktop 1 to 10".into())
        );
        assert_eq!(l(r#"hl.bind("XF86AudioMute", hl.dsp.exec_cmd("x"), { locked = true }) -- aide: Mute"#), ("Media key".into(), "Mute".into()));
        assert_eq!(l(r#"hl.bind("Print", hl.dsp.exec_cmd("grim - | wl-copy")) -- aide: Capture the whole screen (copied)"#).0, "Print Screen");
        assert_eq!(l(r#"hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true }) -- aide: Resize with the mouse (Super + right click)"#), ("Super + right click".into(), "Resize with the mouse".into()));
        assert_eq!(parse_line_help("hl.bind(mod .. \" + Q\", x)"), None, "without help: nothing");
    }

    /// aide.sh (the parity ORACLE, green until 28/11) is removed: the help MUST cover EACH `-- aide:` of
    /// hyprland.lua, with readable keys (no raw Hyprland word), in file order; its text is translated (guard 100).
    #[test]
    fn repo_help_complete_and_translated() {
        let lua = std::fs::read_to_string(root().join("hyprland.lua")).unwrap();
        let n = lua.lines().filter(|l| l.contains("hl.bind(") && l.contains("-- aide:")).count();
        let a = parse_help(&lua);
        assert!(n >= 30, "hyprland.lua: {n} shortcuts");
        assert_eq!(a.len(), n, "one shortcut = one help line");
        for (key, text) in &a {
            assert!(!text.is_empty(), "{key} without text");
            assert!(!key.contains("mod ..") && !key.contains("XF86"), "key not translated: {key}");
            for word in key.split(" + ") {
                assert!(!["SHIFT", "ALT", "CTRL", "Return", "Escape", "period", "space", "left", "right", "up", "down", "Print", "Super_L"].contains(&word), "key not translated: {key}");
                // Every XKB name left raw (`equal`, `comma`…), without a list: a shown key is one sign or has a capital.
                assert!(word.len() < 2 || !word.bytes().all(|b| b.is_ascii_lowercase()), "raw key name shown: {key}");
                assert!(!word.contains("mouse:"), "raw mouse button shown: {key}");
            }
        }
        // Windows' gestures (operator, 28/11): Super alone opens the launcher, Alt+F4 closes, Ctrl+Shift+Esc = tasks.
        assert_eq!(a[0], ("Super".into(), "Launch an application (key alone)".into()));
        assert!(a.contains(&("Super + Enter".into(), "Open a terminal".into())));
        assert!(a.contains(&("Alt + F4".into(), "Close the window".into())));
        assert!(a.contains(&("Ctrl + Shift + Esc".into(), "Task manager".into())));
        assert!(a.contains(&("Super + Alt + Print Screen".into(), "Capture the active window".into())));
        assert!(a.contains(&("Super + Ctrl + →".into(), "Next desktop".into())));
        // No duplicate key (two gestures for one action, yes; one key for two actions, never).
        // (Media and brightness keys read by family: verifier.sh judges their raw names.)
        let mut keys: Vec<&String> = a.iter().map(|(t, _)| t).filter(|t| !t.contains("Media key") && !t.contains("Brightness key")).collect();
        keys.sort();
        let before = keys.len();
        keys.dedup();
        assert_eq!(keys.len(), before, "duplicate key in hyprland.lua");
        assert!(a.contains(&("Super + F1".into(), "Show this help".into())));
        assert!(a.contains(&("Super + Period".into(), "Insert an emoji".into())));
    }

    #[test]
    fn cliphist_ceiling_and_lines() {
        let mut s = String::new();
        for i in (0..150).rev() {
            s.push_str(&format!("{i}\ttexte {i}\n"));
        }
        s.push_str("not a line\n");
        let c = parse_cliphist(s.as_bytes(), CAP_HISTORY);
        assert_eq!(c.len(), 100);
        assert_eq!(c[0], Clip { line: "149\ttexte 149".into(), preview: "texte 149".into() });
    }
}
