//! PACMAN'S LOCAL DATABASE, ONE READER (22/12/2026: Settings > Applications AND the automatic update each walked it).
//! `/var/lib/pacman/local/<name-version-release>/files`: what is installed and which files each package laid.
//! `…/desc`: why each package is there and what it needs (`side_apps`, the launcher).
//! 🛑 Read on demand (a section opened, an update finished), never at rest; one package's list in memory at a time.

use std::cell::RefCell;
use std::collections::{HashMap, HashSet};
use std::path::Path;
use std::time::SystemTime;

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

/// Ids of the `.desktop` files a package lays (`usr/share/applications/x.desktop` ⇒ `x.desktop`), from its `files`.
pub fn apps_of_package(files: &str) -> impl Iterator<Item = &str> {
    files.lines().filter_map(|l| l.strip_prefix("usr/share/applications/")).filter(|f| f.ends_with(".desktop") && !f.contains('/'))
}

/// What the choice below needs of one package (`desc` of the local database).
struct Need {
    name: String,
    /// Came along with another package (`%REASON%` 1), never asked for by name.
    side: bool,
    /// Lays files. A meta-package (`%SIZE%` 0 or absent) only names others: what it names was wanted.
    real: bool,
    depends: Vec<String>,
    provides: Vec<String>,
}

/// `glibc>=2.38` ⇒ `glibc`: the version asked for does not change who is needed.
fn without_version(d: &str) -> String {
    d.split(['<', '>', '=']).next().unwrap_or(d).to_string()
}

fn need(name: &str, desc: &str) -> Need {
    let field = |k: &'static str| desc.lines().skip_while(move |l| *l != k).skip(1).take_while(|l| !l.is_empty());
    Need {
        name: name.to_string(),
        side: field("%REASON%").next() == Some("1"),
        real: field("%SIZE%").next().is_some_and(|s| s != "0"),
        depends: field("%DEPENDS%").map(without_version).collect(),
        provides: field("%PROVIDES%").map(without_version).collect(),
    }
}

/// Packages that are only the parts of another: came along, needed by a real package, named by no meta-package.
/// One pass over the packages, one over their dependencies (hash tables). PURE.
fn parts(all: &[Need]) -> HashSet<&str> {
    let mut who: HashMap<&str, Vec<&str>> = HashMap::new();
    for n in all {
        who.entry(&n.name).or_default().push(&n.name);
        for p in &n.provides {
            who.entry(p).or_default().push(&n.name);
        }
    }
    let asked_by = |real: bool| -> HashSet<&str> {
        let depends = all.iter().filter(|n| n.real == real).flat_map(|n| n.depends.iter().map(move |d| (n.name.as_str(), d.as_str())));
        depends.flat_map(|(n, d)| who.get(d).into_iter().flatten().copied().filter(move |w| *w != n)).collect()
    };
    let (needed, wanted) = (asked_by(true), asked_by(false));
    all.iter().filter(|n| n.side).map(|n| n.name.as_str()).filter(|n| needed.contains(n) && !wanted.contains(n)).collect()
}

fn side_apps_in(base: &Path) -> HashSet<String> {
    let mut all = Vec::new();
    for d in std::fs::read_dir(base).into_iter().flatten().flatten() {
        if let Some(name) = name_of_folder(&d.file_name().to_string_lossy())
            && let Ok(desc) = std::fs::read_to_string(d.path().join("desc"))
        {
            all.push(need(name, &desc));
        }
    }
    let parts = parts(&all);
    installed_in(base, |n| parts.contains(n)).flat_map(|(_, files)| apps_of_package(&files).map(String::from).collect::<Vec<_>>()).collect()
}

/// `.desktop` ids of tools that came along as a PART of another program (a toolkit's designer, a codec's test window):
/// nobody asked for them, the launcher leaves them out; an orphan or a program installed by name stays. Never a list
/// of names. Kept until pacman's database changes (its folder's date moves at every install and removal).
pub fn side_apps() -> HashSet<String> {
    thread_local!(static KEPT: RefCell<Option<(SystemTime, HashSet<String>)>> = const { RefCell::new(None) });
    let base = Path::new(LOCAL);
    let Ok(date) = base.metadata().and_then(|m| m.modified()) else { return HashSet::new() };
    KEPT.with_borrow_mut(|k| {
        if k.as_ref().is_none_or(|(d, _)| *d != date) {
            *k = Some((date, side_apps_in(base)));
        }
        k.as_ref().map(|(_, s)| s.clone()).unwrap_or_default()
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

    #[test]
    fn apps_of_a_package() {
        let files = "%FILES%\nusr/\nusr/share/applications/gimp.desktop\nusr/share/applications/x/y.desktop\nusr/share/applications/mimeinfo.cache\nusr/bin/gimp\n";
        assert_eq!(apps_of_package(files).collect::<Vec<_>>(), ["gimp.desktop"]);
    }

    /// The real cases of the bench VM (23/12/2026), plus the ones the rule must spare.
    #[test]
    fn tools_that_came_along_are_named_and_wanted_programs_are_not() {
        let base = std::env::temp_dir().join(format!("coquille-pacman-side-{}", std::process::id()));
        for (d, app, desc) in [
            ("tigervnc-1-1", "vncviewer", "%SIZE%\n9\n\n%DEPENDS%\nlibfltk.so=1.3-64\ntigervnc-part\n"),
            ("fltk1.3-1.3-4", "fluid", "%SIZE%\n9\n\n%REASON%\n1\n\n%PROVIDES%\nlibfltk.so=1.3-64\n"),
            ("ffmpeg-8-1", "", "%SIZE%\n9\n\n%REASON%\n1\n\n%DEPENDS%\nv4l-utils>=1.2\n"),
            ("v4l-utils-1-1", "qv4l2", "%SIZE%\n9\n\n%REASON%\n1\n"),
            // Needed, but asked for by name: stays.
            ("thunar-4-1", "thunar", "%SIZE%\n9\n"),
            ("archiver-1-1", "archiver", "%SIZE%\n9\n\n%DEPENDS%\nthunar\n"),
            // Came along with a meta-package (no size, or 0): it was the point of installing it.
            ("kde-meta-1-1", "", "%DEPENDS%\ndolphin\n"),
            ("games-meta-1-1", "", "%SIZE%\n0\n\n%DEPENDS%\nchess\n"),
            ("dolphin-1-1", "dolphin", "%SIZE%\n9\n\n%REASON%\n1\n"),
            ("chess-1-1", "chess", "%SIZE%\n9\n\n%REASON%\n1\n"),
            ("board-1-1", "", "%SIZE%\n9\n\n%DEPENDS%\nchess\ndolphin\n"),
            // Nobody needs it any more, or it only needs itself: stays.
            ("orphan-1-1", "orphan", "%SIZE%\n9\n\n%REASON%\n1\n\n%PROVIDES%\nself.so\n\n%DEPENDS%\nself.so\n"),
        ] {
            std::fs::create_dir_all(base.join(d)).unwrap();
            std::fs::write(base.join(d).join("desc"), format!("%NAME%\nx\n\n{desc}")).unwrap();
            std::fs::write(base.join(d).join("files"), format!("%FILES%\nusr/share/applications/{app}.desktop\n")).unwrap();
        }
        let mut side: Vec<String> = side_apps_in(&base).into_iter().filter(|a| a != ".desktop").collect();
        side.sort();
        std::fs::remove_dir_all(&base).unwrap();
        assert_eq!(side, ["fluid.desktop", "qv4l2.desktop"]);
        assert!(side_apps_in(&base).is_empty(), "no database: nothing hidden");
    }
}
