//! Settings > Applications (feature 6, 30/11/2026): PURE decisions, tested. I/O in `software_piece.rs`.
//! - Install / uninstall: Arch's OFFICIAL repositories through pacman, behind the shell's password window
//!   (polkit action `fr.coquille.paquets`); snap-pac takes the before/after snapshot as for the updates.
//! - Default applications: `~/.config/mimeapps.list` [Default Applications], the ONLY source of the XDG specification
//!   (« MIME Applications Associations ») that GTK, Qt, gio and xdg-open read. 🛑 Read and written HERE, in pure Rust:
//!   never `gio mime` (TRANSLATED output, hence not safely readable) nor xdg-utils (extra package, same file).
//! Pareto: one process per gesture (search, installation), NOTHING at rest; list read on entering the section.

use coquille_foundation::n_;
/// Search in the copy of the database that checkupdates refreshes (fresh, never the frozen system database).
pub fn run_search(term: &str, base: &str) -> Vec<String> {
    ["pacman", "-Ss", "--dbpath", base, "--", term].iter().map(|s| s.to_string()).collect()
}
/// 🛑 `nom` MUST have passed `name_valid` (a name starting with `-` would be read as a pacman option).
pub fn installer(name: &str) -> Vec<String> {
    ["pkexec", "pacman", "-S", "--noconfirm", "--", name].iter().map(|s| s.to_string()).collect()
}
pub fn uninstall(name: &str) -> Vec<String> {
    ["pkexec", "pacman", "-Rns", "--noconfirm", "--", name].iter().map(|s| s.to_string()).collect()
}
pub const RESULTS_SHOWN: usize = 30;

/// « Startup apps » (OS gap, Windows 11: Settings > Apps > Startup): the argument that opens the task manager
/// (dashboard piece) on its STARTUP section, the ONE list of autostart apps (`dashboard/startup.rs`, XDG
/// autostart with `Hidden=true`). 🛑 NEVER a second startup list here: two writers would disagree in silence.
/// ⚠️ DO NOT CHANGE without the dashboard's `Event::Open` arm (test `startup_argument_known_to_the_dashboard`).
pub const OPEN_STARTUP: &str = "demarrage";

/// Arch package name: `[a-z0-9@._+-]`, never empty, never starting with `-` or `.` (makepkg's rule).
pub fn name_valid(n: &str) -> bool {
    !n.is_empty() && !n.starts_with(['-', '.']) && n.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b"@._+-".contains(&b))
}

#[derive(Debug, Clone, PartialEq)]
pub struct Software {
    pub name: String,
    pub version: String,
    pub description: String,
    pub installed: bool,
}

/// Output of `pacman -Ss`: `repo/name version [(groups)] [[installed…]]` then the indented description. The
/// « installed » mention is TRANSLATED according to the language: we only read the presence of a bracket after the version.
pub fn read_search(output: &str) -> Vec<Software> {
    let mut v: Vec<Software> = Vec::new();
    for l in output.lines() {
        if l.starts_with(' ') || l.starts_with('\t') {
            if let Some(d) = v.last_mut() {
                d.description = l.trim().to_string();
            }
            continue;
        }
        let mut words = l.split_whitespace();
        let (Some(id), Some(version)) = (words.next(), words.next()) else { continue };
        let Some((_, name)) = id.split_once('/') else { continue };
        if !name_valid(name) {
            continue;
        }
        v.push(Software { name: name.into(), version: version.into(), description: String::new(), installed: l.contains('[') });
    }
    v.truncate(RESULTS_SHOWN);
    v
}

/// `files` file of a package of the local database (`/var/lib/pacman/local/<name-version>/files`) ⇒ ids of the
/// `.desktop` files it installs (`usr/share/applications/x.desktop` ⇒ `x.desktop`).
pub fn apps_of_package(files: &str) -> Vec<String> {
    files
        .lines()
        .filter_map(|l| l.strip_prefix("usr/share/applications/"))
        .filter(|f| f.ends_with(".desktop") && !f.contains('/'))
        .map(String::from)
        .collect()
}

