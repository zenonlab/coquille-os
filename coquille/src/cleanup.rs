//! CORE — AUTOMATIC CLEANUP (OS gap 3/21, 04/12/2026; doc `coquille-cleanup.md`). Model: Windows 11's « Storage
//! Sense » (trash older than 30 days, temporary files), without its permanent service:
//! - 🛑 OFF by default (`Switch::Cleanup`). Enabled, it is the user systemd TIMER
//!   `coquille-nettoyage.timer` (daily, `Persistent=true`) that runs `coquille nettoyer`, a SHORT process:
//!   0 process and 0 wake-up of the shell at rest.
//! - Removed: THIS user's trash whose `DeletionDate` (freedesktop Trash 1.0 spec, local time) is more than
//!   30 days old; files of the XDG cache (thumbnails included) not READ for 30 days (access date, `relatime` keeps it
//!   to within a day). Never `cache/coquille` (converted animated wallpaper, read only when its daemon starts).
//! - Known, not done: trashes of removable disks, package cache (requires the administrator: stays a gesture
//!   of Settings > Storage).
//! - Summary kept in `$XDG_STATE_HOME/coquille/nettoyage` (one line, rewritten): read by Settings > Storage.

use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime};

/// Age beyond which we remove (Windows offers 30 days by default for the trash).
pub const AGE: Duration = Duration::from_secs(30 * 24 * 3600);

/// THIS user's trash and thumbnails (`None` = neither XDG nor HOME). ONLY copy: Settings > Storage too.
pub fn trash() -> Option<PathBuf> {
    Some(crate::xdg::data()?.join("Trash"))
}
pub fn thumbnails() -> Option<PathBuf> {
    Some(crate::xdg::cache()?.join("thumbnails"))
}

/// `DeletionDate` d'un `.trashinfo` (`2026-12-04T10:00:00`, heure locale). PURE.
pub fn date_suppression(info: &str) -> Option<chrono::NaiveDateTime> {
    let v = info.lines().find_map(|l| l.trim().strip_prefix("DeletionDate="))?;
    chrono::NaiveDateTime::parse_from_str(v.trim(), "%Y-%m-%dT%H:%M:%S").ok()
}

/// Deleted more than `AGE` ago? Future date (clock changed) = never. PURE.
pub fn trash_stale(deleted: chrono::NaiveDateTime, now: chrono::NaiveDateTime) -> bool {
    (now - deleted).to_std().is_ok_and(|d| d > AGE)
}

/// Cache file not read for more than `AGE`? PURE.
pub fn cache_stale(read: SystemTime, now: SystemTime) -> bool {
    now.duration_since(read).is_ok_and(|d| d > AGE)
}

/// What was removed.
#[derive(Debug, Default, PartialEq, Eq)]
pub struct Report {
    pub trash: u64,
    pub thumbnails: u64,
    pub cache: u64,
    pub files: u64,
}

impl Report {
    pub fn bytes(&self) -> u64 {
        self.trash + self.thumbnails + self.cache
    }
    /// Line of the state file: `<timestamp> <bytes> <files>`.
    pub fn line(&self, when: i64) -> String {
        format!("{when} {} {}\n", self.bytes(), self.files)
    }
}

/// Line of the state file ⇒ (timestamp, bytes, files). PURE.
pub fn read_line(t: &str) -> Option<(i64, u64, u64)> {
    let mut m = t.split_whitespace();
    Some((m.next()?.parse().ok()?, m.next()?.parse().ok()?, m.next()?.parse().ok()?))
}

pub fn state() -> Option<PathBuf> {
    Some(crate::xdg::state()?.join("coquille/nettoyage"))
}

/// Size of a file or a folder (links never followed) and number of files.
fn size(p: &Path) -> (u64, u64) {
    let Ok(m) = std::fs::symlink_metadata(p) else { return (0, 0) };
    if !m.is_dir() {
        return (m.len(), 1);
    }
    std::fs::read_dir(p).into_iter().flatten().flatten().map(|e| size(&e.path())).fold((0, 0), |a, b| (a.0 + b.0, a.1 + b.1))
}

/// Trash: each outdated `info/X.trashinfo` removes `files/X` then the info (the spec's order: the info last).
fn empty_trash(c: &Path, now: chrono::NaiveDateTime, b: &mut Report) {
    for e in std::fs::read_dir(c.join("info")).into_iter().flatten().flatten() {
        let info = e.path();
        let Some(name) = info.file_name().and_then(|n| n.to_str()).and_then(|n| n.strip_suffix(".trashinfo")) else { continue };
        let Some(d) = std::fs::read_to_string(&info).ok().as_deref().and_then(date_suppression) else { continue };
        if !trash_stale(d, now) {
            continue;
        }
        let f = c.join("files").join(name);
        let (o, n) = size(&f);
        let gone = match std::fs::symlink_metadata(&f) {
            Ok(m) if m.is_dir() => std::fs::remove_dir_all(&f),
            Ok(_) => std::fs::remove_file(&f),
            Err(_) => Ok(()),
        };
        match gone.and_then(|_| std::fs::remove_file(&info)) {
            Ok(()) => {
                b.trash += o;
                b.files += n;
            }
            Err(e) => eprintln!("coquille nettoyer: trash {name}: {e}"),
        }
    }
}

