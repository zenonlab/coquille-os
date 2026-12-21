//! FILES WRITTEN by the launcher — 🛑 each declares its CAP and its EVICTION (rule « space is declared »):
//!
//! | file (`$XDG_STATE_HOME/coquille/`, otherwise `~/.local/state/coquille/`) | cap | eviction |
//! |---|---|---|
//! | `lanceur-applis.txt`   (usage counter, `n\tidentifier`) | 1,000 lines, key ≤ 512 B ⇒ ≤ 0.6 MB | the smallest (then the oldest) leaves |
//! | `lanceur-emojis.txt`   (usage counter, `n\temoji`)       | 2,048 lines (≥ 1,923 emojis) ⇒ ≤ 1.1 MB | same |
//! | `presse-papiers-epingles.txt` (one escaped entry per line) | 50 entries × 64 KiB ⇒ ≤ 3.3 MB | named refusal beyond (the operator unpins) |
//!
//! In 10 years: same caps (the counters saturate at `u32::MAX`, no line added without removing one).
//! ATOMIC write (`.tmp` file then `rename`): a power cut never leaves a half-written file.
//! Bounded reading: beyond the cap, the extra lines are ignored (a file inflated by hand does not inflate
//! the memory).

use coquille_foundation::{tr, trf};
use std::collections::HashMap;
use std::path::{Path, PathBuf};

pub const CAP_APPS: usize = 1000;
pub const CAP_EMOJIS: usize = 2048;
pub const CAP_PINS: usize = 50;
pub const SIZE_MAX_PINNED: usize = 64 * 1024;
pub const SIZE_MAX_KEY: usize = 512;

pub fn folder_state() -> Option<PathBuf> {
    Some(crate::xdg::state()?.join("coquille"))
}

fn write_atomic(path: &Path, content: &str) -> Result<(), String> {
    coquille_foundation::files::write_atomic(path, content.as_bytes())
}

/// Bounded usage counter: `plafond` keys at most; beyond, the least used (then the oldest) leaves.
#[derive(Clone, Debug, Default)]
pub struct Counters {
    /// key ⇒ (count, arrival rank: breaks ties in the eviction).
    table: HashMap<String, (u32, u64)>,
    next: u64,
    cap: usize,
}

impl Counters {
    pub fn new(cap: usize) -> Self {
        Counters { table: HashMap::new(), next: 0, cap }
    }

    pub fn read_text(text: &str, cap: usize) -> Self {
        let mut c = Counters::new(cap);
        for l in text.lines().take(cap) {
            if let Some((n, key)) = l.split_once('\t')
                && let Ok(n) = n.parse::<u32>()
                && !key.is_empty()
                && key.len() <= SIZE_MAX_KEY
            {
                c.table.insert(key.to_string(), (n, c.next));
                c.next += 1;
            }
        }
        c
    }

    pub fn text(&self) -> String {
        let mut v: Vec<(&String, &(u32, u64))> = self.table.iter().collect();
        v.sort_by(|a, b| b.1.0.cmp(&a.1.0).then(a.1.1.cmp(&b.1.1)));
        v.into_iter().map(|(k, (n, _))| format!("{n}\t{k}\n")).collect()
    }

    pub fn number(&self, key: &str) -> u32 {
        self.table.get(key).map_or(0, |x| x.0)
    }

    pub fn len(&self) -> usize {
        self.table.len()
    }

    /// +1 for `key`. Empty key, too long or with a newline ⇒ ignored (the format would not read it back).
    pub fn count(&mut self, key: &str) {
        if key.is_empty() || key.len() > SIZE_MAX_KEY || key.contains(['\n', '\t']) {
            return;
        }
        let rank = self.next;
        self.next += 1;
        let e = self.table.entry(key.to_string()).or_insert((0, rank));
        e.0 = e.0.saturating_add(1);
        e.1 = rank;
        while self.table.len() > self.cap {
            // O(N), N ≤ 2,048: once per choice.
            let Some(outgoing) = self.table.iter().filter(|(k, _)| k.as_str() != key).min_by(|a, b| a.1.0.cmp(&b.1.0).then(a.1.1.cmp(&b.1.1))).map(|(k, _)| k.clone()) else { break };
            self.table.remove(&outgoing);
        }
    }

    pub fn load(path: &Path, cap: usize) -> Self {
        // Reading bounded in bytes too: cap × (max key + number).
        let max = cap * (SIZE_MAX_KEY + 12);
        match std::fs::read(path) {
            Ok(o) => Counters::read_text(&String::from_utf8_lossy(&o[..o.len().min(max)]), cap),
            Err(_) => Counters::new(cap),
        }
    }

    pub fn save(&self, path: &Path) -> Result<(), String> {
        write_atomic(path, &self.text())
    }
}

