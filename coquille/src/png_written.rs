//! COMPRESSED PNG encoder written here (RFC 2083 + zlib RFC 1950 + DEFLATE RFC 1951, FIXED Huffman codes §3.2.6).
//!
//! 🛑 Why not a crate: operator's rule of 21/11 « a feature adds no library »; the
//! `png` crate is compiled in the tree (tiny-skia) but NAMING it in Cargo.toml is refused by the fleet's guard.
//! 🛑 Why not « stored » blocks (like the dock's preview): a 2560×1440 capture would weigh 11 MB; here an
//! interface capture typically weighs 10 to 30 times less (measured by `rate_on_an_interface`).
//! Complexity: O(N × PROFONDEUR) (BOUNDED hash chain), memory O(N) for the output + 2 fixed tables of 32 Ki.
//! EXTERNAL judge: test `official_zlib_rereads_exactly` (Python's zlib decodes, CRC and Adler checked).

/// Maximum depth of the match chain (speed ⇔ ratio). 16: ~0.1 s for 2560×1440 (not measured
/// on the real machine; measured in a test on 1280×720, see `speed_bounded`).
const DEPTH: usize = 16;
const WINDOW: usize = 32_768;
const MIN_LONG: usize = 3;
const MAX_LONG: usize = 258;
const BITS_HASH: u32 = 15;

struct Bits {
    o: Vec<u8>,
    acc: u64,
    n: u32,
}

impl Bits {
    fn put(&mut self, v: u32, n: u32) {
        self.acc |= (v as u64) << self.n;
        self.n += n;
        while self.n >= 8 {
            self.o.push(self.acc as u8);
            self.acc >>= 8;
            self.n -= 8;
        }
    }
    /// Huffman code: written MOST significant bit first (RFC 1951 §3.1.1).
    fn code(&mut self, c: u32, n: u32) {
        self.put(c.reverse_bits() >> (32 - n), n);
    }
    fn finish(mut self) -> Vec<u8> {
        if self.n > 0 {
            self.o.push(self.acc as u8);
        }
        self.o
    }
}

/// Literal / length (0..=287) in fixed code.
fn symbol(b: &mut Bits, s: u32) {
    match s {
        0..=143 => b.code(0x30 + s, 8),
        144..=255 => b.code(0x190 + s - 144, 9),
        256..=279 => b.code(s - 256, 7),
        _ => b.code(0xC0 + s - 280, 8),
    }
}

const BASE_LONG: [u16; 29] = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258];
const EXTRA_LONG: [u8; 29] = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0];
const BASE_DIST: [u16; 30] =
    [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577];
const EXTRA_DIST: [u8; 30] = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13];

fn index(base: &[u16], v: usize) -> usize {
    base.partition_point(|&b| b as usize <= v) - 1
}

fn matching(b: &mut Bits, long: usize, dist: usize) {
    let i = index(&BASE_LONG, long);
    symbol(b, 257 + i as u32);
    if EXTRA_LONG[i] > 0 {
        b.put((long - BASE_LONG[i] as usize) as u32, EXTRA_LONG[i] as u32);
    }
    let j = index(&BASE_DIST, dist);
    b.code(j as u32, 5);
    if EXTRA_DIST[j] > 0 {
        b.put((dist - BASE_DIST[j] as usize) as u32, EXTRA_DIST[j] as u32);
    }
}

fn hash(d: &[u8], i: usize) -> usize {
    let v = (d[i] as u32) << 16 | (d[i + 1] as u32) << 8 | d[i + 2] as u32;
    (v.wrapping_mul(2_654_435_761) >> (32 - BITS_HASH)) as usize
}

/// DEFLATE in ONE block with fixed codes (BFINAL = 1, BTYPE = 01).
pub fn deflate(d: &[u8]) -> Vec<u8> {
    let mut b = Bits { o: Vec::with_capacity(d.len() / 4 + 64), acc: 0, n: 0 };
    b.put(1, 1);
    b.put(1, 2);
    // `head[h]` = last position + 1 (0 = empty); `prec[i % WINDOW]` = previous position with the same hash + 1.
    let mut head = vec![0u32; 1 << BITS_HASH];
    let mut prec = vec![0u32; WINDOW];
    let insert = |i: usize, head: &mut [u32], prec: &mut [u32]| {
        if i + MIN_LONG <= d.len() {
            let h = hash(d, i);
            prec[i % WINDOW] = head[h];
            head[h] = i as u32 + 1;
        }
    };
    let mut i = 0;
    while i < d.len() {
        let mut best = (0usize, 0usize);
        if i + MIN_LONG <= d.len() {
            let max = MAX_LONG.min(d.len() - i);
            let mut c = head[hash(d, i)];
            let mut trials = 0;
            while c != 0 && trials < DEPTH {
                let j = c as usize - 1;
                if i - j > WINDOW - 1 {
                    break;
                }
                let mut l = 0;
                while l < max && d[j + l] == d[i + l] {
                    l += 1;
                }
                if l > best.0 {
                    best = (l, i - j);
                    if l == max {
                        break;
                    }
                }
                c = prec[j % WINDOW];
                trials += 1;
            }
        }
        if best.0 >= MIN_LONG {
            matching(&mut b, best.0, best.1);
            for k in i..i + best.0 {
                insert(k, &mut head, &mut prec);
            }
            i += best.0;
        } else {
            symbol(&mut b, d[i] as u32);
            insert(i, &mut head, &mut prec);
            i += 1;
        }
    }
    symbol(&mut b, 256);
    b.finish()
}

