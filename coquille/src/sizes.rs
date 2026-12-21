//! SOCLE brick (leaf crate `coquille-sizes`) — sizes, rates and percentages said in the session's language. ONE
//! copy for the whole OS (30/11/2026: the preview AND the dashboard each had one; 05/12/2026: materiel and the
//! dashboard's memory, rate and percentage too). 🛑 Nobody writes a unit elsewhere: guard
//! `pieces::single_copy_in_foundation`.
//! - Files and disks: DECIMAL units (like Thunar, macOS, Windows for disks, and the makers).
//! - Memory and rates of the dashboard: BINARY values under the MB/GB/KB names, exactly like Windows' Task Manager
//!   (the operator's reference), so the figures match what he knows.
//! The unit names and the space before « % » belong to the catalogue (one WHOLE template per form: « {} MB »,
//! French « {} Mo »). 🛑 The DECIMAL SEPARATOR and the 12/24-hour clock belong to the system's REGIONAL FORMATS
//! (POSIX `LC_NUMERIC`/`LC_TIME`, glibc locale data, read once by `newlocale(…, "")` + `nl_langinfo_l`), exactly like
//! Windows' « Regional format » that is separate from the display language: NEVER a separator written in a template
//! (07/12/2026: « {}.{} MB » / « {},{} Mo » per language; test `no_template_glues_a_decimal_separator`).

use std::ffi::CStr;
use std::sync::OnceLock;

use coquille_i18n::{tr, trf, trn};

/// Regional formats of the session, as the system's locale data gives them. Pure rendering (`decimal`, `clock`):
/// tested on the data of several locales without needing them installed.
#[derive(Clone, Debug, PartialEq)]
pub struct Formats {
    /// Thousands separator (`THOUSEP`): « , » en_US, U+202F fr_FR, none in POSIX; used by `trn!` (i18n::set_thousands).
    pub thousands: String,
    /// Decimal separator (`RADIXCHAR`): « . » en_US, « , » fr_FR.
    pub radix: String,
    /// Clock pattern WITHOUT seconds, from `T_FMT` (`%r` ⇒ `T_FMT_AMPM`): « %I:%M %p » en_US, « %H:%M » fr_FR.
    pub clock: String,
    pub am: String,
    pub pm: String,
}

impl Formats {
    /// POSIX « C » locale: what a system without regional formats (or a broken `LANG`) shows.
    pub fn posix() -> Formats {
        Formats::from_langinfo(".", "%H:%M:%S", "%I:%M:%S %p", "AM", "PM")
    }

    /// From the four `nl_langinfo` items. Pure.
    pub fn from_langinfo(radix: &str, t_fmt: &str, t_fmt_ampm: &str, am: &str, pm: &str) -> Formats {
        let pattern = match t_fmt {
            "%r" => t_fmt_ampm,
            "%T" | "" => "%H:%M:%S",
            p => p,
        };
        let radix = if radix.is_empty() { "." } else { radix };
        Formats { thousands: String::new(), radix: radix.into(), clock: without_seconds(pattern), am: am.into(), pm: pm.into() }
    }

    /// `value` with `digits` decimals and the regional separator: « 1.2 », French « 1,2 ».
    pub fn decimal(&self, value: f64, digits: usize) -> String {
        format!("{value:.digits$}").replacen('.', &self.radix, 1)
    }

    /// Time of day `h:m` by the regional clock: « 09:05 PM » en_US, « 21:05 » fr_FR. Unknown directive ⇒ dropped.
    pub fn clock(&self, h: u32, m: u32) -> String {
        let h12 = if h % 12 == 0 { 12 } else { h % 12 };
        let mut out = String::new();
        let mut c = self.clock.chars();
        while let Some(x) = c.next() {
            if x != '%' {
                out.push(x);
                continue;
            }
            let mut d = c.next();
            while matches!(d, Some('E' | 'O' | '-' | '_' | '0')) {
                d = c.next(); // modifiers (alternative digits, padding): the plain form is written
            }
            match d {
                Some('H') => out.push_str(&format!("{h:02}")),
                Some('k') => out.push_str(&h.to_string()),
                Some('I') => out.push_str(&format!("{h12:02}")),
                Some('l') => out.push_str(&h12.to_string()),
                Some('M') => out.push_str(&format!("{m:02}")),
                Some('p') => out.push_str(if h < 12 { &self.am } else { &self.pm }),
                Some('P') => out.push_str(&(if h < 12 { &self.am } else { &self.pm }).to_lowercase()),
                Some('R') => out.push_str(&format!("{h:02}:{m:02}")),
                Some('%') => out.push('%'),
                _ => {}
            }
        }
        out.trim().to_string()
    }
}

