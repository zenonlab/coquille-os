//! THE DESKTOP FROZEN, NOT CRASHED (31/12/2026). macOS watches its WindowServer and starts it again when it no longer
//! answers; without that, the picture stays still for ever and only the power button is left.
//! Two watchers, on the minute the shell already wakes for (nothing more at rest):
//! - Hyprland, asked one question by the shell. `REPRISE_FIGE_S` seconds without an answer (coquille/reprise.sh, 0 = never):
//!   it is ended, and comes back as after any crash, terminals and applications in their place;
//! - the shell itself, by systemd (`WatchdogSec=` of coquille.service): a minute that no longer comes, it is started again.
//! 🛑 Time comes from the kernel's running clock: a sleep of the computer never counts as a silence.

use crate::bus::hypr;
use std::os::fd::{AsRawFd, OwnedFd};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

/// `REPRISE_FIGE_S` of coquille/reprise.sh (same value: test below).
const SILENCE_S: u64 = 60;
/// Time left to write its crash report, before the kernel ends it.
const REPORT_S: u64 = 20;

/// The user's own value, else ours. `None` = never. PURE.
fn silence(own: Option<&str>) -> Option<Duration> {
    let kept = own.and_then(|t| t.lines().filter_map(|l| l.strip_prefix("REPRISE_FIGE_S=")).filter_map(|v| v.parse().ok()).next_back());
    Some(kept.unwrap_or(SILENCE_S)).filter(|s| *s > 0).map(Duration::from_secs)
}

/// Asks, waits, ends it if it stayed silent. `true` = it was frozen.
fn check() -> bool {
    let Some(limit) = silence(crate::files::own("reprise.conf").as_deref()) else { return false };
    let Some(pid) = hypr::frozen::silent(limit) else { return false };
    eprintln!("coquille: Hyprland (pid {pid}) has not answered for {} s: frozen, started again", limit.as_secs());
    // The pidfd is this process and no other, even if the number is given again.
    let Some(fd) = super::pidfd_of(pid) else { return false };
    for (signal, wait) in [(libc::SIGABRT, limit.as_secs().min(REPORT_S)), (libc::SIGKILL, REPORT_S)] {
        if end_within(&fd, signal, Duration::from_secs(wait)) {
            return true;
        }
    }
    eprintln!("coquille: Hyprland (pid {pid}) cannot be ended: held by the kernel");
    true
}

/// Sends the signal and waits for the end. `true` = ended.
fn end_within(fd: &OwnedFd, signal: i32, wait: Duration) -> bool {
    // SAFETY: a pidfd we own, no `siginfo`, no flag; `poll` writes only `revents` of our own structure.
    unsafe {
        libc::syscall(libc::SYS_pidfd_send_signal, fd.as_raw_fd(), signal, std::ptr::null::<libc::siginfo_t>(), 0);
        let mut p = libc::pollfd { fd: fd.as_raw_fd(), events: libc::POLLIN, revents: 0 };
        libc::poll(&raw mut p, 1, wait.as_millis() as libc::c_int) == 1
    }
}

/// `coquille bureau-fige`: the same check at once, by hand (a console, a test). 1 = it was frozen.
pub fn main() -> i32 {
    i32::from(check())
}

/// Each minute, from the loop: never waits here.
pub fn minute() {
    if let Some(s) = std::env::var_os("NOTIFY_SOCKET")
        && let Err(e) = alive(std::path::Path::new(&s))
    {
        eprintln!("coquille: systemd not told that the shell is alive: {e}");
    }
    static ASKED: AtomicBool = AtomicBool::new(false);
    if ASKED.swap(true, Ordering::AcqRel) {
        return;
    }
    let started = std::thread::Builder::new().name("desktop-frozen".into()).spawn(|| {
        check();
        ASKED.store(false, Ordering::Release);
    });
    if started.is_err() {
        ASKED.store(false, Ordering::Release);
    }
}

/// sd_notify(3): one datagram.
fn alive(socket: &std::path::Path) -> std::io::Result<()> {
    std::os::unix::net::UnixDatagram::unbound()?.send_to(b"WATCHDOG=1", socket).map(|_| ())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_silence_is_the_users_or_the_one_of_reprise() {
        assert_eq!(silence(None), Some(Duration::from_secs(60)));
        assert_eq!(silence(Some("REPRISE_APPLIS=0\nREPRISE_FIGE_S=5\n")), Some(Duration::from_secs(5)));
        assert_eq!(silence(Some("REPRISE_FIGE_S=x\n")), Some(Duration::from_secs(60)));
        assert_eq!(silence(Some("REPRISE_FIGE_S=0\n")), None, "0 = never");
        assert!(include_str!("../reprise.sh").contains(&format!("\nREPRISE_FIGE_S={SILENCE_S} ")));
    }

    #[test]
    fn systemd_hears_that_the_shell_is_alive() {
        let f = std::env::temp_dir().join(format!("coquille-alive-{}", std::process::id()));
        let s = std::os::unix::net::UnixDatagram::bind(&f).unwrap();
        alive(&f).unwrap();
        let mut t = [0; 32];
        let n = s.recv(&mut t).unwrap();
        assert_eq!(&t[..n], b"WATCHDOG=1");
        std::fs::remove_file(&f).unwrap();
        assert!(alive(&f).is_err());
        assert!(include_str!("../coquille.service").contains("\nWatchdogSec=3min\n"), "the minute has nobody to tell");
    }

    #[test]
    fn a_process_is_ended_and_seen_ended() {
        let mut c = crate::launching::signals_renders(&mut std::process::Command::new("cat")).stdin(std::process::Stdio::piped()).spawn().unwrap();
        let fd = crate::pidfd_of(c.id()).unwrap();
        assert!(!super::end_within(&fd, 0, Duration::ZERO), "alive, only asked");
        assert!(super::end_within(&fd, libc::SIGKILL, Duration::from_secs(5)));
        c.wait().unwrap();
    }
}
