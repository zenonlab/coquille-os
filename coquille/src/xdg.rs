//! CORE — XDG base directories (freedesktop « XDG Base Directory » specification), SINGLE door (30/11/2026: the computation
//! was copied 12 times, each copy handling an empty or relative variable differently). Rules of the spec:
//! variable absent, EMPTY or a RELATIVE path ⇒ default value under $HOME; lists (`*_DIRS`): relative elements
//! ignored, empty list ⇒ default. `None` = neither a valid variable nor HOME: the caller says so.
//! 🛑 Guard `pieces::single_copy_in_foundation`: NO string `"XDG_…"` (variable name) outside this file.

use std::path::{Path, PathBuf};

/// PURE: `value` of the variable, `maison` = $HOME, `default` relative to $HOME.
pub fn base(value: Option<&str>, custom: Option<&str>, default: &str) -> Option<PathBuf> {
    match value.filter(|v| v.starts_with('/')) {
        Some(v) => Some(PathBuf::from(v)),
        None => custom.filter(|m| !m.is_empty()).map(|m| PathBuf::from(m).join(default)),
    }
}

/// PURE: list `a:b:c` of a `*_DIRS` variable; relative paths ignored; nothing valid ⇒ `default`.
pub fn list(value: Option<&str>, default: &str) -> Vec<PathBuf> {
    let guard = |t: &str| t.split(':').filter(|d| d.starts_with('/')).map(PathBuf::from).collect::<Vec<_>>();
    let v = value.map(guard).unwrap_or_default();
    if v.is_empty() { guard(default) } else { v }
}

fn var(name: &str) -> Option<String> {
    std::env::var(name).ok()
}

fn read(name: &str, default: &str) -> Option<PathBuf> {
    base(var(name).as_deref(), var("HOME").as_deref(), default)
}

/// $XDG_CONFIG_HOME (~/.config).
pub fn config() -> Option<PathBuf> {
    read("XDG_CONFIG_HOME", ".config")
}
/// `name` among the shell's own settings files (`~/.config/coquille/<name>`); read and written by `files::{own, save_own}`.
pub fn own(name: &str) -> Option<PathBuf> {
    Some(config()?.join("coquille").join(name))
}
/// $XDG_DATA_HOME (~/.local/share).
pub fn data() -> Option<PathBuf> {
    read("XDG_DATA_HOME", ".local/share")
}
/// $XDG_CACHE_HOME (~/.cache).
pub fn cache() -> Option<PathBuf> {
    read("XDG_CACHE_HOME", ".cache")
}
/// $XDG_STATE_HOME (~/.local/state).
pub fn state() -> Option<PathBuf> {
    read("XDG_STATE_HOME", ".local/state")
}
/// $XDG_RUNTIME_DIR: NO default in the spec (absent ⇒ `None`, never guessed).
pub fn execution() -> Option<PathBuf> {
    var("XDG_RUNTIME_DIR").filter(|v| v.starts_with('/')).map(PathBuf::from)
}
/// $XDG_DATA_DIRS (/usr/local/share:/usr/share), without the user's folder.
pub fn data_system() -> Vec<PathBuf> {
    list(var("XDG_DATA_DIRS").as_deref(), "/usr/local/share:/usr/share")
}
/// $XDG_CONFIG_DIRS (/etc/xdg), without the user's folder.
pub fn config_system() -> Vec<PathBuf> {
    list(var("XDG_CONFIG_DIRS").as_deref(), "/etc/xdg")
}
/// $XDG_CURRENT_DESKTOP split (`Hyprland`, …); absent ⇒ empty.
pub fn desktops() -> Vec<String> {
    var("XDG_CURRENT_DESKTOP").unwrap_or_default().split(':').filter(|s| !s.is_empty()).map(String::from).collect()
}

/// The user's folders of xdg-user-dirs (`user-dirs.dirs`, written in the user's LANGUAGE by `xdg-user-dirs-update`:
/// « Images » in French, « Pictures » in English). 🛑 A folder the shell writes into (screenshots, recordings) or reads
/// from (downloads) is found HERE, never a folder name written in the code (06/12/2026: « Images/Captures »,
/// « Vidéos/Enregistrements », « Téléchargements » were French on any OS).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum UserDir {
    Download,
    Pictures,
    Videos,
}

impl UserDir {
    fn variable(self) -> &'static str {
        match self {
            UserDir::Download => "XDG_DOWNLOAD_DIR",
            UserDir::Pictures => "XDG_PICTURES_DIR",
            UserDir::Videos => "XDG_VIDEOS_DIR",
        }
    }
}

