//! Glyphs of the bar and images of the icon tray.
//!
//! 🛑 Glyphs = Material Design of the Nerd font (U+F0000 and above), written by ESCAPE `\u{...}`: the writing
//! tool removes the private area U+E000–F8FF (classic Nerd icons) — skill `/arch-hyprland`.
//! Images: SVG (`Image::load_from_svg_data`), PNG WRAPPED in an SVG (`<image href="data:image/png;base64,...">`,
//! decoded by resvg ALREADY in the tree: no library more), StatusNotifierItem ARGB32 pixmap.
//! ⚠️ NEVER call `Image::load_from_path`: it requires the `image-decoders` feature (`image` library).

use std::path::{Path, PathBuf};

// base64 and PNG header: core (src/encoding.rs), shared with `coquille ordi voir`.
use coquille_foundation::encoding::{base64, size_png};

pub const LOGO: &str = "\u{F08C7}"; // logo Arch (waybar : 󰣇)
pub const READING: &str = "\u{F040A}";
pub const PAUSE: &str = "\u{F03E4}";
pub const BELL: &str = "\u{F009A}";
pub const BELL_OFF: &str = "\u{F009B}";
pub const VOLUME_BOTTOM: &str = "\u{F057F}";
pub const VOLUME_AVERAGE: &str = "\u{F0580}";
pub const VOLUME_TOP: &str = "\u{F057E}";
pub const MUTE: &str = "\u{F075F}";
pub const BLUETOOTH: &str = "\u{F00AF}";
pub const BLUETOOTH_CONNECTED: &str = "\u{F00B1}";
pub const BLUETOOTH_OFF: &str = "\u{F00B2}";
pub const ETHERNET: &str = "\u{F0200}";
pub const WIFI: &str = "\u{F05A9}";
pub const WIFI_OFF: &str = "\u{F05AA}";
pub const DISCONNECTED: &str = "\u{F092D}";
pub const MICRO: &str = "\u{F036C}";
pub const CAMERA: &str = "\u{F05A0}";
pub const POWER: &str = "\u{F0425}";
/// Screen recording light (Material « record », full dot), in red.
pub const RECORDING: &str = "\u{F044A}";

pub const TOOLS: &str = "\u{F1064}";
pub const MINIMIZE: &str = "\u{F05B0}";
pub const MAXIMIZE: &str = "\u{F05AF}";
pub const RESTORE: &str = "\u{F05B2}";
pub const CLOSE: &str = "\u{F05AD}";

/// Every glyph (test: none in the forbidden private area, all in the Material area).
#[cfg(test)]
pub const ALL: [&str; 25] = [
    LOGO, READING, PAUSE, BELL, BELL_OFF, VOLUME_BOTTOM, VOLUME_AVERAGE, VOLUME_TOP, MUTE, BLUETOOTH, BLUETOOTH_CONNECTED,
    BLUETOOTH_OFF, ETHERNET, WIFI, WIFI_OFF, DISCONNECTED, MICRO, CAMERA, POWER, RECORDING,
    TOOLS, MINIMIZE, MAXIMIZE, RESTORE, CLOSE,
];

/// SVG that wraps a PNG (decoded by resvg).
pub fn svg_of_png(o: &[u8]) -> Option<String> {
    let (l, h) = size_png(o)?;
    Some(format!(
        "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"{l}\" height=\"{h}\"><image width=\"{l}\" height=\"{h}\" href=\"data:image/png;base64,{}\"/></svg>",
        base64(o)
    ))
}

/// Loads an image file (SVG or PNG). Unreadable ⇒ `None` (said on stderr by the caller).
pub fn load(p: &Path) -> Option<slint::Image> {
    let o = std::fs::read(p).ok()?;
    if let Some(svg) = svg_of_png(&o) {
        return slint::Image::load_from_svg_data(svg.as_bytes()).ok();
    }
    slint::Image::load_from_svg_data(&o).ok()
}

