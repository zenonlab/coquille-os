//! CORE — READING a PNG (RFC 2083): zlib (RFC 1950) + DEFLATE (RFC 1951, stored blocks, fixed AND
//! dynamic Huffman) + line filters, written here. Serves the notifications' `image-path` thumbnails (screenshot,
//! applications' avatars). Twin encoder: `png_written.rs` (writing, fixed Huffman).
//!
//! 🛑 Why not a crate: operator's rule of 21/11 « a feature adds no library » (the
//! `png` crate is in tiny-skia's tree, NAMING it in Cargo.toml is refused). Why not Slint's image
//! decoders: feature `image-decoders` = the whole `image` crate on top.
//! Covered: depth 8, types 0 (grey), 2 (RGB), 3 (palette + tRNS), 4 (grey + alpha), 6 (RGBA), without
//! interlacing. NAMED refusal for the rest (16 bits, Adam7): the notification then keeps the application's icon.
//! 🛑 Bounds: `MAX_BYTES` decompressed (a giant image does not swell the shell); any read outside the
//! buffer = error, never a panic (input coming from ANY application through D-Bus).
//! Complexity: O(compressed bytes + pixels); the thumbnail is a block average, O(source pixels).
//! Judges: round trip with the encoder of `png_written.rs`, and DYNAMIC/stored blocks produced by Python's zlib
//! (vectors frozen in the tests).

// Neighbouring bricks seen under `crate::` (one crate per brick since 29/11/2026).
#[cfg(test)]
use coquille_png_written as png_written;

/// Maximum decompressed size (a 4K RGBA capture = 33 MiB).
pub const MAX_BYTES: usize = 64 << 20;

/// 8-bit RGBA image, contiguous lines.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Rgba {
    pub width: u32,
    pub height: u32,
    pub bytes: Vec<u8>,
}

// ------------------------------------------------------------------------------------------------ DEFLATE

struct Bits<'a> {
    o: &'a [u8],
    pos: usize,
    acc: u64,
    n: u32,
}

impl Bits<'_> {
    fn read(&mut self, k: u32) -> Result<u32, String> {
        while self.n < k {
            let b = *self.o.get(self.pos).ok_or("DEFLATE: truncated data")?;
            self.acc |= (b as u64) << self.n;
            self.pos += 1;
            self.n += 8;
        }
        let v = (self.acc & ((1u64 << k) - 1)) as u32;
        self.acc >>= k;
        self.n -= k;
        Ok(v)
    }

    /// Stored block: resume at the next byte (the remaining bits of the current byte are dropped).
    fn align(&mut self) {
        let r = self.n % 8;
        self.acc >>= r;
        self.n -= r;
    }
}

/// Canonical Huffman code (form of zlib's `puff.c`): number of codes per length + sorted symbols.
struct Huffman {
    count: [u16; 16],
    symbols: Vec<u16>,
}

impl Huffman {
    fn new(lengths: &[u8]) -> Result<Huffman, String> {
        let mut count = [0u16; 16];
        for &l in lengths {
            count[l as usize] += 1;
        }
        // Over-subscribed code = corrupt stream (an incomplete code stays allowed, like zlib for the distances).
        let mut rest: i32 = 1;
        for &c in &count[1..] {
            rest = (rest << 1) - c as i32;
            if rest < 0 {
                return Err("DEFLATE: oversubscribed Huffman code".into());
            }
        }
        let mut start = [0u16; 16];
        for l in 1..15 {
            start[l + 1] = start[l] + count[l];
        }
        let mut symbols = vec![0u16; lengths.len()];
        for (s, &l) in lengths.iter().enumerate() {
            if l != 0 {
                symbols[start[l as usize] as usize] = s as u16;
                start[l as usize] += 1;
            }
        }
        Ok(Huffman { count, symbols })
    }

    fn decoder(&self, b: &mut Bits) -> Result<u16, String> {
        let (mut code, mut first, mut index) = (0i32, 0i32, 0i32);
        for l in 1..16 {
            code |= b.read(1)? as i32;
            let c = self.count[l] as i32;
            if code - c < first {
                return self.symbols.get((index + code - first) as usize).copied().ok_or_else(|| "DEFLATE: symbol outside the table".into());
            }
            index += c;
            first = (first + c) << 1;
            code <<= 1;
        }
        Err("DEFLATE: invalid Huffman code".into())
    }
}

const LONG_BASE: [u16; 29] = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258];
const LONG_EXTRA: [u8; 29] = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0];
const DIST_BASE: [u16; 30] =
    [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577];
const DIST_EXTRA: [u8; 30] = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13];
const ORDER_LENGTHS: [usize; 19] = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15];

