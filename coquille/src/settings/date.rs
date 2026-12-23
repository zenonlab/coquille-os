//! Settings > Date and language (29/11/2026): time zone, automatic time, system language.
//! SYSTEM services (systemd), system bus, contract MEASURED by introspection in the VM on 29/11:
//! - `org.freedesktop.timedate1`: properties `Timezone` (s), `NTP` (b), `CanNTP` (b), `NTPSynchronized` (b);
//!   methods `ListTimezones() -> as`, `SetTimezone(s zone, b interactive)`, `SetNTP(b, b interactive)`.
//! - `org.freedesktop.locale1`: property `Locale` (as, « LANG=fr_FR.UTF-8 »); `SetLocale(as, b interactive)`.
//! Rights (polkit, `auth_admin_keep` by default): time zone and automatic time are OPEN to the active local session
//! through `coquille/50-coquille-hour.rules` (like Windows: changing time zone is not an administrator act);
//! the SYSTEM language stays with the administrator (password asked by the polkit agent, like macOS).
//! Offered languages = those GENERATED on the machine (`/usr/lib/locale/locale-archive`: what `localectl
//! list-locales` reads); a language not generated would break the session, it is never offered.
//! PURE, tested functions; the D-Bus calls live in `mod.rs` (one door to the system bus).

use coquille_foundation::{n_, tr};
pub const TD: &str = "org.freedesktop.timedate1";
pub const PATH_TD: &str = "/org/freedesktop/timedate1";
pub const LC: &str = "org.freedesktop.locale1";
pub const PATH_LC: &str = "/org/freedesktop/locale1";
/// Time zone search results shown at once (the full list holds ~600).
pub const RESULTS: usize = 6;

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Date {
    pub timezone: String,
    pub ntp: bool,
    pub ntp_possible: bool,
    pub synced: bool,
    /// System language, code (« fr_FR.UTF-8 »); empty = not read yet.
    pub language: String,
    /// Languages generated on the machine, codes.
    pub languages: Vec<String>,
    /// Language chosen in the page (index in `langues`), not applied yet.
    pub choice_language: usize,
    /// The user just APPLIED a language (SetLocale answered): the next reading of locale1 is followed live.
    pub language_applied: bool,
    pub timezones: Vec<String>,
    pub search: String,
    /// Every entry of locale1's `Locale` as read (« LANG=… », « LC_TIME=… »): each change starts from it
    /// (`locale_language`, `locale_format`). 🛑 SetLocale MERGES (systemd `locale_context_merge`): a variable left
    /// out is KEPT; only a variable EQUAL to LANG is removed (`locale_variables_simplify`).
    pub locale: Vec<String>,
    /// Regional format (dates, times, numbers), a language code; = the language when no LC_TIME is set.
    pub format: String,
    /// Format chosen in the page (index in `languages`), not applied yet.
    pub choice_format: usize,
}

/// `LANG=fr_FR.UTF-8` among the entries of `Locale` ⇒ « fr_FR.UTF-8 ».
pub fn language_of(inputs: &[String]) -> String {
    inputs.iter().find_map(|e| e.strip_prefix("LANG=")).unwrap_or("").to_string()
}

/// Variables of the REGIONAL FORMAT (Windows « Regional format », macOS « Region »): dates and times, numbers. Read by
/// glibc for the whole session; the coquille follows them through `sizes::formats` (newlocale LC_TIME|LC_NUMERIC).
pub const FORMAT_VARIABLES: [&str; 2] = ["LC_TIME", "LC_NUMERIC"];

/// Regional format read in `Locale`: LC_TIME when set, otherwise the language (what the session then follows).
pub fn format_of(inputs: &[String]) -> String {
    inputs.iter().find_map(|e| e.strip_prefix("LC_TIME=")).map(str::to_string).unwrap_or_else(|| language_of(inputs))
}

fn is_format(entry: &str) -> bool {
    FORMAT_VARIABLES.iter().any(|v| entry.strip_prefix(v).is_some_and(|r| r.starts_with('=')))
}

