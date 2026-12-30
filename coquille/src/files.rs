//! The shell's BOUNDED FOLDERS (rule « space is declared »): screenshots in the user's Pictures folder, video
//! recordings in the Videos folder (piece `tableau`, which reuses THIS module: a single eviction policy). Base folder
//! = `xdg::user_dir`, sub-folder and prefix TRANSLATED by the caller (`trc!("folder", …)`): « Images/Captures » in
//! French, « Pictures/Screenshots » in English; the policies below carry the ENGLISH prefix.
//!
//! 🛑 DECLARED cap (count AND bytes) + eviction of the OLDEST at each new write, in the same gesture.
//! 🛑 Eviction touches ONLY the files named by the shell (`<prefix>-YYYY-MM-DD_HH-MM-SS[-n].<ext>`):
//! never a file the person put or renamed themselves in this folder.
//! Complexity: O(F log F) per write (F = files of the folder, capped), no watching of the folder at rest.

use std::path::{Path, PathBuf};

/// Policy of a bounded folder.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Cap {
    pub prefix: &'static str,
    pub extension: &'static str,
    pub number: usize,
    pub bytes: u64,
}

/// Screenshots: 2,000 images, 2 GiB (≈ 6,000 interface captures of 300 KB: the byte cap decides
/// for screens full of photos).
pub const CAPTURES: Cap = Cap { prefix: "Screenshot", extension: "png", number: 2_000, bytes: 2 << 30 };
/// Video recordings: 40 files, 30 GiB (≈ 8 h at 8 Mbit/s).
pub const VIDEOS: Cap = Cap { prefix: "Recording", extension: "mp4", number: 40, bytes: 30 << 30 };

/// Dated name, alphabetical order = chronological order.
pub fn name_date(p: &Cap, date: &chrono::DateTime<chrono::Local>) -> String {
    format!("{}-{}.{}", p.prefix, date.format("%Y-%m-%d_%H-%M-%S"), p.extension)
}

/// Was this file named by the shell for this folder?
pub fn is_a_we(p: &Cap, name: &str) -> bool {
    let Some(rest) = name.strip_prefix(p.prefix).and_then(|r| r.strip_prefix('-')) else { return false };
    let Some(body) = rest.strip_suffix(p.extension).and_then(|r| r.strip_suffix('.')) else { return false };
    let (date, suite) = body.split_at(body.len().min(19));
    let template = "0000-00-00_00-00-00";
    date.len() == 19
        && date.bytes().zip(template.bytes()).all(|(c, g)| if g == b'0' { c.is_ascii_digit() } else { c == g })
        && (suite.is_empty() || suite.strip_prefix('-').is_some_and(|n| !n.is_empty() && n.bytes().all(|c| c.is_ascii_digit())))
}

/// Files to delete so that, AFTER adding a new file of `nouveau` bytes, the folder stays under the
/// cap. `fichiers` = (name, bytes) of THIS folder; only those `is_a_we` count and leave, from the oldest to
/// the most recent. PURE.
pub fn a_evict(p: &Cap, files: &[(String, u64)], new: u64) -> Vec<String> {
    let mut ours: Vec<&(String, u64)> = files.iter().filter(|(n, _)| is_a_we(p, n)).collect();
    ours.sort_by(|a, b| a.0.cmp(&b.0));
    let mut number = ours.len() + 1;
    let mut bytes: u64 = ours.iter().map(|(_, o)| o).sum::<u64>() + new;
    let mut leave = Vec::new();
    for (name, o) in ours {
        if number <= p.number && bytes <= p.bytes {
            break;
        }
        leave.push(name.clone());
        number -= 1;
        bytes -= o;
    }
    leave
}

/// `<base>/<sub>` (e.g. `~/Images` + `Captures`), created if needed. `base` = the user's folder (`xdg::user_dir`);
/// none (no `user-dirs.dirs`, folder disabled) ⇒ $HOME, as `xdg-user-dir` answers. HOME absent ⇒ named refusal.
pub fn folder(base: Option<PathBuf>, sub: &str) -> Result<PathBuf, String> {
    let base = match base {
        Some(b) => b,
        None => PathBuf::from(std::env::var_os("HOME").ok_or("HOME missing: folder unknown")?),
    };
    let d = base.join(sub);
    std::fs::create_dir_all(&d).map_err(|e| format!("create {}: {e}", d.display()))?;
    Ok(d)
}

