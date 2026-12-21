//! Settings > Storage (function 7, 30/11/2026): PURE decisions, tested. I/O in `space_piece.rs`.
//! Model: Windows 11 (Storage + clean-up recommendations) and macOS (Storage). Pareto: TWO short processes on
//! entering the section (`df`, `du` from coreutils, already in the base system), nothing at rest, no library.
//! - Disks = file systems on a `/dev/…` device; one disk mounted several times (btrfs subvolumes:
//!   /, /home, /.snapshots) is shown ONCE only, under its shortest mount point.
//! - Space to free (sizes measured by `du`): package cache (`pkexec pacman -Sc` keeps the INSTALLED
//!   versions: a rollback stays possible through the snapshots), trash (`gio trash --empty`, the freedesktop
//!   rule: every trash, removable disks included), thumbnails (`rm -rf`, made again when needed).
//! Known, not done (outside the finish line of 30/11): system journals (journald caps itself at 10 % of the disk).

use coquille_foundation::{n_, tr, trf, trn};
use crate::sizes;

pub const DISKS: &[&str] = &["df", "-B1", "--output=source,fstype,size,used,avail,target"];
pub const CACHE_PACKAGES: &str = "/var/cache/pacman/pkg";
pub const CLEAN_CACHE: &[&str] = &["pkexec", "pacman", "-Sc", "--noconfirm"];
pub const EMPTY_TRASH: &[&str] = &["gio", "trash", "--empty"];

/// The three places to free, in the order shown (title, what it is).
pub const PLACES: [(&str, &str); 3] = [
    (n_!("Package cache"), n_!("Software downloaded by updates. The installed versions are kept.")),
    (n_!("Trash"), n_!("Deleted files, on every disk. They can no longer be restored.")),
    (n_!("Thumbnails"), n_!("Previews of images and videos, made again when a folder is reopened.")),
];

/// `du -sb` of the three places (absent folders: du says so on its error output, the size is 0).
pub fn measure(trash: &str, thumbnails: &str) -> Vec<String> {
    ["du", "-sb", "--", CACHE_PACKAGES, trash, thumbnails].iter().map(|s| s.to_string()).collect()
}
/// 🛑 `thumbnails` MUST be the folder computed by the piece (never a text coming from the interface).
pub fn erase_thumbnails(thumbnails: &str) -> Vec<String> {
    ["rm", "-rf", "--", thumbnails].iter().map(|s| s.to_string()).collect()
}

#[derive(Debug, Clone, PartialEq)]
pub struct Disk {
    pub source: String,
    /// File system type (`btrfs`, `vfat`…): Settings > Backup keeps only the btrfs ones.
    pub fstype: String,
    pub montage: String,
    pub size: u64,
    pub busy: u64,
    pub free: u64,
}

impl Disk {
    pub fn name(&self) -> String {
        if self.montage == "/" { tr!("System disk").into() } else { self.montage.clone() }
    }
    pub fn detail(&self) -> String {
        trf!("{} free of {}", sizes::readable(self.free), sizes::capacity(self.size))
    }
    pub fn part(&self) -> f32 {
        if self.size == 0 { 0.0 } else { (self.busy as f64 / self.size as f64).clamp(0.0, 1.0) as f32 }
    }
}

/// Output of `df -B1 --output=…`: the first line (TRANSLATED headers) is skipped; only the `/dev/…` remain.
pub fn read_disks(output: &str) -> Vec<Disk> {
    let mut v: Vec<Disk> = Vec::new();
    for l in output.lines().skip(1) {
        let m: Vec<&str> = l.split_whitespace().collect();
        let [source, fstype, size, busy, free, montage @ ..] = m.as_slice() else { continue };
        if !source.starts_with("/dev/") || montage.is_empty() || matches!(*fstype, "squashfs" | "iso9660") {
            continue;
        }
        let (Ok(size), Ok(busy), Ok(free)) = (size.parse(), busy.parse(), free.parse()) else { continue };
        // Mount point with spaces: df keeps them as they are, we glue them back.
        let d = Disk { source: source.to_string(), fstype: fstype.to_string(), montage: montage.join(" "), size, busy, free };
        match v.iter_mut().find(|x| x.source == d.source) {
            Some(x) if d.montage.len() < x.montage.len() => *x = d,
            Some(_) => {}
            None => v.push(d),
        }
    }
    v.sort_by(|a, b| (a.montage != "/").cmp(&(b.montage != "/")).then(a.montage.cmp(&b.montage)));
    v
}

