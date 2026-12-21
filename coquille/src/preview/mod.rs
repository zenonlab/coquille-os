//! PIECE « apercu »: QUICK PREVIEW (macOS Quick Look, PowerToys Peek under Windows). 29/11/2026.
//!
//! CONTRAT :
//! - `Ouvrir apercu <absolute path>`: NORMAL window `coquille-apercu` (floating centred rule of hyprland.lua) with the
//!   file's name, type, size and date, then its CONTENT: the text (text file, 64 KiB read at most),
//!   otherwise tumbler's xx-large THUMBNAIL (1024 px), otherwise a large icon. Same path asked again = close (Quick
//!   Look's space bar). Space or Esc = close, Enter = open in the default application (`gio open`).
//! - Doors: Ctrl+Space in Thunar (custom action `thunar-preview.xml`, like Peek) and Tab on a recent file
//!   of the launcher.
//! - Thumbnail = D-Bus service `org.freedesktop.thumbnails.Thumbnailer1` (tumbler, already there for Thunar: images, PDF,
//!   videos, documents), interface read by introspection on 29/11 (`Queue(as uris, as types, s size, s scheduler,
//!   u)`, signals `Ready(u, as uris)` and `Error(u, as uris, i, s)`). The produced file follows the freedesktop
//!   thumbnail specification: `<cache>/thumbnails/xx-large/<md5 of the URI>.png`, read by `png_read` (core). A
//!   thumbnail already there and newer than the file is shown without asking anything.
//! - Type of the file (required by tumbler) = `gio info` (already declared for the launcher), read by the loop.
//! - 🛑 NOTHING AT REST: window created at the 1st opening; image and text DROPPED on closing; tumblerd stopped on
//!   closing if no Thunar window uses it (31 MB, it would stay 5 min otherwise).
//! - 🛑 No delay, no polling: everything arrives through the loop (`gio`'s descriptor, D-Bus signals).

use coquille_foundation::{tr, trf, trn};
use coquille_foundation::*;

pub use coquille_preview_ui::{Preview, PreviewKey};
#[allow(unused_imports)]
use slint::{ComponentHandle as _, Global as _, ModelExt as _};

use std::io::Read as _;
use std::path::{Path, PathBuf};
use std::rc::Rc;

use crate::bus::dbus::{Genre, Message as MessageDBus, Value};
use crate::bus::{Event, WhichBus};
use crate::piece::prelude::*;
use crate::bridge::spec::SpecWindow;

/// Geometry: MUST follow ui.slint.
pub const WIDTH: u32 = 880;
pub const HEIGHT: u32 = 620;
/// Text shown at most (a 2 GB journal opens as fast as a note).
pub const CAP_TEXT: usize = 64 * 1024;
/// Thumbnail read at most (the spec bounds it to 1024 px: a few MiB).
const CAP_THUMBNAIL: u64 = 32 * 1024 * 1024;
/// Output of `gio info` read at most.
const CAP_TYPE: usize = 16 * 1024;
const SIZE_THUMBNAIL: &str = "xx-large";

const TUMBLER: &str = "org.freedesktop.thumbnails.Thumbnailer1";
const TUMBLER_PATH: &str = "/org/freedesktop/thumbnails/Thumbnailer1";
const RULE_TUMBLER: &str = "type='signal',interface='org.freedesktop.thumbnails.Thumbnailer1'";

/// 🛑 The class `coquille-apercu` is ALSO written in hyprland.lua (floating centred rule) and tests/vm: changing it =
/// changing the three.
pub fn spec() -> SpecWindow {
    SpecWindow::fixed("coquille-apercu", tr!("Preview"), WIDTH, HEIGHT)
}

// ---------- PURE functions (tested) ----------

