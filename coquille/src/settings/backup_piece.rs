//! Settings > Backup: programs started and read (core door `output.rs`), decisions in `backup.rs`.
//! 🛑 Nothing at rest: disks (`df`), configs (files) and service state read on ENTRY; the state is read again every
//! 2 s ONLY while a backup runs AND the page is open (the piece's timer, stopped on closing).

use coquille_foundation::{tr, trf};
use std::collections::VecDeque;

use super::{Action, LineSave, PieceSettings, space, backup};
use crate::piece::Context;
use crate::output::Launch;

pub const TOKEN_BACKUP: u64 = 8;
const CAP_OUTPUT: usize = 64 * 1024;
/// Reading the state again during a backup (reason « undecidable »: systemd only notifies through the system bus,
/// and a subscription for a page open a few seconds would cost more than 2 s of bounded re-reading).
const REREAD: std::time::Duration = std::time::Duration::from_secs(2);

#[derive(Clone, PartialEq, Debug)]
enum Task {
    Disks,
    State,
    Script(Vec<String>),
}

#[derive(Default)]
pub struct Backups {
    disks: Vec<space::Disk>,
    choice: usize,
    /// The machine's snapper configs (valid names only).
    configs: Vec<String>,
    /// (config, target folder) backed up by the shell.
    actives: Vec<(String, String)>,
    state: backup::StateService,
    message: String,
    in_progress: Option<Launch<Task>>,
    file: VecDeque<Task>,
    timer: Option<slint::Timer>,
}

impl PieceSettings {
    pub(super) fn save_enter(&mut self, ctx: &mut Context) {
        self.save_reread_configs();
        self.save_ask(Task::Disks, ctx);
        self.save_ask(Task::State, ctx);
        self.save_display();
    }

    pub(super) fn save_empty(&mut self) {
        let s = &mut self.backups;
        s.timer = None;
        s.disks = Vec::new();
        s.configs = Vec::new();
        s.actives = Vec::new();
        s.message.clear();
        s.file.clear();
        self.models.save_configs.set_vec(Vec::new());
    }

    /// Names of the snapper configs (readable folder) and the shell's backup configs (readable JSON files).
    fn save_reread_configs(&mut self) {
        let names = |d: &str| -> Vec<(String, std::path::PathBuf)> {
            std::fs::read_dir(d).map(|r| r.flatten().map(|e| (e.file_name().to_string_lossy().into_owned(), e.path())).collect()).unwrap_or_default()
        };
        let mut c: Vec<String> = names(backup::CONFIGS_SNAPPER).into_iter().map(|(n, _)| n).filter(|n| backup::name_valid(n)).collect();
        c.sort_by_key(|n| (n != "root", n.clone()));
        let mut a: Vec<(String, String)> = names(backup::CONFIGS_BACKUP)
            .into_iter()
            .filter_map(|(n, p)| backup::read_config_backup(&n, &std::fs::read_to_string(p).ok()?))
            .collect();
        a.sort();
        self.backups.configs = c;
        self.backups.actives = a;
    }

    fn save_disk_chosen(&self) -> Option<&space::Disk> {
        let p = backup::disks_possibles(&self.backups.disks);
        p.get(self.backups.choice.min(p.len().saturating_sub(1))).copied()
    }

    pub(super) fn save_disk_neighbor(&mut self, direction: i32) {
        let n = backup::disks_possibles(&self.backups.disks).len() as i32;
        if n > 0 {
            self.backups.choice = (self.backups.choice as i32 + direction).rem_euclid(n) as usize;
        }
        self.save_display();
    }

    pub(super) fn save_toggle(&mut self, config: String, ctx: &mut Context) {
        if !backup::name_valid(&config) || !self.backups.configs.contains(&config) {
            return;
        }
        let argv = if self.backups.actives.iter().any(|(c, _)| *c == config) {
            backup::disable(&config)
        } else {
            let Some(d) = self.save_disk_chosen() else {
                self.backups.message = tr!("First plug in an external disk formatted in btrfs.").into();
                self.save_display();
                return;
            };
            backup::activate(&config, &d.montage)
        };
        self.backups.message.clear();
        self.save_ask(Task::Script(argv), ctx);
    }

    pub(super) fn save_now(&mut self, ctx: &mut Context) {
        if !self.backups.actives.is_empty() {
            self.save_ask(Task::Script(backup::now()), ctx);
        }
    }

    /// Timer: reads the state again (backup in progress, page open).
    pub(super) fn save_refresh(&mut self, ctx: &mut Context) {
        self.backups.timer = None;
        if self.ui.is_some() {
            self.save_ask(Task::State, ctx);
        }
    }

