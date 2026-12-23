use super::*;

fn env<'a>(pairs: &'a [(&'a str, &'a str)]) -> impl Fn(&str) -> Option<String> + 'a {
    move |k| pairs.iter().find(|(n, _)| *n == k).map(|(_, v)| v.to_string())
}

const SHIPPED: &[&str] = &["fr", "pt", "pt_BR"];

/// 🛑 A folder name (`trc!("folder", …)`) has ITS translation, never the label's: « Screenshots » is the label
/// « Captures d'écran » but the folder « Captures » (an apostrophe in every screenshot path otherwise).
#[test]
fn folder_names_never_take_a_label_translation() {
    let c = parse(include_str!("../translations/fr.po")).unwrap();
    assert_eq!(c.get("folder\u{4}Screenshots"), Some("Captures"));
    assert_eq!(c.get("folder\u{4}Screenshot"), Some("Capture"));
    assert_eq!(c.get("folder\u{4}Recordings"), Some("Enregistrements"));
    assert_eq!(c.get("folder\u{4}Recording"), Some("Enregistrement"));
    // The wallpapers folder kept its French name (`~/Images/fonds`, routes 30, 32, 68): never « Fonds d'écran ».
    assert_eq!(c.get("folder\u{4}Wallpapers"), Some("fonds"));
    assert_ne!(c.get("Screenshots"), c.get("folder\u{4}Screenshots"), "the label keeps its own translation");
}

/// The pseudo-language covers EVERY text of the template, bracketed (a cut text loses its `]`), accented
/// (an untranslated text stays plain), 40 % longer, its placeholders untouched, plurals included.
#[test]
fn pseudo_language_covers_every_text() {
    assert_eq!(pseudo("Open {} files"), "[Ópéñ {} fílés ~~~~~]");
    assert_eq!(pseudo("{n} scanner found"), "[{n} sçáññér fóúñd ~~~~~~]");
    // A long text: 40 % longer, padding in breakable words (never one run wider than a window).
    let long = pseudo(&"word ".repeat(40));
    assert!(long.split(' ').all(|w| w.chars().count() <= PSEUDO_WORD + 1), "{long}");
    assert_eq!(long.chars().count(), "[".len() + 200 + 80 + "]".len());
    assert_eq!(pseudo(""), "[]", "an empty text gets no padding");
    let pot = parse(include_str!("../translations/coquille.pot")).unwrap();
    let p = pot.pseudo();
    let table = p.table();
    assert_eq!(table.len(), pot.entries.len(), "every template entry, none dropped");
    assert!(table.len() > 500, "the real template ({} entries)", table.len());
    let placeholders = |s: &str| s.match_indices('{').map(|(i, _)| s[i..].split_inclusive('}').next().unwrap_or("").to_string()).collect::<Vec<_>>();
    for (key, forms) in &table {
        let english = key.rsplit('\u{4}').next().unwrap();
        for f in forms {
            assert!(f.starts_with('[') && f.ends_with(']') && f != english, "{key:?} ⇒ {f:?}");
        }
        assert_eq!(placeholders(&forms[0]), placeholders(english), "{key:?}");
    }
    let plural = pot.entries.iter().find(|(_, e)| e.english_plural.is_some()).map(|(k, _)| k.clone()).unwrap();
    assert_eq!(p.get_plural(&plural, 1).map(|s| s.starts_with('[')), Some(true), "plural form 1 of {plural:?}");
    assert_eq!(p.plural().unwrap().index(1), Some(0));
    assert!(language_from(env(&[("LANG", "fr_FR.UTF-8"), ("LANGUAGE", "qps-ploc")]), &["fr", PSEUDO]) == Some(PSEUDO), "asked by LANGUAGE");
}

