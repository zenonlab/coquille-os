//! CORE — CLOSED list of the external programs the shell starts by itself (outside the user's applications).
//! 🛑 Why: a program started without its package in `packages.txt` breaks SILENTLY at the real installation.
//! tests/statique/09-paquets.sh reads THIS list and requires a package for each name; `Context::launch` /
//! `launch_reading` REFUSE (named refusal) a program absent from here. The user's applications (`.desktop`
//! files: dock, launcher) go through `Context::launch_app`, the only unfiltered door.
//! 🛑 A program started INSIDE another (`sh -c "... | cliphist decode | wl-copy"`, `env LC_ALL=... wtype`) MUST also
//! be written here: the refusal sees only the first word, verifier.sh sees the whole list.
//! ⚠️ NEVER start a fixed program through `launch_app` to get around the list.

/// Fixed programs, in alphabetical order (verifier.sh reads the strings between `= &[` and `];`).
pub const PROGRAMS: &[&str] = &[
    "arch-audit",  // settings: known security flaws of the installed packages (public list compared here)
    "awww",        // game mode: pause / resume of the hidden animated wallpaper
    "brightnessctl", // displays, gauge: brightness of a laptop panel (kernel backlight through logind)
    "checkupdates", // settings: available updates (copied database, nothing changed)
    "cliphist",    // launcher: clipboard (list, decoding); dashboard: recent clipboard
    "curl",        // dictation: download of the chosen model (first use only)
    "dconf",       // settings: proxy (`dconf load /system/proxy/`, all keys in ONE write; dconf package)
    "ddcutil",     // displays, gauge: brightness of an external screen (DDC/CI VCP 0x10)
    "df",          // settings: storage (room on the mounted disks)
    "du",          // settings: storage (size of the package cache, the trash, the thumbnails)
    "env",         // launcher: `env LC_ALL=<UTF-8 locale> wtype` (wtype requires a UTF-8 locale); settings: `env SQUEEKBOARD_DEBUG=force-show squeekboard`
    "fc-list",     // settings: installed font families (Wallpaper > Fonts, read on entering the section; fontconfig)
    "ffmpegthumbnailer", // settings: thumbnail of a wallpaper video (1st frame, PNG on standard output)
    "fprintd-enroll", // settings: Accounts > Fingerprint, enrolment of one finger on request (fprintd; asks through polkit)
    "gio",         // launcher: recent file opened by the default application of its type (`gio open`, glib2)
    "grim",        // capture: frozen screen (PPM), whole screen, active window
    "gsettings",   // settings: accessibility (text and pointer size, contrast, animations; glib2)
    "hyprctl",     // started ONLY by bus::hypr's argv (settings, trials, transients, launcher, dictation)
    "hyprlock",    // the lock screen, started ONLY by verrou.sh (launcher: `sh /usr/lib/coquille/verrou.sh`)
    "hyprsunset",  // settings: night light restarted on its new config (no documented reload)
    "ip",          // settings: Tailscale address of the remote desktop (`ip -j -4 addr show dev tailscale0`, iproute2)
    "lp",          // settings: printers (test page)
    "lpadmin",     // settings: printers (add driverless, remove, default; wheel group = CUPS administrator)
    "lpinfo",      // settings: printers (USB search, on demand)
    "lpoptions",   // settings: printers (address of a printer seen on the network, before adding it)
    "lpstat",      // settings: printers (queues, default, jobs waiting `-o`)
    "nmcli",       // settings: VPN « always on » (`connection modify`, the user's connection)
    "orca",        // settings: screen reader, started ONLY if it is on (Super+Ctrl+Enter), stopped by pkill otherwise
    "pacman",      // settings: search in the repositories (`-Ss`), and started by pkexec (install, uninstall, update)
    "pidwait",     // settings: night light, waits for the REAL death of hyprsunset before restarting it (pkill returns before, measured on 01/12)
    "pkexec",      // settings: `pkexec pacman -Syu|-S|-Rns` (polkit action fr.coquille.paquets, password through the shell)
    "pkill",       // settings: screen reader (orca has no option to quit: SIGTERM), on-screen keyboard, night light (restart)
    "playerctl",   // tableau : musique (suivi, lecture/pause)
    "plocate",     // launcher: files searched in the home folder's index (at each keystroke, search.rs)
    "pw-play",     // system sounds (login, alert, USB key), ONLY if they are on; ends by itself
    "rm",          // settings: storage (thumbnails erased, folder computed by the piece)
    "satty",       // capture: edit (click on the notification)
    "scanimage",   // settings: scanners (list, scan to PNG)
    "sh",          // lanceur : tuyau `cliphist decode | wl-copy`
    "sha256sum",   // dictation: checksum of the downloaded model
    "snapper",     // settings: list of the system's snapshots (read only)
    "squeekboard", // settings: on-screen keyboard, started SHOWN by `env SQUEEKBOARD_DEBUG=force-show` ONLY when opened, ended by pkill
    "systemctl",   // launcher (restart, shut down), game mode (tumblerd)
    "tar",         // dictation: extraction of the model
    "tesseract",   // capture: « Copy the text » (text of a capture, on demand)
    "thunar",      // disks: « Open » button of the « key mounted » notification
    "updatedb",    // launcher: file name index rebuilt on opening if older than search::AGE_MAX (plocate), BACKGROUND
    "wf-recorder", // dashboard: screen recording (Super+Alt+R)
    "wl-copy",     // launcher: emoji, pinned, clipboard; capture: copied image
    "wpctl",       // barre, jauge : volume
    "wtype",       // launcher: typed emoji; dictation: text typed in the active window
];

