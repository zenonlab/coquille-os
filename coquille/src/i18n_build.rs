//! Build script of the binary: the ONE catalogue per language (`translations/<code>.po`, src/i18n.rs) compiled in.
//!
//! - Slint's `@tr` texts are NOT bundled by Slint: they ask the same table at run time (`bridge::Translator`, through
//!   src/slint_tr.rs). 🛑 Slint's bundling ignored SLINT_BUNDLE_TRANSLATIONS without i-slint-compiler's
//!   `bundle-translations` (05/12/2026: every screen English under a French session), and that feature drags ~10 host
//!   crates and a catalogue copy per interface crate.
//! - The root crate includes `languages.rs`: every language COMPILED into a sorted table (`coquille_i18n::Compiled`,
//!   parsed HERE by the same parser as src/i18n.rs, included below) handed to `coquille_i18n::install`. No parse at
//!   start, no heap copy: a text costs memory only when shown. A catalogue edit rebuilds the binary alone, never an
//!   interface crate nor the socle.
//! - A catalogue that does not parse, or whose Plural-Forms does not, FAILS THE BUILD naming the file and the line.
//! - 🛑 NEVER a per-crate or per-screen catalogue, NEVER a language listed in code: a language is its file. Adding
//!   one = dropping `translations/<code>.po` (gettext code: `de`, `pt_BR`) and its emoji list (guard 08). The
//!   pseudo-language `qps_ploc` (i18n::PSEUDO) is compiled here from coquille.pot, never a file.
//! - Directory read from COQUILLE_TRANSLATIONS (.cargo/config.toml): missing or holding no catalogue = build
//!   error naming it, never an English-only build in silence.

use std::fmt::Write as _;
use std::path::PathBuf;

// The runtime door itself: one parser, one plural evaluator, never a copy.
#[path = "i18n.rs"]
#[allow(dead_code, unused_macros)]
mod i18n;

fn main() {
    println!("cargo:rerun-if-env-changed=COQUILLE_TRANSLATIONS");
    let dir = PathBuf::from(std::env::var("COQUILLE_TRANSLATIONS").expect("COQUILLE_TRANSLATIONS unset (.cargo/config.toml)"));
    // A directory: cargo rescans every file in it.
    println!("cargo:rerun-if-changed={}", dir.display());
    let out = PathBuf::from(std::env::var("OUT_DIR").expect("OUT_DIR"));
    let mut catalogues: Vec<(String, PathBuf)> = std::fs::read_dir(&dir)
        .unwrap_or_else(|e| panic!("{}: {e}", dir.display()))
        .filter_map(|e| e.ok().map(|e| e.path()))
        .filter(|p| p.extension().is_some_and(|x| x == "po"))
        .filter_map(|p| Some((p.file_stem()?.to_str()?.to_owned(), p)))
        .collect();
    catalogues.sort();
    assert!(!catalogues.is_empty(), "{}: no <code>.po catalogue", dir.display());

    let mut table = String::from("&[\n");
    let mut compile = |code: &str, catalog: &i18n::Catalog, origin: &std::path::Path| {
        let rule = catalog.plural_rule();
        i18n::Plural::parse(&rule).unwrap_or_else(|e| panic!("{}: {e}", origin.display()));
        write!(table, "    coquille_foundation::i18n::Compiled {{ code: {code:?}, plural: {rule:?}, entries: &[\n").unwrap();
        for (key, forms) in catalog.table() {
            writeln!(table, "        ({key:?}, &{forms:?}),").unwrap();
        }
        table.push_str("    ] },\n");
    };
    let read = |p: &std::path::Path| {
        let text = std::fs::read_to_string(p).unwrap_or_else(|e| panic!("{}: {e}", p.display()));
        i18n::parse(&text).unwrap_or_else(|e| panic!("{}: {e}", p.display()))
    };
    for (code, po) in &catalogues {
        compile(code, &read(po), po);
    }
    // The pseudo-language (i18n::PSEUDO), from the template: every text of the shell, none forgotten.
    let pot = dir.join("coquille.pot");
    compile(i18n::PSEUDO, &read(&pot).pseudo(), &pot);
    table.push_str("]\n");
    std::fs::write(out.join("languages.rs"), table).expect("languages.rs");
}
