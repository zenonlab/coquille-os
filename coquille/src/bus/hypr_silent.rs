//! A Hyprland that is there and says nothing: asked, never guessed from a clock.

use super::{ask, common};
use std::time::Duration;

/// Pid of a Hyprland that is there and gives NO answer within `limit`. Dead, or refusing = `None`: somebody else's matter.
pub fn silent(limit: Duration) -> Option<u32> {
    silent_in(&common::folder_hypr()?, limit)
}

fn silent_in(folder: &std::path::Path, limit: Duration) -> Option<u32> {
    use std::io::ErrorKind::{TimedOut, WouldBlock};
    let e = ask(folder, "version", limit).err()?;
    if !matches!(e.kind(), TimedOut | WouldBlock) {
        return None;
    }
    std::fs::read_to_string(folder.join("hyprland.lock")).ok()?.lines().next()?.trim().parse().ok()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    #[test]
    fn only_a_hyprland_that_is_there_and_silent_is_frozen() {
        let d = std::env::temp_dir().join(format!("coquille-silent-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        let short = Duration::from_millis(50);
        std::fs::write(d.join("hyprland.lock"), "4242\nwayland-1\n").unwrap();
        assert_eq!(silent_in(&d, short), None, "dead: not frozen");
        let l = std::os::unix::net::UnixListener::bind(d.join(".socket.sock")).unwrap();
        assert_eq!(silent_in(&d, short), Some(4242), "it takes the question and says nothing");
        drop(l.accept().unwrap());
        let answering = std::thread::spawn(move || {
            let (mut s, _) = l.accept().unwrap();
            s.write_all(b"Hyprland").unwrap();
        });
        assert_eq!(silent_in(&d, Duration::from_secs(5)), None, "it answers");
        answering.join().unwrap();
        std::fs::remove_dir_all(&d).unwrap();
    }
}