/// PURE: value of ONE line of `user-dirs.dirs` for `variable`, read EXACTLY like `xdg_user_dir_lookup` of
/// xdg-user-dirs (`xdg-user-dir-lookup.c`, the reference reader the toolkits copy): blanks before the name and around
/// `=` skipped; the value MUST open with a double quote, then `$HOME/` (relative to `home`) or `/` (absolute),
/// anything else ⇒ line ignored; it ends at the next unescaped `"` (or the end of the line); `\x` = `x`.
/// 🛑 NEVER `trim_matches('"')` nor `split_once('=')` again (the reader before 07/12/2026): an unquoted value,
/// `$HOME` without its slash, `$HOMEX/…` are NOT folders for xdg-user-dirs; reading them otherwise gives the shell a
/// folder no other program of the session agrees on.
fn user_dir_line(line: &str, variable: &str, home: &Path) -> Option<PathBuf> {
    let blanks: &[char] = &[' ', '\t'];
    let p = line.trim_start_matches(blanks).strip_prefix(variable)?;
    let p = p.trim_start_matches(blanks).strip_prefix('=')?;
    let p = p.trim_start_matches(blanks).strip_prefix('"')?;
    let (relative, p) = match p.strip_prefix("$HOME/") {
        Some(rest) => (true, rest),
        None if p.starts_with('/') => (false, p),
        None => return None,
    };
    let mut value = String::new();
    let mut chars = p.chars();
    while let Some(c) = chars.next() {
        match c {
            '"' => break,
            // A backslash escapes the next character; a backslash at the very end is kept (same as the C reader).
            '\\' => value.push(chars.next().unwrap_or('\\')),
            c => value.push(c),
        }
    }
    // `$HOME//x` = home + `/x` in the C reader. ⚠️ NEVER `home.join("/x")`: an absolute join DROPS home.
    Some(if relative { home.join(value.trim_start_matches('/')) } else { PathBuf::from(value) })
}

/// PURE: `d` in the text of `user-dirs.dirs` (shell assignments, the LAST valid one wins, as in the C reader: an
/// invalid line is skipped, it never erases the one before). A folder equal to $HOME means « disabled »
/// (user-dirs.dirs(5): `XDG_DOWNLOAD_DIR="$HOME/"`) ⇒ `None`.
pub fn user_dir_in(user_dirs: &str, d: UserDir, home: &Path) -> Option<PathBuf> {
    let p = user_dirs.lines().filter_map(|l| user_dir_line(l, d.variable(), home)).last()?;
    (p != home).then_some(p)
}

/// PURE: `d` with the fallback of the specification: no `user-dirs.dirs` (`None`), key missing, invalid or disabled
/// ⇒ `home` itself (`xdg-user-dir PICTURES` answers $HOME), never a folder name guessed in one language.
pub fn user_dir_or_home_in(user_dirs: Option<&str>, d: UserDir, home: &Path) -> PathBuf {
    user_dirs.and_then(|t| user_dir_in(t, d, home)).unwrap_or_else(|| home.to_path_buf())
}

/// $HOME, absolute only (a relative HOME is no folder).
fn home() -> Option<PathBuf> {
    var("HOME").filter(|h| h.starts_with('/')).map(PathBuf::from)
}

/// Text of `$XDG_CONFIG_HOME/user-dirs.dirs`, the ONLY place this file is opened.
fn user_dirs_text() -> Option<String> {
    std::fs::read_to_string(config()?.join("user-dirs.dirs")).ok()
}

/// `d` for this user; `None` = no `user-dirs.dirs`, folder disabled or HOME unknown (the caller says what it falls back to).
pub fn user_dir(d: UserDir) -> Option<PathBuf> {
    let home = home()?;
    user_dir_in(&user_dirs_text()?, d, &home)
}