/// MD5 (RFC 1321): name of the freedesktop thumbnails, NEVER a security use. Written here (no extra library),
/// proven by the 7 official vectors of the RFC (test `md5_rfc_1321_vectors`).
pub fn md5(data: &[u8]) -> [u8; 16] {
    const S: [u32; 64] = [
        7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10,
        15, 21, 6, 10, 15, 21,
    ];
    let k: Vec<u32> = (0..64).map(|i: u32| ((i as f64 + 1.0).sin().abs() * 4_294_967_296.0) as u32).collect();
    let mut m = data.to_vec();
    let bits = (data.len() as u64).wrapping_mul(8);
    m.push(0x80);
    while m.len() % 64 != 56 {
        m.push(0);
    }
    m.extend_from_slice(&bits.to_le_bytes());
    let (mut a0, mut b0, mut c0, mut d0) = (0x6745_2301u32, 0xefcd_ab89u32, 0x98ba_dcfeu32, 0x1032_5476u32);
    for bloc in m.chunks(64) {
        let w: Vec<u32> = bloc.chunks(4).map(|o| u32::from_le_bytes([o[0], o[1], o[2], o[3]])).collect();
        let (mut a, mut b, mut c, mut d) = (a0, b0, c0, d0);
        for i in 0..64 {
            let (f, g) = match i / 16 {
                0 => ((b & c) | (!b & d), i),
                1 => ((d & b) | (!d & c), (5 * i + 1) % 16),
                2 => (b ^ c ^ d, (3 * i + 5) % 16),
                _ => (c ^ (b | !d), (7 * i) % 16),
            };
            let f = f.wrapping_add(a).wrapping_add(k[i]).wrapping_add(w[g]);
            a = d;
            d = c;
            c = b;
            b = b.wrapping_add(f.rotate_left(S[i]));
        }
        a0 = a0.wrapping_add(a);
        b0 = b0.wrapping_add(b);
        c0 = c0.wrapping_add(c);
        d0 = d0.wrapping_add(d);
    }
    let mut r = [0u8; 16];
    for (i, v) in [a0, b0, c0, d0].into_iter().enumerate() {
        r[i * 4..i * 4 + 4].copy_from_slice(&v.to_le_bytes());
    }
    r
}

pub fn hex(o: &[u8]) -> String {
    o.iter().map(|b| format!("{b:02x}")).collect()
}

/// `file://` URI of an absolute path: bytes outside `A-Za-z0-9 -._~ / !$&'()*+,;=:@` encoded `%XX` (set of
/// `g_filename_to_uri`, Thunar's). It is THIS string that is given to tumbler AND hashed: the two follow.
pub fn uri_file(path: &Path) -> String {
    use std::os::unix::ffi::OsStrExt as _;
    let mut u = String::from("file://");
    for &o in path.as_os_str().as_bytes() {
        if o.is_ascii_alphanumeric() || b"-._~/!$&'()*+,;=:@".contains(&o) {
            u.push(o as char);
        } else {
            u.push_str(&format!("%{o:02X}"));
        }
    }
    u
}


/// File of the thumbnail of a URI, given size (`normal`, `large`, `x-large`, `xx-large`).
pub fn path_thumbnail(folder: &Path, uri: &str, size: &str) -> PathBuf {
    folder.join(size).join(format!("{}.png", hex(&md5(uri.as_bytes()))))
}

/// Start of a file ⇒ its text if it is one: no null byte, valid UTF-8 (a character cut by the read limit
/// is removed). `complet` = the whole file was read.
pub fn text(start: &[u8], full: bool) -> Option<String> {
    if start.contains(&0) {
        return None;
    }
    match std::str::from_utf8(start) {
        Ok(t) => Some(if full { t.to_string() } else { format!("{t}\n…") }),
        Err(e) if !full && e.error_len().is_none() => Some(format!("{}\n…", std::str::from_utf8(&start[..e.valid_up_to()]).ok()?)),
        Err(_) => None,
    }
}

/// `gio info -a standard::content-type` ⇒ the type (`image/png`).
pub fn type_from_gio(output: &str) -> Option<String> {
    output.lines().find_map(|l| l.trim().strip_prefix("standard::content-type:")).map(|t| t.trim().to_string()).filter(|t| !t.is_empty())
}