/// `SetLocale` entries for a new LANGUAGE: `LANG=<language>`, then the regional format KEPT (Windows: the display
/// language never changes the format). Every other `LC_*` is cleared: an LC_MESSAGES left behind would keep the old
/// language on screen. 🛑 Cleared = written EQUAL to the new LANG, never left out: SetLocale MERGES, an omitted
/// variable stays (measured in systemd's code, route 76); one equal to LANG is removed by locale1 itself. Pure.
pub fn locale_language(inputs: &[String], language: &str) -> Vec<String> {
    let mut v = vec![format!("LANG={language}")];
    v.extend(inputs.iter().filter(|e| e.starts_with("LC_") && e.contains('=')).map(|e| match is_format(e) {
        true => e.clone(),
        false => format!("{}={language}", e.split('=').next().unwrap_or_default()),
    }));
    v
}

/// `SetLocale` entries for a new regional FORMAT: every entry kept except the format variables, then `LC_TIME` and
/// `LC_NUMERIC` = `format`, ALWAYS written: a format equal to the language is then removed by locale1 (equal to
/// LANG), so the format follows the language again (Windows' « match the display language »). 🛑 Never omit them
/// to clear: SetLocale MERGES, the old format would stay. Pure.
pub fn locale_format(inputs: &[String], format: &str) -> Vec<String> {
    let mut v: Vec<String> = inputs.iter().filter(|e| !is_format(e)).cloned().collect();
    v.extend(FORMAT_VARIABLES.iter().map(|k| format!("{k}={format}")));
    v
}

/// Language codes read in `locale-archive` (glibc format, `locarhandle.h`: header then name table): we look there
/// for the names `xx_YY.utf8` / `C.utf8`, written in clear. Returned with the OFFICIAL `.UTF-8` suffix, sorted, unique.
pub fn languages_generated(archive: &[u8]) -> Vec<String> {
    let mut v: Vec<String> = archive
        .split(|b| *b == 0)
        .filter_map(|m| std::str::from_utf8(m).ok())
        .filter_map(|m| {
            let base = m.strip_suffix(".utf8")?;
            let ok = base == "C" || (base.len() >= 5 && base.as_bytes()[2] == b'_' && base.chars().all(|c| c.is_ascii_alphabetic() || c == '_' || c == '@'));
            ok.then(|| format!("{base}.UTF-8"))
        })
        .collect();
    v.sort();
    v.dedup();
    v
}

/// Nombre magique de `locale-archive` (glibc, `locale/locarchive.h` : `AR_MAGIC`).
const AR_MAGIC: u32 = 0xde02_0109;

/// Header of `locale-archive` (glibc `struct locarhead`, the machine's 32-bit integers) ⇒ (start, length) of the
/// STRING table, where the language names are. Wrong magic number ⇒ None. Pure.
pub fn table_of_names(header: &[u8]) -> Option<(u64, usize)> {
    let word = |i: usize| header.get(i * 4..i * 4 + 4).map(|b| u32::from_ne_bytes([b[0], b[1], b[2], b[3]]));
    (word(0)? == AR_MAGIC).then_some(())?;
    // magic, serial, namehash_offset, namehash_used, namehash_size, string_offset, string_used, string_size
    Some((word(5)? as u64, word(6)? as usize))
}

/// Languages GENERATED on the machine: names of the `locale-archive` table (read alone, never the whole archive:
/// tens of MB when many languages are generated) + folders of `/usr/lib/locale` (`C.utf8` there is a
/// FOLDER, measured on 29/11 in the VM). Unreadable ⇒ empty list (the page says so). I/O.
pub fn machine_languages() -> Vec<String> {
    use std::io::{Read, Seek, SeekFrom};
    let mut v = Vec::new();
    if let Ok(mut f) = std::fs::File::open("/usr/lib/locale/locale-archive") {
        let mut e = [0u8; 32];
        if let Some((start, n)) = f.read_exact(&mut e).ok().and_then(|_| table_of_names(&e)) {
            let mut t = vec![0u8; n.min(1 << 20)];
            if f.seek(SeekFrom::Start(start)).and_then(|_| f.read_exact(&mut t)).is_ok() {
                v = languages_generated(&t);
            }
        }
    }
    if let Ok(d) = std::fs::read_dir("/usr/lib/locale") {
        for e in d.flatten().filter(|e| e.file_type().is_ok_and(|t| t.is_dir())) {
            v.extend(languages_generated(format!("{}\0", e.file_name().to_string_lossy()).as_bytes()));
        }
    }
    v.sort();
    v.dedup();
    v
}