/// `%S` removed with its separator: « %I:%M:%S %p » ⇒ « %I:%M %p »; Korean « %H시 %M분 %S초 » ⇒ « %H시 %M분 ».
fn without_seconds(pattern: &str) -> String {
    let p = pattern.replace("%T", "%H:%M:%S").replace("%r", "%I:%M:%S %p");
    let Some(i) = p.find("%S") else { return p };
    let (before, after) = (&p[..i], &p[i + 2..]);
    if let Some(b) = before.strip_suffix([':', '.']) {
        return format!("{b}{after}");
    }
    // Suffix word (Korean « 초 »): dropped up to the next space or directive, with the space before.
    let rest = after.find([' ', '%']).map_or("", |j| &after[j..]);
    format!("{}{rest}", before.trim_end())
}

/// The session's formats, read ONCE from the system (`LC_ALL` > `LC_NUMERIC`/`LC_TIME` > `LANG`). A locale named
/// by the environment but not generated (`locale -a`) ⇒ POSIX, said in the journal (never a panic in the bar).
pub fn formats() -> &'static Formats {
    static F: OnceLock<Formats> = OnceLock::new();
    F.get_or_init(|| system().unwrap_or_else(|| {
        eprintln!("coquille: regional formats: the locale named by the environment is not installed, POSIX formats used");
        Formats::posix()
    }))
}

fn system() -> Option<Formats> {
    // SAFETY: newlocale/nl_langinfo_l/freelocale (POSIX 2008): a PRIVATE locale object, the process locale is never
    // touched; the item strings are copied before `freelocale`.
    unsafe {
        let loc = libc::newlocale(libc::LC_NUMERIC_MASK | libc::LC_TIME_MASK, c"".as_ptr(), std::ptr::null_mut());
        if loc.is_null() {
            return None;
        }
        let item = |i| {
            let p = libc::nl_langinfo_l(i, loc);
            if p.is_null() { String::new() } else { CStr::from_ptr(p).to_string_lossy().into_owned() }
        };
        let mut f = Formats::from_langinfo(&item(libc::RADIXCHAR), &item(libc::T_FMT), &item(libc::T_FMT_AMPM), &item(libc::AM_STR), &item(libc::PM_STR));
        f.thousands = item(libc::THOUSEP);
        libc::freelocale(loc);
        Some(f)
    }
}

/// `v` with one decimal and the regional separator.
fn one(v: f64) -> String {
    formats().decimal(v, 1)
}

/// "1.2 MB": size of a file or a folder (decimal, one decimal).
pub fn readable(bytes: u64) -> String {
    if bytes < 1000 {
        return trn!("{} byte", "{} bytes", bytes);
    }
    if bytes < 1_000_000 {
        return trf!("{} kB", one(bytes as f64 / 1e3));
    }
    if bytes < 1_000_000_000 {
        return trf!("{} MB", one(bytes as f64 / 1e6));
    }
    if bytes < 1_000_000_000_000 {
        return trf!("{} GB", one(bytes as f64 / 1e9));
    }
    trf!("{} TB", one(bytes as f64 / 1e12))
}

/// "1.2 TB", "512 GB", "315 MB": capacity of a disk (whole GB, TB with one decimal; under 1 GB, whole MB: a 315 MB
/// /efi partition showed "0 GB", seen on a capture on 04/12).
pub fn capacity(o: u64) -> String {
    let go = o as f64 / 1e9;
    if go >= 1000.0 {
        trf!("{} TB", one(go / 1000.0))
    } else if go < 1.0 {
        trf!("{} MB", (o as f64 / 1e6).round() as u64)
    } else {
        trf!("{} GB", go.round() as u64)
    }
}

/// "350 MB", "1.2 GB" from KiB (memory, binary like Task Manager).
pub fn memory(kib: u64) -> String {
    let mb = kib as f64 / 1024.0;
    if mb < 1000.0 {
        trf!("{} MB", mb.round() as u64)
    } else {
        trf!("{} GB", one(mb / 1024.0))
    }
}

