//! WALLPAPER section: choose an image from a folder, apply it (without restarting), remember it.
//!
//! - Folder: the user's Pictures folder (xdg-user-dirs, `crate::xdg`, $HOME failing that) + `trc!("folder",
//!   "Wallpapers")` (`~/Images/fonds` in French), PNG and JPEG, at most `CAP_IMAGES` shown (bounded memory).
//! - Thumbnails: the image is wrapped in an SVG (`data:` in base64) then rendered SMALL by resvg — already in
//!   the tree through Slint's `svg` feature, which decodes PNG and JPEG: NO extra library. Only the
//!   thumbnail (240 × 135 × 4 bytes) is kept; the whole image is released at once. One thumbnail per pass of
//!   the loop (`slint::Timer` at 0): the panel stays alive during decoding.
//! - Apply: `sh ~/.config/hypr/fond.sh <image>` (SINGLE SOURCE, also called by hyprland.lua at start):
//!   still image = swaybg (the new one BEFORE stopping the old ones, by exact name); GIF or WEBP = ANIMATED wallpaper by awww,
//!   daemon started ONLY when an animated wallpaper is chosen (opt-in), stopped on going back to a still image.
//!   Remember: `~/.config/hypr/fond.png` (read by
//!   hyprland.lua at start) becomes a LINK to the chosen image; if it was a real file, it is first
//!   MOVED into the wallpapers folder (`fond-origine.png`), never erased.
//! - VIDEOS (MP4, WEBM, MKV, MOV, M4V, AVI): listed like the images; fond.sh converts them into an animated wallpaper.
//!   Thumbnail = 1st frame drawn by `ffmpegthumbnailer -o -` (PNG on standard output, read without blocking by the
//!   loop): NO file written, and the video is NEVER read whole in the shell (it can weigh GBs).
//! 🛑 The operator generates his wallpapers himself: the shell reads their pixels only for the shown thumbnail.

use coquille_foundation::{tr, trc, trn};
use std::path::{Path, PathBuf};

/// Texts of fond.sh's video notifications in the session's language, ONE per line: application, title,
/// preparation, failure. `coquille textes-fond` prints them; fond.sh reads them by line number (`sed -n Np`).
/// 🛑 NEVER reorder these lines without fond.sh. A text shown by fond.sh MUST come from here (catalogue
/// `translations/<code>.po`), never be written in the shell: a shell literal is never translated.
pub fn texts_video() -> String {
    [
        tr!("Settings"),
        tr!("Video wallpaper"),
        tr!("Preparing the video as an animated wallpaper…"),
        tr!("This video could not be read."),
    ]
    .join("\n")
}

pub const CAP_IMAGES: usize = 24;
pub const THUMBNAIL: (u32, u32) = (240, 135);
pub const BACKGROUND_KEPT: &str = ".config/hypr/fond.png";
/// Still image of the LOCK SCREEN, written by fond.sh at each wallpaper set (link to a PNG, else the first frame)
/// and read by hyprlock.conf: lock screen = desktop wallpaper. 🛑 The three spellings MUST stay equal (test
/// `lock_screen_reads_what_fond_sh_writes`).
pub const LOCK_BACKGROUND: &str = ".config/hypr/fond-verrou.png";
pub const NAME_ORIGIN: &str = "fond-origine.png";
/// The wallpaper a new PC starts with, placed by poser-bureau.sh beside `BACKGROUND_KEPT` (test `the_shipped_one_can_be_chosen_again`).
pub const SHIPPED: &str = ".config/hypr/fond-livre.jpg";
/// Script that SETS the wallpaper (still or animated), copied next to hyprland.lua.
pub const SCRIPT: &str = ".config/hypr/fond.sh";

