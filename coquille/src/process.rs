//! CORE — reading the user's PROCESSES in /proc (came from the dashboard on 04/12/2026: the dashboard and
//! Settings > Power, battery use per application, need it; a piece never imports another).
//! 🛑 Read ONLY at the request of a visible panel: no piece reads /proc at rest.

use std::os::unix::fs::MetadataExt;

/// Raw reading of a process: (pid, name, user + system processor ticks, resident memory in KiB).
pub type Reading = (u32, String, u64, u64);

/// /proc/<pid>/stat: (name, user + system processor time in ticks). The name is in parentheses and MAY
/// contain spaces and parentheses: we cut at the LAST closing parenthesis.
pub fn read_stat_process(t: &str) -> Option<(String, u64)> {
    let (a, b) = (t.find('(')?, t.rfind(')')?);
    let name = t.get(a + 1..b)?.to_string();
    let fields: Vec<&str> = t.get(b + 1..)?.split_whitespace().collect();
    // After « ) »: state(3) ppid(4) ... utime(14) stime(15) ⇒ indices 11 and 12 of this rest.
    let utime: u64 = fields.get(11)?.parse().ok()?;
    let stime: u64 = fields.get(12)?.parse().ok()?;
    Some((name, utime + stime))
}

/// Name cut at 15 bytes ⇒ whole name taken from the first word of `/proc/<pid>/cmdline` (without the path), only if it
/// STARTS with the cut name (otherwise the program changed its title: we keep the kernel's name). PURE.
pub fn name_integer(off: &str, cmdline: &[u8]) -> String {
    let first = cmdline.split(|&b| b == 0).next().unwrap_or_default();
    let base = String::from_utf8_lossy(first.rsplit(|&b| b == b'/').next().unwrap_or_default()).to_string();
    if base.starts_with(off) { base } else { off.to_string() }
}

/// Processes of user `uid` (kernel threads excluded: zero resident memory). I/O: /proc.
pub fn read_process(uid: u32) -> Vec<Reading> {
    let page_kib = (unsafe { libc::sysconf(libc::_SC_PAGESIZE) }.max(4096) / 1024) as u64;
    let Ok(d) = std::fs::read_dir("/proc") else { return vec![] };
    d.flatten()
        .filter_map(|e| {
            let pid: u32 = e.file_name().to_str()?.parse().ok()?;
            if e.metadata().ok()?.uid() != uid {
                return None;
            }
            let (mut name, tics) = read_stat_process(&std::fs::read_to_string(e.path().join("stat")).ok()?)?;
            if name.len() == 15 {
                // The kernel cuts the name at 15 bytes (TASK_COMM_LEN): the whole name comes from the command line.
                if let Ok(c) = std::fs::read(e.path().join("cmdline")) {
                    name = name_integer(&name, &c);
                }
            }
            let pages: u64 = std::fs::read_to_string(e.path().join("statm")).ok()?.split_whitespace().nth(1)?.parse().ok()?;
            (pages > 0).then_some((pid, name, tics, pages * page_kib))
        })
        .collect()
}

/// `/proc/<pid>/stat` ⇒ start of the process, in ticks since the PC started (field 22, proc_pid_stat(5)). PURE: read
/// after the LAST `)`, a name may hold spaces and parentheses.
pub fn stat_start(stat: &str) -> Option<u64> {
    stat.rsplit_once(')')?.1.split_whitespace().nth(19)?.parse().ok()
}

/// Ticks since the PC started ⇒ microseconds of the clock systemd dates its units with. The kernel counts sleep in the
/// first, systemd does not in the second: `asleep_us` is taken off. PURE. A sleep AFTER the start makes the answer too
/// early, never too late.
pub fn ticks_to_monotonic_us(ticks: u64, per_second: u64, asleep_us: u64) -> u64 {
    (ticks.saturating_mul(1_000_000) / per_second.max(1)).saturating_sub(asleep_us)
}

/// Start of a living process, on the clock of `systemctl show -p …TimestampMonotonic`.
pub fn started_monotonic_us(pid: u32) -> Option<u64> {
    let ticks = stat_start(&std::fs::read_to_string(format!("/proc/{pid}/stat")).ok()?)?;
    let now = |clock| {
        let mut t = libc::timespec { tv_sec: 0, tv_nsec: 0 };
        (unsafe { libc::clock_gettime(clock, &mut t) } == 0).then_some(t.tv_sec as u64 * 1_000_000 + t.tv_nsec as u64 / 1_000)
    };
    let asleep = now(libc::CLOCK_BOOTTIME)?.saturating_sub(now(libc::CLOCK_MONOTONIC)?);
    Some(ticks_to_monotonic_us(ticks, unsafe { libc::sysconf(libc::_SC_CLK_TCK) }.max(1) as u64, asleep))
}

/// User of the current process (the session's).
pub fn uid() -> u32 {
    unsafe { libc::getuid() }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn start_of_a_process_on_the_clock_of_systemd() {
        let stat = "638 (a) b (c)) S 1 638 638 0 -1 4194560 100 0 0 0 5 6 0 0 20 0 1 0 4242 1000 50";
        assert_eq!(stat_start(stat), Some(4242));
        assert_eq!(stat_start("638 (cut) S 1"), None);
        assert_eq!(ticks_to_monotonic_us(4242, 100, 0), 42_420_000);
        assert_eq!(ticks_to_monotonic_us(4242, 100, 2_420_000), 40_000_000, "sleep is not counted by systemd");
        assert_eq!(ticks_to_monotonic_us(1, 100, 2_420_000), 0);
        // The real clock: this very process started after the PC did, and before now.
        let mine = started_monotonic_us(std::process::id()).expect("own start readable");
        assert!(mine > 0 && started_monotonic_us(u32::MAX).is_none());
    }

    #[test]
    fn stat_with_parentheses_and_spaces_in_name() {
        let t = "1234 (Web Content (x)) S 1 1234 1234 0 -1 4194560 100 0 0 0 70 30 0 0 20 0 30 0 100 0 0";
        assert_eq!(read_stat_process(t), Some(("Web Content (x)".into(), 100)));
        assert_eq!(read_stat_process("1 (a) S"), None);
    }

    #[test]
    fn full_name_from_command_line() {
        assert_eq!(name_integer("systemd-nsresou", b"/usr/lib/systemd/systemd-nsresourced\0--x\0"), "systemd-nsresourced");
        assert_eq!(name_integer("Web Content", b"/usr/lib/firefox/firefox\0-contentproc\0"), "Web Content", "title changed: the kernel's name");
        assert_eq!(name_integer("abcdefghijklmno", b""), "abcdefghijklmno");
    }

    /// Real I/O: the test's own process is listed, with memory.
    #[test]
    fn reads_the_real_user_processes() {
        let me = std::process::id();
        let v = read_process(uid());
        assert!(v.iter().any(|(p, _, _, m)| *p == me && *m > 0), "the test sees itself in /proc");
    }
}