#[test]
fn language_follows_gettext_order() {
    let l = |pairs: &[(&str, &str)]| language_from(env(pairs), SHIPPED);
    assert_eq!(l(&[]), None);
    assert_eq!(l(&[("LANG", "fr_FR.UTF-8")]), Some("fr"));
    assert_eq!(l(&[("LANG", "en_US.UTF-8")]), None);
    assert_eq!(l(&[("LANG", "de_DE.UTF-8")]), None, "not shipped = English");
    // ll_CC before ll; a dash spelling is the same tag.
    assert_eq!(l(&[("LANG", "pt_BR.UTF-8")]), Some("pt_BR"));
    assert_eq!(l(&[("LANG", "pt_PT.UTF-8")]), Some("pt"));
    assert_eq!(l(&[("LANG", "fr_FR.UTF-8"), ("LANGUAGE", "pt-BR")]), Some("pt_BR"));
    assert_eq!(l(&[("LANG", "fr_FR.UTF-8@euro")]), Some("fr"));
    // LC_ALL beats LC_MESSAGES beats LANG; an empty variable counts as unset.
    assert_eq!(l(&[("LANG", "en_US.UTF-8"), ("LC_MESSAGES", "fr_FR.UTF-8")]), Some("fr"));
    assert_eq!(l(&[("LC_ALL", "en_US.UTF-8"), ("LC_MESSAGES", "fr_FR.UTF-8")]), None);
    assert_eq!(l(&[("LC_ALL", ""), ("LANG", "fr_FR.UTF-8")]), Some("fr"));
    assert_eq!(l(&[("LANG", ""), ("LANGUAGE", ""), ("LC_ALL", ""), ("LC_MESSAGES", "")]), None, "all blank = a fresh English system");
    // LANGUAGE: first shipped entry wins (English included), ignored under the C locale (gettext).
    assert_eq!(l(&[("LANG", "en_US.UTF-8"), ("LANGUAGE", "de:fr:en")]), Some("fr"));
    assert_eq!(l(&[("LANG", "fr_FR.UTF-8"), ("LANGUAGE", "de:en:fr")]), None);
    assert_eq!(l(&[("LANG", "C"), ("LANGUAGE", "fr")]), None);
    assert_eq!(l(&[("LANG", "C.UTF-8"), ("LANGUAGE", "fr")]), None);
    assert_eq!(l(&[("LANG", "fr_FR.UTF-8"), ("LANGUAGE", "de")]), Some("fr"));
}

#[test]
fn plural_rules_of_real_languages() {
    let forms = |h: &str, ns: &[u64]| -> Vec<Option<usize>> {
        let p = Plural::parse(h).unwrap();
        ns.iter().map(|n| p.index(*n)).collect()
    };
    let ns = [0, 1, 2, 3, 5, 11, 12, 21, 22, 25, 101, 111, 112];
    assert_eq!(forms("nplurals=2; plural=n != 1;", &ns[..4]), [Some(1), Some(0), Some(1), Some(1)]);
    assert_eq!(forms("nplurals=2; plural=(n > 1);", &ns[..4]), [Some(0), Some(0), Some(1), Some(1)]);
    assert_eq!(forms("nplurals=1; plural=0;", &ns[..3]), [Some(0), Some(0), Some(0)]);
    // Russian (gettext manual, "Plural forms").
    let ru = "nplurals=3; plural=(n%10==1 && n%100!=11 ? 0 : n%10>=2 && n%10<=4 && (n%100<10 || n%100>=20) ? 1 : 2);";
    assert_eq!(
        forms(ru, &ns),
        [2, 0, 1, 1, 2, 2, 2, 0, 1, 2, 0, 2, 2].map(Some),
    );
    // Arabic, 6 forms (CLDR).
    let ar = "nplurals=6; plural=n==0 ? 0 : n==1 ? 1 : n==2 ? 2 : n%100>=3 && n%100<=10 ? 3 : n%100>=11 ? 4 : 5;";
    assert_eq!(forms(ar, &[0, 1, 2, 3, 11, 100, 102]), [0, 1, 2, 3, 4, 5, 5].map(Some));
    // Polish uses `!` and nesting.
    let pl = "nplurals=3; plural=(n==1 ? 0 : !(n%10>=2 && n%10<=4) || (n%100>=12 && n%100<=14) ? 2 : 1);";
    assert_eq!(forms(pl, &[1, 2, 5, 12, 22]), [0, 1, 2, 2, 1].map(Some));
    // Past nplurals = the source; division by zero = 0, never a panic.
    assert_eq!(forms("nplurals=2; plural=n;", &[5]), [None]);
    assert_eq!(forms("nplurals=2; plural=n/0 + n%0;", &[5]), [Some(0)]);
}