/// Name of the type shown to the user.
pub fn name_type(mime: &str) -> String {
    let (family, precise) = mime.split_once('/').unwrap_or((mime, ""));
    match (family, precise) {
        ("inode", "directory") => tr!("Folder").into(),
        ("image", p) => format!("Image {}", p.trim_start_matches("x-").to_uppercase()),
        ("video", _) => tr!("Video").into(),
        ("audio", _) => tr!("Sound").into(),
        ("text", _) => tr!("Text").into(),
        ("application", "pdf") => "Document PDF".into(),
        _ => tr!("File").into(),
    }
}

// ---------- Piece ----------

enum Message {
    Key(PreviewKey),
}


#[derive(Default)]
pub struct PiecePreview {
    ui: Option<(IdSurface, Win<Preview>)>,
    path: Option<PathBuf>,
    uri: String,
    infos: String,
    /// Reading of `gio info` in progress (door `output.rs` of the core).
    reading: Option<crate::output::Output>,
    token: u64,
    rule: bool,
    /// tumbler was asked during this preview (to stop on closing if Thunar does not use it).
    tumbler: bool,
}

impl PiecePreview {
    fn create(&mut self, ctx: &mut Context) -> Result<(), String> {
        if self.ui.is_some() {
            return Ok(());
        }
        let ui = ctx.create_window(spec(), Preview::new)?;
        let id = ui.id();
        let e = Rc::new(ctx.sender());
        ui.on_key(move |t| e.send(Message::Key(t)));
        self.ui = Some((id, ui));
        Ok(())
    }

    fn visible(&self, ctx: &Context) -> bool {
        self.ui.as_ref().is_some_and(|(id, _)| ctx.visible(*id))
    }

    fn open(&mut self, argument: &str, ctx: &mut Context) {
        let path = PathBuf::from(argument);
        if !path.is_absolute() {
            eprintln!("coquille: preview: absolute path expected, got « {argument} »");
            return;
        }
        if self.visible(ctx) && self.path.as_deref() == Some(path.as_path()) {
            return self.close(ctx);
        }
        self.stop_reading(ctx);
        if let Err(e) = self.create(ctx) {
            eprintln!("coquille: preview: {e}");
            return;
        }
        let Some((id, ui)) = &self.ui else { return };
        let name = path.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_else(|| path.display().to_string());
        ui.set_heading(name.into());
        ui.set_image(Default::default());
        ui.set_text("".into());
        let meta = std::fs::metadata(&path);
        let date = meta.as_ref().ok().and_then(|m| m.modified().ok()).map(|t| chrono::DateTime::<chrono::Local>::from(t).format(tr!("modified %Y-%m-%d at %H:%M")).to_string()).unwrap_or_default();
        let (genre, glyph, wait, infos) = match &meta {
            Err(e) => (0, "\u{F0026}", tr!("File not found").to_string(), e.to_string()),
            Ok(m) if m.is_dir() => {
                let n = std::fs::read_dir(&path).map(|d| d.count()).unwrap_or(0);
                (0, "\u{F024B}", trn!("{} item", "{} items", n), trf!("Folder  ·  {}", date))
            }
            Ok(m) => {
                let mut start = Vec::new();
                let read = std::fs::File::open(&path).and_then(|f| f.take(CAP_TEXT as u64).read_to_end(&mut start));
                let infos = format!("{}  ·  {date}", crate::sizes::readable(m.len()));
                match read.ok().and_then(|_| text(&start, m.len() as usize <= CAP_TEXT)) {
                    Some(t) if m.len() > 0 => {
                        ui.set_text(t.into());
                        (2, "", String::new(), trf!("Text  ·  {}", infos))
                    }
                    _ => (0, "\u{F0214}", tr!("Preparing preview…").to_string(), infos),
                }
            }
        };
        ui.set_genre(genre);
        ui.set_glyph(glyph.into());
        ui.set_wait(wait.into());
        ui.set_infos(infos.clone().into());
        if let Err(e) = ctx.show(*id) {
            eprintln!("coquille: preview: {e}");
        }
        ui.invoke_take_focus();
        self.uri = uri_file(&path);
        self.infos = infos;
        self.path = Some(path.clone());
        eprintln!("coquille: preview: {} ({})", path.display(), ["icon", "image", "text"][genre as usize]);
        if genre == 0 && meta.as_ref().is_ok_and(|m| m.is_file()) && !self.thumbnail_ready(meta.as_ref().ok().and_then(|m| m.modified().ok())) {
            self.ask_type(&path, ctx);
        }
    }