/// Package name from its folder in the local database (`gimp-3.2.8-2` ⇒ `gimp`): version and release removed.
pub fn name_of_folder(d: &str) -> Option<&str> {
    let i = d.rfind('-')?;
    let j = d[..i].rfind('-')?;
    Some(&d[..j]).filter(|n| name_valid(n))
}

/// Categories of the default applications (Windows 11's order: browser first). The 1st type of each list is
/// the one READ; the same application is WRITTEN for all (one category = one choice).
pub const CATEGORYS: [(&str, &[&str]); 8] = [
    (n_!("Web browser"), &["x-scheme-handler/https", "x-scheme-handler/http", "text/html"]),
    (n_!("Email"), &["x-scheme-handler/mailto"]),
    (n_!("Images"), &["image/png", "image/jpeg", "image/webp", "image/gif"]),
    (n_!("Videos"), &["video/mp4", "video/x-matroska", "video/webm"]),
    (n_!("Music"), &["audio/mpeg", "audio/flac", "audio/ogg"]),
    (n_!("PDF documents"), &["application/pdf"]),
    (n_!("Folders"), &["inode/directory"]),
    (n_!("Text"), &["text/plain"]),
];

/// Value of `type=` in the [Default Applications] section (1st application of the list `a.desktop;b.desktop;`).
pub fn default_read(mimeapps: &str, type_: &str) -> Option<String> {
    let mut inside = false;
    for l in mimeapps.lines() {
        let t = l.trim();
        if t.starts_with('[') {
            inside = t == "[Default Applications]";
            continue;
        }
        if !inside {
            continue;
        }
        if let Some((k, v)) = t.split_once('=')
            && k.trim() == type_
        {
            return v.split(';').map(str::trim).find(|s| !s.is_empty()).map(String::from);
        }
    }
    None
}

/// Writes `appli` as the default of each type in [Default Applications]: the other lines and sections stay
/// intact, the section is created if missing. Idempotent.
pub fn default_written(mimeapps: &str, types: &[&str], app: &str) -> String {
    let mut lines: Vec<String> = mimeapps.lines().map(String::from).collect();
    let start = lines.iter().position(|l| l.trim() == "[Default Applications]");
    let start = match start {
        Some(i) => i,
        None => {
            if lines.last().is_some_and(|l| !l.trim().is_empty()) {
                lines.push(String::new());
            }
            lines.push("[Default Applications]".into());
            lines.len() - 1
        }
    };
    let end = lines[start + 1..].iter().position(|l| l.trim().starts_with('[')).map_or(lines.len(), |p| start + 1 + p);
    let mut guard: Vec<String> = lines[start + 1..end]
        .iter()
        .filter(|l| !l.split_once('=').is_some_and(|(k, _)| types.contains(&k.trim())))
        .cloned()
        .collect();
    while guard.last().is_some_and(|l| l.trim().is_empty()) {
        guard.pop();
    }
    guard.extend(types.iter().map(|t| format!("{t}={app};")));
    let mut out: Vec<String> = lines[..=start].to_vec();
    out.extend(guard);
    if end < lines.len() {
        out.push(String::new());
        out.extend(lines[end..].iter().cloned());
    }
    out.join("\n") + "\n"
}