fn codes(b: &mut Bits, reads: &Huffman, dist: &Huffman, output: &mut Vec<u8>, max: usize) -> Result<(), String> {
    loop {
        let s = reads.decoder(b)? as usize;
        if s < 256 {
            if output.len() >= max {
                return Err("PNG: image too large".into());
            }
            output.push(s as u8);
        } else if s == 256 {
            return Ok(());
        } else {
            let i = s - 257;
            if i >= 29 {
                return Err("DEFLATE: invalid length".into());
            }
            let long = LONG_BASE[i] as usize + b.read(LONG_EXTRA[i] as u32)? as usize;
            let d = dist.decoder(b)? as usize;
            if d >= 30 {
                return Err("DEFLATE: invalid distance".into());
            }
            let back = DIST_BASE[d] as usize + b.read(DIST_EXTRA[d] as u32)? as usize;
            if back > output.len() {
                return Err("DEFLATE: distance before the start".into());
            }
            if output.len() + long > max {
                return Err("PNG: image too large".into());
            }
            let start = output.len() - back;
            // Byte by byte: an overlapping copy (recul < long) repeats the pattern, as the RFC requires.
            for k in 0..long {
                let c = output[start + k];
                output.push(c);
            }
        }
    }
}

/// Decompresses a raw DEFLATE stream (RFC 1951), at most `max` bytes.
pub fn inflate(o: &[u8], max: usize) -> Result<Vec<u8>, String> {
    let mut b = Bits { o, pos: 0, acc: 0, n: 0 };
    let mut output = Vec::new();
    loop {
        let last = b.read(1)?;
        match b.read(2)? {
            0 => {
                b.align();
                let long = b.read(16)?;
                let inverse = b.read(16)?;
                if long != !inverse & 0xFFFF {
                    return Err("DEFLATE: corrupt stored block".into());
                }
                for _ in 0..long {
                    if output.len() >= max {
                        return Err("PNG: image too large".into());
                    }
                    output.push(b.read(8)? as u8);
                }
            }
            1 => {
                let mut l = [0u8; 288];
                l[..144].fill(8);
                l[144..256].fill(9);
                l[256..280].fill(7);
                l[280..].fill(8);
                let reads = Huffman::new(&l)?;
                let dist = Huffman::new(&[5u8; 30])?;
                codes(&mut b, &reads, &dist, &mut output, max)?;
            }
            2 => {
                let nlit = b.read(5)? as usize + 257;
                let ndist = b.read(5)? as usize + 1;
                let nlong = b.read(4)? as usize + 4;
                if nlit > 286 || ndist > 30 {
                    return Err("DEFLATE: too many codes".into());
                }
                let mut l = [0u8; 19];
                for &i in &ORDER_LENGTHS[..nlong] {
                    l[i] = b.read(3)? as u8;
                }
                let lit_huff = Huffman::new(&l)?;
                let mut lengths = vec![0u8; nlit + ndist];
                let mut i = 0;
                while i < nlit + ndist {
                    let s = lit_huff.decoder(&mut b)?;
                    let (value, times) = match s {
                        0..=15 => (s as u8, 1),
                        16 => (*lengths.get(i.wrapping_sub(1)).filter(|_| i > 0).ok_or("DEFLATE: repeat without length")?, 3 + b.read(2)? as usize),
                        17 => (0, 3 + b.read(3)? as usize),
                        18 => (0, 11 + b.read(7)? as usize),
                        _ => return Err("DEFLATE: invalid length symbol".into()),
                    };
                    if i + times > nlit + ndist {
                        return Err("DEFLATE: too many lengths".into());
                    }
                    lengths[i..i + times].fill(value);
                    i += times;
                }
                if lengths[256] == 0 {
                    return Err("DEFLATE: no end code".into());
                }
                let reads = Huffman::new(&lengths[..nlit])?;
                let dist = Huffman::new(&lengths[nlit..])?;
                codes(&mut b, &reads, &dist, &mut output, max)?;
            }
            _ => return Err("DEFLATE: reserved block type 3".into()),
        }
        if last == 1 {
            return Ok(output);
        }
    }
}

/// zlib stream (RFC 1950): header checked, Adler-32 checked.
pub fn zlib(o: &[u8], max: usize) -> Result<Vec<u8>, String> {
    if o.len() < 6 || o[0] & 0x0F != 8 || (o[0] as u32 * 256 + o[1] as u32) % 31 != 0 || o[1] & 0x20 != 0 {
        return Err("zlib: invalid header".into());
    }
    let d = inflate(&o[2..], max)?;
    let (mut a, mut b) = (1u32, 0u32);
    for &x in &d {
        a = (a + x as u32) % 65521;
        b = (b + a) % 65521;
    }
    // Adler-32 = last 4 bytes of the stream (after the DEFLATE, which may end before: we read the END).
    let expected = u32::from_be_bytes(o[o.len() - 4..].try_into().map_err(|_| "zlib: checksum missing")?);
    if (b << 16 | a) != expected {
        return Err("zlib: wrong Adler-32 checksum".into());
    }
    Ok(d)
}