/// Free path for a new dated file (suffix `-2`, `-3`... if the same second is already taken).
pub fn path_new(d: &Path, p: &Cap, date: &chrono::DateTime<chrono::Local>) -> PathBuf {
    let base = name_date(p, date);
    let c = d.join(&base);
    if !c.exists() {
        return c;
    }
    let trunk = base.trim_end_matches(&format!(".{}", p.extension)).to_string();
    (2..).map(|n| d.join(format!("{trunk}-{n}.{}", p.extension))).find(|c| !c.exists()).unwrap_or(c)
}

/// TEMPORARY name of a file being written: `.<name>.part`, hidden, in the SAME folder (the final `rename`
/// is atomic only on the same file system). 🛑 MANDATORY for every write of a capture: without it, the
/// dated file is visible HALF written (grim compresses as a stream: 1 s and more in the VM, measured on 28/11), and a
/// reader (Thunar, a thumbnail, a test) reads a truncated image.
pub fn temporary(c: &Path) -> PathBuf {
    let name = c.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default();
    c.with_file_name(format!(".{name}.part"))
}

/// Temporary left by an interrupted write (shell killed during grim)? Only those of OUR names.
pub fn is_our_temporary(p: &Cap, name: &str) -> bool {
    name.strip_prefix('.').and_then(|r| r.strip_suffix(".part")).is_some_and(|n| is_a_we(p, n))
}

/// Removes the orphan temporaries of `d` (called when NO write is in progress: bound = 0 at rest).
pub fn remove_temporary(d: &Path, p: &Cap) -> usize {
    let Ok(reading) = std::fs::read_dir(d) else { return 0 };
    reading
        .flatten()
        .filter(|e| e.file_name().to_str().is_some_and(|n| is_our_temporary(p, n)))
        .filter(|e| std::fs::remove_file(e.path()).is_ok())
        .count()
}

/// Text of one of the shell's own settings files (`xdg::own`); absent or unreadable ⇒ `None` (the caller's defaults).
pub fn own(name: &str) -> Option<String> {
    std::fs::read_to_string(coquille_xdg::own(name)?).ok()
}

/// Writes one of the shell's own settings files (atomic). Error = technical detail, said by the caller.
pub fn save_own(name: &str, text: &str) -> Result<(), String> {
    let p = coquille_xdg::own(name).ok_or_else(|| format!("neither XDG_CONFIG_HOME nor HOME: {name} not saved"))?;
    write_atomic(&p, text.as_bytes())
}

/// Writes `octets` in one VISIBLE go: parent folder created, temporary then `rename` (atomic). SINGLE SOURCE of
/// the atomic write (guard 90: dock, launcher and dashboard copied it before 03/12/2026).
pub fn write_atomic(c: &Path, bytes: &[u8]) -> Result<(), String> {
    if let Some(d) = c.parent().filter(|d| !d.as_os_str().is_empty()) {
        std::fs::create_dir_all(d).map_err(|e| format!("create {}: {e}", d.display()))?;
    }
    let t = temporary(c);
    std::fs::write(&t, bytes).map_err(|e| format!("write {}: {e}", t.display()))?;
    std::fs::rename(&t, c).map_err(|e| {
        let _ = std::fs::remove_file(&t);
        format!("rename {}: {e}", c.display())
    })
}

/// Evicts in `d` what `a_evict` designates for an addition of `nouveau` bytes. Returns the DELETED names (measure of
/// what the eviction really removed, written to the journal by the caller).
pub fn evict(d: &Path, p: &Cap, new: u64) -> Vec<String> {
    let Ok(reading) = std::fs::read_dir(d) else { return vec![] };
    let files: Vec<(String, u64)> = reading
        .flatten()
        .filter(|e| e.file_type().is_ok_and(|t| t.is_file()))
        .filter_map(|e| Some((e.file_name().into_string().ok()?, e.metadata().ok()?.len())))
        .collect();
    a_evict(p, &files, new).into_iter().filter(|n| std::fs::remove_file(d.join(n)).is_ok()).collect()
}

