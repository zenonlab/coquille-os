//! System load and list of programs, read in /proc. 🛑 Read ONLY while the panel is visible,
//! every 1 s (Slint timer asked by the piece, stopped on closing: nothing at rest); the list of programs
//! ONLY while the Processes section is visible.
//! Complexity: O(P) file reads per second (P = the user's processes, typically < 500), sort
//! O(P log P), kept state = one table pid ⇒ processor time, BOUNDED by P and emptied on closing.

use coquille_foundation::trf;
use std::collections::HashMap;
// Reading of processes (`Reading`, `read_process`): core `processus` (04/12/2026).
use crate::process::Reading;

/// `cpu` line of /proc/stat: total time and idle time (idle + iowait), in ticks.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Cpu {
    pub total: u64,
    pub inactive: u64,
}

pub fn read_cpu(stat: &str) -> Option<Cpu> {
    let l = stat.lines().find(|l| l.starts_with("cpu "))?;
    let v: Vec<u64> = l.split_whitespace().skip(1).filter_map(|x| x.parse().ok()).collect();
    if v.len() < 4 {
        return None;
    }
    // user nice system idle iowait irq softirq steal (guest is ALREADY counted in user: we stop at steal).
    let total = v.iter().take(8).sum();
    Some(Cpu { total, inactive: v[3] + v.get(4).copied().unwrap_or(0) })
}

/// Busy share between two surveys (0..1).
pub fn load(a: Cpu, b: Cpu) -> f32 {
    let t = b.total.saturating_sub(a.total);
    if t == 0 {
        return 0.0;
    }
    1.0 - b.inactive.saturating_sub(a.inactive) as f32 / t as f32
}

/// /proc/meminfo : (total, disponible) en Kio.
pub fn read_memory(meminfo: &str) -> Option<(u64, u64)> {
    let field = |name: &str| meminfo.lines().find_map(|l| l.strip_prefix(name)).and_then(|r| r.split_whitespace().next()?.parse().ok());
    Some((field("MemTotal:")?, field("MemAvailable:")?))
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Process {
    pub pid: u32,
    pub name: String,
    /// Share of the WHOLE machine (0..1), like Windows' task manager.
    pub cpu: f32,
    pub memory_kib: u64,
    /// Bytes/s read + written on storage (0 at the 1st survey: no history).
    pub disk_os: u64,
    /// One entry per touched card, sorted by address: MULTI-CARD, never added together.
    pub cards: Vec<UsageCard>,
}

/// What a process takes on ONE card.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct UsageCard {
    pub address: String,
    pub vram_kib: u64,
    /// Engine time / elapsed time (0..1, bounded: several engines can exceed 1).
    pub load: f32,
}

/// Disk + cards survey of a process, kept from one second to the next for the rates.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct MeasureEs {
    pub io: Option<Io>,
    pub cards: HashMap<String, (u64, u64)>,
}

/// Fills `disk_os` and `cartes` from the previous measure (`prec`) and the current one; `elapsed_ns` = real time
/// between the two. A pid without history has 0 rate and 0 load, but its card memory is shown. PURE.
pub fn complete(v: &mut [Process], prec: &HashMap<u32, MeasureEs>, now: &HashMap<u32, MeasureEs>, elapsed_ns: u64) {
    for p in v.iter_mut() {
        let Some(m) = now.get(&p.pid) else { continue };
        let before = prec.get(&p.pid);
        p.disk_os = match (before.and_then(|a| a.io), m.io) {
            (Some(a), Some(b)) if elapsed_ns > 0 => {
                let bytes = b.read.saturating_sub(a.read) + b.written.saturating_sub(a.written);
                (bytes as u128 * 1_000_000_000 / elapsed_ns as u128) as u64
            }
            _ => 0,
        };
        let mut cards: Vec<UsageCard> = m
            .cards
            .iter()
            .map(|(adr, &(vram, engine))| {
                let load = match before.and_then(|a| a.cards.get(adr)) {
                    Some(&(_, m0)) if elapsed_ns > 0 => (engine.saturating_sub(m0) as f64 / elapsed_ns as f64).min(1.0) as f32,
                    _ => 0.0,
                };
                UsageCard { address: adr.clone(), vram_kib: vram, load }
            })
            .collect();
        cards.sort_by(|a, b| a.address.cmp(&b.address));
        p.cards = cards;
    }
}

/// Rate, memory and percentage of the dashboard: the ONE size brick of the socle (05/12/2026: a French copy lived
/// here). Names kept for the dashboard's call sites.
pub use crate::sizes::{rate, memory as size, percent};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Sort {
    #[default]
    Memory,
    Processor,
    Disk,
    /// Card memory, ALL cards added for ranking only (the display separates them).
    Card,
}

