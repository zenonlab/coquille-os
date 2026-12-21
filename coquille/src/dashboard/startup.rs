//! « Startup » section (Windows' « Startup apps » tab): the applications started when the session
//! opens, in the STANDARD freedesktop « Desktop Application Autostart » format (where Discord, Steam, Nextcloud...
//! register when « start at login » is ticked):
//! - read in `$XDG_CONFIG_HOME/autostart` (the user), then each `$XDG_CONFIG_DIRS/autostart` (the system);
//!   same file name ⇒ the user's wins;
//! - disable = write the USER's copy with `Hidden=true` (the spec's rule: never touch /etc);
//!   enable again = the same copy without `Hidden` nor `X-GNOME-Autostart-enabled=false`.
//! 🛑 Who STARTS them: `systemd-xdg-autostart-generator` (units `app-*@autostart.service`), started by the target
//! `xdg-desktop-autostart.target`, which hyprland.lua MUST start (Hyprland does not do it alone: systemd.special(7)).
//! Reading of the `.desktop` = `apps::parse`, `apps::boolean`, `apps::toggle_startup` (the core's SINGLE reader). Read only when the section opens.

use std::path::{Path, PathBuf};

use crate::apps::{self, Frame};

/// A startup application on screen.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Input {
    /// File name (`discord.desktop`): the KEY, shared between the user and the system.
    pub file: String,
    pub name: String,
    pub command: String,
    pub icon: String,
    pub active: bool,
    /// Comes from the system (`/etc/xdg/autostart`) without a user copy.
    pub of_system: bool,
}

/// An entry from its text. `None` = not an application, or not for this desktop (it would not start). PURE.
pub fn input(file: &str, text: &str, of_system: bool, frame: &Frame) -> Option<Input> {
    let active = apps::boolean(text, "Hidden") != Some(true) && apps::boolean(text, "X-GNOME-Autostart-enabled") != Some(false);
    // `parse` discards a hidden entry: we analyse it WITHOUT its two state keys to know its name.
    let a = apps::parse(file, &apps::toggle_startup(text, true), frame)?;
    if !a.for_ce_desktop {
        return None;
    }
    Some(Input { file: file.to_string(), name: if a.name.is_empty() { file.trim_end_matches(".desktop").into() } else { a.name.clone() }, command: a.argv.join(" "), icon: a.icon, active, of_system })
}

/// `autostart` folders, the user first (the spec's priority order).
pub fn folders() -> Vec<PathBuf> {
    crate::xdg::config().into_iter().chain(crate::xdg::config_system()).map(|d| d.join("autostart")).collect()
}

/// All the entries, sorted by name. Cap: 500 files per folder (declared; a machine has < 50).
pub fn read(folders: &[PathBuf]) -> Vec<Input> {
    let (languages, desktops) = apps::languages_and_desktops();
    let frame = Frame { languages: &languages, desktops: &desktops, exists: &apps::inside_the_path };
    let mut seen = std::collections::HashSet::new();
    let mut r = vec![];
    for (i, d) in folders.iter().enumerate() {
        let Ok(rd) = std::fs::read_dir(d) else { continue };
        let mut names: Vec<String> = rd.flatten().map(|e| e.file_name().to_string_lossy().to_string()).filter(|n| n.ends_with(".desktop")).take(500).collect();
        names.sort();
        for n in names {
            if !seen.insert(n.clone()) {
                continue;
            }
            if let Ok(t) = std::fs::read_to_string(d.join(&n))
                && let Some(e) = input(&n, &t, i > 0, &frame)
            {
                r.push(e);
            }
        }
    }
    r.sort_by_key(|e| e.name.to_lowercase());
    r
}

/// Enables or disables `fichier`: writes the user's copy (`folders[0]`), from the highest-priority existing
/// copy. 🛑 The error is for the JOURNAL ONLY, in plain English `format!` (07/12/2026): the caller (dashboard/mod.rs,
/// `Msg::Startup`) writes it with `eprintln!` and SHOWS its own translated sentence « Cannot change “{}”. ».
/// NEVER `tr!`/`trf!` here: a translated text that never reaches the screen is a dead catalogue entry (guard 100), and the
/// journal is read in English by the VM routes. If one day this error reaches the screen, it MUST go through `failure`.
pub fn toggle(folders: &[PathBuf], file: &str, active: bool) -> Result<(), String> {
    if file.contains('/') || !file.ends_with(".desktop") {
        return Err(format!("entry name refused: {file}"));
    }
    let Some(user) = folders.first() else { return Err("startup folder not found".into()) };
    let source = folders.iter().map(|d| d.join(file)).find(|p| p.is_file()).ok_or_else(|| format!("entry not found: {file}"))?;
    let text = std::fs::read_to_string(&source).map_err(|e| format!("cannot read {} ({e})", source.display()))?;
    std::fs::create_dir_all(user).map_err(|e| format!("cannot create {} ({e})", user.display()))?;
    write_atomic(&user.join(file), &apps::toggle_startup(&text, active))
}

