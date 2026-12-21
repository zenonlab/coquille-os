//! CORE: base64 and PNG header, written by hand (no library). Shared by the bar (PNG wrapped in
//! an SVG) and `coquille ordi voir` / MCP `computer_see` (image of a window given to the AI), 30/11/2026.
//! 🛑 Single copy: guard `pieces::single_copy_in_foundation` (no `fn base64` nor `fn size_png` elsewhere).

/// Standard base64 (RFC 4648 §4, with `=`).
pub fn base64(o: &[u8]) -> String {
    const A: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut s = String::with_capacity(o.len().div_ceil(3) * 4);
    for c in o.chunks(3) {
        let n = (c[0] as u32) << 16 | (*c.get(1).unwrap_or(&0) as u32) << 8 | *c.get(2).unwrap_or(&0) as u32;
        s.push(A[(n >> 18) as usize & 63] as char);
        s.push(A[(n >> 12) as usize & 63] as char);
        s.push(if c.len() > 1 { A[(n >> 6) as usize & 63] as char } else { '=' });
        s.push(if c.len() > 2 { A[n as usize & 63] as char } else { '=' });
    }
    s
}

/// Decodes an ESCAPED string byte by byte: `sequence(rest)` returns `Some((byte, consumed))` on a sequence
/// recognised at the head of `reste`, otherwise the byte passes as is. Non UTF-8 bytes ⇒ replaced. SINGLE SOURCE of the
/// loop (guard 90: polkit `\NNN` and URI `%XX` copied it before 03/12/2026); each format keeps its own rule.
/// URI `%XX` ⇒ text (`Nom%20Imprimante` ⇒ « Nom Imprimante », `%C3%A9` ⇒ « é »); an invalid sequence is kept as
/// is. Printers (dnssd) and phone (received file): SINGLE SOURCE.
pub fn decoder_percent(s: &str) -> String {
    decoder_bytes(s, |r| {
        let h = r.get(1..3).filter(|_| r[0] == b'%')?;
        std::str::from_utf8(h).ok().and_then(|h| u8::from_str_radix(h, 16).ok()).map(|v| (v, 3))
    })
}

pub fn decoder_bytes(s: &str, sequence: impl Fn(&[u8]) -> Option<(u8, usize)>) -> String {
    let b = s.as_bytes();
    let mut o = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        match sequence(&b[i..]) {
            Some((v, n)) if n > 0 => {
                o.push(v);
                i += n;
            }
            _ => {
                o.push(b[i]);
                i += 1;
            }
        }
    }
    String::from_utf8_lossy(&o).into_owned()
}

/// Size (width, height) read in the IHDR header of a PNG; `None` = not a PNG.
pub fn size_png(o: &[u8]) -> Option<(u32, u32)> {
    if o.len() < 24 || &o[..8] != b"\x89PNG\r\n\x1a\n" || &o[12..16] != b"IHDR" {
        return None;
    }
    let l = u32::from_be_bytes(o[16..20].try_into().ok()?);
    let h = u32::from_be_bytes(o[20..24].try_into().ok()?);
    Some((l, h))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Official test vectors of RFC 4648 §10.
    #[test]
    fn base64_rfc4648() {
        for (e, s) in [("", ""), ("f", "Zg=="), ("fo", "Zm8="), ("foo", "Zm9v"), ("foob", "Zm9vYg=="), ("fooba", "Zm9vYmE="), ("foobar", "Zm9vYmFy")] {
            assert_eq!(base64(e.as_bytes()), s);
        }
    }

    #[test]
    fn en_head_png() {
        let mut o = b"\x89PNG\r\n\x1a\n\0\0\0\x0dIHDR".to_vec();
        o.extend_from_slice(&1250u32.to_be_bytes());
        o.extend_from_slice(&738u32.to_be_bytes());
        assert_eq!(size_png(&o), Some((1250, 738)));
        assert_eq!(size_png(b"<svg/>"), None);
    }
}