    /// One task at a time, in the order asked.
    fn save_ask(&mut self, t: Task, ctx: &mut Context) {
        if !self.backups.file.contains(&t) {
            self.backups.file.push_back(t);
        }
        self.save_next(ctx);
    }

    fn save_next(&mut self, ctx: &mut Context) {
        while self.backups.in_progress.is_none() {
            let Some(t) = self.backups.file.pop_front() else { break };
            let argv: Vec<String> = match &t {
                Task::Disks => space::DISKS.iter().map(|s| s.to_string()).collect(),
                Task::State => backup::STATE.iter().map(|s| s.to_string()).collect(),
                Task::Script(a) => a.clone(),
            };
            let a: Vec<&str> = argv.iter().map(String::as_str).collect();
            match Launch::launch(ctx, t, &a, TOKEN_BACKUP, CAP_OUTPUT) {
                Ok(l) => self.backups.in_progress = Some(l),
                Err(e) => eprintln!("coquille: settings: backup: {e}"),
            }
        }
        self.save_display();
    }

    pub(super) fn save_fd(&mut self, ctx: &mut Context) {
        let Some(e) = self.backups.in_progress.as_mut() else { return };
        if !e.read(ctx) {
            return;
        }
        self.save_conclude(ctx);
    }

    /// `false` = not one of ours.
    pub(super) fn save_finished(&mut self, pid: u32, code: Option<i32>, ctx: &mut Context) -> bool {
        let Some(e) = self.backups.in_progress.as_mut().filter(|e| e.pid == pid) else { return false };
        e.finish(code, ctx);
        self.save_conclude(ctx);
        true
    }

    fn save_conclude(&mut self, ctx: &mut Context) {
        if !self.backups.in_progress.as_ref().is_some_and(|e| e.finished()) {
            return;
        }
        let Some(e) = self.backups.in_progress.take() else { return };
        let code = e.code.flatten();
        match e.task {
            Task::Disks => {
                self.backups.disks = space::read_disks(&e.text);
                let p: Vec<&str> = backup::disks_possibles(&self.backups.disks).iter().map(|d| d.montage.as_str()).collect();
                eprintln!("coquille: settings: backup: disks: {}", p.join(" "));
            }
            Task::State => {
                self.backups.state = backup::read_state(&e.text);
                let s = &self.backups.state;
                eprintln!("coquille: settings: backup: state: {} {} {:?}", s.active, s.result, s.end);
                if s.in_progress() && self.ui.is_some() {
                    let t = slint::Timer::default();
                    let sender = ctx.sender();
                    t.start(slint::TimerMode::SingleShot, REREAD, move || sender.send(Action::SaveRefresh));
                    self.backups.timer = Some(t);
                }
            }
            Task::Script(argv) => {
                eprintln!("coquille: settings: backup: {} (code {code:?})", argv[2..].join(" "));
                if code != Some(0) {
                    eprintln!("coquille: settings: sauvegarde.sh: {}", crate::output::last_line(&e.text));
                }
                self.backups.message = backup::refusal(code).into();
                if self.ui.is_some() {
                    self.save_reread_configs();
                    self.backups.file.push_back(Task::State);
                }
            }
        }
        if self.ui.is_none() {
            self.backups.file.clear();
        }
        self.save_next(ctx);
    }

    pub(super) fn save_display(&self) {
        let Some(ui) = &self.ui else { return };
        let s = &self.backups;
        let possibles = backup::disks_possibles(&s.disks);
        ui.set_save_disks_n(possibles.len() as i32);
        ui.set_save_disk(
            self.save_disk_chosen().map(|d| format!("{} ({})", d.montage.rsplit('/').next().unwrap_or(""), d.detail())).unwrap_or_default().into(),
        );
        ui.set_save_busy(s.in_progress.as_ref().is_some_and(|e| matches!(e.task, Task::Script(_))));
        ui.set_save_in_progress(s.state.in_progress());
        ui.set_save_state(s.state.phrase(crate::hour::moment).into());
        ui.set_save_message(s.message.as_str().into());
        let lines: Vec<LineSave> = s
            .configs
            .iter()
            .map(|c| {
                let target = s.actives.iter().find(|(x, _)| x == c).map(|(_, t)| t.clone());
                LineSave {
                    name: backup::name_config(c).into(),
                    config: c.as_str().into(),
                    detail: target.as_deref().map(|t| trf!("Backed up to {}", t)).unwrap_or_else(|| tr!("Not backed up").into()).into(),
                    active: target.is_some(),
                }
            })
            .collect();
        super::replace(&self.models.save_configs, lines);
        ui.set_save_actives(!s.actives.is_empty());
    }
}