/// PURE: the wallpapers folder = the user's Pictures folder (`pictures`, xdg-user-dirs) or `home` as the spec says
/// + a sub-folder named in the session's language (`trc!("folder", "Wallpapers")`: « Images/fonds » in French,
/// « Pictures/Wallpapers » in English). 🛑 NEVER a fixed « Images/fonds » again (French on every OS until 07/12/2026).
pub fn folder_in(pictures: Option<PathBuf>, home: &Path, sub: &str) -> PathBuf {
    pictures.unwrap_or_else(|| home.to_path_buf()).join(sub)
}

/// The wallpapers folder of this session (door `crate::xdg`, same fallback as captures: `files::folder`).
pub fn folder(home: &Path) -> PathBuf {
    folder_in(crate::xdg::user_dir(crate::xdg::UserDir::Pictures), home, trc!("folder", "Wallpapers"))
}

/// Every wallpaper the user can pick: his folder, then the one the system came with (never lost once he chose another).
pub fn choices(folder: &Path, home: &Path) -> Vec<PathBuf> {
    list(folder).into_iter().chain(Some(home.join(SHIPPED)).filter(|p| p.is_file())).collect()
}

/// The folder as SHOWN in Settings: under $HOME ⇒ `~/…` (the help text names it), elsewhere the whole path. PURE.
pub fn folder_shown(folder: &Path, home: &Path) -> String {
    match folder.strip_prefix(home) {
        Ok(rest) if !home.as_os_str().is_empty() => format!("~/{}", rest.display()),
        _ => folder.display().to_string(),
    }
}

/// MIME type of a supported image (by the extension), otherwise `None`.
pub fn mime(p: &Path) -> Option<&'static str> {
    match p.extension()?.to_str()?.to_ascii_lowercase().as_str() {
        "png" => Some("image/png"),
        "jpg" | "jpeg" => Some("image/jpeg"),
        // Animated (awww): the thumbnail shows the 1st frame (resvg, already in the tree, reads GIF and WEBP).
        "gif" => Some("image/gif"),
        "webp" => Some("image/webp"),
        _ => None,
    }
}

/// Supported video (by the extension): converted into an animated wallpaper by fond.sh.
pub fn is_video(p: &Path) -> bool {
    p.extension()
        .and_then(|e| e.to_str())
        .is_some_and(|e| matches!(e.to_ascii_lowercase().as_str(), "mp4" | "webm" | "mkv" | "mov" | "m4v" | "avi"))
}

/// Cap of a video's PNG thumbnail read on ffmpegthumbnailer's output (240 px wide: ~100 KiB).
pub const CAP_THUMBNAIL_VIDEO: usize = 2 << 20;

/// Command that writes the 1st frame of a video as PNG on standard output, 240 px wide.
pub fn command_thumbnail_video(path: &str) -> [&str; 9] {
    ["ffmpegthumbnailer", "-i", path, "-o", "-", "-c", "png", "-s", "240"]
}

/// Images of the folder, sorted by name, capped. Folder absent ⇒ empty list (the section says so).
pub fn list(d: &Path) -> Vec<PathBuf> {
    let mut v: Vec<PathBuf> = std::fs::read_dir(d)
        .map(|it| it.filter_map(|e| e.ok().map(|e| e.path())).filter(|p| p.is_file() && (mime(p).is_some() || is_video(p))).collect())
        .unwrap_or_default();
    v.sort();
    v.truncate(CAP_IMAGES);
    v
}

// base64: core (src/encoding.rs), a single copy (guard pieces::une_seule_copie_au_socle).
use coquille_foundation::encoding::base64;

/// SVG that draws the image CROPPING it to fill `l × h` (like `swaybg -m fill`).
pub fn svg_thumbnail(bytes: &[u8], mime: &str, l: u32, h: u32) -> Vec<u8> {
    format!(
        "<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" width=\"{l}\" height=\"{h}\" viewBox=\"0 0 {l} {h}\">\
         <image width=\"{l}\" height=\"{h}\" preserveAspectRatio=\"xMidYMid slice\" xlink:href=\"data:{mime};base64,{}\"/></svg>",
        base64(bytes)
    )
    .into_bytes()
}