/// Cache: files not read for `AGE` (folders walked, links never followed), `cache/coquille` spared.
fn empty_cache(d: &Path, spared: &Path, thumbnails: &Path, now: SystemTime, b: &mut Report) {
    if d == spared {
        return;
    }
    for e in std::fs::read_dir(d).into_iter().flatten().flatten() {
        let p = e.path();
        let Ok(m) = std::fs::symlink_metadata(&p) else { continue };
        if m.is_dir() {
            empty_cache(&p, spared, thumbnails, now, b);
        } else if m.accessed().is_ok_and(|read| cache_stale(read, now)) && std::fs::remove_file(&p).is_ok() {
            if p.starts_with(thumbnails) {
                b.thumbnails += m.len();
            } else {
                b.cache += m.len();
            }
            b.files += 1;
        }
    }
}

/// `coquille nettoyer` (systemd timer): cleans, writes the summary, returns 0. Off ⇒ nothing (the timer should not
/// run, but the switch is read again: a single authority).
pub fn main() -> i32 {
    use crate::switches::Switch;
    if !Switch::Cleanup.active() {
        eprintln!("coquille nettoyer: off in Settings, nothing done");
        return 0;
    }
    let mut b = Report::default();
    if let Some(c) = trash() {
        empty_trash(&c, chrono::Local::now().naive_local(), &mut b);
    }
    if let (Some(c), Some(m)) = (crate::xdg::cache(), thumbnails()) {
        empty_cache(&c, &c.join("coquille"), &m, SystemTime::now(), &mut b);
    }
    eprintln!(
        "coquille nettoyer: {} freed ({} files: trash {}, thumbnails {}, cache {})",
        crate::sizes::readable(b.bytes()),
        b.files,
        b.trash,
        b.thumbnails,
        b.cache
    );
    match state() {
        Some(e) => match crate::files::write_atomic(&e, b.line(chrono::Local::now().timestamp()).as_bytes()) {
            Ok(()) => 0,
            Err(x) => {
                eprintln!("coquille nettoyer: report not written: {x}");
                1
            }
        },
        None => 1,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn trash_dates() {
        let d = date_suppression("[Trash Info]\nPath=/home/a/x.txt\nDeletionDate=2026-10-01T08:30:00\n").unwrap();
        let p = |s| chrono::NaiveDateTime::parse_from_str(s, "%Y-%m-%dT%H:%M:%S").unwrap();
        assert!(trash_stale(d, p("2026-11-01T08:30:01")), "31 days: removed");
        assert!(!trash_stale(d, p("2026-10-31T08:29:59")), "30 days: kept");
        assert!(!trash_stale(d, p("2026-09-01T00:00:00")), "future date: kept");
        assert!(date_suppression("[Trash Info]\nPath=/x\n").is_none(), "without a date: never removed");
    }

    #[test]
    fn cache_and_report() {
        let t = SystemTime::UNIX_EPOCH + Duration::from_secs(100 * 24 * 3600);
        assert!(cache_stale(t - AGE - Duration::from_secs(1), t));
        assert!(!cache_stale(t - AGE, t));
        let b = Report { trash: 10, thumbnails: 5, cache: 1, files: 3 };
        assert_eq!(read_line(&b.line(42)), Some((42, 16, 3)));
        assert_eq!(read_line("x"), None);
    }

    /// Real folder: outdated and recent trash, cache read and not read, the shell's cache spared.
    #[test]
    fn cleans_a_real_folder() {
        let r = std::env::temp_dir().join(format!("coquille-nettoyage-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&r);
        let (c, k) = (r.join("Trash"), r.join("cache"));
        for d in [c.join("info"), c.join("files/vieux-dossier"), k.join("thumbnails/large"), k.join("coquille"), k.join("appli")] {
            std::fs::create_dir_all(d).unwrap();
        }
        std::fs::write(c.join("files/vieux-dossier/a"), b"12345").unwrap();
        std::fs::write(c.join("info/vieux-dossier.trashinfo"), "[Trash Info]\nDeletionDate=2026-01-01T00:00:00\n").unwrap();
        std::fs::write(c.join("files/recent"), b"1").unwrap();
        std::fs::write(c.join("info/recent.trashinfo"), "[Trash Info]\nDeletionDate=2026-12-03T00:00:00\n").unwrap();
        for f in ["thumbnails/large/m.png", "coquille/fond.gif", "appli/vieux"] {
            std::fs::write(k.join(f), b"123").unwrap();
        }
        let mut b = Report::default();
        let now = chrono::NaiveDateTime::parse_from_str("2026-12-04T00:00:00", "%Y-%m-%dT%H:%M:%S").unwrap();
        empty_trash(&c, now, &mut b);
        // Access dates read in 60 days: the whole cache is outdated, except what is spared.
        empty_cache(&k, &k.join("coquille"), &k.join("thumbnails"), SystemTime::now() + 2 * AGE, &mut b);
        assert_eq!(b, Report { trash: 5, thumbnails: 3, cache: 3, files: 3 });
        assert!(!c.join("files/vieux-dossier").exists() && !c.join("info/vieux-dossier.trashinfo").exists());
        assert!(c.join("files/recent").exists() && c.join("info/recent.trashinfo").exists(), "recent kept");
        assert!(k.join("coquille/fond.gif").exists(), "the shell's cache spared");
        let _ = std::fs::remove_dir_all(&r);
    }
}