/// Applications that open the category's 1st type (`MimeType` field read by the core), sorted by name.
pub fn candidates<'a>(apps: &'a [crate::apps::App], types: &[&str]) -> Vec<&'a crate::apps::App> {
    let mut v: Vec<_> = apps.iter().filter(|a| a.for_ce_desktop && a.types.iter().any(|t| t == types[0])).collect();
    v.sort_by_key(|a| a.name.to_lowercase());
    v.dedup_by(|a, b| a.id == b.id);
    v
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Drift: « Startup apps » sends `OPEN_STARTUP` to the dashboard; its `Event::Open` MUST still read that argument
    /// as its Startup section (an unknown argument there opens nothing: the button would be dead in silence).
    #[test]
    fn startup_argument_known_to_the_dashboard() {
        let d = std::fs::read_to_string(crate::preview_memory::repo().join("coquille").join("src").join("dashboard").join("mod.rs")).expect("dashboard/mod.rs");
        let arm = format!("\"{OPEN_STARTUP}\" => {{");
        let body = d.split(&arm).nth(1).expect("the dashboard no longer opens on the startup argument");
        assert!(body.split("\n                }").next().unwrap_or_default().contains("Section(3)"), "the startup argument no longer leads to section 3 (Startup)");
        assert!(!OPEN_STARTUP.is_empty() && OPEN_STARTUP.bytes().all(|b| b.is_ascii_lowercase()));
    }

    #[test]
    fn search_read_installed_or_not() {
        // Form taken in the VM (pacman 7, French language) on 30/11/2026.
        let s = "extra/gimp 3.2.8-2 [installé]\n    Programme de manipulation d'images GNU\nextra/gimp-help-fr 2.10.34-1 (gimp-help)\n    Aide en français\ncore/-x 1-1\n    piège\n";
        let v = read_search(s);
        assert_eq!(v.len(), 2);
        assert_eq!(v[0], Software { name: "gimp".into(), version: "3.2.8-2".into(), description: "Programme de manipulation d'images GNU".into(), installed: true });
        assert!(!v[1].installed);
    }

    #[test]
    fn safe_names_and_commands() {
        assert!(name_valid("gimp") && name_valid("libc++") && name_valid("python-pip"));
        assert!(!name_valid("-rf") && !name_valid("") && !name_valid("a b") && !name_valid("A"));
        assert_eq!(installer("gimp"), ["pkexec", "pacman", "-S", "--noconfirm", "--", "gimp"]);
        assert_eq!(uninstall("gimp")[2], "-Rns");
        assert_eq!(run_search("--x", "/b")[4..], ["--".to_string(), "--x".to_string()]);
    }

    /// Every started program goes through the core's door (paid on 30/11: `pacman` absent from PROGRAMMES, the search
    /// would have been refused in the VM). A pkexec also names the program it starts.
    #[test]
    fn programs_declared() {
        for argv in [run_search("x", "/b"), installer("x"), uninstall("x")] {
            assert_eq!(crate::programs::allowed(&argv[0]), Ok(()), "{argv:?}");
            if argv[0] == "pkexec" {
                assert_eq!(crate::programs::allowed(&argv[1]), Ok(()), "{argv:?}");
            }
        }
    }

    #[test]
    fn package_and_apps_from_local_database() {
        assert_eq!(apps_of_package("%FILES%\nusr/\nusr/share/applications/gimp.desktop\nusr/share/applications/x/y.desktop\nusr/bin/gimp\n"), ["gimp.desktop"]);
        assert_eq!(name_of_folder("gimp-3.2.8-2"), Some("gimp"));
        assert_eq!(name_of_folder("python-pip-25.1-1"), Some("python-pip"));
        assert_eq!(name_of_folder("x"), None);
    }

    #[test]
    fn defaults_read_and_written_without_touching_the_rest() {
        let m = "[Added Associations]\ntext/plain=a.desktop;\n\n[Default Applications]\nimage/png=old.desktop;b.desktop;\ntext/plain=ed.desktop;\n";
        assert_eq!(default_read(m, "image/png").as_deref(), Some("old.desktop"));
        assert_eq!(default_read(m, "application/pdf"), None);
        let e = default_written(m, &["image/png", "image/jpeg"], "loupe.desktop");
        assert_eq!(default_read(&e, "image/png").as_deref(), Some("loupe.desktop"));
        assert_eq!(default_read(&e, "image/jpeg").as_deref(), Some("loupe.desktop"));
        assert_eq!(default_read(&e, "text/plain").as_deref(), Some("ed.desktop"));
        assert!(e.contains("[Added Associations]\ntext/plain=a.desktop;"));
        assert_eq!(default_written(&e, &["image/png", "image/jpeg"], "loupe.desktop"), e, "idempotent");
        let new = default_written("", &["text/plain"], "t.desktop");
        assert_eq!(new, "[Default Applications]\ntext/plain=t.desktop;\n");
        // Section followed by another: the other stays after.
        let two = default_written("[Default Applications]\na/b=x.desktop;\n[Removed Associations]\nc/d=y.desktop;\n", &["e/f"], "z.desktop");
        assert_eq!(two, "[Default Applications]\na/b=x.desktop;\ne/f=z.desktop;\n\n[Removed Associations]\nc/d=y.desktop;\n");
    }
}
