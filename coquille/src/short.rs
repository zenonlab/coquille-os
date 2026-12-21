//! EVERY word of the `coquille` binary (`coquille <word>`): ONE table in main.rs (`WORDS`), ONE decision here.
//! ⚠️ OBLIGATORY: a new word is a LINE of that table, NEVER an `if` in main.rs. A branch of the binary cannot be
//! proven by the mutation (assay selects every test for main.rs and refuses to guess, 13/12/2026); this decision is
//! tested here, and a table line carries no operator to break.
//! ⚠️ NEVER start the desktop on an unknown word. Paid on 14/12/2026: an older program (the VM's package under the
//! bench's) got `coquille sante` from coquille-sante.service, started a SECOND full shell that took the bus name, and
//! the real coquille could never come back (« a coquille already runs on this session »). A newer unit asking an
//! older program a new word is exactly what a package update does. Guard tests/statique/148-mots-coquille.sh: every
//! shipped `coquille <word>` (units, scripts, Lua, Rust) must be a word of the table.

/// What a word starts.
#[derive(Clone, Copy)]
pub enum Entry {
    /// A short process (timer, service, script): the binary exits with its code.
    Exit(fn() -> i32),
    /// A short process that reads the arguments after its word.
    Args(fn(&[String]) -> i32),
    /// The login screen (its piece alone, never the desktop).
    Home,
}

/// A word of the binary and what it starts.
pub type Word = (&'static str, Entry);

/// The decision for one command line.
#[derive(Clone, Copy)]
pub enum Route {
    Exit(fn() -> i32),
    Args(fn(&[String]) -> i32),
    Home,
    /// No argument: the desktop.
    Desktop,
    /// A word the table does not hold: refused with `CODE_UNKNOWN_WORD`.
    Unknown,
}

/// Exit code of a word the binary does not know (14/12/2026).
pub const CODE_UNKNOWN_WORD: i32 = 2;

/// The route of the first argument: its EXACT word in `table`, the desktop without one, refused otherwise.
pub fn route(table: &[Word], first: Option<&str>) -> Route {
    let Some(first) = first else { return Route::Desktop };
    match table.iter().find(|(word, _)| *word == first) {
        Some((_, Entry::Exit(f))) => Route::Exit(*f),
        Some((_, Entry::Args(f))) => Route::Args(*f),
        Some((_, Entry::Home)) => Route::Home,
        None => Route::Unknown,
    }
}

#[cfg(test)]
mod tests {
    use super::{route, Entry, Route};

    fn one() -> i32 {
        1
    }
    fn two() -> i32 {
        2
    }
    fn count(a: &[String]) -> i32 {
        a.len() as i32
    }
    const T: &[super::Word] = &[("sante", Entry::Exit(one)), ("maj-auto", Entry::Exit(two)), ("ordi", Entry::Args(count)), ("accueil", Entry::Home)];

    #[test]
    fn a_word_is_found_by_its_exact_name_only() {
        assert!(matches!(route(T, Some("maj-auto")), Route::Exit(f) if f() == 2));
        assert!(matches!(route(T, Some("sante")), Route::Exit(f) if f() == 1));
        assert!(matches!(route(T, Some("ordi")), Route::Args(f) if f(&["a".into(), "b".into()]) == 2));
        assert!(matches!(route(T, Some("accueil")), Route::Home), "the login screen, never the desktop");
        assert!(matches!(route(T, Some("sant")), Route::Unknown), "a prefix is not the word");
    }

    #[test]
    fn an_unknown_word_never_starts_the_desktop() {
        assert!(matches!(route(T, Some("inconnu")), Route::Unknown));
        assert!(matches!(route(T, Some("")), Route::Unknown), "an empty word is a word");
        assert!(matches!(route(T, None), Route::Desktop), "no argument: the desktop");
        assert!(matches!(route(&[], Some("sante")), Route::Unknown), "an older table that lacks a newer word");
        assert_ne!(super::CODE_UNKNOWN_WORD, 0, "a refusal is never a success");
    }
}