/// Written through a temporary file + rename: never a half-written `.desktop` if the machine stops. Journal-only error.
fn write_atomic(target: &Path, text: &str) -> Result<(), String> {
    coquille_foundation::files::write_atomic(target, text.as_bytes()).map_err(|e| format!("cannot write {} ({e})", target.display()))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn frame_test() -> (Vec<String>, Vec<String>) {
        (vec![], vec!["Hyprland".into()])
    }

    const DISCORD: &str = "[Desktop Entry]\nType=Application\nName=Discord\nName[fr]=Discord FR\nExec=/usr/bin/discord --start-minimized\nIcon=discord\nX-GNOME-Autostart-enabled=true\n\n[Desktop Action x]\nHidden=true\nExec=y\n";

    #[test]
    fn state_and_desktop() {
        let (l, b) = frame_test();
        let c = Frame { languages: &l, desktops: &b, exists: &|_| true };
        let e = input("discord.desktop", DISCORD, false, &c).unwrap();
        assert_eq!((e.name.as_str(), e.command.as_str(), e.active), ("Discord", "/usr/bin/discord --start-minimized", true), "Hidden of an ACTION ignored");
        let cache = apps::toggle_startup(DISCORD, false);
        assert!(!input("discord.desktop", &cache, false, &c).unwrap().active);
        let gnome_off = DISCORD.replace("X-GNOME-Autostart-enabled=true", "X-GNOME-Autostart-enabled=false");
        assert!(!input("discord.desktop", &gnome_off, false, &c).unwrap().active, "GNOME key respected");
        let kde = "[Desktop Entry]\nType=Application\nName=K\nExec=k\nOnlyShowIn=KDE;\n";
        assert!(input("k.desktop", kde, true, &c).is_none(), "not for this desktop: would not start");
        let invisible = "[Desktop Entry]\nType=Application\nName=Agent\nExec=agent\nNoDisplay=true\n";
        assert!(input("a.desktop", invisible, true, &c).is_some(), "NoDisplay starts at login anyway");
    }

    #[test]
    fn toggle_keeps_everything_else() {
        let off = apps::toggle_startup(DISCORD, false);
        assert!(off.starts_with("[Desktop Entry]\nHidden=true\n"));
        assert!(!off.contains("X-GNOME-Autostart-enabled"));
        assert!(off.contains("Name[fr]=Discord FR") && off.contains("[Desktop Action x]\nHidden=true\nExec=y"), "translations and actions intact");
        let on = apps::toggle_startup(&off, true);
        assert!(!on.lines().take(3).any(|l| l.starts_with("Hidden")));
        assert_eq!(apps::toggle_startup(&on, true), on, "idempotent");
    }

    /// Real I/O in a temporary folder: the user wins, the system is never written.
    #[test]
    fn copy_user_only() {
        let base = std::env::temp_dir().join(format!("coquille-demarrage-{}", std::process::id()));
        let (u, s) = (base.join("u"), base.join("s"));
        std::fs::create_dir_all(&s).unwrap();
        std::fs::write(s.join("discord.desktop"), DISCORD).unwrap();
        let d = vec![u.clone(), s.clone()];
        toggle(&d, "discord.desktop", false).unwrap();
        assert_eq!(std::fs::read_to_string(s.join("discord.desktop")).unwrap(), DISCORD, "system intact");
        assert!(std::fs::read_to_string(u.join("discord.desktop")).unwrap().contains("Hidden=true"));
        assert_eq!(toggle(&d, "../x.desktop", false), Err("entry name refused: ../x.desktop".into()), "path refused, journal English");
        assert_eq!(toggle(&d, "absent.desktop", false), Err("entry not found: absent.desktop".into()), "journal English");
        assert_eq!(toggle(&[], "discord.desktop", false), Err("startup folder not found".into()), "journal English");
        toggle(&d, "discord.desktop", true).unwrap();
        assert_eq!(apps::boolean(&std::fs::read_to_string(u.join("discord.desktop")).unwrap(), "Hidden"), None, "enabled again: no more Hidden in [Desktop Entry]");
        std::fs::remove_dir_all(&base).unwrap();
    }

    /// `toggle`'s errors only reach the journal (dashboard/mod.rs prints them, then shows its own translated
    /// sentence): no translation macro in the code of this file, so no dead catalogue entry (07/12/2026).
    #[test]
    fn journal_errors_are_not_translated() {
        let source = include_str!("startup.rs");
        let code = source.split("#[cfg(test)]").next().unwrap_or_default();
        assert!(code.len() < source.len(), "test module marker missing");
        for macro_call in ["tr!(", "trf!(", "trn!(", "trc!(", "n_!("] {
            assert!(!code.contains(macro_call), "`{macro_call}` in startup.rs: its errors never reach the screen, write `format!`");
        }
    }
}
