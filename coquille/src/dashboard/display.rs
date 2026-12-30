//! The piece's state put on its window.
use super::*;

impl PieceDashboard {
    pub(super) fn display(&self) {
        let Some((_, ui)) = &self.ui else { return };
        ui.set_section(self.section);
        let default = |g| self.sound.list(g).into_iter().find(|n| self.sound.is_default(n)).or_else(|| self.sound.list(g).into_iter().next()).map(track);
        match default(Genre::Output) {
            Some(p) => {
                ui.set_output(p);
                ui.set_a_output(true);
            }
            None => ui.set_a_output(false),
        }
        match default(Genre::Input) {
            Some(p) => {
                ui.set_input(p);
                ui.set_a_input(true);
            }
            None => ui.set_a_input(false),
        }
        let apps: Vec<Track> = self.sound.list(Genre::App).into_iter().take(APPS_SHOWN).map(track).collect();
        ui.set_apps(ModelRc::new(VecModel::from(apps)));
        ui.set_sound_message(self.sound_message.as_str().into());
        match &self.chunk {
            Some(m) => {
                ui.set_a_music(true);
                ui.set_music_title(m.title.as_str().into());
                ui.set_music_artist(m.artist.as_str().into());
                ui.set_music_reading(m.reading);
            }
            None => ui.set_a_music(false),
        }
        ui.set_saved(self.rec.is_some());
        ui.set_chrono(self.rec.as_ref().map(|e| sources::chrono(e.start.elapsed().as_secs())).unwrap_or_default().into());
        ui.set_cpu(self.cpu_part);
        ui.set_cpu_text(system::percent(self.cpu_part).into());
        match self.memory {
            Some((total, available)) => {
                let used = total.saturating_sub(available);
                ui.set_ram(used as f32 / total.max(1) as f32);
                ui.set_ram_text(trf!("{} of {}", system::size(used), system::size(total)).into());
            }
            None => ui.set_ram_text("".into()),
        }
        ui.set_do_not_disturb(self.ndd);
        ui.set_mode_game(self.game);
        let recent: Vec<SharedString> = self.recent.iter().map(|r| r.as_str().into()).collect();
        ui.set_recent(ModelRc::new(VecModel::from(recent)));
        ui.set_sort(self.sort.number());
        if self.section == 1 {
            let lines: Vec<Proc> = system::sort(self.all.clone(), self.sort, LINES_PROCESS)
                .into_iter()
                .map(|p| Proc {
                    pid: p.pid as i32,
                    name: p.name.as_str().into(),
                    cpu: system::percent(p.cpu).into(),
                    memory: system::size(p.memory_kib).into(),
                    disk: system::rate(p.disk_os).into(),
                    card: system::text_cards(&p, &self.names_cards).into(),
                    chosen: self.chosen.as_ref().is_some_and(|(c, _)| *c == p.pid),
                })
                .collect();
            ui.set_process(ModelRc::new(VecModel::from(lines)));
            let summary = if self.message_process.is_empty() {
                trn!("{} program open", "{} programs open", self.all.len())
            } else {
                self.message_process.clone()
            };
            ui.set_summary(summary.into());
        }
        if self.section == 4 {
            let visible_items: Vec<&services::Service> = self.services.iter().filter(|s| services::correspond(s, &self.search)).collect();
            let lines: Vec<ServiceUi> = visible_items
                .iter()
                .map(|s| ServiceUi {
                    name: (if s.description.is_empty() { s.unit.as_str() } else { s.description.as_str() }).into(),
                    unit: s.unit.as_str().into(),
                    state: s.state_text().into(),
                    failure: s.active == "failed",
                    in_progress: s.in_progress(),
                    startup: s.startup_text().into(),
                    place: (if s.place == services::Place::System { tr!("System") } else { "Session" }).into(),
                    chosen: self.service_chosen.as_ref().is_some_and(|(l, u)| *l == s.place && *u == s.unit),
                })
                .collect();
            ui.set_services(ModelRc::new(VecModel::from(lines)));
            let chosen = self.service_chosen.as_ref().and_then(|(l, u)| self.services.iter().find(|s| s.place == *l && s.unit == *u));
            ui.set_service_a_chosen(chosen.is_some());
            ui.set_service_in_progress(chosen.is_some_and(|s| s.in_progress()));
            ui.set_service_toggleable(chosen.is_some_and(|s| s.toggleable()));
            ui.set_service_auto(chosen.is_some_and(|s| s.startup == "enabled"));
            let summary = if !self.services_message.is_empty() {
                self.services_message.clone()
            } else if self.services.is_empty() {
                tr!("Reading the services…").into()
            } else {
                let failures = self.services.iter().filter(|s| s.active == "failed").count();
                let active = self.services.iter().filter(|s| s.in_progress()).count();
                let base = trf!("{}, {} running", trn!("{} service", "{} services", self.services.len() as u64), active);
                if failures > 0 { trf!("{}, {} failed", base, failures) } else { base }
            };
            ui.set_services_summary(summary.into());
        }
        if self.section == 3 {
            let lines: Vec<StartupUi> = self
                .startup
                .iter()
                .flatten()
                .map(|e| StartupUi {
                    name: e.name.as_str().into(),
                    command: e.command.as_str().into(),
                    origin: (if e.of_system { tr!("System") } else { tr!("You") }).into(),
                    active: e.active,
                })
                .collect();
            let n = lines.len();
            ui.set_startup(ModelRc::new(VecModel::from(lines)));
            let summary = if !self.startup_message.is_empty() {
                self.startup_message.clone()
            } else if n == 0 {
                tr!("No application starts with the session").into()
            } else {
                let actives = self.startup.iter().flatten().filter(|e| e.active).count();
                trf!("{} of {} start with the session", actives, n)
            };
            ui.set_startup_summary(summary.into());
        }
        if self.section == 2 {
            devices(ui, &self.devices, &self.history, &self.device_chosen);
        }
        ui.set_a_chosen(self.chosen.is_some());
        ui.set_confirmation(match (&self.chosen, self.confirm) {
            (Some((pid, name)), true) => trf!("End “{}” (no. {})? What is not saved will be lost.", name, pid).into(),
            _ => "".into(),
        });
    }
}

/// « Performance »: the list of devices, and the detail of the one `chosen` (its key).
pub fn devices(ui: &Dashboard, devices: &[perf::Device], history: &perf::History, chosen: &str) {
    let curve = |key: &str| ModelRc::new(VecModel::from(history.curve(key)));
    let list: Vec<DeviceUi> = devices
        .iter()
        .map(|a| DeviceUi { title: a.title.as_str().into(), summary: a.summary.as_str().into(), curve: curve(&a.key), chosen: a.key == chosen })
        .collect();
    ui.set_devices(ModelRc::new(VecModel::from(list)));
    if let Some(a) = devices.iter().find(|a| a.key == chosen) {
        ui.set_detail_title(a.title.as_str().into());
        ui.set_detail_summary(a.summary.as_str().into());
        ui.set_detail_measure(a.part.is_some());
        ui.set_detail_curve(curve(&a.key));
        let stats: Vec<Stat> = a.details.iter().map(|(n, v)| Stat { name: n.as_str().into(), value: v.as_str().into() }).collect();
        ui.set_stats(ModelRc::new(VecModel::from(stats)));
    }
}
