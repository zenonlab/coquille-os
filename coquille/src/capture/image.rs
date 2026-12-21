//! Capture: PURE part (tested without a compositor) — grim's frozen PPM image, drawn rectangle, Hyprland's windows,
//! cropping, COMPUTED darkening, PNG encoding.
//!
//! 🛑 The outside of the area is darkened by COMPUTING opaque pixels (`dim`), never by a surface
//! transparente (loi de Pareto : surfaces opaques, XRGB8888).
//! 🛑 PNG encoding = `png.rs` (written here, no extra library, external zlib judge).

use crate::bus::monitors::Monitor;
use crate::bus::hypr::Client;

/// 8-bit RGB image (3 bytes per pixel, contiguous lines).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Rgb {
    pub width: u32,
    pub height: u32,
    pub bytes: Vec<u8>,
}

/// Maximum size of a PPM expected for a screen (header included): beyond, grim lied or the screen changed, and the
/// piece GIVES UP instead of endlessly keeping what a program writes.
pub fn cap_ppm(width: u32, height: u32) -> usize {
    width as usize * height as usize * 3 + 64
}

/// Binary PPM (`P6`, max value 255, `#` comments allowed) ⇒ image. Named refusal otherwise.
pub fn read_ppm(o: &[u8]) -> Result<Rgb, String> {
    let mut i = 0;
    let mut fields = Vec::with_capacity(4);
    while fields.len() < 4 {
        while i < o.len() && (o[i].is_ascii_whitespace() || o[i] == b'#') {
            if o[i] == b'#' {
                while i < o.len() && o[i] != b'\n' {
                    i += 1;
                }
            } else {
                i += 1;
            }
        }
        let start = i;
        while i < o.len() && !o[i].is_ascii_whitespace() {
            i += 1;
        }
        if start == i {
            return Err("PPM truncated (incomplete header)".into());
        }
        fields.push(std::str::from_utf8(&o[start..i]).map_err(|_| "PPM: header unreadable".to_string())?.to_string());
    }
    // ONE single blank separates the header from the pixels (PPM format).
    i += 1;
    if fields[0] != "P6" {
        return Err(format!("PPM expected (P6), got '{}'", fields[0]));
    }
    let n = |s: &str| s.parse::<u32>().map_err(|_| format!("PPM: unreadable number '{s}'"));
    let (width, height, max) = (n(&fields[1])?, n(&fields[2])?, n(&fields[3])?);
    if max != 255 {
        return Err(format!("PPM: depth {max} not handled (255 expected)"));
    }
    let expected = width as usize * height as usize * 3;
    if width == 0 || height == 0 || o.len() < i + expected {
        return Err(format!("PPM truncated: {} pixel bytes for {expected} expected", o.len().saturating_sub(i)));
    }
    Ok(Rgb { width, height, bytes: o[i..i + expected].to_vec() })
}

/// Darkening factor of the outside of the area (out of 256): 0.40 ⇒ the desktop stays readable, the area stands out.
pub const SHADOW_ON_256: u16 = 102;

/// Darkened, COMPUTED (opaque) copy: each component × OMBRE_SUR_256 / 256, written into `dst` (the Slint
/// image's buffer: no intermediate 11 MB copy).
pub fn dim_inside(src: &[u8], dst: &mut [u8]) {
    for (d, &s) in dst.iter_mut().zip(src) {
        *d = ((s as u16 * SHADOW_ON_256) >> 8) as u8;
    }
}

/// Rectangle in pixels of the captured screen.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Rect {
    pub x: i32,
    pub y: i32,
    pub l: i32,
    pub h: i32,
}

impl Rect {
    /// Rectangle between two points (any drawing direction), bounded to the screen `(l, h)`.
    pub fn from_points(a: (i32, i32), b: (i32, i32), screen: (i32, i32)) -> Rect {
        let bx = |v: i32| v.clamp(0, screen.0);
        let by = |v: i32| v.clamp(0, screen.1);
        let (x0, x1) = (bx(a.0.min(b.0)), bx(a.0.max(b.0)));
        let (y0, y1) = (by(a.1.min(b.1)), by(a.1.max(b.1)));
        Rect { x: x0, y: y0, l: x1 - x0, h: y1 - y0 }
    }

