//! What the panel reads of /proc and /sys, only while it is visible.
use super::*;

impl PieceDashboard {
    /// Reading of /proc (called at opening and every second, panel visible ONLY).
    pub(super) fn reading(&mut self, _ctx: &mut Context) {
        let cpu = std::fs::read_to_string("/proc/stat").ok().and_then(|t| system::read_cpu(&t));
        let delta = match (self.cpu, cpu) {
            (Some(a), Some(b)) => {
                self.cpu_part = system::load(a, b);
                b.total.saturating_sub(a.total)
            }
            _ => 0,
        };
        if cpu.is_some() {
            self.cpu = cpu;
        }
        let meminfo = std::fs::read_to_string("/proc/meminfo").unwrap_or_default();
        self.memory = system::read_memory(&meminfo);
        self.reading_performances(&meminfo);
        if self.section == 3 && self.startup.is_none() {
            self.startup = Some(startup::read(&startup::folders()));
        }
        if self.section == 1 {
            let uid = unsafe { libc::getuid() };
            let (mut v, t) = system::compute(&self.ticks, crate::process::read_process(uid), delta);
            self.ticks = t;
            if self.names_cards.is_empty() {
                self.names_cards = system::read_cards().into_iter().map(|c| (c.address, system::name_short(&c.name))).collect();
            }
            // O(P × descriptors) reads per second, Processes section visible ONLY (like Windows).
            let now: HashMap<u32, system::MeasureEs> = v
                .iter()
                .map(|p| {
                    let (io, cards) = system::read_disk_and_cards(p.pid);
                    (p.pid, system::MeasureEs { io, cards })
                })
                .collect();
            let t = Instant::now();
            let elapsed = self.es_instant.map(|a| t.duration_since(a).as_nanos() as u64).unwrap_or(0);
            system::complete(&mut v, &self.es, &now, elapsed);
            self.es = now;
            self.es_instant = Some(t);
            self.all = v;
        } else if !self.ticks.is_empty() {
            self.ticks = HashMap::new();
            self.es = HashMap::new();
            self.es_instant = None;
            self.all = Vec::new();
        }
    }

    /// All the devices, EVERY second while the panel is visible (whatever the section: the curves are full
    /// when Performance opens, like Windows). O(disks + cards + interfaces) reads of /sys and /proc.
    pub(super) fn reading_performances(&mut self, meminfo: &str) {
        let t = Instant::now();
        let elapsed_ms = self.perf_instant.map(|a| t.duration_since(a).as_millis() as u64).unwrap_or(0);
        self.perf_instant = Some(t);
        let (disks, c) = storage::read(&self.disks_prec, elapsed_ms);
        self.disks_prec = c;
        let raw = perf::read_network(&std::fs::read_to_string("/proc/net/dev").unwrap_or_default());
        let network: Vec<(String, u64, u64)> = raw
            .iter()
            .map(|(n, r, e)| match self.network_prec.get(n) {
                Some(&(r0, e0)) if elapsed_ms > 0 => (n.clone(), r.saturating_sub(r0) * 1000 / elapsed_ms, e.saturating_sub(e0) * 1000 / elapsed_ms),
                _ => (n.clone(), 0, 0),
            })
            .collect();
        self.network_prec = raw.into_iter().map(|(n, r, e)| (n, (r, e))).collect();
        let cards = system::read_cards();
        if self.names_cards.is_empty() {
            self.names_cards = cards.iter().map(|c| (c.address.clone(), system::name_short(&c.name))).collect();
        }
        let (name_cpu, cores) = self
            .cpu_info
            .get_or_insert_with(|| {
                perf::processor(&std::fs::read_to_string("/proc/cpuinfo").unwrap_or_default(), &std::fs::read_to_string("/proc/stat").unwrap_or_default())
            })
            .clone();
        let e = perf::Inputs {
            cpu: (name_cpu, cores, self.cpu_part),
            memory: self.memory,
            exchange: perf::exchange(meminfo),
            disks: &disks,
            cards: &cards,
            network: &network,
        };
        self.devices = perf::devices(&e);
        self.history.add(&self.devices);
        if !self.devices.iter().any(|a| a.key == self.device_chosen) {
            self.device_chosen = "cpu".into();
        }
    }
}