/// `d` for this user WITH the specification's fallback ($HOME). 🛑 A piece that writes into or lists a user folder
/// (scans, VPN files to import, wallpapers) MUST take this door (or `user_dir` + `files::folder`, same fallback),
/// never its own default (« ~/Images », « ~/Downloads »: one language's name on every OS). `None` = HOME unknown.
pub fn user_dir_or_home(d: UserDir) -> Option<PathBuf> {
    let home = home()?;
    Some(user_dir_or_home_in(user_dirs_text().as_deref(), d, &home))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn user_dirs_read_like_the_shell() {
        let h = Path::new("/home/t");
        let t = "# comment\nXDG_PICTURES_DIR=\"$HOME/Images\"\nXDG_VIDEOS_DIR=\"/data/Vidéos\"\nXDG_DOWNLOAD_DIR=\"$HOME/\"\n";
        assert_eq!(user_dir_in(t, UserDir::Pictures, h), Some(h.join("Images")));
        assert_eq!(user_dir_in(t, UserDir::Videos, h), Some(PathBuf::from("/data/Vidéos")), "absolute kept");
        assert_eq!(user_dir_in(t, UserDir::Download, h), None, "$HOME = disabled");
        assert_eq!(user_dir_in("XDG_PICTURES_DIR=\"$HOME/A\"\nXDG_PICTURES_DIR=\"$HOME/B\"\n", UserDir::Pictures, h), Some(h.join("B")), "last wins");
        assert_eq!(user_dir_in("XDG_PICTURES_DIR=\"relative\"\n", UserDir::Pictures, h), None, "relative refused");
        assert_eq!(user_dir_in("", UserDir::Pictures, h), None);
    }

    /// The quoting rules of user-dirs.dirs(5), read like xdg-user-dir-lookup.c, and the $HOME fallback of the spec.
    #[test]
    fn user_dirs_quoting_and_fallback() {
        let h = Path::new("/home/t");
        let t = concat!(
            "# This file is written by xdg-user-dirs-update\n",
            "# XDG_VIDEOS_DIR=\"$HOME/Commented\"\n",
            "\tXDG_PICTURES_DIR = \"$HOME/My \\\"Pics\\\"\" # text after the closing quote\n",
            "XDG_DOWNLOAD_DIR=\"/data/T\u{e9}l\u{e9}chargements\"\n",
        );
        assert_eq!(user_dir_in(t, UserDir::Pictures, h), Some(h.join("My \"Pics\"")), "blanks, escaped quotes, text after the quote");
        assert_eq!(user_dir_in(t, UserDir::Download, h), Some(PathBuf::from("/data/T\u{e9}l\u{e9}chargements")));
        assert_eq!(user_dir_in(t, UserDir::Videos, h), None, "commented line = no key");
        assert_eq!(user_dir_or_home_in(Some(t), UserDir::Videos, h), h.to_path_buf(), "missing key = $HOME");
        assert_eq!(user_dir_or_home_in(Some(t), UserDir::Pictures, h), h.join("My \"Pics\""));
        assert_eq!(user_dir_or_home_in(None, UserDir::Pictures, h), h.to_path_buf(), "no user-dirs.dirs = $HOME");
        assert_eq!(user_dir_or_home_in(Some("XDG_VIDEOS_DIR=\"$HOME/\"\n"), UserDir::Videos, h), h.to_path_buf(), "disabled = $HOME");
        // Refused like the C reader: unquoted, $HOME without its slash, $HOMEX, a longer key.
        for bad in ["XDG_VIDEOS_DIR=$HOME/V", "XDG_VIDEOS_DIR=\"$HOME\"", "XDG_VIDEOS_DIR=\"$HOMEX/V\"", "XDG_VIDEOS_DIRS=\"/v\""] {
            assert_eq!(user_dir_in(bad, UserDir::Videos, h), None, "{bad}");
        }
        // An invalid LAST line does not erase the valid one before it (the C reader skips it).
        assert_eq!(user_dir_in("XDG_VIDEOS_DIR=\"$HOME/V\"\nXDG_VIDEOS_DIR=V2\n", UserDir::Videos, h), Some(h.join("V")));
        assert_eq!(user_dir_in("XDG_VIDEOS_DIR=\"$HOME//V\"", UserDir::Videos, h), Some(h.join("V")), "double slash keeps home");
        assert_eq!(user_dir_in("XDG_VIDEOS_DIR=\"/v\\", UserDir::Videos, h), Some(PathBuf::from("/v\\")), "trailing backslash kept");
    }

    #[test]
    fn specification_rules() {
        assert_eq!(base(Some("/x/conf"), Some("/h"), ".config"), Some(PathBuf::from("/x/conf")));
        assert_eq!(base(Some(""), Some("/h"), ".config"), Some(PathBuf::from("/h/.config")), "empty = absent");
        assert_eq!(base(Some("rel"), Some("/h"), ".cache"), Some(PathBuf::from("/h/.cache")), "relative = ignored");
        assert_eq!(base(None, Some("/h"), ".local/share"), Some(PathBuf::from("/h/.local/share")));
        assert_eq!(base(None, None, ".config"), None);
        assert_eq!(base(None, Some(""), ".config"), None);
    }

    #[test]
    fn specification_lists() {
        let p = |v: &[&str]| v.iter().map(PathBuf::from).collect::<Vec<_>>();
        assert_eq!(list(Some("/a:/b"), "/d"), p(&["/a", "/b"]));
        assert_eq!(list(Some("rel:/b:"), "/d"), p(&["/b"]), "relative and empty ignored");
        assert_eq!(list(Some(""), "/u:/v"), p(&["/u", "/v"]), "empty = default");
        assert_eq!(list(Some("rel"), "/d"), p(&["/d"]), "nothing valid = default");
        assert_eq!(list(None, "/etc/xdg"), p(&["/etc/xdg"]));
    }
}
