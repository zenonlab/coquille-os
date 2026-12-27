//! Words of the LOCK SCREEN (hyprlock) in the session's language. hyprlock.conf is generated for everybody
//! (theme/hyprlock.modele) and carries no translation: it reads these two words from `hyprlock-words.conf`, written here
//! once the desktop is up and again when the language changes. Paid 27/12/2026: « Mot de passe » on every PC.
//! 🛑 ONE writer, and only when a word changes: nothing is written at an ordinary start.

/// Beside hyprlock.conf, which names it (`source =`, test `hyprlock_reads_these_words`).
const FILE: &str = "hypr/hyprlock-words.conf";
const HEADER: &str = "# Written by the coquille (src/lock_screen.rs): words of the lock screen in the session's language.\n";

/// The file's content. PURE. hyprlang reads `#` (comment) and `$` (variable), Pango `<` and `&` (markup): never from a word.
fn content(password: &str, wrong: &str) -> String {
    let plain = |t: &str| t.chars().filter(|c| !matches!(c, '#' | '$' | '<' | '&' | '\n')).collect::<String>();
    let mut file = String::from(HEADER);
    for (name, word) in [("password", password), ("wrong", wrong)] {
        file += &format!("${name} = {}\n", plain(word));
    }
    file
}

/// Writes the words of the CURRENT language if they are not there yet. A failure goes to the journal: the lock screen
/// keeps its previous words, or English.
pub fn write_words() {
    let Some(c) = crate::xdg::config() else { return };
    let (path, new) = (c.join(FILE), content(&crate::tr!("Password"), &crate::tr!("Incorrect password.")));
    if std::fs::read_to_string(&path).is_ok_and(|t| t == new) {
        return;
    }
    if let Err(e) = crate::files::write_atomic(&path, new.as_bytes()) {
        eprintln!("coquille: lock screen words not written: {e}");
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_word_never_breaks_the_file() {
        let t = content("Mot de passe", "a#b$c<d&e\nf");
        assert!(t.ends_with("$password = Mot de passe\n$wrong = abcdef\n"), "{t}");
    }

    /// hyprlock.conf reads this very file, gives both words an English value first, and shows them.
    #[test]
    fn hyprlock_reads_these_words() {
        let conf = std::fs::read_to_string(crate::preview_memory::repo().join("hyprlock.conf")).unwrap();
        let at = |l: &str| conf.lines().position(|x| x.trim() == l).unwrap_or_else(|| panic!("missing: {l}"));
        let source = at(&format!("source = ~/.config/{FILE}"));
        for (word, english, shown) in [("password", "Password", "placeholder_text"), ("wrong", "Incorrect password.", "fail_text")] {
            assert!(at(&format!("${word} = {english}")) < source && source < at(&format!("{shown} = ${word}")), "{word}");
            assert!(content("x", "y").contains(&format!("\n${word} = ")));
        }
    }
}
