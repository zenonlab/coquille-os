//! The machine's disks, ONE BY ONE (like « Disk 0 (C:) », « Disk 1 (E:) » of Windows' Performance tab).
//! 🛑 MULTI-DISK: each whole disk is tracked separately, never added up. The kernel does NOT say which disk a
//! process writes to (`/proc/<pid>/io` = total): a program's Disk column is a total (Windows too);
//! the detail per disk lives HERE, from `/proc/diskstats` (kernel doc « iostats.rst »).
//! Read ONLY with the panel visible; O(D) per second (D = disks, < 20).

use std::collections::HashMap;

/// Cumulated counters of a disk (`/proc/diskstats`): sectors of 512 bytes (ALWAYS 512, iostats doc) and
/// milliseconds spent doing I/O (`io_ticks`, field 10: basis of Windows' « active time »).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Counters {
    pub sectors_read: u64,
    pub sectors_written: u64,
    pub ms_active: u64,
}

/// `name ⇒ counters` for each line of /proc/diskstats. PURE.
pub fn read_diskstats(t: &str) -> HashMap<String, Counters> {
    t.lines()
        .filter_map(|l| {
            let c: Vec<&str> = l.split_whitespace().collect();
            // major minor name | reads merges sectors_read ms | writes merges sectors_written ms | in_progress io_ticks ...
            let n = |i: usize| c.get(i).and_then(|v| v.parse::<u64>().ok());
            Some((c.get(2)?.to_string(), Counters { sectors_read: n(5)?, sectors_written: n(9)?, ms_active: n(12)? }))
        })
        .collect()
}

/// WHOLE disk to show? Leaves out loops, RAM disks and zram (they are not physical disks). PURE.
pub fn is_disk_shows(name: &str) -> bool {
    !["loop", "ram", "zram", "sr", "fd"].iter().any(|p| name.starts_with(p))
}

/// Parent disk of a partition (`nvme0n1p2` ⇒ `nvme0n1`, `sda1` ⇒ `sda`): the LONGEST disk name that prefixes it.
pub fn parent<'a>(partition: &str, disks: &'a [String]) -> Option<&'a String> {
    disks.iter().filter(|d| partition.starts_with(d.as_str())).max_by_key(|d| d.len())
}

/// Mount points per disk from /proc/mounts (`/dev/<partition> <point> ...`), without duplicates (btrfs
/// subvolumes mounted several times). Spaces in the point are coded `\040` by the kernel. PURE.
pub fn mounts(mounts: &str, disks: &[String]) -> HashMap<String, Vec<String>> {
    let mut r: HashMap<String, Vec<String>> = HashMap::new();
    for l in mounts.lines() {
        let mut m = l.split_whitespace();
        let (Some(src), Some(point)) = (m.next(), m.next()) else { continue };
        let Some(part) = src.strip_prefix("/dev/") else { continue };
        if let Some(d) = parent(part, disks) {
            let point = point.replace("\\040", " ");
            let v = r.entry(d.clone()).or_default();
            if !v.contains(&point) {
                v.push(point);
            }
        }
    }
    r
}

/// A disk on screen.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Disk {
    pub name: String,
    pub model: String,
    /// `Some(true)` SSD, `Some(false)` hard disk, `None` unknown (never guessed).
    pub ssd: Option<bool>,
    pub size_bytes: u64,
    pub mounts: Vec<String>,
    /// Active time 0..1, read and write in bytes/s (0 on the first reading).
    pub active: f32,
    pub read_os: u64,
    pub written_os: u64,
}

/// Rates of a disk between two readings `elapsed_ms` apart. PURE.
pub fn rates(a: Counters, b: Counters, elapsed_ms: u64) -> (f32, u64, u64) {
    if elapsed_ms == 0 {
        return (0.0, 0, 0);
    }
    let by_s = |s: u64| s * 512 * 1000 / elapsed_ms;
    (
        (b.ms_active.saturating_sub(a.ms_active) as f32 / elapsed_ms as f32).min(1.0),
        by_s(b.sectors_read.saturating_sub(a.sectors_read)),
        by_s(b.sectors_written.saturating_sub(a.sectors_written)),
    )
}

