//! Constants READ BY SEVERAL PIECES (core): a piece never imports another piece, even for a constant
//! (29/11/2026: the dashboard read `dock::HEIGHT` and `gamemode::LUA_GAME`; with one crate per piece, that would be a
//! compile-time link between pieces). The owner re-exports them under its own name.

/// Dock geometry (the dashboard must not overlap it).
pub mod dock {
    /// 1 + 6 + 48 + 6 + 1.
    pub const HEIGHT: u32 = 62;
    pub const MARGIN_BOTTOM: u32 = 10;
}

/// Power commands (launcher: power mode; login screen: bottom buttons). SINGLE SOURCE.
pub mod power {
    pub const RESTART: &[&str] = &["systemctl", "reboot"];
    pub const TURN_OFF: &[&str] = &["systemctl", "poweroff"];
    /// Restart once into Windows (UEFI BootNext then reboot; script `coquille/demarrage.sh`, reader `boot_choice.rs`).
    pub const RESTART_WINDOWS: &[&str] = &["pkexec", "/usr/lib/coquille/demarrage.sh", "windows"];
}

/// Did the last desktop session REACH its shell? (13/12/2026, operator: « an error on the real PC must not happen »;
/// a desktop that dies at start must never leave the user before a login screen that starts it again and again.)
/// Files of THIS boot: /tmp is a tmpfs and neither greetd nor the user units have PrivateTmp (measured 13/12 in the VM).
/// The greeter writes ATTEMPT just before it starts a session; `coquille sante` writes REACHED once the shell runs.
/// ATTEMPT newer than REACHED at the next greeter start ⇒ the desktop died before its shell ⇒ backup session.
/// Known, not done: another LOCAL account could pre-create these names in /tmp (sticky: our write then fails, said in
/// the journal); the PC has one human account.
pub mod session_marks {
    pub const ATTEMPT: &str = "/tmp/coquille-session-attempt";
    pub const REACHED: &str = "/tmp/coquille-session-reached";
    /// Written by `coquille accueil` once its window exists: greetd's wrapper `accueil.sh` falls back to the text
    /// login when Hyprland ended WITHOUT it (card it cannot open, 14/12/2026).
    pub const GREETER_SHOWN: &str = "/tmp/coquille-greeter-shown";
}

// Game mode Lua: `bus::hypr::mode_game` (Hyprland's dialect isolated, 02/12/2026).
