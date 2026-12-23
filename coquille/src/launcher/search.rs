//! File search the Spotlight way (PURE, tested): index of the NAMES of the home folder by plocate, built ON
//! DEMAND (launcher opening, index absent or older than `AGE_MAX`), queried at each keystroke.
//! Manuals read on 30/11/2026 in the official plocate 1.1.25 package: `updatedb -U <root> -o <file> -l 0`
//! (index of a subtree, without visibility check: PERSONAL index), `-n` (pruned names); `plocate -d <index>
//! -i -e -b -l <n> <words...>` (all the words, on the name only, files still present).
//! Pareto rule (30/11): tracker3/localsearch = permanent daemon + continuous writes (file contents);
//! `find` at each keystroke = the whole folder walked at each letter; plocate = 0 at rest, answer in ms. Kept.
//! 🛑 Nothing at rest: no systemd timer (`plocate-updatedb.timer` NEVER enabled), index rebuilt only
//!    when the launcher opens; hidden folders (`.config`, `.local`...) never shown.

use std::path::Path;
use std::time::Duration;

use super::recent::{self, Recent};

/// Age beyond which the index is rebuilt when the launcher opens. 🛑 10 s, NEVER an hour (30/11/2026, real
/// use in the VM: a file created 40 s earlier was NOT FOUND, 1 h index). updatedb reuses the old index
/// and reads only the changed folders (plocate 1.1.25 updatedb(8) manual: « its data is reused to avoid
/// rereading directories that have not changed »): 80 to 116 ms measured for 930 files. The 10 s only avoid
/// a rebuild per opening when one opens and closes in a row.
pub const AGE_MAX: Duration = Duration::from_secs(10);
/// Results asked from plocate (filtered afterwards: hidden ones removed) and shown at most.
const REQUEST: &str = "60";
pub const SHOWN: usize = 8;
/// Folders never indexed (bulky, without the user's files).
const PRUNED: &str = ".git .cache node_modules .cargo .rustup target";

pub fn index_stale(age: Option<Duration>) -> bool {
    age.is_none_or(|a| a > AGE_MAX)
}

/// An index build just ended: is the typed text searched again? Yes, unless files are already listed AND the user has
/// moved the choice: the list must not shift under their hand (Return would open another file).
pub fn again(found: usize, chosen: usize) -> bool {
    found == 0 || chosen == 0
}

pub fn build(custom: &str, index: &str) -> Vec<String> {
    ["updatedb", "-l", "0", "-U", custom, "-o", index, "-n", PRUNED].map(String::from).to_vec()
}

/// Search command, `None` if the query is too short (less than 2 useful characters): nothing started.
pub fn find(index: &str, request: &str) -> Option<Vec<String>> {
    let words: Vec<&str> = request.split_whitespace().collect();
    if words.iter().map(|m| m.chars().count()).sum::<usize>() < 2 {
        return None;
    }
    let mut a: Vec<String> = ["plocate", "-d", index, "-i", "-e", "-b", "-l", REQUEST].map(String::from).to_vec();
    a.extend(words.into_iter().map(String::from));
    Some(a)
}

/// plocate's output (one path per line) ⇒ files that can be shown: under the home folder, no hidden component,
/// without duplicates, capped.
pub fn parse(output: &[u8], custom: &Path) -> Vec<Recent> {
    let mut v: Vec<Recent> = Vec::new();
    for l in String::from_utf8_lossy(output).lines() {
        let p = Path::new(l);
        let Ok(rel) = p.strip_prefix(custom) else { continue };
        if rel.as_os_str().is_empty() || rel.components().any(|c| c.as_os_str().to_string_lossy().starts_with('.')) {
            continue;
        }
        if v.iter().any(|f| f.path == p) {
            continue;
        }
        if let Some(f) = recent::file(p.to_path_buf(), Some(custom)) {
            v.push(f);
        }
        if v.len() >= SHOWN {
            break;
        }
    }
    v
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Red if text typed during the first build stayed unsearched, or if the list moved under a choice already made.
    #[test]
    fn a_finished_index_searches_again_unless_the_choice_moved() {
        assert!(again(0, 0) && again(0, 2), "nothing found yet: the typed text was never searched");
        assert!(again(5, 0), "a file created since the old index appears");
        assert!(!again(5, 1), "the user already chose a line");
    }

    #[test]
    fn commands() {
        assert!(index_stale(None));
        assert!(index_stale(Some(AGE_MAX + Duration::from_secs(1))));
        assert!(!index_stale(Some(Duration::from_secs(5))));
        // A file created a minute ago MUST be findable at the next opening (fault of 30/11: 1 h).
        assert!(index_stale(Some(Duration::from_secs(60))));
        assert_eq!(build("/home/a", "/home/a/.cache/coquille/fichiers.db")[..5], ["updatedb", "-l", "0", "-U", "/home/a"]);
        assert_eq!(find("i.db", "d"), None);
        assert_eq!(find("i.db", "   "), None);
        let c = find("i.db", "devis  été").unwrap();
        assert_eq!(c[c.len() - 2..], ["devis", "été"]);
        assert!(c.contains(&"-b".to_string()) && c.contains(&"-e".to_string()));
    }

    #[test]
    fn output_read() {
        let s = b"/home/a/Documents/devis.pdf\n/home/a/.config/devis.txt\n/home/a/Documents/devis.pdf\n/autre/devis\n/home/a/devis-2.odt\n";
        let v = parse(s, Path::new("/home/a"));
        assert_eq!(v.iter().map(|f| (f.name.as_str(), f.folder.as_str())).collect::<Vec<_>>(), [("devis.pdf", "~/Documents"), ("devis-2.odt", "~")]);
        let many: String = (0..20).map(|i| format!("/home/a/f{i}\n")).collect();
        assert_eq!(parse(many.as_bytes(), Path::new("/home/a")).len(), SHOWN);
    }
}
