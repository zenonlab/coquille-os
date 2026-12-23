//! Images of the notifications: pixels sent, files, theme icons (all capped).
use super::*;

/// Pixels of `image-data` (RGB or RGBA non-premultiplied, with a row stride) ⇒ Slint image.
/// Nested loop O(width × height) = a pixel copy, bounded by `request::MAX_BYTES_IMAGE`.
pub fn image_pixels(p: &Pixels) -> Image {
    let (l, h, step) = (p.width as usize, p.height as usize, p.step as usize);
    let channels = if p.alpha { 4 } else { 3 };
    let mut buffer = SharedPixelBuffer::<Rgba8Pixel>::new(p.width, p.height);
    let dst = buffer.make_mut_slice();
    for y in 0..h {
        let line = &p.bytes[y * step..y * step + l * channels];
        for x in 0..l {
            let s = &line[x * channels..x * channels + channels];
            dst[y * l + x] = Rgba8Pixel { r: s[0], g: s[1], b: s[2], a: if p.alpha { s[3] } else { 255 } };
        }
    }
    Image::from_rgba8(buffer)
}

pub(super) fn image_svg(p: &std::path::Path) -> Option<Image> {
    if p.extension().and_then(|e| e.to_str()) != Some("svg") {
        return None;
    }
    std::fs::read(p).ok().and_then(|o| Image::load_from_svg_data(&o).ok())
}

/// Longest side of an `image-path` PNG thumbnail (2 × the 40 px vignette: sharp after reduction).
pub const SIDE_THUMBNAIL: u32 = 80;
/// Maximum size of a PNG file read for a thumbnail (beyond: the application's icon, never 100 MB in memory).
pub const MAX_FILE_PNG: u64 = 32 << 20;

/// Thumbnail of an image file (`image-path`): SVG as is, PNG decoded by the core (`png_read`) then REDUCED
/// (source pixels released at once). Other format, file too big or unreadable: `None` (the application's icon),
/// said in the journal.
pub fn image_file(p: &std::path::Path) -> Option<Image> {
    if p.extension().and_then(|e| e.to_str()).is_some_and(|e| e.eq_ignore_ascii_case("png")) {
        if std::fs::metadata(p).ok()?.len() > MAX_FILE_PNG {
            eprintln!("coquille: notifications: {}: too big for a thumbnail", p.display());
            return None;
        }
        let o = std::fs::read(p).ok()?;
        return match crate::png_read::read(&o) {
            Ok(i) => {
                let m = crate::png_read::thumbnail(&i, SIDE_THUMBNAIL);
                drop(i);
                Some(coquille_foundation::image_rgba(&m))
            }
            Err(e) => {
                eprintln!("coquille: notifications: {}: {e}", p.display());
                None
            }
        };
    }
    image_svg(p)
}

/// Icon name of an application known only by its shown name (freedesktop icon names: lower case, no space). Anything
/// that could leave the icon folders is no name.
fn icon_of(app: &str) -> String {
    let name = app.trim().to_lowercase().replace(' ', "-");
    if name.contains('/') || name.starts_with('.') { String::new() } else { name }
}

/// Resolved icons: theme (bounded cache) and notification images (by id, removed on closing).
#[derive(Default)]
pub struct Icons {
    theme: HashMap<String, Option<Image>>,
    pixels: HashMap<u32, Image>,
}

impl Icons {
    pub(super) fn named(&mut self, name: &str) -> Option<Image> {
        if let Some(i) = self.theme.get(name) {
            return i.clone();
        }
        if self.theme.len() >= MAX_CACHE_ICONS {
            self.theme.clear();
        }
        let i = crate::icons::find(&[name], &crate::icons::NOTIFICATIONS, None).and_then(|p| image_svg(&p));
        self.theme.insert(name.to_string(), i.clone());
        i
    }

    /// Image of a live notification (`id` Some) or of a history entry (`id` None: no cache). A sender that gives no
    /// icon still gets its application's, by its desktop entry then by its name: never a bare letter for a known one.
    pub fn image(&mut self, id: Option<u32>, icon: &Icon, input_desktop: Option<&str>, app: &str) -> Option<Image> {
        let found = match icon {
            Icon::Pixels(p) => match id {
                Some(id) => Some(self.pixels.entry(id).or_insert_with(|| image_pixels(p)).clone()),
                None => Some(image_pixels(p)),
            },
            // File: read ONCE per live notification (cache by id, like the pixels), never at each
            // repaint; the history (id None) reads the file again.
            Icon::Path(c) => match id {
                Some(id) => match self.pixels.get(&id) {
                    Some(i) => Some(i.clone()),
                    None => {
                        let i = image_file(std::path::Path::new(c));
                        if let Some(i) = &i {
                            self.pixels.insert(id, i.clone());
                        }
                        i
                    }
                },
                None => image_file(std::path::Path::new(c)),
            },
            Icon::Name(n) => self.named(n),
            Icon::None => None,
        };
        found.or_else(|| input_desktop.and_then(|e| self.named(e))).or_else(|| {
            let name = icon_of(app);
            if name.is_empty() { None } else { self.named(&name) }
        })
    }

    pub(super) fn forget(&mut self, id: u32) {
        self.pixels.remove(&id);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_application_without_icon_is_found_by_its_name() {
        assert_eq!(icon_of(" Thunar "), "thunar");
        assert_eq!(icon_of("Visual Studio Code"), "visual-studio-code");
        assert_eq!(icon_of("../../etc/x"), "", "never a path");
        let mut icons = Icons::default();
        let known = Image::from_rgba8(SharedPixelBuffer::<Rgba8Pixel>::new(3, 3));
        icons.theme.insert("thunar".into(), Some(known));
        icons.theme.insert("nobody".into(), None);
        assert!(icons.image(None, &Icon::None, None, "Thunar").is_some(), "found by its name");
        assert!(icons.image(None, &Icon::None, Some("nobody"), "Thunar").is_some(), "unknown desktop entry, then the name");
        assert!(icons.image(None, &Icon::None, None, "Nobody").is_none(), "unknown: the letter stays");
        assert!(icons.image(None, &Icon::None, None, "").is_none());
    }
}
