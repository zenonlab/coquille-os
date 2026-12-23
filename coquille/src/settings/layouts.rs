//! Settings > Mouse and keyboard: EVERY keyboard layout of the system (23/12/2026: 8 were offered out of ~600).
//!
//! 🛑 NO list of keyboards here (operator, 09/12): the layouts, their variants (BEPO, Dvorak…) and their names come from
//! xkeyboard-config, their translation from ITS OWN catalogue (`xkeyboard-config.mo`), never from our .po files.
//! A layout is written the XKB way: `fr`, `fr(bepo)`. Read at the entry of the page, dropped when Settings closes.
//! PURE functions; the two files are read by `offered` alone.

use super::date::fold;

const LIST: &str = "/usr/share/X11/xkb/rules/evdev.lst";
/// Search results shown at once.
pub const RESULTS: usize = 8;
/// Moves between the two layouts of a keyboard without Latin letters: Windows' own gesture, the installer's too.
pub const TOGGLE: &str = "grp:alt_shift_toggle";

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Layout {
    pub id: String,
    pub name: String,
}

/// A layout chosen here. `latin` false = it types no « a » (Russian, Greek…): written with US in front, both reached by
/// Alt+Shift, otherwise neither a password nor a command could be typed any more.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Chosen {
    pub id: String,
    pub latin: bool,
}

impl Chosen {
    /// The three XKB values: layout, variant, options (empty = nothing to say).
    pub fn xkb(&self) -> (String, String, &'static str) {
        let (code, variant) = split(&self.id);
        if self.latin {
            return (code.into(), variant.into(), "");
        }
        (format!("us,{code}"), if variant.is_empty() { String::new() } else { format!(",{variant}") }, TOGGLE)
    }
}

/// `fr(bepo)` ⇒ (`fr`, `bepo`); `fr` ⇒ (`fr`, ``).
pub fn split(id: &str) -> (&str, &str) {
    id.strip_suffix(')').and_then(|r| r.split_once('(')).unwrap_or((id, ""))
}

fn word(s: &str) -> bool {
    !s.is_empty() && s.chars().all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
}

/// The layout in use from XKB's own values: the LAST of a list (`us,ru` = Russian with US to type passwords).
/// Empty = nothing said, or something that is not a layout.
pub fn id_of(layout: &str, variant: &str) -> String {
    let last = |s: &str| s.rsplit(',').next().unwrap_or("").to_string();
    match (last(layout), last(variant)) {
        (l, _) if !word(&l) => String::new(),
        (l, v) if word(&v) => format!("{l}({v})"),
        (l, _) => l,
    }
}

/// XKB's values ⇒ GNOME's `input-sources`, the ONLY place squeekboard reads its layout from (24/12/2026: empty, so it
/// showed QWERTY to a French PC). The user's own layout (the LAST of the list) first, US beside it reached by the globe key.
/// `None` = nothing said: whatever is there stays.
pub fn sources(layout: &str, variant: &str) -> Option<String> {
    let variants: Vec<&str> = variant.split(',').collect();
    let mut all: Vec<String> = layout.split(',').enumerate().filter(|(_, l)| word(l)).map(|(i, l)| match variants.get(i) {
        Some(v) if word(v) => format!("('xkb', '{l}+{v}')"),
        _ => format!("('xkb', '{l}')"),
    }).collect();
    all.reverse();
    (!all.is_empty()).then(|| format!("[{}]", all.join(", ")))
}

/// Layout the login screen has (`/usr/lib/coquille/pc.lua` reads the same facts): XKB values, else the first word of the
/// console keymap (`fr-latin1` ⇒ `fr`).
pub fn login(layout: &str, variant: &str, keymap: &str) -> String {
    match id_of(layout, variant) {
        s if s.is_empty() => keymap.chars().take_while(char::is_ascii_lowercase).collect(),
        s => s,
    }
}