/// Thumbnail ready to show (pixels kept: 240 × 135 only). `None` = unreadable image (said on stderr).
pub fn thumbnail(p: &Path) -> Option<slint::Image> {
    let m = mime(p)?;
    let bytes = std::fs::read(p).ok()?;
    thumbnail_bytes(bytes, m, p)
}

/// Thumbnail of an image already in memory (`p` only serves the journal).
pub fn thumbnail_bytes(bytes: Vec<u8>, m: &str, p: &Path) -> Option<slint::Image> {
    let svg = slint::Image::load_from_svg_data(&svg_thumbnail(&bytes, m, THUMBNAIL.0, THUMBNAIL.1)).ok()?;
    drop(bytes);
    // Slint's internal API (version PINNED =1.19.1 in Cargo): rendering of the SVG in pixels, then the SVG is released.
    let internal: &i_slint_core::graphics::ImageInner = (&svg).into();
    let size = i_slint_core::graphics::euclid::size2(THUMBNAIL.0, THUMBNAIL.1);
    let buffer = internal.render_to_buffer(Some(size));
    let image = match buffer? {
        i_slint_core::graphics::SharedImageBuffer::RGB8(b) => slint::Image::from_rgb8(b),
        i_slint_core::graphics::SharedImageBuffer::RGBA8(b) => slint::Image::from_rgba8(b),
        i_slint_core::graphics::SharedImageBuffer::RGBA8Premultiplied(b) => slint::Image::from_rgba8_premultiplied(b),
        // Slint's non-exhaustive enumeration: a future format = thumbnail refused and SAID, never invented.
        _ => {
            eprintln!("coquille: wallpaper in an unknown pixel format: {}", p.display());
            return None;
        }
    };
    if image.size().width == 0 {
        eprintln!("coquille: wallpaper unreadable: {}", p.display());
        return None;
    }
    Some(image)
}

/// Remembers `choix` as start wallpaper: `kept` becomes a link to `choix` (ATOMIC replacement by
/// rename). A real file in place of `kept` is first MOVED to `guard` if it does not exist already.
pub fn keep(choice: &Path, kept: &Path, guard: &Path) -> Result<(), String> {
    let meta = std::fs::symlink_metadata(kept);
    if let Ok(m) = &meta
        && m.file_type().is_file()
    {
        if guard.exists() {
            return Err(format!("{} is a real file and {} already exists: nothing replaced", kept.display(), guard.display()));
        }
        if let Some(d) = guard.parent() {
            std::fs::create_dir_all(d).map_err(|e| format!("{} : {e}", d.display()))?;
        }
        std::fs::rename(kept, guard).map_err(|e| format!("keep {}: {e}", kept.display()))?;
    }
    let temporary = kept.with_extension("png.coquille");
    let _ = std::fs::remove_file(&temporary);
    std::os::unix::fs::symlink(choice, &temporary).map_err(|e| format!("lien {} : {e}", temporary.display()))?;
    std::fs::rename(&temporary, kept).map_err(|e| format!("lien {} : {e}", kept.display()))
}

/// Current target of the remembered wallpaper (to mark the active thumbnail).
pub fn background_current(kept: &Path) -> Option<PathBuf> {
    std::fs::read_link(kept).ok()
}

// ---------------------------------------------------------------------------------------------------------------
// SLIDESHOW (OS gap 11/21, doc coquille-diaporama.md). OFF by default (`Switch::Slideshow`).
// 🛑 Never a sleeping process: the systemd USER timer `coquille-diaporama.timer` (package, never
// enabled by it) starts `coquille diaporama` (SHORT process: next image remembered THEN set by fond.sh, then
// end). The interval lives in ONE drop-in file of the timer (`INTERVAL_CONF`, systemd.unit(5) « drop-in »),
// read by systemd alone: the shell keeps nothing in memory.
// ---------------------------------------------------------------------------------------------------------------

