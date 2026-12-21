//! « Performance » section (Performance tab of the Windows Task Manager): ONE device per row,
//! processor, memory, EACH disk, EACH graphics card, EACH network card; never added together.
//! History of 60 points per device, kept ONLY while the panel is visible (emptied on closing). PURE except `read_*`.

use coquille_foundation::{tr, trf};
use std::collections::HashMap;

use super::storage::Disk;
use super::system::{self, Card};

/// Points kept per curve (60 s at one reading per second, like Windows).
pub const POINTS: usize = 60;

/// A device on screen. `key` is STABLE (kernel name or PCI address): the history follows it, never a position.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Device {
    pub key: String,
    pub title: String,
    pub summary: String,
    /// 0..1; `None` = no load measurement (the curve stays empty, never an invented 0).
    pub part: Option<f32>,
    pub details: Vec<(String, String)>,
}

/// Curves of every device, bounded to `POINTS` each.
#[derive(Default)]
pub struct History(HashMap<String, crate::capped::Capped<f32, POINTS>>);

impl History {
    pub fn add(&mut self, devices: &[Device]) {
        // A vanished device (USB key removed) loses its curve: the table stays bounded by the devices present.
        self.0.retain(|k, _| devices.iter().any(|a| &a.key == k));
        for a in devices {
            let c = self.0.entry(a.key.clone()).or_default();
            if let Some(p) = a.part {
                c.push_back(p.clamp(0.0, 1.0));
            }
        }
    }
    /// Always `POINTS` values, aligned RIGHT (the most recent at the right edge), 0 in front.
    pub fn curve(&self, key: &str) -> Vec<f32> {
        let c = self.0.get(key);
        let n = c.map_or(0, |c| c.len());
        let mut v = vec![0.0; POINTS - n];
        if let Some(c) = c {
            v.extend(c.iter());
        }
        v
    }
}

/// /proc/net/dev: interface ⇒ (bytes received, bytes sent). `lo` left out. PURE.
pub fn read_network(t: &str) -> Vec<(String, u64, u64)> {
    let mut v: Vec<(String, u64, u64)> = t
        .lines()
        .filter_map(|l| {
            let (name, rest) = l.split_once(':')?;
            let name = name.trim();
            let c: Vec<u64> = rest.split_whitespace().filter_map(|x| x.parse().ok()).collect();
            (name != "lo" && c.len() >= 9).then(|| (name.to_string(), c[0], c[8]))
        })
        .collect();
    v.sort();
    v
}

/// Processor name (/proc/cpuinfo `model name`) and number of logical processors (`cpuN` lines of /proc/stat). PURE.
pub fn processor(cpuinfo: &str, stat: &str) -> (String, usize) {
    let name = cpuinfo.lines().find_map(|l| l.strip_prefix("model name")).and_then(|r| r.split_once(':')).map(|(_, n)| n.trim().to_string());
    let cores = stat.lines().filter(|l| l.starts_with("cpu") && l.as_bytes().get(3).is_some_and(u8::is_ascii_digit)).count();
    (name.unwrap_or_else(|| tr!("Processor").into()), cores)
}

/// Swap (SwapTotal, SwapFree) in KiB from /proc/meminfo. PURE.
pub fn exchange(meminfo: &str) -> Option<(u64, u64)> {
    let field = |name: &str| meminfo.lines().find_map(|l| l.strip_prefix(name)).and_then(|r| r.split_whitespace().next()?.parse().ok());
    Some((field("SwapTotal:")?, field("SwapFree:")?))
}

pub struct Inputs<'a> {
    pub cpu: (String, usize, f32),
    pub memory: Option<(u64, u64)>,
    pub exchange: Option<(u64, u64)>,
    pub disks: &'a [Disk],
    pub cards: &'a [Card],
    /// (interface, received/s, sent/s)
    pub network: &'a [(String, u64, u64)],
}