    fn folder_thumbnails() -> Option<PathBuf> {
        // `$XDG_CACHE_HOME/thumbnails` (thumbnail spec), rules of the variable: door `xdg.rs` of the core.
        crate::xdg::cache().map(|c| c.join("thumbnails"))
    }

    /// Thumbnail already made and newer than the file ⇒ shown at once (nothing asked of tumbler).
    fn thumbnail_ready(&mut self, modified: Option<std::time::SystemTime>) -> bool {
        let Some(p) = Self::folder_thumbnails().map(|d| path_thumbnail(&d, &self.uri, SIZE_THUMBNAIL)) else { return false };
        let fresh = std::fs::metadata(&p).and_then(|m| m.modified()).is_ok_and(|t| modified.is_none_or(|f| t >= f));
        fresh && self.show_thumbnail(&p)
    }

    fn show_thumbnail(&mut self, p: &Path) -> bool {
        let read = std::fs::metadata(p).map_err(|e| e.to_string()).and_then(|m| if m.len() > CAP_THUMBNAIL { Err("too large".into()) } else { std::fs::read(p).map_err(|e| e.to_string()) });
        match read.and_then(|o| png_read::read(&o)) {
            Ok(i) => {
                if let Some((_, ui)) = &self.ui {
                    ui.set_image(crate::image_rgba(&i));
                    ui.set_genre(1);
                }
                eprintln!("coquille: preview: thumbnail {}×{} shown", i.width, i.height);
                true
            }
            Err(e) => {
                eprintln!("coquille: preview: thumbnail {}: {e}", p.display());
                false
            }
        }
    }

    fn ask_type(&mut self, path: &Path, ctx: &mut Context) {
        let p = path.display().to_string();
        self.token += 1;
        match crate::output::Output::launch(ctx, &["gio", "info", "-a", "standard::content-type", "--", &p], self.token, CAP_TYPE) {
            Ok(s) => self.reading = Some(s),
            Err(e) => self.without_preview(&format!("gio: {e}")),
        }
    }

    fn stop_reading(&mut self, ctx: &mut Context) {
        if let Some(s) = self.reading.take() {
            s.close(ctx);
        }
    }

    fn type_readable(&mut self, ctx: &mut Context) {
        // Cap: the END is kept (`keep_end`), where gio writes the asked attribute.
        if !self.reading.as_mut().is_some_and(|s| s.read()) {
            return;
        }
        let Some(s) = self.reading.take() else { return };
        match type_from_gio(&s.close(ctx)) {
            Some(mime) => {
                if let Some((_, ui)) = &self.ui {
                    ui.set_infos(format!("{}  ·  {}", name_type(&mime), self.infos).into());
                }
                self.ask_thumbnail(&mime, ctx);
            }
            None => self.without_preview("unknown type (gio info)"),
        }
    }

    fn ask_thumbnail(&mut self, mime: &str, ctx: &mut Context) {
        let c = match ctx.dbus(WhichBus::Session) {
            Ok(c) => c,
            Err(e) => return self.without_preview(&e),
        };
        if !self.rule {
            self.rule = c.add_rule(RULE_TUMBLER).is_ok();
        }
        let send = MessageDBus::call(TUMBLER, TUMBLER_PATH, TUMBLER, "Queue").and_then(|mut m| {
            m.add(&[
                Value::Array("s".into(), vec![Value::Str(self.uri.clone())]),
                Value::Array("s".into(), vec![Value::Str(mime.to_string())]),
                Value::Str(SIZE_THUMBNAIL.into()),
                Value::Str("foreground".into()),
                Value::U32(0),
            ])?;
            c.send(&m)
        });
        match send {
            Ok(_) => self.tumbler = true,
            Err(e) => self.without_preview(&format!("tumbler: {e}")),
        }
    }