/// User systemd timer of the slideshow (installed by the PKGBUILD).
pub const TIMER: &str = "coquille-diaporama.timer";
/// Drop-in file of the timer, under `$XDG_CONFIG_HOME` (systemd reads it: `~/.config/systemd/user/<unit>.d/`).
pub const INTERVAL_CONF: &str = "systemd/user/coquille-diaporama.timer.d/intervalle.conf";
/// Offered intervals, in minutes (those of Windows 11: 1 min, 10 min, 30 min, 1 h, 6 h, 1 day).
pub const INTERVALS: [u32; 6] = [1, 10, 30, 60, 360, 1440];
/// Interval without a written choice (Windows 11's default, and that of the shipped timer).
pub const INTERVAL_DEFAULT: u32 = 30;

/// An interval, said in the session's language.
pub fn label_interval(min: u32) -> String {
    match min {
        m if m % 1440 == 0 => trn!("{} day", "{} days", m / 1440),
        m if m % 60 == 0 => trn!("{} hour", "{} hours", m / 60),
        m => trn!("{} minute", "{} minutes", m),
    }
}

/// Content of the drop-in file. The EMPTY line resets the list before the value (systemd.timer(5): an
/// empty assignment erases the previous ones, otherwise the shipped timer would ALSO KEEP its original interval).
pub fn text_interval(min: u32) -> String {
    format!("# Wallpaper slideshow: written by Settings > Wallpaper.\n[Timer]\nOnActiveSec=\nOnActiveSec={min}min\nOnUnitActiveSec=\nOnUnitActiveSec={min}min\n")
}

/// Interval read in the drop-in file; absent, unreadable or outside the list ⇒ default.
pub fn read_interval(text: &str) -> u32 {
    text
        .lines()
        .filter_map(|l| l.trim().strip_prefix("OnUnitActiveSec="))
        .filter_map(|v| v.trim().strip_suffix("min")?.parse::<u32>().ok())
        .last()
        .filter(|m| INTERVALS.contains(m))
        .unwrap_or(INTERVAL_DEFAULT)
}

/// Neighbouring interval in the list (arrows of the selector), bounded at the ends.
pub fn neighbor_interval(current: u32, direction: i32) -> u32 {
    let i = INTERVALS.iter().position(|m| *m == current).unwrap_or(2) as i32;
    INTERVALS[(i + direction.signum()).clamp(0, INTERVALS.len() as i32 - 1) as usize]
}

/// Command that applies the choice. On: systemd reads the drop-in file again, then the timer is enabled
/// (survives a reboot) and RESTARTED (new interval counted from now). Off: disabled AND stopped.
/// 🛑 ONE single `sh -c` (FIXED text, no user data): the three stages MUST follow each other, three
/// separate starts could restart the timer before systemd has read the interval again.
pub fn command_timer(active: bool) -> [&'static str; 3] {
    if active {
        ["sh", "-c", "systemctl --user daemon-reload && systemctl --user enable coquille-diaporama.timer && systemctl --user restart coquille-diaporama.timer"]
    } else {
        ["sh", "-c", "systemctl --user disable --now coquille-diaporama.timer"]
    }
}

/// NEXT image of the slideshow: the one after `current` in the sorted list (looped); `current` absent from the list
/// ⇒ the first. Videos LEFT OUT (ffmpeg conversion of several tens of seconds at each pass). Fewer than
/// two images, or only the current one ⇒ `None` (nothing to change). PURE.
pub fn next(list: &[PathBuf], current: Option<&Path>) -> Option<PathBuf> {
    let images: Vec<&PathBuf> = list.iter().filter(|p| mime(p).is_some()).collect();
    let i = current.and_then(|a| images.iter().position(|p| p.as_path() == a));
    let n = match i {
        Some(i) => images.get((i + 1) % images.len())?,
        None => images.first()?,
    };
    (Some(n.as_path()) != current).then(|| (*n).clone())
}