fn escape(s: &str) -> String {
    s.replace('\\', "\\\\").replace('\n', "\\n").replace('\r', "\\r")
}

fn unescape(s: &str) -> String {
    let mut r = String::with_capacity(s.len());
    let mut it = s.chars();
    while let Some(c) = it.next() {
        if c == '\\' {
            match it.next() {
                Some('n') => r.push('\n'),
                Some('r') => r.push('\r'),
                Some(x) => r.push(x),
                None => {}
            }
        } else {
            r.push(c);
        }
    }
    r
}

/// Pinned clipboard entries (TEXT only: they survive cliphist's eviction).
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Pins(pub Vec<String>);

impl Pins {
    pub fn read_text(t: &str) -> Self {
        Pins(t.lines().take(CAP_PINS).map(unescape).filter(|s| !s.is_empty() && s.len() <= SIZE_MAX_PINNED).collect())
    }

    pub fn text(&self) -> String {
        self.0.iter().map(|e| format!("{}\n", escape(e))).collect()
    }

    /// Adds at the head (or removes it if already there). NAMED refusal: empty, too long, cap reached.
    pub fn toggle(&mut self, content: &str) -> Result<bool, String> {
        if let Some(i) = self.0.iter().position(|e| e == content) {
            self.0.remove(i);
            return Ok(false);
        }
        if content.is_empty() {
            return Err(tr!("nothing to pin").into());
        }
        if content.len() > SIZE_MAX_PINNED {
            return Err(trf!("too long to be pinned ({} KiB at most)", SIZE_MAX_PINNED / 1024));
        }
        if self.0.len() >= CAP_PINS {
            return Err(trf!("{} pinned at most: unpin first", CAP_PINS));
        }
        self.0.insert(0, content.to_string());
        Ok(true)
    }

    pub fn load(path: &Path) -> Self {
        let max = CAP_PINS * (2 * SIZE_MAX_PINNED + 1);
        match std::fs::read(path) {
            Ok(o) => Pins::read_text(&String::from_utf8_lossy(&o[..o.len().min(max)])),
            Err(_) => Pins::default(),
        }
    }

    pub fn save(&self, path: &Path) -> Result<(), String> {
        write_atomic(path, &self.text())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bounded_counter_evicts_least_used_then_oldest() {
        let mut c = Counters::new(3);
        for k in ["a", "a", "b", "c", "c"] {
            c.count(k);
        }
        c.count("d");
        assert_eq!(c.len(), 3, "plafond tenu");
        assert_eq!(c.number("b"), 0, "b (1 usage) sort");
        c.count("e");
        assert_eq!(c.len(), 3);
        assert_eq!(c.number("d"), 0, "on a tie, the oldest leaves; the new one stays");
        assert_eq!(c.number("e"), 1);
        assert_eq!(c.number("a"), 2);
    }

    #[test]
    fn counter_round_trip_and_bounded_read() {
        let mut c = Counters::new(10);
        c.count("🚀");
        c.count("🚀");
        c.count("firefox.desktop");
        let t = c.text();
        assert_eq!(t, "2\t🚀\n1\tfirefox.desktop\n");
        let r = Counters::read_text(&t, 10);
        assert_eq!(r.number("🚀"), 2);
        let big: String = (0..5000).map(|i| format!("1\tk{i}\n")).collect();
        assert_eq!(Counters::read_text(&big, 10).len(), 10, "inflated file: bounded reading");
        c.count("a\nb");
        assert_eq!(c.number("a\nb"), 0, "unreadable key refused");
    }

    #[test]
    fn pins_bounded_and_round_trip() {
        let mut e = Pins::default();
        assert_eq!(e.toggle("ligne 1\nligne 2 \\ fin"), Ok(true));
        let r = Pins::read_text(&e.text());
        assert_eq!(r, e, "newlines and backslashes kept");
        assert_eq!(e.toggle("ligne 1\nligne 2 \\ fin"), Ok(false), "toggling again = unpinning");
        assert!(e.toggle(&"x".repeat(SIZE_MAX_PINNED + 1)).is_err());
        for i in 0..CAP_PINS {
            e.toggle(&format!("e{i}")).unwrap();
        }
        assert!(e.toggle("encore").unwrap_err().contains("at most"));
        assert_eq!(e.0.len(), CAP_PINS);
    }

    #[test]
    fn writing_atomic_real() {
        let d = std::env::temp_dir().join(format!("coquille-lanceur-test-{}", std::process::id()));
        let f = d.join("lanceur-emojis.txt");
        let mut c = Counters::new(CAP_EMOJIS);
        c.count("🚀");
        c.save(&f).unwrap();
        assert_eq!(Counters::load(&f, CAP_EMOJIS).number("🚀"), 1);
        assert!(!f.with_extension("tmp").exists());
        std::fs::remove_dir_all(&d).unwrap();
    }
}
