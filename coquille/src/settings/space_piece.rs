//! Settings > Storage: programs started and read (core door `output.rs`), decisions in `space.rs`.
//! 🛑 Nothing at rest: `df` then `du` on ENTERING the section, read again after each clean-up; lists emptied on
//! closing. A clean-up in progress CONTINUES with the window closed (nothing read afterwards).

use coquille_foundation::{failure, n_, tr, trf};
use std::path::PathBuf;


use super::{LineDisk, LinePlace, PieceSettings, space};
use crate::switches::Switch;
use crate::piece::Context;
use crate::output::Launch;

pub const TOKEN_SPACE: u64 = 7;
const CAP_OUTPUT: usize = 64 * 1024;

#[derive(Clone, Copy, PartialEq, Debug)]
enum Task {
    Disks,
    Sizes,
    /// Index in `space::PLACES`.
    Clean(usize),
}

#[derive(Default)]
pub struct Space {
    disks: Vec<space::Disk>,
    /// Size of each place (`None` = not measured yet).
    sizes: Vec<Option<u64>>,
    message: String,
    in_progress: Option<Launch<Task>>,
    /// Started as soon as the current task ends (df ⇒ du).
    next: Option<Task>,
}

/// Trash and thumbnails of THIS user (`None` = neither XDG nor HOME: not measured, not cleaned).
fn folders() -> Option<(PathBuf, PathBuf)> {
    Some((crate::cleanup::trash()?, crate::cleanup::thumbnails()?))
}

impl PieceSettings {
    pub(super) fn space_enter(&mut self, ctx: &mut Context) {
        if self.space.in_progress.is_none() {
            self.space_launch(Task::Disks, ctx);
            self.space.next = Some(Task::Sizes);
        }
        self.space_display();
    }

    pub(super) fn space_empty(&mut self) {
        let e = &mut self.space;
        e.disks = Vec::new();
        e.sizes = Vec::new();
        e.message.clear();
        e.next = None;
        self.models.esp_disks.set_vec(Vec::new());
        self.models.esp_places.set_vec(Vec::new());
    }

    pub(super) fn space_clean(&mut self, i: i32, ctx: &mut Context) {
        if self.space.in_progress.is_some() || !(0..space::PLACES.len() as i32).contains(&i) {
            return;
        }
        self.space.message = trf!("{}: cleaning…", crate::i18n::translate(space::PLACES[i as usize].0));
        self.space_launch(Task::Clean(i as usize), ctx);
    }

    fn space_launch(&mut self, t: Task, ctx: &mut Context) {
        let argv: Vec<String> = match (t, folders()) {
            (Task::Disks, _) => space::DISKS.iter().map(|s| s.to_string()).collect(),
            (Task::Clean(0), _) => space::CLEAN_CACHE.iter().map(|s| s.to_string()).collect(),
            (Task::Clean(1), _) => space::EMPTY_TRASH.iter().map(|s| s.to_string()).collect(),
            (Task::Sizes, Some((c, m))) => space::measure(&c.to_string_lossy(), &m.to_string_lossy()),
            (Task::Clean(_), Some((_, m))) => space::erase_thumbnails(&m.to_string_lossy()),
            (_, None) => {
                eprintln!("coquille: settings: storage: neither XDG_DATA_HOME/XDG_CACHE_HOME nor HOME");
                self.space.message = tr!("Home folder not found: trash and thumbnails not measured.").into();
                return;
            }
        };
        let a: Vec<&str> = argv.iter().map(String::as_str).collect();
        match Launch::launch(ctx, t, &a, TOKEN_SPACE, CAP_OUTPUT) {
            Ok(l) => self.space.in_progress = Some(l),
            Err(e) => {
                eprintln!("coquille: settings: storage: {e}");
                self.space.message = tr!("The storage cannot be measured.").into();
            }
        }
    }

    pub(super) fn space_fd(&mut self, ctx: &mut Context) {
        let Some(e) = self.space.in_progress.as_mut() else { return };
        if !e.read(ctx) {
            return;
        }
        self.space_conclude(ctx);
    }

    /// `false` = not one of ours.
    pub(super) fn space_finished(&mut self, pid: u32, code: Option<i32>, ctx: &mut Context) -> bool {
        let Some(e) = self.space.in_progress.as_mut().filter(|e| e.pid == pid) else { return false };
        e.finish(code, ctx);
        self.space_conclude(ctx);
        true
    }