const LANGUAGES: [(&str, &str); 14] = [
    ("fr", n_!("French")),
    ("en", n_!("English")),
    ("de", n_!("German")),
    ("es", n_!("Spanish")),
    ("it", n_!("Italian")),
    ("pt", n_!("Portuguese")),
    ("nl", n_!("Dutch")),
    ("ar", n_!("Arabic")),
    ("pl", n_!("Polish")),
    ("ru", n_!("Russian")),
    ("tr", n_!("Turkish")),
    ("zh", n_!("Chinese")),
    ("ja", n_!("Japanese")),
    ("ko", n_!("Korean")),
];
const COUNTRY: [(&str, &str); 16] = [
    ("FR", n_!("France")),
    ("BE", n_!("Belgium")),
    ("CH", n_!("Switzerland")),
    ("CA", n_!("Canada")),
    ("LU", n_!("Luxembourg")),
    ("US", n_!("United States")),
    ("GB", n_!("United Kingdom")),
    ("DE", n_!("Germany")),
    ("AT", n_!("Austria")),
    ("ES", n_!("Spain")),
    ("MX", n_!("Mexico")),
    ("IT", n_!("Italy")),
    ("PT", n_!("Portugal")),
    ("BR", n_!("Brazil")),
    ("NL", n_!("Netherlands")),
    ("MA", n_!("Morocco")),
];

/// English name of a language code, translated at display: « fr_FR.UTF-8 » ⇒ « French (France) »; `C.UTF-8` ⇒
/// « English (system default) ». Unknown ⇒ the code itself (never an empty cell).
pub fn name_language(code: &str) -> String {
    let base = code.split('.').next().unwrap_or(code);
    if base == "C" || base == "POSIX" {
        return tr!("English (system default)").into();
    }
    let (l, p) = base.split_once('_').unwrap_or((base, ""));
    let p = p.split('@').next().unwrap_or(p);
    match LANGUAGES.iter().find(|(c, _)| *c == l) {
        Some((_, n)) => match COUNTRY.iter().find(|(c, _)| *c == p).map(|(_, country)| crate::i18n::translate(*country)) {
            Some(country) => format!("{} ({country})", crate::i18n::translate(*n)),
            None if p.is_empty() => crate::i18n::translate(*n).to_string(),
            None => format!("{} ({p})", crate::i18n::translate(*n)),
        },
        None => code.to_string(),
    }
}

/// « Europe/Paris » ⇒ « Paris (Europe) »; « America/Argentina/Buenos_Aires » ⇒ « Buenos Aires (America, Argentina) »;
/// « UTC » ⇒ « UTC ». The city name comes from the time zone database (English): never translated by hand.
pub fn name_timezone(zone: &str) -> String {
    match zone.rsplit_once('/') {
        Some((region, city)) => format!("{} ({})", city.replace('_', " "), region.replace('/', ", ").replace('_', " ")),
        None => zone.replace('_', " "),
    }
}

/// Case and accents ignored: every search of Settings compares through it.
pub(super) fn fold(s: &str) -> String {
    s.chars()
        .flat_map(char::to_lowercase)
        .map(|c| match c {
            'à' | 'á' | 'â' | 'ã' | 'ä' => 'a',
            'é' | 'è' | 'ê' | 'ë' => 'e',
            'í' | 'î' | 'ï' => 'i',
            'ó' | 'ô' | 'õ' | 'ö' => 'o',
            'ú' | 'ù' | 'û' | 'ü' => 'u',
            'ç' => 'c',
            'ñ' => 'n',
            '_' | '/' => ' ',
            c => c,
        })
        .collect()
}

/// Time zones containing the search (case and accents ignored, « _ » = space), at most `RESULTS`, those whose
/// CITY starts with the search first. Empty search ⇒ nothing (the page shows the current time zone).
pub fn find_timezones<'a>(timezones: &'a [String], search: &str) -> Vec<&'a str> {
    let r = fold(search.trim());
    if r.is_empty() {
        return Vec::new();
    }
    let mut v: Vec<(bool, &str)> = timezones
        .iter()
        .filter(|z| fold(z).contains(&r))
        .map(|z| (!fold(z.rsplit('/').next().unwrap_or(z)).starts_with(&r), z.as_str()))
        .collect();
    v.sort();
    v.into_iter().take(RESULTS).map(|(_, z)| z).collect()
}