// ------------------------------------------------------------------------------------------------ PNG

use coquille_png_written::paeth; // one copy, in the writer (guard 90)

/// Decodes a whole PNG into RGBA.
pub fn read(o: &[u8]) -> Result<Rgba, String> {
    if o.len() < 8 || &o[..8] != b"\x89PNG\r\n\x1a\n" {
        return Err("PNG: signature missing".into());
    }
    let mut pos = 8;
    let (mut width, mut height, mut color) = (0u32, 0u32, 0u8);
    let (mut palette, mut transparency, mut idat): (Vec<u8>, Vec<u8>, Vec<u8>) = (vec![], vec![], vec![]);
    while pos + 8 <= o.len() {
        let long = u32::from_be_bytes(o[pos..pos + 4].try_into().unwrap()) as usize;
        let genre = &o[pos + 4..pos + 8];
        let data = o.get(pos + 8..pos + 8 + long).ok_or("PNG: truncated chunk")?;
        match genre {
            b"IHDR" => {
                if long != 13 {
                    return Err("PNG: invalid IHDR".into());
                }
                width = u32::from_be_bytes(data[0..4].try_into().unwrap());
                height = u32::from_be_bytes(data[4..8].try_into().unwrap());
                color = data[9];
                if data[8] != 8 {
                    return Err(format!("PNG: depth {} not read (8 only)", data[8]));
                }
                if data[12] != 0 {
                    return Err("PNG: Adam7 interlacing not read".into());
                }
            }
            b"PLTE" => palette = data.to_vec(),
            b"tRNS" => transparency = data.to_vec(),
            b"IDAT" => {
                if idat.len() + long > MAX_BYTES {
                    return Err("PNG: too much data".into());
                }
                idat.extend_from_slice(data);
            }
            b"IEND" => break,
            _ => {}
        }
        pos += 12 + long;
    }
    let channels: usize = match color {
        0 | 3 => 1,
        4 => 2,
        2 => 3,
        6 => 4,
        c => return Err(format!("PNG: unknown colour type {c}")),
    };
    if width == 0 || height == 0 {
        return Err("PNG: zero size or IHDR missing".into());
    }
    let line = width as usize * channels;
    let total = (line + 1).checked_mul(height as usize).filter(|t| *t <= MAX_BYTES && width as usize * height as usize * 4 <= MAX_BYTES).ok_or("PNG: image too large")?;
    let raw = zlib(&idat, total)?;
    if raw.len() < total {
        return Err("PNG: incomplete image data".into());
    }
    // Filters (RFC 2083 §6): each line starts with its type; `bpp` = bytes per pixel (depth 8).
    let mut pixels = vec![0u8; line * height as usize];
    for y in 0..height as usize {
        let filter = raw[y * (line + 1)];
        let src = &raw[y * (line + 1) + 1..(y + 1) * (line + 1)];
        let (before, courante) = pixels.split_at_mut(y * line);
        let top = if y > 0 { &before[(y - 1) * line..] } else { &[][..] };
        let courante = &mut courante[..line];
        for x in 0..line {
            let a = if x >= channels { courante[x - channels] } else { 0 };
            let b = if y > 0 { top[x] } else { 0 };
            let c = if y > 0 && x >= channels { top[x - channels] } else { 0 };
            courante[x] = src[x].wrapping_add(match filter {
                0 => 0,
                1 => a,
                2 => b,
                3 => ((a as u16 + b as u16) / 2) as u8,
                4 => paeth(a, b, c),
                f => return Err(format!("PNG: unknown filter {f}")),
            });
        }
    }
    let mut bytes = Vec::with_capacity(width as usize * height as usize * 4);
    for p in pixels.chunks_exact(channels) {
        let rgba = match color {
            0 => [p[0], p[0], p[0], 255],
            4 => [p[0], p[0], p[0], p[1]],
            2 => [p[0], p[1], p[2], 255],
            6 => [p[0], p[1], p[2], p[3]],
            _ => {
                let i = p[0] as usize;
                let c = palette.get(i * 3..i * 3 + 3).ok_or("PNG: index outside the palette")?;
                [c[0], c[1], c[2], *transparency.get(i).unwrap_or(&255)]
            }
        };
        bytes.extend_from_slice(&rgba);
    }
    Ok(Rgba { width, height, bytes })
}