/// Root of the arch-config REPOSITORY (hyprland.lua, emojis-fr.txt) for the tests of every crate: 🛑 never
/// `env!("CARGO_MANIFEST_DIR")` elsewhere (each crate lives in `crates/<name>`, the path would change silently).
#[cfg(any(test, feature = "essais"))]
pub fn repo() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../..")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn temporary_hidden_and_never_evicted_like_a_capture() {
        let c = Path::new("/x/Screenshot-2026-11-28_21-52-33.png");
        let t = temporary(c);
        assert_eq!(t, Path::new("/x/.Screenshot-2026-11-28_21-52-33.png.part"));
        let n = t.file_name().unwrap().to_str().unwrap();
        assert!(!is_a_we(&CAPTURES, n), "a temporary is never counted as a capture");
        assert!(is_our_temporary(&CAPTURES, n));
        assert!(!is_our_temporary(&CAPTURES, ".mon-dessin.png.part"), "never a file of the person");
        assert!(!is_our_temporary(&CAPTURES, "Screenshot-2026-11-28_21-52-33.png"));
    }

    #[test]
    fn atomic_write_then_orphans_removed() {
        let d = std::env::temp_dir().join(format!("coquille-atomique-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        let c = d.join("Screenshot-2026-11-28_21-52-33.png");
        write_atomic(&c, b"png").unwrap();
        assert_eq!(std::fs::read(&c).unwrap(), b"png");
        assert!(!temporary(&c).exists(), "the temporary is renamed, never left");
        std::fs::write(d.join(".Screenshot-2026-11-28_21-52-34.png.part"), b"tronque").unwrap();
        std::fs::write(d.join(".autre.part"), b"a moi").unwrap();
        assert_eq!(remove_temporary(&d, &CAPTURES), 1);
        assert!(d.join(".autre.part").exists(), "a file of the person stays");
        std::fs::remove_dir_all(&d).unwrap();
    }

    const P: Cap = Cap { prefix: "Capture", extension: "png", number: 3, bytes: 100 };

    #[test]
    fn names_dated_and_recognized() {
        use chrono::TimeZone;
        let d = chrono::Local.with_ymd_and_hms(2026, 11, 28, 14, 3, 22).unwrap();
        assert_eq!(name_date(&CAPTURES, &d), "Screenshot-2026-11-28_14-03-22.png");
        assert_eq!(name_date(&VIDEOS, &d), "Recording-2026-11-28_14-03-22.mp4");
        assert!(is_a_we(&P, "Capture-2026-11-28_14-03-22.png"));
        assert!(is_a_we(&P, "Capture-2026-11-28_14-03-22-12.png"));
        for n in ["Capture-2026-11-28_14-03-22.jpg", "capture-2026-11-28_14-03-22.png", "Capture-mon-chat.png", "Capture-2026-11-28_14-03-22-.png",
            "Capture-2026-11-28_14-03-2x.png", "Photo-2026-11-28_14-03-22.png", "Capture-2026-11-28_14-03-22-a.png"]
        {
            assert!(!is_a_we(&P, n), "{n}");
        }
    }

    #[test]
    fn eviction_of_oldest_only_ours() {
        let f = |n: &str, o: u64| (n.to_string(), o);
        let files = vec![
            f("Capture-2026-11-28_10-00-00.png", 10),
            f("Capture-2026-11-27_10-00-00.png", 10),
            f("mon-dessin.png", 1000),
            f("Capture-2026-11-28_11-00-00.png", 10),
        ];
        // Count: 3 of ours + 1 new = 4 > 3 ⇒ the OLDEST leaves (the 27th), never « mon-dessin ».
        assert_eq!(a_evict(&P, &files, 10), vec!["Capture-2026-11-27_10-00-00.png"]);
        // Bytes: 30 + 75 = 105 > 100 ⇒ one departure (then 95 ≤ 100); the count required it already.
        assert_eq!(a_evict(&P, &files, 75), vec!["Capture-2026-11-27_10-00-00.png"]);
        // 30 + 85 = 115 ⇒ one departure (105, still too much), two departures (95): the bytes decide.
        assert_eq!(a_evict(&P, &files, 85).len(), 2);
        // Under both caps: nothing.
        assert!(a_evict(&P, &files[..2], 10).is_empty());
        // A new one bigger than the cap empties everything of ours, never the rest.
        assert_eq!(a_evict(&P, &files, 1_000).len(), 3);
    }

    /// Eviction PROVEN on disk: we count what it DELETES (a cleaner that matches nothing would be silent).
    #[test]
    fn eviction_real_measured() {
        let d = std::env::temp_dir().join(format!("coquille-captures-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        for n in ["Capture-2026-01-01_00-00-00.png", "Capture-2026-01-02_00-00-00.png", "Capture-2026-01-03_00-00-00.png", "a-moi.png"] {
            std::fs::write(d.join(n), b"0123456789").unwrap();
        }
        let gone = evict(&d, &P, 10);
        assert_eq!(gone, vec!["Capture-2026-01-01_00-00-00.png"]);
        assert!(!d.join(&gone[0]).exists() && d.join("a-moi.png").exists());
        use chrono::TimeZone;
        let date = chrono::Local.with_ymd_and_hms(2026, 1, 2, 0, 0, 0).unwrap();
        assert_eq!(path_new(&d, &P, &date).file_name().unwrap(), "Capture-2026-01-02_00-00-00-2.png");
        std::fs::remove_dir_all(&d).unwrap();
    }
}