#[test]
fn plural_errors_are_named() {
    assert!(Plural::parse("plural=n != 1;").unwrap_err().contains("nplurals"));
    assert!(Plural::parse("nplurals=2;").unwrap_err().contains("plural="));
    assert!(Plural::parse("nplurals=2; plural=(n > 1;").unwrap_err().contains("`)`"));
    assert!(Plural::parse("nplurals=2; plural=n ? 1;").unwrap_err().contains("`:`"));
    assert!(Plural::parse("nplurals=2; plural=n > x;").unwrap_err().contains("expected n"));
    assert!(Plural::parse("nplurals=2; plural=n 1;").unwrap_err().contains("unexpected"));
}

const PO: &str = r#"# French translation
msgid ""
msgstr ""
"Content-Type: text/plain; charset=UTF-8\n"
"Plural-Forms: nplurals=2; plural=(n > 1);\n"

#: src/x.rs:1
msgid "Settings"
msgstr "Réglages"

msgid "Tor: the service could not be {}."
msgstr "Tor : le service n'a pas pu être {}."

msgid ""
"A long "
"text"
msgstr ""
"Un long "
"texte \"cité\""

msgid "{} file"
msgid_plural "{} files"
msgstr[0] "{} fichier"
msgstr[1] "{} fichiers"

msgctxt "Page"
msgid "Settings"
msgstr "Réglages (page)"

msgid "Untranslated"
msgstr ""
"#;

#[test]
fn po_parses_every_form() {
    let c = parse(PO).unwrap();
    assert_eq!(c.get("Settings"), Some("Réglages"));
    assert_eq!(c.get("A long text"), Some("Un long texte \"cité\""));
    assert_eq!(c.get("Page\u{4}Settings"), Some("Réglages (page)"));
    assert_eq!(c.get("Untranslated"), None);
    assert_eq!(c.get(""), None, "the header is not an entry");
    assert_eq!(c.get("{} file"), Some("{} fichier"));
    assert_eq!(c.get_plural("{} file", 1), Some("{} fichiers"));
    assert_eq!(c.plural().unwrap().index(2), Some(1), "Plural-Forms read from the header");
    assert_eq!(parse("msgid \"a\"\nmsgstr \"b\"").unwrap().plural().unwrap(), Plural::germanic());
}

#[test]
fn po_errors_are_named() {
    assert!(parse("msgid \"a\nmsgstr \"b\"").unwrap_err().contains("line 1"));
    assert!(parse("msgid \"a\"\nmsgzz \"b\"").unwrap_err().contains("unknown keyword msgzz"));
    assert!(parse("\"orphan\"").unwrap_err().contains("outside an entry"));
    assert!(parse("msgid \"a\\q\"\nmsgstr \"\"").unwrap_err().contains("unknown escape"));
}