    /// Too small to be a capture (click without dragging, shaking hand).
    pub fn is_empty(&self) -> bool {
        self.l < MIN_SIDE || self.h < MIN_SIDE
    }

    pub fn contains(&self, x: i32, y: i32) -> bool {
        x >= self.x && y >= self.y && x < self.x + self.l && y < self.y + self.h
    }

    /// Intersection with the screen (a window may overflow the edge).
    pub fn bound(&self, screen: (i32, i32)) -> Rect {
        Rect::from_points((self.x, self.y), (self.x + self.l, self.y + self.h), screen)
    }
}

/// Minimum side of an area (pixels).
pub const MIN_SIDE: i32 = 4;

/// Pixels of `r` in an RGB image of `box-width` × `height`. `r` is first BOUNDED to the image (never a panic on
/// a selection that overflows).
pub fn crop(bytes: &[u8], width: u32, height: u32, r: Rect) -> Rgb {
    let r = r.bound((width as i32, height as i32));
    let (l, h) = (r.l as usize, r.h as usize);
    let mut output = Vec::with_capacity(l * h * 3);
    for y in r.y as usize..r.y as usize + h {
        let start = (y * width as usize + r.x as usize) * 3;
        output.extend_from_slice(&bytes[start..start + l * 3]);
    }
    Rgb { width: l as u32, height: h as u32, bytes: output }
}

/// 8-bit RGB PNG, compressed (encoder of `png.rs`, see the header).
pub fn encoder_png(img: &Rgb) -> Result<Vec<u8>, String> {
    crate::png_written::encoder(img.width, img.height, &img.bytes)
}

/// VISIBLE windows of screen `m`, in screen coordinates, from the HIGHEST to the lowest
/// (`recency` increasing: 0 = active window, drawn on top). Floating before tiled on a tie.
pub fn windows_visible(clients: &[Client], m: &Monitor) -> Vec<Rect> {
    let mut v: Vec<(i64, Rect)> = clients
        .iter()
        .filter(|c| !c.hidden && c.screen == m.id && (c.desktop_id == m.desktop || (m.special != 0 && c.desktop_id == m.special)))
        .map(|c| (c.recency, Rect { x: c.position.0 - m.x, y: c.position.1 - m.y, l: c.size.0, h: c.size.1 }.bound((m.width as i32, m.height as i32))))
        .filter(|(_, r)| !r.is_empty())
        .collect();
    v.sort_by_key(|(o, _)| *o);
    v.into_iter().map(|(_, r)| r).collect()
}

/// Active window ⇒ GLOBAL geometry `x,y wxh` for `grim -g`. Zero size ⇒ None.
pub fn geometry_active(c: &Client) -> Option<String> {
    let ((x, y), (l, h)) = (c.position, c.size);
    (l > 0 && h > 0).then(|| format!("{x},{y} {l}x{h}"))
}