/// Thumbnail: longest side brought down to `side` at most (never enlarged), AVERAGE of each block of source pixels
/// (a nearest-neighbour reduction would alias a screenshot).
pub fn thumbnail(i: &Rgba, side: u32) -> Rgba {
    let large = i.width.max(i.height);
    if large <= side || side == 0 {
        return i.clone();
    }
    let (l, h) = (((i.width as u64 * side as u64) / large as u64).max(1) as u32, ((i.height as u64 * side as u64) / large as u64).max(1) as u32);
    let mut sum = vec![[0u32; 5]; (l * h) as usize];
    for y in 0..i.height {
        let dy = (y as u64 * h as u64 / i.height as u64) as u32;
        for x in 0..i.width {
            let dx = (x as u64 * l as u64 / i.width as u64) as u32;
            let s = &mut sum[(dy * l + dx) as usize];
            let p = &i.bytes[((y * i.width + x) * 4) as usize..][..4];
            for k in 0..4 {
                s[k] += p[k] as u32;
            }
            s[4] += 1;
        }
    }
    let bytes = sum.iter().flat_map(|s| (0..4).map(move |k| (s[k] / s[4].max(1)) as u8)).collect();
    Rgba { width: l, height: h, bytes }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// zlib de Python, niveau 9, de `bytes(((i*i*31 + i//7) % 50) + 65 for i in range(5000))` : bloc DYNAMIQUE
    /// (external judge; vector frozen in `tests/donnees`).
    #[test]
    fn official_zlib_dynamic_block() {
        let expected: Vec<u8> = (0..5000u64).map(|i| ((i * i * 31 + i / 7) % 50 + 65) as u8).collect();
        let stream = include_bytes!("../tests/donnees/zlib-dynamique.bin");
        assert_eq!((stream[2] >> 1) & 3, 2, "the vector MUST be a dynamic block (BTYPE 2)");
        assert_eq!(zlib(stream, 1 << 20).unwrap(), expected);
    }

    /// Python's zlib level 0: STORED blocks.
    #[test]
    fn official_zlib_stored_block() {
        let stream = include_bytes!("../tests/donnees/zlib-stocke.bin");
        assert_eq!((stream[2] >> 1) & 3, 0, "stored blocks (BTYPE 0)");
        assert_eq!(zlib(stream, 1 << 20).unwrap(), b"coquille ".repeat(30));
    }

    /// Round trip with the capture's encoder (fixed Huffman, filters): identical pixels.
    #[test]
    fn rereads_coquille_captures() {
        let (l, h) = (37u32, 23u32);
        let rgb: Vec<u8> = (0..l * h * 3).map(|i| (i * 7 % 251) as u8).collect();
        let png = crate::png_written::encoder(l, h, &rgb).unwrap();
        let i = read(&png).unwrap();
        assert_eq!((i.width, i.height), (l, h));
        let reread: Vec<u8> = i.bytes.chunks(4).flat_map(|p| [p[0], p[1], p[2]]).collect();
        assert_eq!(reread, rgb);
        assert!(i.bytes.chunks(4).all(|p| p[3] == 255));
    }

    #[test]
    fn hostile_inputs_refused_without_panic() {
        assert!(read(b"not a png").is_err());
        let png = crate::png_written::encoder(4, 4, &[9u8; 48]).unwrap();
        for off in [9, 20, 33, png.len() - 13, png.len() - 1] {
            let _ = read(&png[..off]); // never a panic
        }
        let mut fake = png.clone();
        let n = fake.len();
        fake[n - 20] ^= 0xFF; // damaged compressed data: error (Adler or Huffman), never a panic
        assert!(read(&fake).is_err());
        assert!(inflate(&[0b111], 100).is_err(), "type de bloc 3");
        // Image announced as giant: refused BEFORE allocating.
        let mut ihdr = png[..33].to_vec();
        ihdr[16..20].copy_from_slice(&100_000u32.to_be_bytes());
        ihdr[20..24].copy_from_slice(&100_000u32.to_be_bytes());
        assert!(read(&ihdr).is_err());
    }

    #[test]
    fn thumbnail_averaged_and_never_enlarged() {
        let i = Rgba { width: 4, height: 2, bytes: [[0, 0, 0, 255], [200, 100, 50, 255]].repeat(4).concat() };
        let m = thumbnail(&i, 2);
        assert_eq!((m.width, m.height), (2, 1));
        assert_eq!(&m.bytes[..4], &[100, 50, 25, 255], "block average");
        assert_eq!(thumbnail(&i, 80), i, "never enlarged");
    }
}