fn compile(code: &'static str, po: &str) -> Compiled {
    let leak = |t: String| -> &'static str { Box::leak(t.into_boxed_str()) };
    let c = parse(po).unwrap();
    let entries: Vec<(&'static str, &'static [&'static str])> = c
        .table()
        .into_iter()
        .map(|(k, f)| (leak(k), &*Box::leak(f.into_iter().map(leak).collect::<Vec<_>>().into_boxed_slice())))
        .collect();
    Compiled { code, plural: leak(c.plural_rule()), entries: Box::leak(entries.into_boxed_slice()) }
}

#[test]
fn compiled_table_is_sorted_and_complete() {
    let t = parse(PO).unwrap().table();
    assert!(t.windows(2).all(|w| w[0].0 < w[1].0), "binary search needs a sorted table");
    assert!(t.iter().all(|(k, _)| k != "Untranslated" && !k.is_empty()), "no untranslated entry, no header");
    assert_eq!(t.iter().find(|(k, _)| k == "{} file").unwrap().1, ["{} fichier", "{} fichiers"]);
}

#[test]
fn session_translates_and_falls_back_to_english() {
    let shipped: Shipped = Box::leak(vec![compile("fr", PO)].into_boxed_slice());
    let (fr, problem) = Session::choose(env(&[("LANG", "fr_FR.UTF-8")]), shipped);
    assert_eq!((fr.code(), problem), ("fr", None));
    assert_eq!(fr.translate("Settings"), "Réglages");
    assert_eq!(fr.translate("Page\u{4}Settings"), "Réglages (page)");
    assert_eq!(fr.translate("Untranslated"), "Untranslated");
    assert_eq!(fr.translate("Unknown"), "Unknown");
    assert_eq!(fr.translate_plural("{} file", "{} files", 0), "{} fichier");
    assert_eq!(fr.translate_plural("{} file", "{} files", 2), "{} fichiers");
    assert_eq!(fr.translate_plural("{} dir", "{} dirs", 2), "{} dirs");
    let (en, _) = Session::choose(env(&[("LANG", "en_GB.UTF-8")]), shipped);
    assert_eq!((en.code(), en.translate("Settings")), ("", "Settings"));
    assert_eq!(en.translate_plural("{} file", "{} files", 0), "{} files");
    assert_eq!(en.translate_plural("{} file", "{} files", 1), "{} file");
    // A rule that does not parse: English, and the reason said.
    let broken: Shipped = Box::leak(vec![Compiled { code: "fr", plural: "plural=x", entries: &[] }].into_boxed_slice());
    let (en, problem) = Session::choose(env(&[("LANG", "fr_FR.UTF-8")]), broken);
    assert_eq!(en.code(), "");
    assert!(problem.unwrap().contains("translations/fr.po"));
}

/// LIVE switch (Settings > Date and language): the session follows the new LANG without restart; same language ⇒
/// nothing; a session is built ONCE per language (a text handed out before a switch stays valid). The ONLY test of
/// this binary touching the process session.
#[test]
fn language_switched_live() {
    let shipped: Shipped = Box::leak(vec![compile("fr", PO)].into_boxed_slice());
    install(shipped);
    let before = translate("Settings");
    let fr = switch("fr_FR.UTF-8").expect("French chosen");
    assert_eq!((fr.code(), current_code(), translate("Settings")), ("fr", "fr", "Réglages"));
    assert!(switch("fr_FR.UTF-8").is_none(), "same language: nothing to redo");
    let en = switch("en_US.UTF-8").expect("English chosen");
    assert_eq!((en.code(), translate("Settings"), before), ("", "Settings", "Settings"));
    let again = switch("fr_FR.UTF-8").expect("French again");
    assert!(std::ptr::eq(fr, again), "one session per language, never rebuilt");
    install(shipped);
    assert_eq!(current_code(), "fr", "a 2nd install changes nothing");
}

/// Counts grouped by three with the regional separator; none (POSIX) ⇒ plain digits.
#[test]
fn counts_grouped_by_the_regional_separator() {
    assert_eq!(group(1_234_567, ","), "1,234,567");
    assert_eq!(group(1_000, "\u{202f}"), "1\u{202f}000");
    assert_eq!(group(999, ","), "999");
    assert_eq!(group(100_000, "."), "100.000");
    assert_eq!(group(0, ","), "0");
    assert_eq!(group(1_234, ""), "1234");
    assert_eq!(fill("{} files", &[&Count(42)]), "42 files");
}

#[test]
fn fill_follows_slint_syntax() {
    assert_eq!(fill("{} of {}", &[&1, &"two"]), "1 of two");
    assert_eq!(fill("{1} before {0}", &[&"a", &"b"]), "b before a");
    assert_eq!(fill("{{literal}} {}", &[&5]), "{literal} 5");
    assert_eq!(fill("missing {} {}", &[&1]), "missing 1 {}");
    assert_eq!(fill("no placeholder", &[]), "no placeholder");
    assert_eq!(fill("lone } and {", &[]), "lone } and {");
}
