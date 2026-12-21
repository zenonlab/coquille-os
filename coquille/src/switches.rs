//! CORE — SINGLE DOOR of the SWITCHES of the features OFF BY DEFAULT (operator, 04/12/2026, OS gaps:
//! « each feature is OFF by default, 0 process and 0 wake-up at rest, switch in Settings »).
//! - A switch = ONE file `$XDG_CONFIG_HOME/coquille/<name>.conf`, line `actif = oui`. File absent,
//!   unreadable or any other value ⇒ OFF: nothing starts by accident (fail-closed).
//! - 🛑 Read again at EACH use, never kept in memory: Settings writes, another piece reads at the moment of the event;
//!   a state in memory would diverge from the disk. Uses are rare (an event, a section opening).
//! - 🛑 CLOSED list (`Switch`): adding a feature = a variant + its name + its title, nothing else.
//! - ⚠️ NEVER read or write a switch's `<name>.conf` outside of here (guard: test `file_name_outside_door`).

use std::path::PathBuf;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Switch {
    /// Linked phone (KDE Connect, 29/11): the daemon is started only if it is on.
    Phone,
    /// System sounds (login, alert, USB key; gap 1/21): a player started on the event, never a daemon.
    Sounds,
    /// Battery use per application (gap 2/21): sampled only on battery, panel open.
    BatteryApps,
    /// Automatic cleanup (gap 3/21): daily systemd timer, `coquille nettoyer` short process.
    Cleanup,
    /// Remote desktop (gap 4/21): wayvnc on the Tailscale address alone, the account's password (PAM).
    RemoteDesktop,
    /// Return to a snapshot from Settings > Updates (gap 5/21): « Revert » button shown only if it is
    /// on; nothing runs at rest (pkexec revenir.sh started by the gesture).
    BackBack,
    /// Custom shortcuts (gap 6/21): hyprland.lua reads `shortcuts.lua` ONLY if it is on; off ⇒
    /// original shortcuts, choices kept. Nothing runs.
    Shortcuts,
    /// Wallpaper slideshow (gap 11/21): user systemd timer, `coquille diaporama` short process.
    Slideshow,
    /// Light mode (gap 12/21): scheme of the Slint process + GTK + Qt, the core's `apparence` door; off = dark.
    ModeLight,
    /// Tor (goal 2026-12-05): C tor client in a user service, SOCKS 127.0.0.1:9050; off = 0 process.
    Tor,
    /// Dock always shown (Settings > Wallpaper, 07/12): off = smart hiding (the shipped behaviour, `dock/hiding.rs`);
    /// on = the dock never folds. Read by the dock at its start and when Settings sends `Open { argument:
    /// REREAD_DOCK_HIDING }` after the toggle: nothing polls.
    DockAlwaysShown,
    /// Scheduled « Do not disturb » (OS gap, 07/12): the notifications piece flips it at the boundaries of the
    /// hours of `dnd_schedule.rs`, on the core's aligned minute; off = nothing changes.
    DndSchedule,
    /// Automatic update (gap 17/21): user systemd timer, `coquille maj-auto` short process (news read, snapshot
    /// before, then pacman through a fixed root script); off = the timer is disabled.
    AutoUpdate,
    /// Live captions (gap 20/21, Windows 11 « Live captions »): the dictation piece transcribes the sound the computer
    /// PLAYS; on = its bounded computation thread lives, off = nothing (no PipeWire stream, no thread, no model).
    /// Written by Settings > Accessibility or by the shortcut (`bus::CAPTIONS_TOGGLE`), read by the dictation piece.
    LiveCaptions,
}

impl Switch {
    pub const ALL: [Switch; 14] = [
        Switch::Phone,
        Switch::Sounds,
        Switch::BatteryApps,
        Switch::Cleanup,
        Switch::RemoteDesktop,
        Switch::BackBack,
        Switch::Shortcuts,
        Switch::Slideshow,
        Switch::ModeLight,
        Switch::Tor,
        Switch::DockAlwaysShown,
        Switch::DndSchedule,
        Switch::AutoUpdate,
        Switch::LiveCaptions,
    ];

