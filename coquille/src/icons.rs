//! CORE — the shell's SINGLE freedesktop icon lookup (dock, launcher, notifications, the bar's tray).
//! 🛑 SINGLE SOURCE (merge of 28/11 of four copies): a piece MUST NEVER copy these loops, it picks
//! a `Recherche` (or declares one HERE) and calls `find`. Loading the image stays with the piece (SVG through
//! `Image::load_from_svg_data`; PNG only by the bar, wrapped in an SVG: see `bar/icons.rs`).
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
}

/// APPLICATION icon (dock, launcher): SVG only, Papirus-Dark then its parents, sizes 48, 64, scalable.
pub const APPS: Search = Search {
    themes: &["Papirus-Dark", "Papirus", "hicolor"],
    sizes: &["48x48", "64x64", "scalable"],
    kinds: &["apps"],
    extensions: &["svg"],
    absolute: true,
    pixmaps: true,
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
};

/// TRAY icon (bar): Papirus « panel » icons first (drawn for a dark bar), small
/// sizes, SVG then PNG.
pub const TRAY: Search = Search {
    themes: &["Papirus-Dark", "Papirus", "hicolor"],
    sizes: &["16x16", "22x22", "24x24", "32x32", "48x48", "scalable"],
    kinds: &["panel", "apps", "status"],
    extensions: &["svg", "png"],
    absolute: true,
    pixmaps: false,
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
        assert_eq!(c.last(), Some(&PathBuf::from("/usr/share/pixmaps/foot.svg")));
        assert!(c.iter().all(|p| p.extension().is_some_and(|e| e == "svg")), "SVG seulement");
        assert_eq!(candidates("/opt/a.svg", &APPS, None, &b()), vec![PathBuf::from("/opt/a.svg")]);
        assert!(candidates("/opt/a.png", &APPS, None, &b()).is_empty(), "absolute PNG refused (no decoder)");
        assert!(candidates("", &APPS, None, &b()).is_empty());
    }

    #[test]
    fn notifications_every_kind_never_a_path() {
        let c = candidates("battery-low", &NOTIFICATIONS, None, &b());
        assert!(c.contains(&PathBuf::from("/usr/share/icons/Adwaita/32x32/status/battery-low.svg")));
        assert!(candidates("/etc/passwd.svg", &NOTIFICATIONS, None, &b()).is_empty());
        assert!(candidates("../x", &NOTIFICATIONS, None, &b()).is_empty());
    }
}