/// `coquille diaporama` (started by the timer alone): switch read again (off ⇒ nothing), next image REMEMBERED
/// (start link, door `retenir`) THEN set by fond.sh (single wallpaper door). fond.sh's code returned.
pub fn main() -> i32 {
    if !coquille_foundation::switches::Switch::Slideshow.active() {
        eprintln!("coquille diaporama: off, nothing changed");
        return 0;
    }
    let Some(h) = std::env::var_os("HOME").map(PathBuf::from) else {
        eprintln!("coquille diaporama: HOME missing");
        return 2;
    };
    let d = folder(&h);
    let kept = h.join(BACKGROUND_KEPT);
    let Some(n) = next(&list(&d), background_current(&kept).as_deref()) else {
        eprintln!("coquille diaporama: fewer than two images in {}, nothing changed", d.display());
        return 0;
    };
    if let Err(e) = keep(&n, &kept, &d.join(NAME_ORIGIN)) {
        eprintln!("coquille diaporama: {e}");
        return 1;
    }
    eprintln!("coquille diaporama: {}", n.display());
    match coquille_foundation::launching::signals_renders(&mut std::process::Command::new("sh")).arg(h.join(SCRIPT)).arg(&n).status() {
        Ok(s) => s.code().unwrap_or(1),
        Err(e) => {
            eprintln!("coquille diaporama: fond.sh: {e}");
            1
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Lock screen = desktop wallpaper: hyprlock.conf reads the file fond.sh writes, and fond.sh writes it in the
    /// still branch (link or frame) AND the animated branch (frame; a video comes back through it as a GIF).
    fn lock_drift(hyprlock: &str, script: &str) -> Vec<String> {
        let mut red = Vec::new();
        if !hyprlock.lines().any(|l| l.trim() == format!("path = ~/{LOCK_BACKGROUND}")) {
            red.push("hyprlock.conf does not read the lock image fond.sh writes".to_string());
        }
        if !script.contains(&format!("verrou=$HOME/{LOCK_BACKGROUND}\n")) {
            red.push("fond.sh does not name the lock image".to_string());
        }
        let writes = script.matches("mv \"$verrou.part\" \"$verrou\"").count() + script.matches("ln -sf \"$cible\" \"$verrou\"").count();
        if writes < 3 {
            red.push(format!("fond.sh writes the lock image {writes} times (still link, still frame, animated frame expected)"));
        }
        red
    }

    #[test]
    fn lock_screen_reads_what_fond_sh_writes() {
        let repo = coquille_foundation::preview_memory::repo();
        let hyprlock = std::fs::read_to_string(repo.join("hyprlock.conf")).unwrap();
        let script = std::fs::read_to_string(repo.join("fond.sh")).unwrap();
        assert_eq!(lock_drift(&hyprlock, &script), Vec::<String>::new());
        // Sabotages: hyprlock back on fond.png (a GIF or video link: black lock screen); the animated branch forgotten.
        let old = hyprlock.replace("fond-verrou.png", "fond.png");
        assert!(!lock_drift(&old, &script).is_empty(), "guard blind to hyprlock reading another file");
        let forgotten = script.replacen("mv \"$verrou.part\" \"$verrou\"", "true", 1);
        assert!(!lock_drift(&hyprlock, &forgotten).is_empty(), "guard blind to a branch that no longer writes it");
    }

    /// Wallpapers = Pictures folder of user-dirs.dirs + translated sub-folder; no Pictures folder ⇒ $HOME (spec).
    #[test]
    fn wallpapers_follow_the_pictures_folder() {
        let h = Path::new("/home/t");
        assert_eq!(folder_in(Some(PathBuf::from("/home/t/Pictures")), h, "Wallpapers"), PathBuf::from("/home/t/Pictures/Wallpapers"));
        assert_eq!(folder_in(Some(PathBuf::from("/data/Images")), h, "fonds"), PathBuf::from("/data/Images/fonds"));
        assert_eq!(folder_in(None, h, "Wallpapers"), PathBuf::from("/home/t/Wallpapers"), "no Pictures folder = $HOME");
        assert_eq!(folder_shown(Path::new("/home/t/Images/fonds"), h), "~/Images/fonds");
        assert_eq!(folder_shown(Path::new("/data/Images/fonds"), h), "/data/Images/fonds", "outside $HOME = whole path");
    }

    /// fond.sh reads `texts_video` by line number: every line it reads exists, every line is read, and the shell
    /// carries no `notify-send` text of its own.
    #[test]
    fn background_sh_reads_every_text_line() {
        let script = std::fs::read_to_string(coquille_foundation::preview_memory::repo().join("fond.sh")).unwrap();
        let mut read: Vec<usize> = script
            .split("sed -n ")
            .skip(1)
            .filter_map(|s| s.split_once('p').and_then(|(n, _)| n.parse().ok()))
            .collect();
        read.sort_unstable();
        read.dedup();
        let n = texts_video().lines().count();
        assert_eq!(read, (1..=n).collect::<Vec<_>>(), "fond.sh lines read vs the {n} texts of texts_video");
        let calls: Vec<&str> = script.lines().filter_map(|l| l.split_once("notify-send ").map(|(_, a)| a)).collect();
        assert_eq!(calls.len(), 2, "preparation and failure notifications");
        for a in calls {
            // A literal = a quote opening on a letter (`"Background`), or an unquoted application name (`-a Réglages`).
            let literal = a.char_indices().any(|(i, c)| c == '"' && a[i + 1..].chars().next().is_some_and(char::is_alphabetic));
            assert!(!literal && a.starts_with("-a \"$"), "literal text in fond.sh: {a}");
        }
    }

    #[test]
    fn svg_cropped_and_mime() {
        let s = String::from_utf8(svg_thumbnail(b"foo", "image/png", 240, 135)).unwrap();
        assert!(s.contains("data:image/png;base64,Zm9v") && s.contains("slice") && s.contains("width=\"240\""));
        assert_eq!(mime(Path::new("a/B.JPG")), Some("image/jpeg"));
        assert_eq!(mime(Path::new("a/b.webp")), Some("image/webp"), "animated wallpaper (awww)");
        assert_eq!(mime(Path::new("a/b.GIF")), Some("image/gif"), "animated wallpaper (awww)");
        assert_eq!(mime(Path::new("a/b.bmp")), None);
        assert!(is_video(Path::new("a/b.MP4")) && is_video(Path::new("a/b.webm")) && !is_video(Path::new("a/b.gif")));
        assert_eq!(command_thumbnail_video("/v.mp4")[3..5], ["-o", "-"], "PNG on standard output, no file");
    }

    fn folder_trial(name: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("coquille-fond-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn the_shipped_one_can_be_chosen_again() {
        let home = folder_trial("shipped");
        let folder = home.join("fonds");
        std::fs::create_dir_all(&folder).unwrap();
        std::fs::write(folder.join("a.png"), b"x").unwrap();
        assert_eq!(choices(&folder, &home), [folder.join("a.png")], "absent: never a dead choice");
        let shipped = home.join(SHIPPED);
        std::fs::create_dir_all(shipped.parent().unwrap()).unwrap();
        std::fs::write(&shipped, b"x").unwrap();
        assert_eq!(choices(&folder, &home), [folder.join("a.png"), shipped.clone()]);
        assert_eq!(shipped.parent(), home.join(BACKGROUND_KEPT).parent());
        let placed = include_str!("../../../poser-bureau.sh");
        assert!(placed.contains(&format!("ln -sfn $H/{} $H/fond.png", SHIPPED.rsplit('/').next().unwrap())));
        std::fs::remove_dir_all(&home).ok();
    }

    #[test]
    fn capped_and_sorted_list() {
        let d = folder_trial("liste");
        for i in 0..30 {
            std::fs::write(d.join(format!("f{i:02}.png")), b"x").unwrap();
        }
        std::fs::write(d.join("note.txt"), b"x").unwrap();
        let l = list(&d);
        assert_eq!(l.len(), CAP_IMAGES);
        assert!(l[0].ends_with("f00.png"));
        assert!(list(&d.join("absent")).is_empty());
        std::fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn keep_moves_the_original_then_links() {
        let d = folder_trial("retenir");
        let kept = d.join("hypr/fond.png");
        std::fs::create_dir_all(kept.parent().unwrap()).unwrap();
        std::fs::write(&kept, b"original").unwrap();
        let choice = d.join("fonds/neige.png");
        std::fs::create_dir_all(choice.parent().unwrap()).unwrap();
        std::fs::write(&choice, b"neige").unwrap();
        let guard = d.join("fonds").join(NAME_ORIGIN);
        keep(&choice, &kept, &guard).unwrap();
        assert_eq!(std::fs::read(&guard).unwrap(), b"original", "the original is kept");
        assert_eq!(background_current(&kept), Some(choice.clone()));
        assert_eq!(std::fs::read(&kept).unwrap(), b"neige");
        // Second choice: the link is replaced, the original stays.
        keep(&guard, &kept, &guard).unwrap();
        assert_eq!(std::fs::read(&kept).unwrap(), b"original");
        // Real file AND kept one already there: named refusal, nothing touched.
        std::fs::remove_file(&kept).unwrap();
        std::fs::write(&kept, b"autre").unwrap();
        assert!(keep(&choice, &kept, &guard).unwrap_err().contains("nothing replaced"));
        assert_eq!(std::fs::read(&kept).unwrap(), b"autre");
        std::fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn slideshow_next_loops_and_skips_videos() {
        let l: Vec<PathBuf> = ["a.png", "b.mp4", "c.jpg", "d.gif"].iter().map(|n| PathBuf::from("/f").join(n)).collect();
        let p = |n: &str| PathBuf::from("/f").join(n);
        assert_eq!(next(&l, Some(&p("a.png"))), Some(p("c.jpg")), "the video is skipped");
        assert_eq!(next(&l, Some(&p("d.gif"))), Some(p("a.png")), "looped");
        assert_eq!(next(&l, None), Some(p("a.png")));
        assert_eq!(next(&l, Some(Path::new("/elsewhere/x.png"))), Some(p("a.png")), "outside the folder ⇒ the first");
        assert_eq!(next(&l[..1], Some(&p("a.png"))), None, "only the current one ⇒ nothing");
        assert_eq!(next(&l[1..2], None), None, "video alone ⇒ nothing");
    }

    #[test]
    fn slideshow_interval_written_reread_and_bounded() {
        for m in INTERVALS {
            assert_eq!(read_interval(&text_interval(m)), m);
        }
        assert!(text_interval(10).contains("\nOnUnitActiveSec=\nOnUnitActiveSec=10min\n"), "reset before the value");
        assert_eq!(read_interval(""), INTERVAL_DEFAULT);
        assert_eq!(read_interval("OnUnitActiveSec=7min"), INTERVAL_DEFAULT, "outside the list ⇒ default");
        assert_eq!(neighbor_interval(1, -1), 1);
        assert_eq!(neighbor_interval(1440, 1), 1440);
        assert_eq!(neighbor_interval(30, 1), 60);
        assert_eq!(neighbor_interval(7, 1), 60, "unknown ⇒ from the default");
        assert_eq!(label_interval(1), "1 minute");
        assert_eq!(label_interval(360), "6 hours");
        assert_eq!(label_interval(1440), "1 day");
        assert_eq!(command_timer(false)[2], "systemctl --user disable --now coquille-diaporama.timer");
        assert!(command_timer(true)[2].starts_with("systemctl --user daemon-reload && "));
        assert!(command_timer(true)[2].contains(TIMER));
    }
}