impl Sort {
    /// Column number of the interface (ui.slint `sort`): 0 memory, 1 processor, 2 disk, 3 card.
    pub fn from(n: i32) -> Sort {
        match n {
            1 => Sort::Processor,
            2 => Sort::Disk,
            3 => Sort::Card,
            _ => Sort::Memory,
        }
    }
    pub fn number(self) -> i32 {
        match self {
            Sort::Memory => 0,
            Sort::Processor => 1,
            Sort::Disk => 2,
            Sort::Card => 3,
        }
    }
}

/// Computes the processor share since the previous survey (`prec`: pid ⇒ ticks) and returns the new table. A new
/// pid counts 0 % this round (no history). PURE.
pub fn compute(prec: &HashMap<u32, u64>, readings: Vec<Reading>, delta_total: u64) -> (Vec<Process>, HashMap<u32, u64>) {
    let mut table = HashMap::with_capacity(readings.len());
    let v = readings
        .into_iter()
        .map(|(pid, name, tics, memory_kib)| {
            let cpu = match prec.get(&pid) {
                Some(&before) if delta_total > 0 => tics.saturating_sub(before) as f32 / delta_total as f32,
                _ => 0.0,
            };
            table.insert(pid, tics);
            Process { pid, name, cpu, memory_kib, ..Default::default() }
        })
        .collect();
    (v, table)
}

/// The first `n` according to the sort (tie: by name then pid, stable order on screen).
pub fn sort(mut v: Vec<Process>, sort: Sort, n: usize) -> Vec<Process> {
    v.sort_by(|a, b| {
        let c = match sort {
            Sort::Memory => b.memory_kib.cmp(&a.memory_kib),
            Sort::Processor => b.cpu.total_cmp(&a.cpu),
            Sort::Disk => b.disk_os.cmp(&a.disk_os),
            Sort::Card => vram(b).cmp(&vram(a)),
        };
        c.then_with(|| a.name.cmp(&b.name)).then(a.pid.cmp(&b.pid))
    });
    v.truncate(n);
    v
}

fn vram(p: &Process) -> u64 {
    p.cards.iter().map(|c| c.vram_kib).sum()
}

/// Short name of a card for a column: from the 1st word that carries a digit, with the acronym before it
/// (« Radeon RX 9060 XT » ⇒ « RX 9060 XT », « GeForce RTX 4090 » ⇒ « RTX 4090 », « Arc A770 » ⇒ « A770 »). PURE.
pub fn name_short(name: &str) -> String {
    let words: Vec<&str> = name.split_whitespace().collect();
    let Some(i) = words.iter().position(|m| m.chars().any(|c| c.is_ascii_digit())) else { return name.to_string() };
    let start = if i > 0 && words[i - 1].len() <= 3 && words[i - 1].chars().all(|c| c.is_ascii_uppercase()) { i - 1 } else { i };
    words[start..].join(" ")
}

/// « Graphics card » column of a program. A single card in the machine ⇒ without its name; several ⇒ each
/// touched card named (« RX 9060 XT 120 MB · RX 7900 XT 9.8 GB »), never added together. `names`: address ⇒ short name.
pub fn text_cards(p: &Process, names: &HashMap<String, String>) -> String {
    let one_only = names.len() <= 1;
    p.cards
        .iter()
        .map(|c| {
            let load = if c.load > 0.0 { format!(" {}", percent(c.load)) } else { String::new() };
            let value = format!("{}{load}", size(c.vram_kib));
            if one_only {
                value
            } else {
                let name = names.get(&c.address).cloned().unwrap_or_else(|| c.address.clone());
                format!("{name} {value}")
            }
        })
        .collect::<Vec<_>>()
        .join(" · ")
}


/// Bytes really read and written ON STORAGE by a process (`/proc/<pid>/io`, fields `read_bytes` and
/// `write_bytes`: kernel doc « proc.rst », §3.3; never `rchar`/`wchar`, which also count pipes and cache).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Io {
    pub read: u64,
    pub written: u64,
}

pub fn read_io(t: &str) -> Option<Io> {
    let field = |name: &str| t.lines().find_map(|l| l.strip_prefix(name)).and_then(|r| r.trim().parse().ok());
    Some(Io { read: field("read_bytes:")?, written: field("write_bytes:")? })
}