/// `evdev.lst` ⇒ every layout then every variant, sorted by the name shown.
pub fn parse(list: &str, translate: impl Fn(&str) -> Option<String>) -> Vec<Layout> {
    let shown = |english: &str| translate(english).unwrap_or_else(|| english.to_string());
    let (mut section, mut all) = ("", Vec::new());
    for l in list.lines() {
        if let Some(s) = l.strip_prefix("! ") {
            section = s.trim();
            continue;
        }
        let Some((code, rest)) = l.trim().split_once(char::is_whitespace) else { continue };
        let rest = rest.trim();
        match section {
            "layout" if word(code) => all.push(Layout { id: code.into(), name: shown(rest) }),
            "variant" => {
                if let Some((of, name)) = rest.split_once(": ").filter(|(of, _)| word(of) && word(code)) {
                    all.push(Layout { id: format!("{of}({code})"), name: shown(name) });
                }
            }
            _ => {}
        }
    }
    all.sort_by_cached_key(|l| (fold(&l.name), l.id.clone()));
    all
}

/// Translation of `english` in a gettext catalogue (.mo, little-endian: every machine we run on). Damaged = none.
pub fn mo_find<'a>(mo: &'a [u8], english: &str) -> Option<&'a str> {
    let u = |at: usize| Some(u32::from_le_bytes(mo.get(at..at.checked_add(4)?)?.try_into().ok()?) as usize);
    if u(0)? != 0x9504_12de {
        return None;
    }
    let (count, originals, translations) = (u(8)?, u(12)?, u(16)?);
    let text = |table: usize, i: usize| {
        let at = table.checked_add(i.checked_mul(8)?)?;
        let (size, from) = (u(at)?, u(at.checked_add(4)?)?);
        std::str::from_utf8(mo.get(from..from.checked_add(size)?)?).ok()
    };
    // The originals are sorted (gettext manual, « The Format of GNU MO Files »).
    let (mut lo, mut hi) = (0, count);
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        match text(originals, mid)?.cmp(english) {
            std::cmp::Ordering::Less => lo = mid + 1,
            std::cmp::Ordering::Greater => hi = mid,
            std::cmp::Ordering::Equal => return text(translations, mid).filter(|t| !t.is_empty()),
        }
    }
    None
}

/// Every layout of this machine, named in the language of the desktop.
pub fn offered() -> Vec<Layout> {
    let list = std::fs::read_to_string(LIST).unwrap_or_else(|e| {
        eprintln!("coquille: settings: keyboard layouts unreadable ({LIST}): {e}");
        String::new()
    });
    let mo = std::fs::read(format!("/usr/share/locale/{}/LC_MESSAGES/xkeyboard-config.mo", crate::i18n::current_code())).unwrap_or_default();
    parse(&list, |e| mo_find(&mo, e).map(str::to_string))
}

/// Layouts holding every word of the search (case and accents ignored), or named by their code; the ones whose name
/// starts with it first. Empty search ⇒ nothing (the page shows the layout in use).
pub fn find<'a>(all: &'a [Layout], search: &str) -> Vec<&'a Layout> {
    let r = fold(search.trim());
    if r.is_empty() {
        return Vec::new();
    }
    let mut v: Vec<(u8, &Layout)> = all
        .iter()
        .filter_map(|l| {
            let name = fold(&l.name);
            let rank = if name == r || l.id == r { 0 } else if name.starts_with(&r) { 1 } else { 2 };
            (rank == 0 || r.split_whitespace().all(|w| name.contains(w))).then_some((rank, l))
        })
        .collect();
    v.sort_by_key(|(rank, _)| *rank);
    v.into_iter().take(RESULTS).map(|(_, l)| l).collect()
}

/// Name shown for a layout; its code when the list does not hold it.
pub fn name(all: &[Layout], id: &str) -> String {
    all.iter().find(|l| l.id == id).map_or_else(|| id.to_string(), |l| l.name.clone())
}

#[cfg(test)]
mod tests {
    use super::*;

    const LST: &str = "! model\n  pc86            Generic 86-key PC\n\n! layout\n  fr              French\n  us              English (US)\n  ru              Russian\n\n! variant\n  bepo            fr: French (BEPO)\n  dvorak          us: English (Dvorak)\n  bad;name        us: Never offered\n\n! option\n  grp             Switching to another layout\n";

