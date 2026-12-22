//! PACMAN'S LOCAL DATABASE, ONE READER (22/12/2026: Settings > Applications AND the automatic update each walked it).
//! `/var/lib/pacman/local/<name-version-release>/files`: what is installed and which files each package laid.
//! 🛑 Read on demand (a section opened, an update finished), never at rest; one package's list in memory at a time.

use std::path::Path;

const LOCAL: &str = "/var/lib/pacman/local";

/// A package name pacman accepts. 🛑 Every name given to pacman MUST pass here (a name starting with `-` would be an option).
pub fn name_valid(n: &str) -> bool {
    !n.is_empty() && !n.starts_with(['-', '.']) && n.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b"@._+-".contains(&b))
}

/// Package name from its folder in the local database (`gimp-3.2.8-2` ⇒ `gimp`): version and release removed.
fn name_of_folder(d: &str) -> Option<&str> {
    let i = d.rfind('-')?;
    let j = d[..i].rfind('-')?;
    Some(&d[..j]).filter(|n| name_valid(n))
}

/// The installed packages `wanted` keeps: (name, text of its `files`). An unreadable package is skipped.
pub fn installed(wanted: impl Fn(&str) -> bool) -> impl Iterator<Item = (String, String)> {
    installed_in(Path::new(LOCAL), wanted)
}

fn installed_in(base: &Path, wanted: impl Fn(&str) -> bool) -> impl Iterator<Item = (String, String)> {
    std::fs::read_dir(base).into_iter().flatten().flatten().filter_map(move |d| {
        let folder = d.file_name().to_string_lossy().into_owned();
        let name = name_of_folder(&folder).filter(|n| wanted(n))?;
        Some((name.to_string(), std::fs::read_to_string(d.path().join("files")).ok()?))
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn package_names_and_their_folders() {
        assert!(name_valid("gimp") && name_valid("libc++") && name_valid("python-pip"));
        assert!(!name_valid("-rf") && !name_valid("") && !name_valid("a b") && !name_valid("A"));
        assert_eq!(name_of_folder("gimp-3.2.8-2"), Some("gimp"));
        assert_eq!(name_of_folder("python-pip-25.1-1"), Some("python-pip"));
        assert_eq!(name_of_folder("x"), None);
        assert_eq!(name_of_folder("ALPM_DB_VERSION"), None, "a file of the database is no package");
    }

    #[test]
    fn only_the_wanted_packages_are_read() {
        let base = std::env::temp_dir().join(format!("coquille-pacman-{}", std::process::id()));
        for (d, files) in [("gimp-3.2.8-2", Some("usr/bin/gimp")), ("foot-1.2-1", Some("usr/bin/foot")), ("broken-1-1", None)] {
            std::fs::create_dir_all(base.join(d)).unwrap();
            if let Some(f) = files {
                std::fs::write(base.join(d).join("files"), f).unwrap();
            }
        }
        std::fs::write(base.join("ALPM_DB_VERSION"), "9").unwrap();
        let mut all: Vec<_> = installed_in(&base, |_| true).collect();
        all.sort();
        let some: Vec<_> = installed_in(&base, |n| n == "foot").collect();
        std::fs::remove_dir_all(&base).unwrap();
        assert_eq!(all, [("foot".into(), "usr/bin/foot".into()), ("gimp".into(), "usr/bin/gimp".into())] as [(String, String); 2]);
        assert_eq!(some, [("foot".into(), "usr/bin/foot".into())] as [(String, String); 1]);
        assert_eq!(installed_in(&base, |_| true).count(), 0, "no database: nothing, never a panic");
    }
}