/// A graphics card client seen through a DRM descriptor (`/proc/<pid>/fdinfo/<fd>`, kernel doc « drm-usage-stats »):
/// card (`drm-pdev`, PCI address: tells the 9060 from the 7900), client (`drm-client-id`), card memory in
/// KiB (`drm-memory-vram` or `drm-total-vram`) and cumulated engine time in ns (sum of the `drm-engine-*`).
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct ClientCard {
    pub card: String,
    pub client: u64,
    pub vram_kib: u64,
    pub engine_ns: u64,
}

/// Value `N unit` of an fdinfo field, brought to KiB (kernel units: without unit = bytes, KiB, MiB, GiB).
fn kib(v: &str) -> Option<u64> {
    let mut m = v.split_whitespace();
    let n: u64 = m.next()?.parse().ok()?;
    Some(match m.next() {
        None => n / 1024,
        Some("KiB") => n,
        Some("MiB") => n * 1024,
        Some("GiB") => n * 1024 * 1024,
        Some(_) => return None,
    })
}

/// `None` if the descriptor is not a DRM client (no `drm-client-id`). PURE.
pub fn read_fdinfo_drm(t: &str) -> Option<ClientCard> {
    let mut c = ClientCard::default();
    let mut vu = false;
    for l in t.lines() {
        let Some((key, val)) = l.split_once(':') else { continue };
        let val = val.trim();
        match key {
            "drm-pdev" => c.card = val.to_string(),
            "drm-client-id" => {
                c.client = val.parse().ok()?;
                vu = true;
            }
            // Old name (amdgpu) then standard name: the same quantity, we keep the largest seen.
            "drm-memory-vram" | "drm-total-vram" => c.vram_kib = c.vram_kib.max(kib(val)?),
            _ if key.starts_with("drm-engine-") && !key.starts_with("drm-engine-capacity") => {
                c.engine_ns += val.split_whitespace().next()?.parse::<u64>().ok()?;
            }
            _ => {}
        }
    }
    vu.then_some(c)
}

/// The same client is seen through SEVERAL descriptors (dup, fork): we count it once per (card, client),
/// then add per card. Returns card ⇒ (vram KiB, engine time ns). PURE.
pub fn by_card(clients: Vec<ClientCard>) -> HashMap<String, (u64, u64)> {
    let mut unique: HashMap<(String, u64), ClientCard> = HashMap::new();
    for c in clients {
        unique.entry((c.card.clone(), c.client)).or_insert(c);
    }
    let mut r: HashMap<String, (u64, u64)> = HashMap::new();
    for c in unique.into_values() {
        let e = r.entry(c.card).or_default();
        e.0 += c.vram_kib;
        e.1 += c.engine_ns;
    }
    r
}

/// Disk and cards of ONE process (I/O: /proc; unreadable = empty, never a shown error).
pub fn read_disk_and_cards(pid: u32) -> (Option<Io>, HashMap<String, (u64, u64)>) {
    let base = std::path::PathBuf::from(format!("/proc/{pid}"));
    let io = std::fs::read_to_string(base.join("io")).ok().and_then(|t| read_io(&t));
    let mut clients = vec![];
    if let Ok(d) = std::fs::read_dir(base.join("fdinfo")) {
        for e in d.flatten() {
            if let Some(c) = std::fs::read_to_string(e.path()).ok().and_then(|t| read_fdinfo_drm(&t)) {
                clients.push(c);
            }
        }
    }
    (io, by_card(clients))
}

/// A graphics card of the machine, seen by the kernel (`/sys/class/drm/cardN/device`). MULTI-CARD: the key is
/// the PCI address (`0000:03:00.0`), the same as the processes' `drm-pdev`: never a `cardN` number, which may
/// change from one boot to the next.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Card {
    pub address: String,
    pub name: String,
    /// Engine load 0..1 (`gpu_busy_percent`, amdgpu); `None` = the driver does not give it (never an invented 0).
    pub load: Option<f32>,
    pub vram_used_kib: Option<u64>,
    pub vram_total_kib: Option<u64>,
}