    /// File name (without `.conf`). ⚠️ DO NOT CHANGE a shipped name: the choice already written would be lost.
    pub fn name(self) -> &'static str {
        match self {
            Switch::Phone => "telephone",
            Switch::Sounds => "sons",
            Switch::BatteryApps => "batterie-applis",
            Switch::Cleanup => "nettoyage",
            Switch::RemoteDesktop => "bureau-distance",
            Switch::BackBack => "retour-arriere",
            Switch::Shortcuts => "raccourcis",
            Switch::Slideshow => "diaporama",
            Switch::ModeLight => "mode-clair",
            Switch::Tor => "tor",
            Switch::DockAlwaysShown => "dock-toujours-visible",
            Switch::DndSchedule => "ne-pas-deranger-horaire",
            Switch::AutoUpdate => "maj-auto",
            Switch::LiveCaptions => "sous-titres",
        }
    }

    /// First line of the file (comment readable by a human).
    fn title(self) -> &'static str {
        match self {
            Switch::Phone => "Phone link (KDE Connect)",
            Switch::Sounds => "System sounds (login, alert, USB stick)",
            Switch::BatteryApps => "Battery use by app",
            Switch::Cleanup => "Automatic cleanup (cache, trash, thumbnails)",
            Switch::RemoteDesktop => "Remote desktop (VNC through Tailscale)",
            Switch::BackBack => "Roll back to a snapshot from Settings",
            Switch::Shortcuts => "Custom shortcuts",
            Switch::Slideshow => "Wallpaper slideshow",
            Switch::ModeLight => "Light mode",
            Switch::Tor => "Tor network (SOCKS 127.0.0.1:9050)",
            Switch::DockAlwaysShown => "Dock always shown (never hidden)",
            Switch::DndSchedule => "Scheduled do not disturb (hours: ne-pas-deranger-heures)",
            Switch::AutoUpdate => "Automatic updates (snapshot before, Arch news read)",
            Switch::LiveCaptions => "Live captions (sound played, transcribed on this computer)",
        }
    }

    /// `None` = neither XDG_CONFIG_HOME nor HOME: nothing is read (off) or written (named refusal).
    pub fn path(self) -> Option<PathBuf> {
        Some(crate::xdg::config()?.join("coquille").join(format!("{}.conf", self.name())))
    }

    /// Enabled? Read again on the disk at each call (see the header).
    pub fn active(self) -> bool {
        self.path().and_then(|c| std::fs::read_to_string(c).ok()).is_some_and(|t| read(&t))
    }

    /// Writes the choice (atomic: never a half-written file). Error = sentence in the user's language.
    pub fn set(self, active: bool) -> Result<(), String> {
        let c = self.path().ok_or_else(|| "neither XDG_CONFIG_HOME nor HOME: choice not saved".to_string())?;
        crate::files::write_atomic(&c, text(self, active).as_bytes())
    }
}

/// `actif = oui` ⇒ enabled; everything else (empty included) ⇒ off.
pub fn read(text: &str) -> bool {
    text.lines().filter_map(|l| l.split_once('=')).any(|(k, v)| k.trim() == "actif" && v.trim() == "oui")
}

/// Content written for `i`.
pub fn text(i: Switch, active: bool) -> String {
    format!("# {}: written by Settings.\nactif = {}\n", i.title(), if active { "oui" } else { "non" })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn off_by_default_and_round_trip() {
        for i in Switch::ALL {
            assert!(read(&text(i, true)), "{i:?}");
            assert!(!read(&text(i, false)), "{i:?}");
        }
        assert!(!read(""), "file absent or empty = off (nothing at rest)");
        assert!(!read("actif = oui-non"));
        assert!(!read("inactif = oui"));
    }

    #[test]
    fn unique_names_and_phone_text_unchanged() {
        let names: std::collections::BTreeSet<_> = Switch::ALL.iter().map(|i| i.name()).collect();
        assert_eq!(names.len(), Switch::ALL.len());
        // Bytes written before the door (telephone.rs, 29/11): a file already set stays read identically.
        assert_eq!(text(Switch::Phone, true), "# Phone link (KDE Connect): written by Settings.\nactif = oui\n");
    }

    /// Drift: hyprland.lua reads the shortcuts switch ITSELF (before the shell, when Hyprland starts);
    /// it looks for `actif = oui` in `shortcuts.conf`: the text written here must contain it, and it alone.
    #[test]
    fn shortcuts_read_by_hyprland() {
        let lua = std::fs::read_to_string(crate::preview_memory::repo().join("hyprland.lua")).expect("hyprland.lua");
        let i = Switch::Shortcuts;
        assert!(lua.contains(&format!("io.open(dossier .. \"{}.conf\")", i.name())), "hyprland.lua no longer reads {}.conf", i.name());
        assert!(lua.contains("find(\"actif = oui\", 1, true)"), "hyprland.lua no longer looks for « actif = oui »");
        assert!(text(i, true).contains("actif = oui") && !text(i, false).contains("actif = oui"));
    }

    /// Guard: the name of a switch file appears in no other file of `src/` (a copy would read
    /// or write beside the door).
    #[test]
    fn file_name_outside_door() {
        let root = crate::preview_memory::repo().join("coquille").join("src");
        let mut faults = Vec::new();
        let mut battery = vec![root];
        while let Some(d) = battery.pop() {
            for e in std::fs::read_dir(&d).expect("src lisible").flatten() {
                let p = e.path();
                if p.is_dir() {
                    battery.push(p);
                } else if p.extension().is_some_and(|x| x == "rs") && !p.ends_with("switches.rs") {
                    let t = std::fs::read_to_string(&p).unwrap_or_default();
                    faults.extend(Switch::ALL.iter().filter(|i| t.contains(&format!("{}.conf", i.name()))).map(|i| format!("{} : {}.conf", p.display(), i.name())));
                }
            }
        }
        // Sabotage replayed on 04/12/2026: `// "sounds.conf"` added to sounds.rs ⇒ RED (sons.rs named), removed ⇒ green.
        assert!(faults.is_empty(), "switch file read or written outside the door: {faults:?}");
    }
}