    fn space_conclude(&mut self, ctx: &mut Context) {
        if !self.space.in_progress.as_ref().is_some_and(|e| e.finished()) {
            return;
        }
        let Some(e) = self.space.in_progress.take() else { return };
        let code = e.code.flatten();
        match e.task {
            Task::Disks => {
                self.space.disks = space::read_disks(&e.text);
                let names: Vec<&str> = self.space.disks.iter().map(|d| d.montage.as_str()).collect();
                eprintln!("coquille: settings: storage: disks: {}", names.join(" "));
                if self.space.disks.is_empty() {
                    eprintln!("coquille: settings: df (code {code:?}): {}", crate::output::last_line(&e.text));
                }
            }
            Task::Sizes => {
                // du returns 1 if a folder is missing (trash never used): the sizes read stay right.
                let Some((c, m)) = folders() else { return };
                let (c, m) = (c.to_string_lossy().into_owned(), m.to_string_lossy().into_owned());
                let t = space::read_sizes(&e.text, &[space::CACHE_PACKAGES, &c, &m]);
                eprintln!("coquille: settings: storage: cache {} trash {} thumbnails {}", t[0], t[1], t[2]);
                self.space.sizes = t.into_iter().map(Some).collect();
            }
            Task::Clean(i) => {
                let title = crate::i18n::translate(space::PLACES[i].0);
                self.space.message = match code {
                    Some(0) => {
                        eprintln!("coquille: settings: storage: cleaned: {}", space::PLACES[i].0);
                        trf!("{}: cleaned.", title)
                    }
                    Some(126 | 127) if i == 0 => tr!("Cancelled: nothing was deleted.").into(),
                    _ => {
                        eprintln!("coquille: settings: storage: {title} (code {code:?}): {}", crate::output::last_line(&e.text));
                        trf!("{}: the cleaning failed.", title)
                    }
                };
                if self.ui.is_some() {
                    self.space.next = Some(Task::Disks);
                }
            }
        }
        // Chain: df ⇒ du (and after a clean-up: df ⇒ du). Window closed: nothing read again.
        if self.ui.is_some()
            && let Some(t) = self.space.next.take()
        {
            if t == Task::Disks {
                self.space.next = Some(Task::Sizes);
            }
            self.space_launch(t, ctx);
        }
        self.space_display();
    }

    pub(super) fn space_display(&self) {
        let Some(ui) = &self.ui else { return };
        let e = &self.space;
        ui.set_esp_busy(e.in_progress.is_some());
        ui.set_esp_message(e.message.as_str().into());
        let d: Vec<LineDisk> =
            e.disks.iter().map(|d| LineDisk { name: d.name().into(), detail: d.detail().into(), part: d.part() }).collect();
        super::replace(&self.models.esp_disks, d);
        let p: Vec<LinePlace> = space::PLACES
            .iter()
            .enumerate()
            .map(|(i, (title, help))| {
                let t = e.sizes.get(i).copied().flatten();
                LinePlace {
                    title: crate::i18n::translate(*title).into(),
                    help: crate::i18n::translate(*help).into(),
                    size: t.map(crate::sizes::readable).unwrap_or_else(|| tr!("Measuring…").into()).into(),
                    empty: t.is_none_or(|t| t == 0),
                }
            })
            .collect();
        super::replace(&self.models.esp_places, p);
        let active = Switch::Cleanup.active();
        let report = crate::cleanup::state().and_then(|c| std::fs::read_to_string(c).ok());
        ui.set_esp_auto(active);
        ui.set_esp_auto_note(space::note_auto(active, report.as_deref().and_then(crate::cleanup::read_line)).into());
    }

    /// Automatic clean-up switch (gap 3/21): choice written (`switches` door) THEN systemd timer
    /// enabled or disabled. 🛑 Never the timer without the choice: `coquille nettoyer` reads the switch again.
    pub(super) fn space_auto_toggle(&mut self, ctx: &mut Context) {
        let i = Switch::Cleanup;
        let yes = !i.active();
        if let Err(e) = i.set(yes) {
            return self.say(failure("settings", n_!("The automatic cleanup setting could not be saved."), &e));
        }
        let argv = space::timer(yes);
        match ctx.launch(&argv) {
            Ok(pid) => eprintln!("coquille: settings: automatic cleaning {} (pid {pid})", if yes { "on" } else { "off" }),
            Err(e) => self.say(failure("settings", n_!("The automatic cleanup could not be scheduled."), &e)),
        }
        self.space_display();
    }
}