/// Neighbouring language in the list (arrows), wrapping around.
pub fn language_neighbor(n: usize, i: usize, direction: i32) -> usize {
    if n == 0 {
        return 0;
    }
    ((i as i64 + direction as i64).rem_euclid(n as i64)) as usize
}

/// The language the shell follows LIVE after a reading of locale1: only right after the user APPLIED one, never on a
/// plain reading (a session started under another language, route 72, keeps its own until it changes it). PURE.
pub fn language_to_follow(applied: bool, read: &str) -> Option<&str> {
    (applied && !read.is_empty()).then_some(read)
}

/// Selected language after locale1 is read again. 🛑 A re-read that finds the SAME system language MUST keep the
/// user's pending choice: every timedate change re-reads locale1 too, and its reply can land between « Next language »
/// and « Apply » (05/12: route 38, Apply greyed out). Only a new system language (first read, applied change) moves
/// the selection onto it.
pub fn choice_after_reading(languages: &[String], before: &str, read: &str, choice: usize) -> usize {
    if before == read {
        return choice;
    }
    languages.iter().position(|l| l == read).unwrap_or(0)
}

#[cfg(test)]
mod tests {
    #[test]
    fn language_followed_only_once_applied() {
        assert_eq!(language_to_follow(true, "en_US.UTF-8"), Some("en_US.UTF-8"));
        assert_eq!(language_to_follow(false, "en_US.UTF-8"), None, "a plain reading never changes the shell's language");
        assert_eq!(language_to_follow(true, ""), None, "nothing read: nothing followed");
    }

    #[test]
    fn pending_choice_survives_a_same_language_reread() {
        let l = ["C.UTF-8".to_string(), "fr_FR.UTF-8".to_string()];
        assert_eq!(choice_after_reading(&l, "fr_FR.UTF-8", "fr_FR.UTF-8", 0), 0);
        assert_eq!(choice_after_reading(&l, "", "fr_FR.UTF-8", 0), 1);
        assert_eq!(choice_after_reading(&l, "fr_FR.UTF-8", "C.UTF-8", 0), 0);
        assert_eq!(choice_after_reading(&l, "C.UTF-8", "fr_FR.UTF-8", 0), 1);
        assert_eq!(choice_after_reading(&l, "", "de_DE.UTF-8", 1), 0);
    }

    use super::*;

    #[test]
    fn language_read_from_locale() {
        assert_eq!(language_of(&["LANG=fr_FR.UTF-8".into(), "LC_TIME=C.UTF-8".into()]), "fr_FR.UTF-8");
        assert_eq!(language_of(&[]), "");
    }

    /// Regional format (OS gap): read from LC_TIME, else the language; a new language keeps the format; a new format
    /// keeps the language; the format equal to the language writes no variable.
    #[test]
    fn regional_format_read_and_written_beside_the_language() {
        let s = |v: &[&str]| v.iter().map(|e| e.to_string()).collect::<Vec<_>>();
        let only_lang = s(&["LANG=fr_FR.UTF-8"]);
        let both = s(&["LANG=en_US.UTF-8", "LC_MESSAGES=en_US.UTF-8", "LC_TIME=fr_FR.UTF-8", "LC_NUMERIC=fr_FR.UTF-8"]);
        assert_eq!(format_of(&only_lang), "fr_FR.UTF-8", "no LC_TIME: the format follows the language");
        assert_eq!(format_of(&both), "fr_FR.UTF-8");
        assert_eq!(format_of(&[]), "");
        // SetLocale MERGES: a variable to clear is written equal to LANG (locale1 then removes it), never omitted.
        assert_eq!(
            locale_language(&both, "de_DE.UTF-8"),
            s(&["LANG=de_DE.UTF-8", "LC_MESSAGES=de_DE.UTF-8", "LC_TIME=fr_FR.UTF-8", "LC_NUMERIC=fr_FR.UTF-8"]),
            "format kept, LC_MESSAGES cleared by being equal to LANG"
        );
        assert_eq!(locale_language(&only_lang, "en_US.UTF-8"), s(&["LANG=en_US.UTF-8"]));
        assert_eq!(locale_format(&only_lang, "en_GB.UTF-8"), s(&["LANG=fr_FR.UTF-8", "LC_TIME=en_GB.UTF-8", "LC_NUMERIC=en_GB.UTF-8"]));
        assert_eq!(
            locale_format(&both, "en_US.UTF-8"),
            s(&["LANG=en_US.UTF-8", "LC_MESSAGES=en_US.UTF-8", "LC_TIME=en_US.UTF-8", "LC_NUMERIC=en_US.UTF-8"]),
            "format = language: written equal to LANG, so locale1 removes it"
        );
        assert_eq!(locale_format(&both, "de_DE.UTF-8"), s(&["LANG=en_US.UTF-8", "LC_MESSAGES=en_US.UTF-8", "LC_TIME=de_DE.UTF-8", "LC_NUMERIC=de_DE.UTF-8"]));
        // A variable whose name only STARTS like a format one is not a format variable: cleared, not kept.
        assert_eq!(locale_language(&s(&["LANG=C.UTF-8", "LC_TIMEZONE=x"]), "C.UTF-8"), s(&["LANG=C.UTF-8", "LC_TIMEZONE=C.UTF-8"]));
        // Read back after writing: the format asked is the format read.
        assert_eq!(format_of(&locale_format(&only_lang, "en_GB.UTF-8")), "en_GB.UTF-8");
        assert_eq!(format_of(&locale_format(&both, "en_US.UTF-8")), "en_US.UTF-8");
    }