/// The highest window under the point (« Window » mode).
pub fn window_sub(windows: &[Rect], x: i32, y: i32) -> Option<Rect> {
    windows.iter().copied().find(|r| r.contains(x, y))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::bus::monitors::read_monitors;
    use crate::bus::monitors::tests::MONITORS;

    fn ppm(l: u32, h: u32) -> Vec<u8> {
        let mut o = format!("P6\n# grim\n{l} {h}\n255\n").into_bytes();
        o.extend((0..l * h * 3).map(|i| (i % 251) as u8));
        o
    }

    #[test]
    fn ppm_read_and_named_refusals() {
        let img = read_ppm(&ppm(3, 2)).unwrap();
        assert_eq!((img.width, img.height, img.bytes.len()), (3, 2, 18));
        assert_eq!(img.bytes[0..4], [0, 1, 2, 3], "pixels right after the header's only blank");
        assert!(read_ppm(b"P3\n1 1\n255\n000").unwrap_err().contains("P6"));
        assert!(read_ppm(b"P6\n2 2\n255\nabc").unwrap_err().contains("truncated"));
        assert!(read_ppm(b"P6\n1 1\n65535\n123456").unwrap_err().contains("depth"));
        assert!(read_ppm(b"P6\n1").unwrap_err().contains("truncated"));
        assert!(read_ppm(b"P6\n0 1\n255\n").is_err());
        assert!(cap_ppm(3, 2) >= ppm(3, 2).len());
    }

    #[test]
    fn dimmed_computed_and_opaque() {
        let mut d = [9u8; 3];
        dim_inside(&[0, 255, 100], &mut d);
        assert_eq!(d, [0, 101, 39]);
    }

    #[test]
    fn rectangle_in_every_direction_and_bounded() {
        let e = (100, 50);
        assert_eq!(Rect::from_points((10, 10), (30, 20), e), Rect { x: 10, y: 10, l: 20, h: 10 });
        assert_eq!(Rect::from_points((30, 20), (10, 10), e), Rect { x: 10, y: 10, l: 20, h: 10 });
        assert_eq!(Rect::from_points((-5, 40), (200, 90), e), Rect { x: 0, y: 40, l: 100, h: 10 });
        assert!(Rect::from_points((5, 5), (7, 30), e).is_empty());
        assert!(!Rect::from_points((5, 5), (9, 9), e).is_empty());
        let r = Rect { x: 2, y: 2, l: 3, h: 3 };
        assert!(r.contains(2, 2) && r.contains(4, 4) && !r.contains(5, 4) && !r.contains(1, 3));
    }

    #[test]
    fn crop_exact() {
        let img: Vec<u8> = (0..36).collect();
        let c = crop(&img, 4, 3, Rect { x: 1, y: 1, l: 2, h: 2 });
        assert_eq!((c.width, c.height), (2, 2));
        assert_eq!(c.bytes, vec![15, 16, 17, 18, 19, 20, 27, 28, 29, 30, 31, 32]);
        let d = crop(&img, 4, 3, Rect { x: 3, y: 2, l: 50, h: 50 });
        assert_eq!((d.width, d.height, d.bytes), (1, 1, vec![33, 34, 35]), "overflow bounded, never a panic");
    }

    #[test]
    fn screen_windows_top_to_bottom() {
        let m = read_monitors(MONITORS).unwrap().remove(1);
        let clients = r#"[
          {"at":[2600,40],"size":[800,600],"monitor":1,"workspace":{"id":5},"mapped":true,"hidden":false,"focusHistoryID":2},
          {"at":[2700,100],"size":[300,200],"monitor":1,"workspace":{"id":5},"mapped":true,"hidden":false,"focusHistoryID":0},
          {"at":[2560,0],"size":[1920,500],"monitor":1,"workspace":{"id":-98},"focusHistoryID":1},
          {"at":[10,10],"size":[500,500],"monitor":0,"workspace":{"id":1},"focusHistoryID":3},
          {"at":[2600,40],"size":[800,600],"monitor":1,"workspace":{"id":6},"focusHistoryID":4},
          {"at":[4400,1000],"size":[400,400],"monitor":1,"workspace":{"id":5},"hidden":true,"focusHistoryID":5}
        ]"#;
        let f = windows_visible(&crate::bus::hypr::clients(clients).unwrap(), &m);
        assert_eq!(f, vec![Rect { x: 140, y: 100, l: 300, h: 200 }, Rect { x: 0, y: 0, l: 1920, h: 500 }, Rect { x: 40, y: 40, l: 800, h: 600 }]);
        assert_eq!(window_sub(&f, 200, 150), Some(f[0]), "the highest wins");
        assert_eq!(window_sub(&f, 100, 550), Some(f[2]));
        assert_eq!(window_sub(&f, 1900, 1000), None);
        assert!(windows_visible(&[], &m).is_empty());
    }

    #[test]
    fn active_window_geometry() {
        let g = |j: &str| geometry_active(&crate::bus::hypr::client_read(j).unwrap());
        assert_eq!(g(r#"{"at":[2600,40],"size":[800,600],"class":"foot"}"#).as_deref(), Some("2600,40 800x600"));
        assert_eq!(g("{}"), None);
        assert_eq!(g(r#"{"at":[0,0],"size":[0,0]}"#), None);
    }
}