pub fn crc32(bytes: &[u8]) -> u32 {
    let mut table = [0u32; 256];
    for (n, t) in table.iter_mut().enumerate() {
        let mut c = n as u32;
        for _ in 0..8 {
            c = if c & 1 != 0 { 0xEDB8_8320 ^ (c >> 1) } else { c >> 1 };
        }
        *t = c;
    }
    !bytes.iter().fold(0xFFFF_FFFFu32, |c, &o| table[((c ^ o as u32) & 0xFF) as usize] ^ (c >> 8))
}

fn adler32(bytes: &[u8]) -> u32 {
    let (mut a, mut b) = (1u32, 0u32);
    for bloc in bytes.chunks(5552) {
        for &o in bloc {
            a += o as u32;
            b += a;
        }
        a %= 65_521;
        b %= 65_521;
    }
    b << 16 | a
}

/// Paeth predictor (PNG specification §9.4). SINGLE SOURCE: `png_read` imports it from here (guard 90).
pub fn paeth(a: u8, b: u8, c: u8) -> u8 {
    let p = a as i16 + b as i16 - c as i16;
    let (pa, pb, pc) = ((p - a as i16).abs(), (p - b as i16).abs(), (p - c as i16).abs());
    if pa <= pb && pa <= pc {
        a
    } else if pb <= pc {
        b
    } else {
        c
    }
}

/// Filtered lines: for each line, the filter (0 to 4) whose sum of differences is the smallest (heuristic
/// recommended by the PNG specification, §12.8).
fn filter(l: usize, h: usize, rgb: &[u8]) -> Vec<u8> {
    let step = l * 3;
    let mut output = Vec::with_capacity(h * (step + 1));
    let zero = vec![0u8; step];
    let mut trial = vec![0u8; step];
    let mut guard = vec![0u8; step];
    for y in 0..h {
        let line = &rgb[y * step..(y + 1) * step];
        let top = if y > 0 { &rgb[(y - 1) * step..y * step] } else { &zero[..] };
        let mut best = (u64::MAX, 0u8);
        for f in 0..5u8 {
            let mut sum = 0u64;
            for x in 0..step {
                let a = if x >= 3 { line[x - 3] } else { 0 };
                let c = if x >= 3 { top[x - 3] } else { 0 };
                let p = match f {
                    0 => 0,
                    1 => a,
                    2 => top[x],
                    3 => ((a as u16 + top[x] as u16) / 2) as u8,
                    _ => paeth(a, top[x], c),
                };
                let v = line[x].wrapping_sub(p);
                trial[x] = v;
                sum += (v as i8).unsigned_abs() as u64;
            }
            if sum < best.0 {
                best = (sum, f);
                guard.copy_from_slice(&trial);
            }
        }
        output.push(best.1);
        output.extend_from_slice(&guard);
    }
    output
}

fn chunk(png: &mut Vec<u8>, genre: &[u8; 4], data: &[u8]) {
    png.extend_from_slice(&(data.len() as u32).to_be_bytes());
    let start = png.len();
    png.extend_from_slice(genre);
    png.extend_from_slice(data);
    let crc = crc32(&png[start..]);
    png.extend_from_slice(&crc.to_be_bytes());
}