/// List of devices in Windows' order: processor, memory, disks, network, graphics cards. PURE.
pub fn devices(e: &Inputs) -> Vec<Device> {
    let mut v = vec![];
    let (name_cpu, cores, part) = &e.cpu;
    v.push(Device {
        key: "cpu".into(),
        title: tr!("Processor").into(),
        summary: system::percent(*part),
        part: Some(*part),
        details: vec![(tr!("Model").into(), name_cpu.clone()), (tr!("Utilization").into(), system::percent(*part)), (tr!("Logical processors").into(), cores.to_string())],
    });
    if let Some((total, available)) = e.memory {
        let used = total.saturating_sub(available);
        let part = used as f32 / total.max(1) as f32;
        let mut d = vec![
            (tr!("In use").into(), system::size(used)),
            (tr!("Available").into(), system::size(available)),
            (tr!("Total").into(), system::size(total)),
        ];
        if let Some((st, sf)) = e.exchange {
            d.push((tr!("Swap").into(), if st == 0 { tr!("none").into() } else { trf!("{} of {}", system::size(st - sf.min(st)), system::size(st)) }));
        }
        v.push(Device {
            key: "memoire".into(),
            title: tr!("Memory").into(),
            summary: trf!("{} of {} ({})", system::size(used), system::size(total), system::percent(part)),
            part: Some(part),
            details: d,
        });
    }
    for (i, d) in e.disks.iter().enumerate() {
        let genre = match d.ssd {
            Some(true) => "SSD",
            Some(false) => tr!("Hard disk"),
            None => tr!("Disk"),
        };
        let mounts = d.mounts.join(", ");
        v.push(Device {
            key: format!("disque:{}", d.name),
            title: if mounts.is_empty() { trf!("Disk {}", i) } else { trf!("Disk {} ({})", i, mounts) },
            summary: trf!("{} · {}", genre, system::percent(d.active)),
            part: Some(d.active),
            details: vec![
                (tr!("Model").into(), if d.model.is_empty() { d.name.clone() } else { trf!("{} ({})", d.model, d.name) }),
                (tr!("Type").into(), genre.into()),
                (tr!("Capacity").into(), crate::sizes::capacity(d.size_bytes)),
                (tr!("Active time").into(), system::percent(d.active)),
                (tr!("Read").into(), system::rate(d.read_os)),
                (tr!("Write").into(), system::rate(d.written_os)),
                (tr!("Mount points").into(), if mounts.is_empty() { tr!("none").into() } else { mounts.clone() }),
            ],
        });
    }
    for (name, received, sent) in e.network {
        v.push(Device {
            key: format!("reseau:{name}"),
            title: trf!("Network ({})", name),
            summary: trf!("↓ {}  ↑ {}", system::rate(*received), system::rate(*sent)),
            part: None,
            details: vec![(tr!("Interface").into(), name.clone()), (tr!("Receive").into(), system::rate(*received)), (tr!("Send").into(), system::rate(*sent))],
        });
    }
    for (i, c) in e.cards.iter().enumerate() {
        let memory = match (c.vram_used_kib, c.vram_total_kib) {
            (Some(u), Some(t)) => trf!("{} of {}", system::size(u), system::size(t)),
            _ => tr!("not measured").into(),
        };
        // Curve = engine load; without it, share of the card's memory; otherwise nothing (never an invented 0).
        let part = c.load.or(match (c.vram_used_kib, c.vram_total_kib) {
            (Some(u), Some(t)) if t > 0 => Some(u as f32 / t as f32),
            _ => None,
        });
        v.push(Device {
            key: format!("carte:{}", c.address),
            title: trf!("GPU {}", i),
            summary: trf!("{} · {}", system::name_short(&c.name), c.load.map(system::percent).unwrap_or_else(|| "—".into())),
            part,
            details: vec![
                (tr!("Model").into(), c.name.clone()),
                (tr!("Utilization").into(), c.load.map(system::percent).unwrap_or_else(|| tr!("not measured").into())),
                (tr!("Dedicated memory").into(), memory),
                (tr!("PCI slot").into(), c.address.clone()),
            ],
        });
    }
    v
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn network_by_interface() {
        let t = "Inter-|   Receive\n face |bytes\n    lo: 10 1 0 0 0 0 0 0 10 1 0 0 0 0 0 0\n  eth0: 1000 5 0 0 0 0 0 0 2000 7 0 0 0 0 0 0\n wlan0: 3 1 0 0 0 0 0 0 4 1 0 0 0 0 0 0\n";
        assert_eq!(read_network(t), vec![("eth0".into(), 1000, 2000), ("wlan0".into(), 3, 4)], "lo left out, each interface apart");
    }

    #[test]
    fn processor_and_exchange() {
        let (n, c) = processor("processor : 0\nmodel name\t: AMD Ryzen 7 5800X 8-Core Processor\n", "cpu  1 2\ncpu0 1\ncpu1 1\ncpu15 1\nintr 3\n");
        assert_eq!((n.as_str(), c), ("AMD Ryzen 7 5800X 8-Core Processor", 3));
        assert_eq!(exchange("SwapTotal: 0 kB\nSwapFree: 0 kB\n"), Some((0, 0)));
    }

    #[test]
    fn each_disk_and_each_card_has_its_row() {
        let disks = vec![
            Disk { name: "nvme0n1".into(), ssd: Some(true), size_bytes: 1_000_204_886_016, mounts: vec!["/".into()], active: 0.1, ..Default::default() },
            Disk { name: "sda".into(), ssd: Some(false), size_bytes: 512_110_190_592, ..Default::default() },
        ];
        let cards = vec![
            Card { address: "0000:03:00.0".into(), name: "Radeon RX 9060 XT".into(), load: Some(0.05), vram_used_kib: Some(1024), vram_total_kib: Some(16 << 20) },
            Card { address: "0000:0b:00.0".into(), name: "Radeon RX 7900 XT/7900 XTX".into(), load: None, vram_used_kib: None, vram_total_kib: None },
        ];
        let network = vec![("eth0".to_string(), 0, 0)];
        let e = Inputs { cpu: ("X".into(), 16, 0.2), memory: Some((100, 40)), exchange: None, disks: &disks, cards: &cards, network: &network };
        let v = devices(&e);
        let titles: Vec<&str> = v.iter().map(|a| a.title.as_str()).collect();
        assert_eq!(titles, ["Processor", "Memory", "Disk 0 (/)", "Disk 1", "Network (eth0)", "GPU 0", "GPU 1"]);
        assert_eq!(v[2].summary, "SSD · 10%");
        assert_eq!(v[3].details[2].1, "512 GB");
        assert_eq!(v[2].details[2].1, "1.0 TB");
        assert_eq!(v[5].summary, "RX 9060 XT · 5%");
        assert_eq!(v[6].part, None, "card without measurement: no invented curve");
        assert_eq!(v[6].details[2].1, "not measured");
        assert_ne!(v[5].key, v[6].key, "two cards, two stable keys");
    }

    #[test]
    fn history_bounded_and_right_aligned() {
        let mut h = History::default();
        let a = |p| vec![Device { key: "cpu".into(), part: Some(p), ..Default::default() }];
        for i in 0..100 {
            h.add(&a(i as f32 / 100.0));
        }
        let c = h.curve("cpu");
        assert_eq!(c.len(), POINTS);
        assert!((c[POINTS - 1] - 0.99).abs() < 1e-6, "the most recent on the right");
        h.add(&[]);
        assert_eq!(h.curve("cpu"), vec![0.0; POINTS], "vanished device: curve forgotten");
        h.add(&a(2.0));
        assert_eq!(h.curve("cpu")[POINTS - 1], 1.0, "bounded to 100 %");
    }
}