/// Output of `du -sb a b c` ⇒ size of each requested path, in order (absent = 0).
pub fn read_sizes(output: &str, paths: &[&str]) -> Vec<u64> {
    paths
        .iter()
        .map(|c| output.lines().find_map(|l| l.split_once('\t').filter(|(_, p)| p == c).and_then(|(t, _)| t.trim().parse().ok())).unwrap_or(0))
        .collect()
}

/// Command of the automatic clean-up timer (gap 3/21): enabled AND started, or disabled AND stopped. PURE.
pub fn timer(active: bool) -> [&'static str; 5] {
    ["systemctl", "--user", if active { "enable" } else { "disable" }, "--now", "coquille-nettoyage.timer"]
}

/// Sentence under the switch: summary of the last run (`(timestamp, bytes, files)`). PURE.
pub fn note_auto(active: bool, report: Option<(i64, u64, u64)>) -> String {
    let base = tr!("Every day: trash and cache older than 30 days.");
    match (active, report) {
        (false, _) => tr!("Off. When on, it removes the trash and the cache older than 30 days every day.").into(),
        (true, None) => trf!("{} First pass during the day.", base),
        (true, Some((when, bytes, n))) => trf!(
            "{} Last pass {}: {} freed ({}).",
            base,
            crate::hour::moment(when),
            sizes::readable(bytes),
            trn!("{} file", "{} files", n)
        ),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cleanup_automatic() {
        assert_eq!(timer(true)[2], "enable");
        assert_eq!(timer(false), ["systemctl", "--user", "disable", "--now", "coquille-nettoyage.timer"]);
        assert!(note_auto(false, Some((0, 5, 1))).starts_with("Off."), "off: never a report");
        assert!(note_auto(true, None).ends_with("First pass during the day."));
        let n = note_auto(true, Some((1_796_400_000, 2_500_000, 12)));
        assert!(n.contains("2.5 MB freed (12 files)"), "{n}");
    }

    #[test]
    fn disks_read_once_each() {
        // Form read in the VM (btrfs in subvolumes, coreutils 9 df, French session) on 30/11/2026.
        let s = "Sys. de fichiers Type     Taille   Utilisé Disponible Monté sur\n\
                 /dev/vda2 btrfs 21464350720 9663676416 11071209472 /\n\
                 tmpfs tmpfs 1048576000 4096 1048571904 /tmp\n\
                 /dev/vda2 btrfs 21464350720 9663676416 11071209472 /home\n\
                 /dev/vda1 vfat 535805952 64000000 471805952 /boot\n\
                 /dev/sdb1 vfat 1000000 1000 999000 /run/media/arch/MA CLE\n";
        let d = read_disks(s);
        assert_eq!(d.iter().map(|x| x.montage.as_str()).collect::<Vec<_>>(), ["/", "/boot", "/run/media/arch/MA CLE"]);
        assert_eq!(d[0].name(), "System disk");
        assert_eq!(d[0].detail(), "11.1 GB free of 21 GB");
        assert!((d[0].part() - 0.45).abs() < 0.01);
        assert_eq!(d[2].fstype, "vfat");
        assert_eq!(Disk { source: "/dev/x".into(), fstype: "btrfs".into(), montage: "/x".into(), size: 0, busy: 0, free: 0 }.part(), 0.0);
    }

    #[test]
    fn sizes_in_order_missing_means_zero() {
        let s = "52428800\t/var/cache/pacman/pkg\n1048576\t/home/a/.local/share/Trash\n";
        assert_eq!(read_sizes(s, &["/var/cache/pacman/pkg", "/home/a/.local/share/Trash", "/home/a/.cache/thumbnails"]), [52428800, 1048576, 0]);
    }

    #[test]
    fn programs_declared() {
        for argv in [DISKS.to_vec(), CLEAN_CACHE.to_vec(), EMPTY_TRASH.to_vec()] {
            assert_eq!(crate::programs::allowed(argv[0]), Ok(()), "{argv:?}");
        }
        assert_eq!(crate::programs::allowed(&measure("a", "b")[0]), Ok(()));
        assert_eq!(crate::programs::allowed(&erase_thumbnails("b")[0]), Ok(()));
        assert_eq!(crate::programs::allowed(CLEAN_CACHE[1]), Ok(()));
        assert_eq!(erase_thumbnails("/h/.cache/thumbnails"), ["rm", "-rf", "--", "/h/.cache/thumbnails"]);
    }
}