/// Programs of BACKGROUND upkeep nobody waits on: `launching::spawn` starts them at the lowest CPU and disk priority
/// (`SCHED_IDLE` + idle I/O class), whatever door launched them. Measured 08/12/2026: updatedb on a 120 000-file
/// home took 5.2 s of CPU beside the launcher's own frames. 🛑 Never a program the user waits on (capture, search
/// answer, typing): under SCHED_IDLE it may starve. Each name MUST also be in `PROGRAMS`.
pub const BACKGROUND: &[&str] = &["updatedb"];

/// NAMED refusal of an undeclared fixed program.
/// Launches that open a window the USER works in (argv prefixes): ONLY through `launch_app` (own systemd scope).
/// 🛑 Through `launch` the window stays in coquille.service and DIES at every restart of the coquille (KillMode=mixed:
/// crash, live update; 13/12/2026). `allowed_argv` refuses them by name; a new one is added HERE, never let through.
pub const APPS: &[&[&str]] = &[&["gio", "open"], &["satty"], &["thunar"]];

/// The door of every launch of the shell's own programs (`launch`, `launch_reading`, `launch_input`, `launch_text`):
/// a user's window is refused (it belongs to `launch_app`), then the program must be declared in `PROGRAMS`.
pub fn allowed_argv(argv: &[&str]) -> Result<(), String> {
    if APPS.iter().any(|a| argv.starts_with(a)) {
        return Err(format!("'{}' opens a window of the user: ctx.launch_app (own scope), never ctx.launch (it would die with the coquille)", argv.join(" ")));
    }
    allowed(argv.first().copied().unwrap_or(""))
}

pub fn allowed(program: &str) -> Result<(), String> {
    if PROGRAMS.contains(&program) {
        Ok(())
    } else {
        Err(format!("program '{program}' missing from programs::PROGRAMS (its package would not be checked): declare it there, or `launch_app` for a user's app"))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sorted_list_without_duplicates_and_named_refusal() {
        let mut t = PROGRAMS.to_vec();
        t.sort();
        t.dedup();
        assert_eq!(t, PROGRAMS, "sorted, without duplicates");
        assert_eq!(allowed("wpctl"), Ok(()));
        assert!(allowed("wofi").unwrap_err().contains("missing"));
        assert!(allowed("").is_err());
    }

    #[test]
    fn a_user_window_is_refused_outside_launch_app() {
        for a in APPS {
            assert_eq!(allowed(a[0]), Ok(()), "{a:?}: its package is checked through PROGRAMS");
            let mut argv = a.to_vec();
            argv.push("/x");
            assert!(allowed_argv(&argv).unwrap_err().contains("ctx.launch_app"), "{argv:?}");
        }
        assert_eq!(allowed_argv(&["gio", "info", "-a", "x"]), Ok(()), "gio that opens no window");
        assert_eq!(allowed_argv(&["gio", "trash", "--empty"]), Ok(()));
        assert!(allowed_argv(&["wofi"]).unwrap_err().contains("missing"));
    }

    #[test]
    fn background_programs_are_declared_programs() {
        assert!(BACKGROUND.contains(&"updatedb"), "the file index walks the whole home: background");
        for p in BACKGROUND {
            assert_eq!(allowed(p), Ok(()), "{p}: background but missing from PROGRAMS");
        }
        assert!(!BACKGROUND.contains(&"wtype"), "typing is awaited by the user: never background");
    }

    // Each fixed argv of a piece passes the door: test `programs_declared` IN each piece (osd, launcher,
    // dashboard; dictation: `steps_allowed`, `wtype_argv_safe_and_bounded`), one crate per piece since 29/11.
}
