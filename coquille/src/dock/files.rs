//! The user's files kept by the dock. 🛑 DECLARED SPACE (rule « space is declared »):
//! - pinned: `$XDG_CONFIG_HOME/coquille/dock-epingles` (default `~/.config`), one key per line, `CAP_PINS`
//!   lines of `CAP_LINE` bytes at most ⇒ ≤ 8 KiB, for life. Written only when the user pins/unpins.
//! - recent: `$XDG_STATE_HOME/coquille/dock-recentes` (default `~/.local/state`), `CAP_RECENT` lines ⇒ ≤ 1 KiB.
//!   Written when the last window of an unpinned application closes.
//! - open now, and where: `places.rs` (memory, never the disk).
//! Eviction = bounded complete rewrite (never an append at the end of the file). ATOMIC write (`.tmp` file then
//! `rename`): a power cut leaves the old one or the new one, never a truncated file.
//! Migration: if `dock-epingles` does not exist and `~/.cache/nwg-dock-pinned` (same format: one key per
//! line) exists, it is READ and copied once. nwg-dock's file is never modified nor deleted.

use crate::bus::names::LOUPE;
use std::path::{Path, PathBuf};

pub const CAP_PINS: usize = 32;
pub const CAP_RECENT: usize = 3;
pub const CAP_LINE: usize = 255;
/// Pinned entries when no file exists: files, the web, the terminal, the images (each one shipped by paquets.txt).
pub const PINS_DEFAULT: [&str; 4] = ["thunar", "firefox", "foot", LOUPE];

/// An acceptable key: not empty, bounded, without newline nor control character (otherwise the file would change
/// meaning when read again).
pub fn key_valid(c: &str) -> bool {
    !c.is_empty() && c.len() <= CAP_LINE && !c.chars().any(char::is_control)
}

/// PURE reading: cleaned lines, `#` comments and empty lines ignored, duplicates removed, cap applied.
pub fn read_list(text: &str, cap: usize) -> Vec<String> {
    let mut l: Vec<String> = Vec::new();
    for c in text.lines().map(str::trim).filter(|c| !c.starts_with('#') && key_valid(c)) {
        if l.len() == cap {
            break;
        }
        if !l.iter().any(|x| x == c) {
            l.push(c.to_string());
        }
    }
    l
}

/// PURE writing (inverse of `read_list` for a valid list).
pub fn write_list(l: &[String], cap: usize) -> String {
    l.iter().filter(|c| key_valid(c)).take(cap).map(|c| format!("{c}\n")).collect()
}

pub fn path_pins() -> Option<PathBuf> {
    crate::xdg::config().map(|d| d.join("coquille/dock-epingles"))
}

pub fn path_recent() -> Option<PathBuf> {
    crate::xdg::state().map(|d| d.join("coquille/dock-recentes"))
}

fn path_nwg() -> Option<PathBuf> {
    crate::xdg::cache().map(|d| d.join("nwg-dock-pinned"))
}

/// Bounded atomic write.
pub fn write(path: &Path, l: &[String], cap: usize) -> Result<(), String> {
    coquille_foundation::files::write_atomic(path, write_list(l, cap).as_bytes())
}

/// The user's pinned entries; migrates nwg-dock's ones the first time; default otherwise (nothing is written).
pub fn load_pins() -> Vec<String> {
    let Some(c) = path_pins() else { return PINS_DEFAULT.map(String::from).to_vec() };
    if let Ok(t) = std::fs::read_to_string(&c) {
        return read_list(&t, CAP_PINS);
    }
    if let Some(t) = path_nwg().and_then(|n| std::fs::read_to_string(n).ok()) {
        let l = read_list(&t, CAP_PINS);
        match write(&c, &l, CAP_PINS) {
            Ok(()) => eprintln!("coquille: dock: pins of nwg-dock taken over in {}", c.display()),
            Err(e) => eprintln!("coquille: dock: migrating the pins: {e}"),
        }
        return l;
    }
    PINS_DEFAULT.map(String::from).to_vec()
}

pub fn load_recent() -> Vec<String> {
    path_recent().and_then(|c| std::fs::read_to_string(c).ok()).map(|t| read_list(&t, CAP_RECENT)).unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A new user reaches the web from the dock, and every default pin is a program the OS installs.
    #[test]
    fn default_pins_are_shipped_and_reach_the_web() {
        assert!(PINS_DEFAULT.contains(&"firefox"));
        let packages = include_str!("../../../paquets.txt");
        for p in PINS_DEFAULT {
            let package = p.rsplit('.').next().unwrap().to_lowercase();
            assert!(packages.lines().any(|l| l.split_whitespace().next() == Some(&package)), "{p}: {package} not in paquets.txt");
        }
    }

    #[test]
    fn bounded_list_round_trip() {
        let l = read_list("thunar\n# commentaire\n\n  foot  \nthunar\norg.gnome.Loupe\n", 32);
        assert_eq!(l, vec!["thunar", "foot", "org.gnome.Loupe"]);
        assert_eq!(read_list(&write_list(&l, 32), 32), l);
        assert_eq!(read_list("a\nb\nc\nd\n", 3).len(), 3);
        assert_eq!(write_list(&["a".into(), "b\nc".into(), "x".repeat(300), "d".into()], 32), "a\nd\n");
        assert_eq!(write_list(&(0..40).map(|i| i.to_string()).collect::<Vec<_>>(), CAP_PINS).lines().count(), 32);
    }
}