    #[test]
    fn the_on_screen_keyboard_gets_the_pcs_layout() {
        let s = |l, v| sources(l, v).unwrap_or_default();
        assert_eq!(s("fr", ""), "[('xkb', 'fr')]");
        assert_eq!(s("fr", "bepo"), "[('xkb', 'fr+bepo')]");
        assert_eq!(s("us,ru", ",phonetic"), "[('xkb', 'ru+phonetic'), ('xkb', 'us')]", "the user's own layout first");
        assert_eq!(sources("", ""), None, "nothing said, nothing written");
        assert_eq!(s("fr')", "x"), "", "never a quote slipped into the value");
    }

    #[test]
    fn every_layout_and_variant_is_offered_and_found() {
        let all = parse(LST, |e| (e == "French").then(|| "Français".to_string()));
        let ids: Vec<&str> = all.iter().map(|l| l.id.as_str()).collect();
        assert_eq!(ids, ["us(dvorak)", "us", "fr", "fr(bepo)", "ru"], "models, options and strange names left out, sorted by name");
        assert_eq!((name(&all, "fr").as_str(), name(&all, "fr(bepo)").as_str(), name(&all, "xx").as_str()), ("Français", "French (BEPO)", "xx"));
        let found = |s: &str| find(&all, s).into_iter().map(|l| l.id.as_str()).collect::<Vec<_>>();
        assert_eq!(found("francais"), ["fr"], "accents ignored");
        assert_eq!(found("bepo"), ["fr(bepo)"]);
        assert_eq!(found("dvorak english"), ["us(dvorak)"], "words in any order");
        assert_eq!(found("us"), ["us", "ru"], "the code asked comes first");
        assert_eq!(found("english"), ["us(dvorak)", "us"]);
        assert!(found("  ").is_empty() && found("zzz").is_empty());
        let many: Vec<Layout> = (0..20).map(|i| Layout { id: format!("a{i}"), name: format!("Same {i}") }).collect();
        assert_eq!(find(&many, "same").len(), RESULTS);
    }

    #[test]
    fn layouts_are_read_and_written_the_xkb_way() {
        assert_eq!((split("fr(bepo)"), split("fr")), (("fr", "bepo"), ("fr", "")));
        assert_eq!((id_of("fr", "bepo"), id_of("us,ru", ""), id_of("us,ru", ",phonetic")), ("fr(bepo)".into(), "ru".to_string(), "ru(phonetic)".to_string()));
        assert_eq!((id_of("", "bepo"), id_of("fr\"", "")), (String::new(), String::new()));
        assert_eq!((login("", "", "fr-latin1"), login("de", "nodeadkeys", "fr")), ("fr".to_string(), "de(nodeadkeys)".to_string()));
        let c = |id: &str, latin| Chosen { id: id.into(), latin }.xkb();
        assert_eq!(c("fr(bepo)", true), ("fr".into(), "bepo".into(), ""));
        assert_eq!(c("ru", false), ("us,ru".into(), String::new(), TOGGLE));
        assert_eq!(c("ru(phonetic)", false), ("us,ru".into(), ",phonetic".into(), TOGGLE));
    }

    /// Catalogue built by hand on the documented format: magic, revision, count, two tables of (size, offset).
    #[test]
    fn names_come_from_the_systems_own_catalogue() {
        let pairs = [("", "header"), ("French", "Français"), ("German", ""), ("Greek", "Grec")];
        let (mut head, mut texts) = (Vec::new(), Vec::new());
        for n in [0x9504_12de_u32, 0, 4, 28, 60, 0, 0] {
            head.extend(n.to_le_bytes());
        }
        for side in [0, 1] {
            for p in pairs {
                let t = if side == 0 { p.0 } else { p.1 };
                head.extend((t.len() as u32).to_le_bytes());
                head.extend((92 + texts.len() as u32).to_le_bytes());
                texts.extend(t.as_bytes());
                texts.push(0);
            }
        }
        head.extend(texts);
        assert_eq!((mo_find(&head, "French"), mo_find(&head, "Greek")), (Some("Français"), Some("Grec")));
        assert_eq!((mo_find(&head, "German"), mo_find(&head, "Zulu"), mo_find(&head, "Abc")), (None, None, None), "untranslated or absent");
        assert_eq!((mo_find(&head[..40], "French"), mo_find(b"text", "French"), mo_find(&[], "French")), (None, None, None), "damaged: none, never a panic");
    }
}