    fn without_preview(&mut self, reason: &str) {
        eprintln!("coquille: preview: no thumbnail: {reason}");
        if let Some((_, ui)) = &self.ui {
            ui.set_wait(tr!("No preview for this type of file").into());
        }
    }

    /// tumbler's signals: only OUR URI counts (the answer may come before or after the handle, the URI decides).
    fn signal(&mut self, m: &MessageDBus) {
        if m.interface().as_deref() != Some(TUMBLER) || self.path.is_none() {
            return;
        }
        let a = m.arguments();
        let we = |v: Option<&Value>| matches!(v, Some(Value::Array(_, l)) if l.iter().any(|x| x.string() == Some(self.uri.as_str())));
        match m.member().as_deref() {
            Some("Ready") if we(a.get(1)) => {
                let p = Self::folder_thumbnails().map(|d| path_thumbnail(&d, &self.uri, SIZE_THUMBNAIL));
                if !p.is_some_and(|p| self.show_thumbnail(&p)) {
                    self.without_preview("thumbnail ready but unreadable");
                }
            }
            Some("Error") if we(a.get(1)) => {
                let text = a.get(3).and_then(Value::string).unwrap_or("").to_string();
                self.without_preview(&format!("tumbler: {text}"));
            }
            _ => {}
        }
    }

    fn close(&mut self, ctx: &mut Context) {
        self.stop_reading(ctx);
        if let Some((id, ui)) = &self.ui {
            // 🛑 Images and text DROPPED before `hide` (the bridge returns the buffer): nothing at rest.
            ui.set_image(Default::default());
            ui.set_text("".into());
            ctx.hide(*id);
        }
        self.path = None;
        if std::mem::take(&mut self.tumbler) && !thunar_open(ctx) {
            if let Err(e) = ctx.launch(&["systemctl", "--user", "stop", "tumblerd.service"]) {
                eprintln!("coquille: preview: {e}");
            }
        }
    }
}

/// Does a Thunar window still use tumbler?
fn thunar_open(ctx: &Context) -> bool {
    ctx.windows_hypr().is_some_and(|c| c.iter().any(|x| x.class.eq_ignore_ascii_case("thunar")))
}

impl Piece for PiecePreview {
    fn name(&self) -> NamePiece {
        NamePiece::Preview
    }

    fn subscriptions(&self) -> Subscriptions {
        Subscriptions::default()
    }

    // `start` = the contract's default: NOTHING at start: the window is born at the first preview.