/// Reads every disk (I/O: /sys/block, /proc/diskstats, /proc/mounts); `prec` = counters of the previous reading.
pub fn read(prec: &HashMap<String, Counters>, elapsed_ms: u64) -> (Vec<Disk>, HashMap<String, Counters>) {
    let mut names: Vec<String> = std::fs::read_dir("/sys/block")
        .map(|d| d.flatten().map(|e| e.file_name().to_string_lossy().to_string()).filter(|n| is_disk_shows(n)).collect())
        .unwrap_or_default();
    names.sort();
    let stats = read_diskstats(&std::fs::read_to_string("/proc/diskstats").unwrap_or_default());
    let mount_map = mounts(&std::fs::read_to_string("/proc/mounts").unwrap_or_default(), &names);
    let read_sys = |n: &str, f: &str| std::fs::read_to_string(format!("/sys/block/{n}/{f}")).ok().map(|s| s.trim().to_string());
    let mut guard = HashMap::new();
    let v = names
        .iter()
        .map(|n| {
            let c = stats.get(n).copied().unwrap_or_default();
            let (active, read_os, written_os) = prec.get(n).map(|&a| rates(a, c, elapsed_ms)).unwrap_or_default();
            guard.insert(n.clone(), c);
            Disk {
                name: n.clone(),
                model: read_sys(n, "device/model").unwrap_or_default(),
                ssd: read_sys(n, "queue/rotational").map(|r| r == "0"),
                size_bytes: read_sys(n, "size").and_then(|s| s.parse::<u64>().ok()).unwrap_or(0) * 512,
                mounts: mount_map.get(n).cloned().unwrap_or_default(),
                active,
                read_os,
                written_os,
            }
        })
        .collect();
    (v, guard)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn counters_by_disk() {
        let t = " 259       0 nvme0n1 100 0 2000 50 300 0 4000 60 0 900 110\n 259       1 nvme0n1p1 1 0 8 0 0 0 0 0 0 1 0\n   8       0 sda 5 0 10 1 0 0 0 0 0 7 1\n";
        let s = read_diskstats(t);
        assert_eq!(s["nvme0n1"], Counters { sectors_read: 2000, sectors_written: 4000, ms_active: 900 });
        assert_eq!(s["sda"].ms_active, 7);
        assert_eq!(s.len(), 3);
    }

    #[test]
    fn only_real_disks() {
        assert!(is_disk_shows("nvme1n1") && is_disk_shows("sda") && is_disk_shows("dm-0"));
        assert!(!is_disk_shows("loop3") && !is_disk_shows("zram0") && !is_disk_shows("ram0"));
    }

    #[test]
    fn partitions_filed_under_their_disk() {
        let d = vec!["nvme0n1".to_string(), "nvme1n1".to_string(), "sda".to_string(), "sdaa".to_string()];
        assert_eq!(parent("nvme1n1p2", &d).map(String::as_str), Some("nvme1n1"));
        assert_eq!(parent("sdaa1", &d).map(String::as_str), Some("sdaa"), "the longest prefix wins");
        let m = "/dev/nvme1n1p2 / btrfs rw 0 0\n/dev/nvme1n1p2 /home btrfs rw 0 0\n/dev/nvme1n1p2 /home btrfs rw 0 0\n\
                 /dev/sda1 /mnt/Mes\\040jeux ext4 rw 0 0\nproc /proc proc rw 0 0\n";
        let r = mounts(m, &d);
        assert_eq!(r["nvme1n1"], vec!["/", "/home"], "subvolumes: without duplicates");
        assert_eq!(r["sda"], vec!["/mnt/Mes jeux"]);
        assert!(!r.contains_key("nvme0n1"));
    }

    #[test]
    fn activity_and_rates() {
        let a = Counters { sectors_read: 0, sectors_written: 0, ms_active: 0 };
        let b = Counters { sectors_read: 2048, sectors_written: 4096, ms_active: 250 };
        assert_eq!(rates(a, b, 500), (0.5, 2_097_152, 4_194_304));
        assert_eq!(rates(a, b, 0), (0.0, 0, 0));
        assert_eq!(rates(a, Counters { ms_active: 9999, ..b }, 500).0, 1.0, "bounded at 100 %");
    }

    /// Real I/O: the test machine has at least one readable disk.
    #[test]
    fn reads_the_real_disks() {
        let (v, c) = read(&HashMap::new(), 0);
        assert!(!v.is_empty() && v.len() == c.len(), "at least one disk, one counter per disk");
    }
}