/// StatusNotifierItem pixmap (`a(iiay)`): ARGB32 in NETWORK order (big-endian) ⇒ RGBA. We keep the smallest
/// image ≥ `target` px, otherwise the largest. Inconsistent size ⇒ ignored (never a read outside the array).
pub fn choose_pixmap(images: &[(i32, i32, Vec<u8>)], target: i32) -> Option<(u32, u32, Vec<u8>)> {
    let valid: Vec<&(i32, i32, Vec<u8>)> =
        images.iter().filter(|(l, h, o)| *l > 0 && *h > 0 && o.len() == (*l as usize) * (*h as usize) * 4).collect();
    let chosen = valid
        .iter()
        .filter(|(l, _, _)| *l >= target)
        .min_by_key(|(l, _, _)| *l)
        .or_else(|| valid.iter().max_by_key(|(l, _, _)| *l))?;
    let (l, h, o) = chosen;
    let mut rgba = Vec::with_capacity(o.len());
    for p in o.chunks_exact(4) {
        rgba.extend_from_slice(&[p[1], p[2], p[3], p[0]]);
    }
    Some((*l as u32, *h as u32, rgba))
}

pub fn image_rgba(l: u32, h: u32, rgba: &[u8]) -> slint::Image {
    slint::Image::from_rgba8(slint::SharedPixelBuffer::<slint::Rgba8Pixel>::clone_from_slice(rgba, l, h))
}

/// Names tried for a tray icon: `IconName`, then taken from the `Id` (`{id}-tray`, `{id}_tray_mono`, `{id}`),
/// in lower case: a GENERAL rule (Papirus names its tray icons that way), never a list of applications.
pub fn names_tried(name_icon: &str, id: &str) -> Vec<String> {
    let mut n = Vec::new();
    if !name_icon.is_empty() {
        n.push(name_icon.to_string());
    }
    let id = id.to_lowercase();
    if !id.is_empty() {
        for f in [format!("{id}-tray"), format!("{id}_tray_mono"), id.clone()] {
            if !n.contains(&f) {
                n.push(f);
            }
        }
    }
    n
}

/// First existing file for these names: the core's SINGLE lookup (`coquille_foundation::icons::TRAY`).
pub fn find(names: &[String], path_theme: Option<&str>) -> Option<PathBuf> {
    coquille_foundation::icons::find(names, &coquille_foundation::icons::TRAY, path_theme)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn material_glyphs_never_classic_private_area() {
        for g in ALL {
            let c = g.chars().next().unwrap() as u32;
            assert!(!(0xE000..=0xF8FF).contains(&c), "U+{c:X} in the area removed by the writing tool");
            assert!(c >= 0xF0000, "U+{c:X} hors Material Design");
            assert_eq!(g.chars().count(), 1);
        }
    }

    #[test]
    fn network_argb_pixmap_to_rgba_and_size_choice() {
        let small = (1, 1, vec![0xFF, 0x11, 0x22, 0x33]);
        let large = (2, 2, vec![0x80, 1, 2, 3].repeat(4));
        let fake = (4, 4, vec![0; 3]); // inconsistent size: ignored
        let (l, h, o) = choose_pixmap(&[small.clone(), large.clone(), fake.clone()], 2).unwrap();
        assert_eq!((l, h), (2, 2));
        assert_eq!(&o[..4], &[1, 2, 3, 0x80]);
        let (l, _, o) = choose_pixmap(&[small, fake.clone()], 16).unwrap();
        assert_eq!(l, 1, "nothing big enough: the largest");
        assert_eq!(o, vec![0x11, 0x22, 0x33, 0xFF]);
        assert!(choose_pixmap(&[fake], 16).is_none());
    }

    #[test]
    fn names_drawn_from_id() {
        assert_eq!(names_tried("", "Discord"), vec!["discord-tray", "discord_tray_mono", "discord"]);
        assert_eq!(names_tried("steam", "steam"), vec!["steam", "steam-tray", "steam_tray_mono"]);
        assert!(names_tried("", "").is_empty());
    }

    /// PNG written by the core's encoder: proves that resvg, ALREADY in the tree, decodes a
    /// wrapped PNG (otherwise the PNG icons of Electron/Steam would be empty silently).
    #[test]
    fn png_wrapped_decoded_by_resvg() {
        let png = coquille_foundation::png_written::encoder(2, 2, &[0, 255, 0].repeat(4)).unwrap();
        assert_eq!(size_png(&png), Some((2, 2)));
        let svg = svg_of_png(&png).unwrap();
        let img = slint::Image::load_from_svg_data(svg.as_bytes()).expect("svg enveloppe");
        assert_eq!((img.size().width, img.size().height), (2, 2));
        assert!(size_png(b"<svg/>").is_none());
    }
}