    fn event(&mut self, ev: &Event, ctx: &mut Context) {
        match ev {
            Event::Open { argument } => self.open(argument, ctx),
            Event::Fd { token } if self.reading.as_ref().is_some_and(|l| l.token == *token) => self.type_readable(ctx),
            Event::MessageDBus { bus: WhichBus::Session, message } if message.genre() == Genre::Signal => self.signal(message),
            Event::WindowClosed(id) | Event::WindowLeft(id) if self.ui.as_ref().is_some_and(|(i, _)| i == id) => self.close(ctx),
            Event::Internal(b) => {
                let Some(Message::Key(t)) = b.downcast_ref::<Message>() else { return };
                match t {
                    PreviewKey::Enter => {
                        if let Some(p) = self.path.clone() {
                            self.close(ctx);
                            if let Err(e) = ctx.launch_app(&["gio", "open", &p.display().to_string()], "gio-open") {
                                eprintln!("coquille: preview: {e}");
                            }
                        }
                    }
                    _ => self.close(ctx),
                }
            }
            _ => {}
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn md5_rfc_1321_vectors() {
        let v = [
            ("", "d41d8cd98f00b204e9800998ecf8427e"),
            ("a", "0cc175b9c0f1b6a831c399e269772661"),
            ("abc", "900150983cd24fb0d6963f7d28e17f72"),
            ("message digest", "f96b697d7cb7938d525a2f31aaf161d0"),
            ("abcdefghijklmnopqrstuvwxyz", "c3fcd3d76192e4007dfb496cca67e13b"),
            ("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789", "d174ab98d277d9f5a5611c2c9f419d9f"),
            ("12345678901234567890123456789012345678901234567890123456789012345678901234567890", "57edf4a22be3c955ac49da2e2107b67a"),
        ];
        for (input, expected) in v {
            assert_eq!(hex(&md5(input.as_bytes())), expected, "MD5(« {input} »)");
        }
    }

    #[test]
    fn thumbnail_per_freedesktop_spec() {
        // Example of the specification: file:///home/jens/photos/me.png ⇒ c6ee772d9e49320e97ec29a7eb5b1697.png
        let p = path_thumbnail(Path::new("/c/thumbnails"), &uri_file(Path::new("/home/jens/photos/me.png")), "normal");
        assert_eq!(p, PathBuf::from("/c/thumbnails/normal/c6ee772d9e49320e97ec29a7eb5b1697.png"));
        assert_eq!(uri_file(Path::new("/home/a/devis été (1).pdf")), "file:///home/a/devis%20%C3%A9t%C3%A9%20(1).pdf");
    }

    #[test]
    fn text_type_and_size() {
        assert_eq!(text(b"Bonjour\n", true).as_deref(), Some("Bonjour\n"));
        assert_eq!(text(b"PNG\x00\x01", true), None, "binaire");
        assert_eq!(text(&[0xff, 0xfe, 0x41], true), None, "not UTF-8");
        let off = "été".as_bytes();
        assert_eq!(text(&off[..4], false).as_deref(), Some("ét\n…"), "character cut by the limit: removed");
        assert_eq!(type_from_gio("attributes:\n  standard::content-type: image/png\n").as_deref(), Some("image/png"));
        assert_eq!(name_type("image/png"), "Image PNG");
        assert_eq!(name_type("application/pdf"), "Document PDF");
    }

    #[test]
    fn window_normal_fixed() {
        let s = spec();
        assert_eq!((s.app_id, s.width, s.height), ("coquille-apercu", WIDTH, HEIGHT));
        let lua = std::fs::read_to_string(preview_memory::repo().join("hyprland.lua")).expect("hyprland.lua");
        assert!(lua.contains("class = \"^coquille-apercu$\" }, float = true, center = true"), "floating centred rule absent from hyprland.lua");
    }

    /// EXACT leak judge of every window this piece creates (16/12/2026, src/preview_memory.rs): opened and closed
    /// again and again, each one gives back every block, to the block. Guard `every_window_judged_without_leak`.
    #[test]
    fn every_window_of_the_piece_leaks_nothing() {
        crate::preview_memory::window_without_leak("Preview", crate::Preview::new, |_| ());
    }

    /// 🛑 Every window of the piece rendered SQUARE (18/12/2026, operator: « every screen square, nothing cut »): real
    /// and pseudo-language texts (+40 %), 1x and 2x, judged by the ONE layout judge. Guard `every_window_judged_square`.
    #[test]
    fn every_window_of_the_piece_is_square() {
        let fill = |p: &crate::Preview, genre: i32| {
            p.set_heading("annual-report-2026-final-version-reviewed-by-legal.pdf".into());
            p.set_infos("PDF document · 2.4 MB · modified today at 14:32".into());
            p.set_genre(genre);
            p.set_image(slint::Image::from_rgb8(slint::SharedPixelBuffer::<slint::Rgb8Pixel>::new(800, 600)));
            p.set_text("First line of the file.\nA second, much longer line that goes on and on to see how the preview treats a sentence wider than its window.\n\nLast line.".into());
            p.set_glyph("\u{F0219}".into());
        };
        for genre in 0..3 {
            crate::preview_memory::window_judged_square("Preview", crate::Preview::new, |p| fill(p, genre), [0, 0]);
        }
    }
}
