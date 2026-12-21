//! CORE — preview of a `cliphist list` entry in words (30/11/2026: the launcher showed
//! « [[ binary data 41 KiB png 1280x800 ]] » as is, the dashboard had its own translation).
//! cliphist format (preview of `cliphist list`): `[[ binary data <size> <unit> <type> [<w>x<h>] ]]`.
//! 🛑 A piece never writes this pattern itself: guard `pieces::single_copy_in_foundation`.

use crate::{tr, trf};
/// Readable preview: text returned as is; binary data ⇒ « PNG image 1280 × 800 (41 KiB) », or « Image » /
/// « Data » when cliphist says less.
pub fn preview(a: &str) -> String {
    let Some(body) = a.trim().strip_prefix(concat!("[[ binary", " data")).and_then(|r| r.trim_end().strip_suffix("]]")) else {
        return a.to_string();
    };
    let words: Vec<&str> = body.split_whitespace().collect();
    let size = match words.as_slice() {
        [n, u, ..] => match *u {
            "B" => Some(trf!("{} bytes", n)),
            "KiB" => Some(trf!("{} KiB", n)),
            "MiB" => Some(trf!("{} MiB", n)),
            "GiB" => Some(trf!("{} GiB", n)),
            _ => None,
        },
        _ => None,
    };
    let genre = words.get(2).copied().unwrap_or("");
    let dims = words.get(3).and_then(|d| d.split_once('x')).map(|(l, h)| format!(" {l} × {h}"));
    let image = matches!(genre, "png" | "jpeg" | "jpg" | "gif" | "webp" | "bmp" | "svg" | "avif");
    let mut t = if image { format!("Image {}", genre.to_uppercase()) } else { tr!("Data").to_string() };
    t.push_str(&dims.unwrap_or_default());
    if let Some(s) = size {
        t.push_str(&format!(" ({s})"));
    }
    t
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn binary_said_translated() {
        assert_eq!(preview("[[ binary data 41 KiB png 1280x800 ]]"), "Image PNG 1280 × 800 (41 KiB)");
        assert_eq!(preview("[[ binary data 512 B jpeg ]]"), "Image JPEG (512 bytes)");
        assert_eq!(preview("[[ binary data 2 MiB zip ]]"), "Data (2 MiB)");
        assert_eq!(preview("[[ binary data ]]"), "Data");
        assert_eq!(preview("Meeting on Thursday at 2 pm"), "Meeting on Thursday at 2 pm", "text stays as it is");
    }
}
