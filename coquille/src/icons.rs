//! CORE — the shell's SINGLE freedesktop icon lookup (dock, launcher, notifications, the bar's tray).
//! 🛑 SINGLE SOURCE (merge of 28/11 of four copies): a piece MUST NEVER copy these loops, it picks
//! a `Recherche` (or declares one HERE) and calls `find`. Loading the file = `coquille_foundation::image_file`
//! (SVG as is, PNG decoded and reduced); the bar wraps its PNG in an SVG (`bar/icons.rs`).
//! ⚠️ NEVER call `Image::load_from_path`: it requires the `image` library (forbidden).
//! `candidates` is PURE (tested without files); `find` does the `is_file` calls, once per icon (the pieces keep
//! a cache): O(names × themes × sizes × kinds × folders), a few hundred calls at most.

use std::path::{Path, PathBuf};

/// Where and how to look. Walk order: theme, size, kind, base folder, extension.
#[derive(Clone, Copy, Debug)]
pub struct Search {
    pub themes: &'static [&'static str],
    pub sizes: &'static [&'static str],
    pub kinds: &'static [&'static str],
    pub extensions: &'static [&'static str],
    /// An ABSOLUTE name (`/opt/x/icon.svg`) is accepted as is if its extension is in `extensions`; otherwise a name
    /// containing `/` gives nothing (a notification does not designate a file by its icon name).
    pub absolute: bool,
    /// Dernier recours : `/usr/share/pixmaps/<nom>.<ext>`.
    pub pixmaps: bool,
    /// Searched for the SAME name when this search finds nothing, before the next name.
    pub then: Option<&'static Search>,
}

/// APPLICATION icon (dock, launcher): SVG first (sharp at any scale), Papirus-Dark then its parents, sizes 48, 64,
/// scalable; then `APPS_PNG`.
pub const APPS: Search = Search {
    themes: &["Papirus-Dark", "Papirus", "hicolor"],
    sizes: &["48x48", "64x64", "scalable"],
    kinds: &["apps"],
    extensions: &["svg"],
    absolute: true,
    pixmaps: true,
    then: Some(&APPS_PNG),
};

/// Icon of an application that ships no SVG (23/12: installed from a package, it had NO icon in the launcher nor in the
/// dock). The smallest size still sharp at twice the drawn size first, then the larger ones, then the smaller ones.
pub const APPS_PNG: Search = Search {
    themes: &["hicolor"],
    sizes: &["96x96", "128x128", "192x192", "256x256", "512x512", "72x72", "64x64", "48x48", "32x32"],
    kinds: &["apps"],
    extensions: &["png"],
    absolute: true,
    pixmaps: true,
    then: None,
};

/// NOTIFICATION icon (theme name given by the application: `dialog-information`, `battery-low`...): all the
/// genres freedesktop, Adwaita en dernier (noms symboliques de GNOME).
pub const NOTIFICATIONS: Search = Search {
    themes: &["Papirus-Dark", "Papirus", "hicolor", "Adwaita"],
    sizes: &["48x48", "64x64", "scalable", "32x32"],
    kinds: &["apps", "status", "devices", "categories", "places", "actions", "mimetypes", "emblems"],
    extensions: &["svg"],
    absolute: false,
    pixmaps: false,
    // An application that ships only a PNG keeps its icon in its notifications too; still never a path.
    then: Some(&NOTIFICATIONS_PNG),
};

const NOTIFICATIONS_PNG: Search = Search { absolute: false, ..APPS_PNG };

/// TRAY icon (bar): Papirus « panel » icons first (drawn for a dark bar), small
/// sizes, SVG then PNG.
pub const TRAY: Search = Search {
    themes: &["Papirus-Dark", "Papirus", "hicolor"],
    sizes: &["16x16", "22x22", "24x24", "32x32", "48x48", "scalable"],
    kinds: &["panel", "apps", "status"],
    extensions: &["svg", "png"],
    absolute: true,
    pixmaps: false,
    then: None,
};

/// freedesktop icon folders: `$HOME/.local/share/icons`, `$HOME/.icons`, then `$XDG_DATA_DIRS/icons`
/// (empty or absent ⇒ `/usr/local/share:/usr/share`, the specification's value).
pub fn bases() -> Vec<PathBuf> {
    let mut b: Vec<PathBuf> = Vec::new();
    if let Some(h) = std::env::var_os("HOME") {
        b.push(PathBuf::from(&h).join(".local/share/icons"));
        b.push(PathBuf::from(&h).join(".icons"));
    }
    b.extend(coquille_xdg::data_system().into_iter().map(|d| d.join("icons")));
    b
}

