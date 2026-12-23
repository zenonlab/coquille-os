//! CORE — an image FILE of the system (application icon, notification thumbnail) ⇒ Slint image: SINGLE door.
//! 🛑 A piece never decodes an icon itself: until 23/12 the dock and the launcher read SVG only, so an application whose
//! package ships only PNG icons showed none.
use crate::{icons, png_read};
use slint::Image;
use std::path::Path;

/// Longest side kept of a PNG (twice the 40 px vignette or dock icon: sharp after reduction).
pub const SIDE_THUMBNAIL: u32 = 80;
/// Maximum size of a PNG file read (beyond: refused, never 100 MB in memory).
pub const MAX_FILE_PNG: u64 = 32 << 20;

pub fn image_svg(p: &Path) -> Option<Image> {
    if p.extension().and_then(|e| e.to_str()) != Some("svg") {
        return None;
    }
    std::fs::read(p).ok().and_then(|o| Image::load_from_svg_data(&o).ok())
}

/// SVG as is, PNG decoded by the core (`png_read`) then REDUCED (source pixels released at once). Other format, file
/// too big or unreadable: `None`, said in the journal under the name of the piece.
pub fn load(piece: &str, p: &Path) -> Option<Image> {
    if !p.extension().and_then(|e| e.to_str()).is_some_and(|e| e.eq_ignore_ascii_case("png")) {
        return image_svg(p);
    }
    if std::fs::metadata(p).ok()?.len() > MAX_FILE_PNG {
        eprintln!("coquille: {piece}: {}: too big for an icon", p.display());
        return None;
    }
    let o = std::fs::read(p).ok()?;
    match png_read::read(&o) {
        Ok(i) => Some(crate::image_rgba(&png_read::thumbnail(&i, SIDE_THUMBNAIL))),
        Err(e) => {
            eprintln!("coquille: {piece}: {}: {e}", p.display());
            None
        }
    }
}

/// Icon of an application (dock, launcher): the first of these names that has a file.
pub fn application(piece: &str, names: &[&str]) -> Option<Image> {
    icons::find(names, &icons::APPS, None).and_then(|p| load(piece, &p))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_application_that_ships_only_a_png_has_its_icon() {
        let d = std::env::temp_dir().join(format!("coquille-icon-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        let p = d.join("app.png");
        let pixels = [10u8, 20, 30].repeat(200 * 100);
        std::fs::write(&p, crate::png_written::encoder(200, 100, &pixels).unwrap()).unwrap();
        let i = application("test", &["", p.to_str().unwrap()]).expect("a PNG icon is shown");
        assert_eq!((i.size().width, i.size().height), (80, 40), "reduced, proportions kept");
        std::fs::write(&p, b"not a png").unwrap();
        assert!(load("test", &p).is_none(), "an unreadable file is no icon");
        let _ = std::fs::remove_dir_all(&d);
    }
}