    #[test]
    fn generated_languages_read_from_archive() {
        let a = b"\0\x07garbage\0fr_FR.utf8\0C.utf8\0fr_FR.utf8\0en_US.utf8\0LC_CTYPE\0fr.utf8x\0de_DE@euro.utf8\0";
        assert_eq!(languages_generated(a), ["C.UTF-8", "de_DE@euro.UTF-8", "en_US.UTF-8", "fr_FR.UTF-8"]);
    }

    #[test]
    fn name_table_read_from_header() {
        let mut e = Vec::new();
        for m in [AR_MAGIC, 0, 0, 0, 0, 4096, 42, 0] {
            e.extend_from_slice(&m.to_ne_bytes());
        }
        assert_eq!(table_of_names(&e), Some((4096, 42)));
        e[0] ^= 1;
        assert_eq!(table_of_names(&e), None, "mauvais nombre magique");
        assert_eq!(table_of_names(&[0; 8]), None, "header too short");
    }

    #[test]
    fn language_names_translated() {
        assert_eq!(name_language("fr_FR.UTF-8"), "French (France)");
        assert_eq!(name_language("fr_CA.UTF-8"), "French (Canada)");
        assert_eq!(name_language("en_US.UTF-8"), "English (United States)");
        assert_eq!(name_language("C.UTF-8"), "English (system default)");
        assert_eq!(name_language("de_DE@euro.UTF-8"), "German (Germany)");
        assert_eq!(name_language("xx_YY.UTF-8"), "xx_YY.UTF-8");
    }

    #[test]
    fn names_of_timezone() {
        assert_eq!(name_timezone("Europe/Paris"), "Paris (Europe)");
        assert_eq!(name_timezone("America/Argentina/Buenos_Aires"), "Buenos Aires (America, Argentina)");
        assert_eq!(name_timezone("UTC"), "UTC");
    }

    #[test]
    fn timezone_search_without_case_or_accents_city_first() {
        let f: Vec<String> = ["America/Paramaribo", "Europe/Paris", "Asia/Kolkata", "America/Sao_Paulo", "Europe/Zurich"]
            .iter()
            .map(|s| s.to_string())
            .collect();
        assert_eq!(find_timezones(&f, "PAR"), ["America/Paramaribo", "Europe/Paris"]);
        assert_eq!(find_timezones(&f, "são paulo"), ["America/Sao_Paulo"]);
        assert_eq!(find_timezones(&f, "  "), Vec::<&str>::new());
        assert_eq!(find_timezones(&f, "europe"), ["Europe/Paris", "Europe/Zurich"]);
    }

    #[test]
    fn language_neighbor_runs() {
        assert_eq!(language_neighbor(3, 0, -1), 2);
        assert_eq!(language_neighbor(3, 2, 1), 0);
        assert_eq!(language_neighbor(0, 0, 1), 0);
    }
}