/// Reads each card (I/O: /sys, `/usr/share/hwdata/pci.ids`). Unreadable = field `None`. One card = one address:
/// the `cardN` and `renderD` of the same card are merged.
pub fn read_cards() -> Vec<Card> {
    let (ids, _) = crate::hardware::bases(std::path::Path::new("/"));   // SINGLE brick of the core (the only reader of pci.ids)
    let read = |p: &std::path::Path| std::fs::read_to_string(p).ok().map(|s| s.trim().to_string());
    let hex = |s: Option<String>| s.and_then(|v| u16::from_str_radix(v.trim_start_matches("0x"), 16).ok());
    let mut views: Vec<Card> = vec![];
    let Ok(d) = std::fs::read_dir("/sys/class/drm") else { return views };
    for e in d.flatten() {
        let n = e.file_name().to_string_lossy().to_string();
        if !n.starts_with("card") || n.contains('-') {
            continue; // card0-DP-1 = an output, not a card
        }
        let dev = e.path().join("device");
        let Some(address) = std::fs::canonicalize(&dev).ok().and_then(|p| p.file_name().map(|f| f.to_string_lossy().to_string())) else { continue };
        if views.iter().any(|c| c.address == address) {
            continue;
        }
        let name = match (hex(read(&dev.join("vendor"))), hex(read(&dev.join("device")))) {
            (Some(f), Some(a)) => crate::hardware::input(&ids, &format!("{f:04x}"), &format!("{a:04x}")).and_then(|e| crate::hardware::name_commercial(&e)).unwrap_or_else(|| format!("Carte {address}")),
            _ => trf!("Card {}", address),
        };
        let number = |f: &str| read(&dev.join(f)).and_then(|v| v.parse::<u64>().ok());
        views.push(Card {
            name,
            load: number("gpu_busy_percent").map(|p| p as f32 / 100.0),
            vram_used_kib: number("mem_info_vram_used").map(|o| o / 1024),
            vram_total_kib: number("mem_info_vram_total").map(|o| o / 1024),
            address,
        });
    }
    views.sort_by(|a, b| a.address.cmp(&b.address));
    views
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_and_multi_card_column() {
        assert_eq!(name_short("Radeon RX 9060 XT"), "RX 9060 XT");
        assert_eq!(name_short("GeForce RTX 4090"), "RTX 4090");
        assert_eq!(name_short("Arc A770"), "A770");
        assert_eq!(name_short("Carte"), "Carte");
        let p = Process {
            cards: vec![
                UsageCard { address: "a".into(), vram_kib: 122_880, load: 0.0 },
                UsageCard { address: "b".into(), vram_kib: 10_276_045, load: 0.42 },
            ],
            ..Default::default()
        };
        let two = HashMap::from([("a".to_string(), "RX 9060 XT".to_string()), ("b".to_string(), "RX 7900 XT".to_string())]);
        assert_eq!(text_cards(&p, &two), "RX 9060 XT 120 MB · RX 7900 XT 9.8 GB 42%");
        let one = HashMap::from([("a".to_string(), "RX 9060 XT".to_string())]);
        let q = Process { cards: vec![p.cards[0].clone()], ..Default::default() };
        assert_eq!(text_cards(&q, &one), "120 MB", "a single card: no name");
        assert_eq!(text_cards(&Process::default(), &two), "");
        let mut v = vec![q.clone(), p.clone(), Process { disk_os: 9, ..Default::default() }];
        v = sort(v, Sort::Card, 3);
        assert_eq!(v[0].cards.len(), 2, "card sort = total card memory");
        assert_eq!(sort(v, Sort::Disk, 1)[0].disk_os, 9);
        for n in 0..4 {
            assert_eq!(Sort::from(n).number(), n);
        }
    }

    #[test]
    fn rates_per_program_and_per_card() {
        let a = "0000:03:00.0".to_string();
        let b = "0000:0b:00.0".to_string();
        let prec = HashMap::from([(1, MeasureEs { io: Some(Io { read: 0, written: 0 }), cards: HashMap::from([(a.clone(), (10, 0))]) })]);
        let now = HashMap::from([
            (1, MeasureEs { io: Some(Io { read: 1_048_576, written: 1_048_576 }), cards: HashMap::from([(a.clone(), (20, 250_000_000)), (b.clone(), (5, 9))]) }),
            (2, MeasureEs { io: Some(Io { read: 99, written: 0 }), cards: HashMap::from([(b.clone(), (64, 1))]) }),
        ]);
        let mut v = vec![Process { pid: 1, ..Default::default() }, Process { pid: 2, ..Default::default() }];
        complete(&mut v, &prec, &now, 500_000_000);
        assert_eq!(v[0].disk_os, 4_194_304, "2 Mio en 0,5 s = 4 Mio/s");
        assert_eq!(v[0].cards.len(), 2, "two cards, never added together");
        assert_eq!((v[0].cards[0].address.as_str(), v[0].cards[0].vram_kib), ("0000:03:00.0", 20));
        assert!((v[0].cards[0].load - 0.5).abs() < 1e-6, "250 ms of engine over 500 ms");
        assert_eq!(v[0].cards[1].load, 0.0, "new card: no history");
        assert_eq!((v[1].disk_os, v[1].cards[0].vram_kib), (0, 64), "new pid: 0 rate, memory shown");
        assert_eq!(rate(3_355_443), "3.2 MB/s");
    }

    #[test]
    fn disk_real_only() {
        let t = "rchar: 999\nwchar: 888\nsyscr: 1\nsyscw: 1\nread_bytes: 4096\nwrite_bytes: 8192\ncancelled_write_bytes: 0\n";
        assert_eq!(read_io(t), Some(Io { read: 4096, written: 8192 }), "rchar/wchar ignored");
        assert_eq!(read_io("rchar: 1\n"), None);
    }

    #[test]
    fn card_client_from_fdinfo() {
        let t = "pos:\t0\nflags:\t02100002\ndrm-driver:\tamdgpu\ndrm-client-id:\t42\ndrm-pdev:\t0000:03:00.0\n\
                 drm-memory-vram:\t20480 KiB\ndrm-memory-gtt:\t512 KiB\ndrm-engine-gfx:\t1000 ns\ndrm-engine-compute:\t500 ns\n\
                 drm-engine-capacity-gfx:\t2\n";
        let c = read_fdinfo_drm(t).unwrap();
        assert_eq!(c, ClientCard { card: "0000:03:00.0".into(), client: 42, vram_kib: 20480, engine_ns: 1500 });
        assert!(read_fdinfo_drm("pos:\t0\nflags:\t0\n").is_none(), "ordinary file: not a card client");
        let std = read_fdinfo_drm("drm-client-id: 7\ndrm-pdev: 0000:0b:00.0\ndrm-total-vram: 3 MiB\n").unwrap();
        assert_eq!(std.vram_kib, 3072, "nom standard drm-total-*, en MiB");
    }

    #[test]
    fn client_seen_twice_counts_once() {
        let a = ClientCard { card: "0000:03:00.0".into(), client: 1, vram_kib: 100, engine_ns: 10 };
        let b = ClientCard { card: "0000:0b:00.0".into(), client: 9, vram_kib: 7, engine_ns: 1 };
        let r = by_card(vec![a.clone(), a.clone(), ClientCard { client: 2, ..a.clone() }, b]);
        assert_eq!(r["0000:03:00.0"], (200, 20), "client 1 deduplicated, client 2 added");
        assert_eq!(r["0000:0b:00.0"], (7, 1), "the two cards stay separate");
    }

    #[test]
    fn load_of_processor() {
        let a = read_cpu("cpu  100 0 50 800 50 0 0 0 0 0\ncpu0 1 2 3 4\n").unwrap();
        assert_eq!(a, Cpu { total: 1000, inactive: 850 });
        let b = read_cpu("cpu  300 0 100 1550 50 0 0 0 0 0\n").unwrap();
        assert!((load(a, b) - 0.25).abs() < 1e-6, "250 busy out of 1000");
        assert_eq!(load(a, a), 0.0);
        assert!(read_cpu("intr 1 2").is_none());
    }

    #[test]
    fn memory_available() {
        let m = "MemTotal:       32768000 kB\nMemFree:  100 kB\nMemAvailable:   16384000 kB\n";
        assert_eq!(read_memory(m), Some((32_768_000, 16_384_000)));
        assert_eq!(read_memory("MemTotal: 1 kB"), None);
    }

    #[test]
    fn share_per_program_then_ranking() {
        let prec = HashMap::from([(1, 100), (2, 50)]);
        let (v, t) = compute(&prec, vec![(1, "foot".into(), 150, 30_000), (2, "firefox".into(), 250, 900_000), (3, "neuf".into(), 999, 10)], 1000);
        assert_eq!(t.get(&3), Some(&999));
        assert!((v[0].cpu - 0.05).abs() < 1e-6 && (v[1].cpu - 0.2).abs() < 1e-6 && v[2].cpu == 0.0, "new pid: 0 % this round");
        let m = sort(v.clone(), Sort::Memory, 2);
        assert_eq!(m.iter().map(|p| p.pid).collect::<Vec<_>>(), vec![2, 1]);
        let c = sort(v, Sort::Processor, 3);
        assert_eq!(c.iter().map(|p| p.pid).collect::<Vec<_>>(), vec![2, 1, 3]);
    }

    #[test]
    fn texts_readable() {
        assert_eq!(size(358_400), "350 MB");
        assert_eq!(percent(0.126), "13%");
    }

    /// Real I/O: the machine's load and memory readable (processes: test of the core `processus`).
    #[test]
    fn reads_the_real_machine() {
        assert!(read_cpu(&std::fs::read_to_string("/proc/stat").unwrap()).is_some());
        assert!(read_memory(&std::fs::read_to_string("/proc/meminfo").unwrap()).is_some());
    }
}