/// "3.2 MB/s", "120 KB/s", "0 MB/s" (binary, like Task Manager).
pub fn rate(bytes_s: u64) -> String {
    let ko = bytes_s as f64 / 1024.0;
    if bytes_s == 0 {
        trf!("{} MB/s", 0)
    } else if ko < 1000.0 {
        trf!("{} KB/s", ko.round().max(1.0) as u64)
    } else {
        trf!("{} MB/s", one(ko / 1024.0))
    }
}

/// "12%"; "< 1%" for a non-zero share under 1 %.
pub fn percent(part: f32) -> String {
    let p = part * 100.0;
    if p > 0.0 && p < 1.0 { tr!("< 1%").into() } else { trf!("{}%", p.round() as u32) }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sizes_readable() {
        assert_eq!(readable(1), "1 byte");
        assert_eq!(readable(999), "999 bytes");
        assert_eq!(readable(1_234), "1.2 kB");
        assert_eq!(readable(1_234_567), "1.2 MB");
        assert_eq!(readable(2_500_000), "2.5 MB");
        assert_eq!(readable(11_071_209_472), "11.1 GB");
        assert_eq!(readable(3_000_000_000_000), "3.0 TB");
        assert_eq!(capacity(512_110_190_592), "512 GB");
        assert_eq!(capacity(2_000_398_934_016), "2.0 TB");
        assert_eq!(capacity(314_572_800), "315 MB");
        assert_eq!(capacity(1_000_000_000), "1 GB");
        assert_eq!(capacity(41_943_040 * 512), "21 GB");
    }

    #[test]
    fn memory_rate_percent() {
        assert_eq!(memory(358_400), "350 MB");
        assert_eq!(memory(1_258_291), "1.2 GB");
        assert_eq!(rate(0), "0 MB/s");
        assert_eq!(rate(3_355_443), "3.2 MB/s");
        assert_eq!(rate(122_880), "120 KB/s");
        assert_eq!(percent(0.004), "< 1%");
        assert_eq!(percent(0.0), "0%");
        assert_eq!(percent(0.126), "13%");
    }

    /// The clock and the separator follow the locale DATA (glibc 2.43 items of en_US, fr_FR, de_DE, ko_KR).
    #[test]
    fn regional_formats_follow_the_locale_data() {
        let en = Formats::from_langinfo(".", "%r", "%I:%M:%S %p", "AM", "PM");
        assert_eq!((en.clock(9, 5), en.clock(21, 5), en.clock(0, 0), en.clock(12, 30)), ("09:05 AM".into(), "09:05 PM".into(), "12:00 AM".into(), "12:30 PM".into()));
        assert_eq!(en.decimal(1.25, 1), "1.2");
        let fr = Formats::from_langinfo(",", "%T", "", "", "");
        assert_eq!((fr.clock(9, 5), fr.clock(21, 5), fr.decimal(2.5, 1), fr.decimal(1.25, 2)), ("09:05".into(), "21:05".into(), "2,5".into(), "1,25".into()));
        let de = Formats::from_langinfo(",", "%T", "", "", "");
        assert_eq!(de.clock(23, 59), "23:59");
        let ko = Formats::from_langinfo(".", "%H시 %M분 %S초", "%p %I시 %M분 %S초", "오전", "오후");
        assert_eq!(ko.clock(9, 5), "09시 05분");
        let ko12 = Formats::from_langinfo(".", "%r", "%p %I시 %M분 %S초", "오전", "오후");
        assert_eq!(ko12.clock(21, 5), "오후 09시 05분");
        assert_eq!(Formats::posix().clock(7, 3), "07:03");
        assert_eq!(Formats::from_langinfo("", "", "", "", "").decimal(0.5, 1), "0.5", "empty item ⇒ POSIX, never a lost separator");
    }

    /// 🛑 The decimal separator belongs to the regional formats, never to a translated template (07/12/2026).
    #[test]
    fn no_template_glues_a_decimal_separator() {
        let pot = include_str!("../translations/coquille.pot");
        let glued: Vec<&str> = pot.lines().filter(|l| l.starts_with("msgid") && (l.contains("{}.{}") || l.contains("{},{}"))).collect();
        assert!(glued.is_empty(), "decimal separator written in a template (go through sizes::formats().decimal): {glued:?}");
    }
}
