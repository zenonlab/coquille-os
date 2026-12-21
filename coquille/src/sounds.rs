//! CORE — SYSTEM SOUNDS (OS gap 1/21, 04/12/2026): login, alert (critical notification), USB key mounted.
//! - 🛑 NOTHING AT REST: no sound daemon (neither canberra nor a resident player). A sound = ONE `pw-play` started on
//!   the event, which ends by itself at the end of the file (~1 s); between two events, 0 process and 0 wake-up.
//! - 🛑 OFF BY DEFAULT: switch `Switch::Sounds` (`switches` door), read again on EACH event:
//!   toggling it in Settings holds at once for every piece, without announcement nor state in memory.
//! - Files = freedesktop theme (package `sound-theme-freedesktop`, names of the « Sound Naming » spec): `.oga`
//!   read by pw-play (libsndfile). Missing file ⇒ nothing played, said in the journal (never an error on screen).
//! - Login: ONCE per session, not at each restart of the shell (restart after a crash = silent).
//!   Witness = file in `$XDG_RUNTIME_DIR` (the session's tmpfs, erased by logind at logout): it is the
//!   system that knows when the session starts, never a counter of ours.

use crate::switches::Switch;
use crate::piece::Context;

const FOLDER: &str = "/usr/share/sounds/freedesktop/stereo";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Sound {
    BusConnection,
    Alert,
    KeyUsb,
}

impl Sound {
    pub const ALL: [Sound; 3] = [Sound::BusConnection, Sound::Alert, Sound::KeyUsb];

    /// Name of the sound in the freedesktop theme (« Sound Naming » spec). ⚠️ DO NOT invent a name: the package would not
    /// have it (checked in the VM by the sounds route of `tests/vm/`).
    pub fn name(self) -> &'static str {
        match self {
            Sound::BusConnection => "service-login",
            Sound::Alert => "dialog-warning",
            Sound::KeyUsb => "device-added",
        }
    }

    pub fn file(self) -> String {
        format!("{FOLDER}/{}.oga", self.name())
    }
}

/// Command line of a sound: `pw-play <file>` (pure, tested).
pub fn argv(s: Sound) -> [String; 2] {
    ["pw-play".to_string(), s.file()]
}

/// Plays `s` IF sounds are on. No return value: a failed sound must never hinder the event that caused it.
pub fn play(ctx: &mut Context, s: Sound) {
    if !Switch::Sounds.active() {
        return;
    }
    let a = argv(s);
    if !std::path::Path::new(&a[1]).is_file() {
        eprintln!("coquille: sounds: {} missing (package sound-theme-freedesktop?)", a[1]);
        return;
    }
    // Journal line read by the sounds VM route (proof that an event started ITS player).
    match ctx.launch(&[a[0].as_str(), a[1].as_str()]) {
        Ok(pid) => eprintln!("coquille: sounds: {} played (pid {pid})", s.name()),
        Err(e) => eprintln!("coquille: sounds: {}: {e}", s.name()),
    }
}

/// Login sound: once per session (witness in `$XDG_RUNTIME_DIR`, see the header). The witness is set
/// even with sounds off: turning sounds on during the session does not replay a « login » that did not happen.
pub fn connection(ctx: &mut Context) {
    let Some(indicator) = crate::xdg::execution().map(|d| d.join("coquille-connexion-jouee")) else {
        return;
    };
    if first_times(&indicator) {
        play(ctx, Sound::BusConnection);
    }
}

/// Creates the witness; `true` only if it did not exist (exclusive creation: no race possible).
fn first_times(indicator: &std::path::Path) -> bool {
    std::fs::OpenOptions::new().write(true).create_new(true).open(indicator).is_ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn theme_names_and_reader() {
        assert_eq!(argv(Sound::KeyUsb), ["pw-play".to_string(), "/usr/share/sounds/freedesktop/stereo/device-added.oga".to_string()]);
        let names: std::collections::BTreeSet<_> = Sound::ALL.iter().map(|s| s.name()).collect();
        assert_eq!(names.len(), Sound::ALL.len());
        assert_eq!(crate::programs::allowed("pw-play"), Ok(()), "pw-play must be in PROGRAMS (package checked)");
    }

    #[test]
    fn connection_only_once() {
        let d = std::env::temp_dir().join(format!("coquille-sons-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        let t = d.join("temoin");
        assert!(first_times(&t));
        assert!(!first_times(&t), "shell restart in the same session: silent");
        std::fs::remove_dir_all(&d).unwrap();
    }
}
