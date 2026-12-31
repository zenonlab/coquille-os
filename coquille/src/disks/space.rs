//! THE DISK FILLS UP (31/12/2026): a full disk makes programs crash and lose what they save. Windows and macOS say it
//! before; here it was found out by the first failure. Read on the core's minute (the bar already wakes for it: one kernel
//! question, no program), said ONCE, and again only after the room came back.
//! 🔑 Setting: `~/.config/coquille/disque-plein.conf`, one number = GiB left under which it is said; `0` = never.

use coquille_foundation::disk_space::Room;

pub const FILE: &str = "disque-plein.conf";
const GIB: u64 = 1 << 30;

/// Bytes left under which it is said: the user's number, else 5 % of the disk, never more than 10 GiB.
pub fn limit(setting: Option<&str>, total: u64) -> u64 {
    setting.and_then(|t| t.trim().parse::<u64>().ok()).map_or_else(|| (total / 20).min(10 * GIB), |n| n.saturating_mul(GIB))
}

#[derive(Default)]
pub struct Watch {
    said: bool,
}

impl Watch {
    /// To be said now? Armed again once half more than the limit is free: around the limit, never a message a minute.
    pub fn low(&mut self, r: Room, limit: u64) -> bool {
        if r.free >= limit.saturating_add(limit / 2) {
            self.said = false;
        }
        let now = r.free < limit && !self.said;
        self.said |= now;
        now
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_limit_follows_the_disk_and_the_user() {
        assert_eq!(limit(None, 40 * GIB), 2 * GIB);
        assert_eq!(limit(None, 4000 * GIB), 10 * GIB, "a big disk does not cry with 200 GiB left");
        assert_eq!(limit(Some("25\n"), 40 * GIB), 25 * GIB);
        assert_eq!(limit(Some("0"), 40 * GIB), 0, "never");
        assert_eq!(limit(Some("lots"), 40 * GIB), 2 * GIB, "unreadable: the default");
    }

    #[test]
    fn said_once_and_again_after_the_room_came_back() {
        let mut w = Watch::default();
        let at = |free: u64| Room { free, total: 1000 };
        assert!(!w.low(at(100), 100), "at the limit: not yet");
        assert!(w.low(at(99), 100));
        assert!(!w.low(at(10), 100), "said once");
        assert!(!w.low(at(149), 100));
        assert!(!w.low(at(99), 100), "around the limit: not again");
        assert!(!w.low(at(150), 100));
        assert!(w.low(at(99), 100), "room came back, then left again");
        assert!(!Watch::default().low(at(0), 0), "0 = never");
    }
}