/// Candidate paths, in order (PURE). `theme_app` = icon folder given by the application itself
/// (`IconThemePath` of a tray item: Electron, Steam), searched first.
pub fn candidates(name: &str, r: &Search, theme_app: Option<&str>, bases: &[PathBuf]) -> Vec<PathBuf> {
    let mut c = own_candidates(name, r, theme_app, bases);
    if let Some(next) = r.then {
        c.extend(candidates(name, next, theme_app, bases));
    }
    c
}

/// The paths of ONE search, without the one that follows it.
fn own_candidates(name: &str, r: &Search, theme_app: Option<&str>, bases: &[PathBuf]) -> Vec<PathBuf> {
    let mut c = Vec::new();
    if name.is_empty() {
        return c;
    }
    if name.contains('/') {
        let p = Path::new(name);
        if r.absolute && p.is_absolute() && p.extension().and_then(|e| e.to_str()).is_some_and(|e| r.extensions.contains(&e)) {
            c.push(p.to_path_buf());
        }
        return c;
    }
    if let Some(t) = theme_app.filter(|t| !t.is_empty()) {
        for ext in r.extensions {
            c.push(PathBuf::from(t).join(format!("{name}.{ext}")));
        }
        for size in r.sizes {
            for ext in r.extensions {
                c.push(PathBuf::from(t).join("hicolor").join(size).join("apps").join(format!("{name}.{ext}")));
            }
        }
    }
    for theme in r.themes {
        for size in r.sizes {
            for genre in r.kinds {
                for base in bases {
                    for ext in r.extensions {
                        c.push(base.join(theme).join(size).join(genre).join(format!("{name}.{ext}")));
                    }
                }
            }
        }
    }
    if r.pixmaps {
        for ext in r.extensions {
            c.push(PathBuf::from("/usr/share/pixmaps").join(format!("{name}.{ext}")));
        }
    }
    c
}

/// First existing file for these names, tried in order (empty name ignored).
pub fn find<S: AsRef<str>>(names: &[S], r: &Search, theme_app: Option<&str>) -> Option<PathBuf> {
    let b = bases();
    names.iter().flat_map(|n| candidates(n.as_ref(), r, theme_app, &b)).find(|p| p.is_file())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn b() -> Vec<PathBuf> {
        vec![PathBuf::from("/usr/share/icons")]
    }

    #[test]
    fn tray_app_theme_first_then_papirus_panel() {
        let c = candidates("steam_tray_mono", &TRAY, Some("/tmp/x"), &b());
        assert_eq!(c[0], PathBuf::from("/tmp/x/steam_tray_mono.svg"));
        let papirus = c.iter().position(|p| p.starts_with("/usr/share/icons/Papirus-Dark")).unwrap();
        assert_eq!(c[papirus], PathBuf::from("/usr/share/icons/Papirus-Dark/16x16/panel/steam_tray_mono.svg"));
        assert_eq!(candidates("/opt/a.png", &TRAY, None, &b()), vec![PathBuf::from("/opt/a.png")]);
    }

    #[test]
    fn apps_svg_papirus_48_then_pixmaps() {
        let c = candidates("foot", &APPS, None, &b());
        assert_eq!(c[0], PathBuf::from("/usr/share/icons/Papirus-Dark/48x48/apps/foot.svg"));
        // Every SVG is tried before the first PNG: a sharp icon never loses to a bitmap.
        let svg = c.iter().rposition(|p| p.ends_with("foot.svg")).unwrap();
        assert_eq!(c[svg], PathBuf::from("/usr/share/pixmaps/foot.svg"));
        assert_eq!(c[svg + 1], PathBuf::from("/usr/share/icons/hicolor/96x96/apps/foot.png"));
        assert_eq!(c.last(), Some(&PathBuf::from("/usr/share/pixmaps/foot.png")));
        assert_eq!(candidates("/opt/a.svg", &APPS, None, &b()), vec![PathBuf::from("/opt/a.svg")]);
        assert_eq!(candidates("/opt/a.png", &APPS, None, &b()), vec![PathBuf::from("/opt/a.png")]);
        assert!(candidates("/opt/a.jpg", &APPS, None, &b()).is_empty(), "no decoder for it");
        assert!(candidates("", &APPS, None, &b()).is_empty());
    }

    #[test]
    fn notifications_every_kind_never_a_path() {
        let c = candidates("battery-low", &NOTIFICATIONS, None, &b());
        assert!(c.contains(&PathBuf::from("/usr/share/icons/Adwaita/32x32/status/battery-low.svg")));
        assert!(candidates("nekora", &NOTIFICATIONS, None, &b()).contains(&PathBuf::from("/usr/share/icons/hicolor/96x96/apps/nekora.png")));
        assert!(candidates("/etc/x.png", &NOTIFICATIONS, None, &b()).is_empty());
        assert!(candidates("/etc/passwd.svg", &NOTIFICATIONS, None, &b()).is_empty());
        assert!(candidates("../x", &NOTIFICATIONS, None, &b()).is_empty());
    }
}