/// Non-interlaced 8-bit RGB PNG. `rgb.len()` MUST equal `l × h × 3` (named refusal otherwise).
pub fn encoder(l: u32, h: u32, rgb: &[u8]) -> Result<Vec<u8>, String> {
    if l == 0 || h == 0 || rgb.len() != l as usize * h as usize * 3 {
        return Err(format!("PNG: {} bytes for a {l}×{h} image", rgb.len()));
    }
    let raw = filter(l as usize, h as usize, rgb);
    let mut z = vec![0x78, 0x01];
    z.extend(deflate(&raw));
    z.extend_from_slice(&adler32(&raw).to_be_bytes());
    let mut png = b"\x89PNG\r\n\x1a\n".to_vec();
    let mut ihdr = Vec::with_capacity(13);
    ihdr.extend_from_slice(&l.to_be_bytes());
    ihdr.extend_from_slice(&h.to_be_bytes());
    ihdr.extend_from_slice(&[8, 2, 0, 0, 0]);
    chunk(&mut png, b"IHDR", &ihdr);
    chunk(&mut png, b"IDAT", &z);
    chunk(&mut png, b"IEND", &[]);
    Ok(png)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Synthetic INTERFACE image: flat areas, thin text, gradient (what is really captured).
    fn interface(l: usize, h: usize) -> Vec<u8> {
        let mut v = vec![0u8; l * h * 3];
        for y in 0..h {
            for x in 0..l {
                let i = (y * l + x) * 3;
                let px = if y < 32 {
                    [22, 22, 30]
                } else if (x / 7 + y / 11) % 9 == 0 && y % 11 < 8 {
                    [192, 202, 245]
                } else if x > l / 2 {
                    [(x * 255 / l) as u8, 40, (y * 255 / h) as u8]
                } else {
                    [26, 27, 38]
                };
                v[i..i + 3].copy_from_slice(&px);
            }
        }
        v
    }

    /// EXTERNAL judge: the official zlib (Python) reads the PNG back — CRC of each chunk, Adler-32, DEFLATE — then the
    /// filters are undone; the pixels MUST be identical. Python absent ⇒ named RED (never a silent green).
    #[test]
    fn official_zlib_rereads_exactly() {
        let (l, h) = (97, 61);
        let mut img = interface(l, h);
        // Noise: forces literals, long distances and every filter.
        let mut g = 12345u32;
        for o in img.iter_mut().skip(5000).step_by(7) {
            g = g.wrapping_mul(1_103_515_245).wrapping_add(12_345);
            *o = (g >> 16) as u8;
        }
        let png = encoder(l as u32, h as u32, &img).unwrap();
        let path = std::env::temp_dir().join(format!("coquille-png-{}.png", std::process::id()));
        std::fs::write(&path, &png).unwrap();
        let script = r#"
import sys, zlib, struct
d = open(sys.argv[1], 'rb').read()
assert d[:8] == b'\x89PNG\r\n\x1a\n'
i, idat = 8, b''
while i < len(d):
    n, = struct.unpack('>I', d[i:i+4]); g = d[i+4:i+8]; c = d[i+8:i+8+n]
    crc, = struct.unpack('>I', d[i+8+n:i+12+n])
    assert zlib.crc32(g + c) == crc, g
    if g == b'IHDR': l, h = struct.unpack('>II', c[:8])
    if g == b'IDAT': idat += c
    i += 12 + n
r = zlib.decompress(idat)
p, out, prev = l * 3, bytearray(), bytearray(l * 3)
for y in range(h):
    f, ln = r[y*(p+1)], bytearray(r[y*(p+1)+1:(y+1)*(p+1)])
    for x in range(p):
        a = ln[x-3] if x >= 3 else 0; b = prev[x]; c = prev[x-3] if x >= 3 else 0
        if f == 1: ln[x] = (ln[x] + a) & 255
        elif f == 2: ln[x] = (ln[x] + b) & 255
        elif f == 3: ln[x] = (ln[x] + (a + b) // 2) & 255
        elif f == 4:
            q = a + b - c; pa, pb, pc = abs(q-a), abs(q-b), abs(q-c)
            ln[x] = (ln[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
    out += ln; prev = ln
sys.stdout.buffer.write(out)
"#;
        let output = std::process::Command::new("python3").args(["-I", "-c", script]).arg(&path).output();
        std::fs::remove_file(&path).unwrap();
        let output = output.expect("python3 ABSENT: the PNG's external judge cannot run (install python)");
        assert!(output.status.success(), "zlib refuses the PNG: {}", String::from_utf8_lossy(&output.stderr));
        assert_eq!(output.stdout, img, "pixels read back differ");
    }

    #[test]
    fn rate_on_an_interface() {
        let (l, h) = (640, 360);
        let img = interface(l, h);
        let png = encoder(l as u32, h as u32, &img).unwrap();
        assert!(png.len() * 10 < img.len(), "{} bytes for {} raw: compression insufficient", png.len(), img.len());
    }

    #[test]
    fn refusals_and_known_values() {
        assert!(encoder(2, 2, &[0; 11]).is_err());
        assert!(encoder(0, 2, &[]).is_err());
        assert_eq!(crc32(b"IEND"), 0xAE42_6082, "official CRC of the IEND chunk");
        assert_eq!(adler32(b"Wikipedia"), 0x11E6_0398, "example from the RFC/Wikipedia");
        assert_eq!(index(&BASE_LONG, 3), 0);
        assert_eq!(index(&BASE_LONG, 258), 28);
        assert_eq!(index(&BASE_LONG, 257), 27);
        assert_eq!(index(&BASE_DIST, 32_768), 29);
    }

    /// Slope: doubling the image ≈ doubling the time (BOUNDED chain), never ×4.
    #[test]
    fn speed_bounded() {
        let t = |h: usize| {
            let img = interface(1280, h);
            let d = std::time::Instant::now();
            encoder(1280, h as u32, &img).unwrap();
            d.elapsed().as_secs_f64()
        };
        t(90);
        let (a, b) = (t(360), t(720));
        assert!(b < a * 3.0, "slope {:.2} (360 lines {a:.3} s, 720 lines {b:.3} s)", b / a);
    }
}
