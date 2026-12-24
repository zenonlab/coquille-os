//! Settings > Updates: programs started and read (the core's `output.rs` door), decisions in `updates.rs`.
//! 🛑 Nothing at rest: checkupdates, arch-audit and snapper run only on entering the section or on a button; an
//! installation CONTINUES with the window closed (pacman is never interrupted) and its end is then said by a notification.


use coquille_foundation::{failure, n_, tr};
use super::{Action, LineUpdate, PieceSettings, updates};
use crate::bus::WhichBus;
use crate::bus::notifier;
use crate::switches::Switch;
use crate::piece::Context;
use crate::output::Launch;

/// Tokens of the three readings (search OR installation; snapshots; return to a snapshot).
pub const TOKEN_UPDATE: u64 = 4;
pub const TOKEN_SNAPSHOTS: u64 = 5;
pub const TOKEN_BACK: u64 = 12;
pub const TOKEN_FLAWS: u64 = 16;
/// Bytes kept of each output (the end only: progress, last message).
const CAP_OUTPUT: usize = 64 * 1024;
/// The list of known flaws is one JSON text, read whole or refused (a cut one is unreadable, never « no flaw »).
const CAP_FLAWS: usize = 1024 * 1024;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Task {
    Search,
    Installation,
    Snapshots,
    Flaws,
    Back,
}

/// Countdown of a return (gap 5/21): targeted snapshot, seconds left, one-second timer (falls with
/// the count: Cancel, panel closed, switch off ⇒ no more wake-up).
struct Count {
    targets: updates::Snapshot,
    rest: u32,
    _timer: slint::Timer,
}

/// Program in progress: its output (as long as the pipe is open), the received text, its exit code once known.
#[derive(Default)]
pub struct Updates {
    pub state: updates::State,
    pub packages: Vec<updates::Package>,
    pub snapshots: Vec<updates::Snapshot>,
    pub note_snapshots: String,
    pub flaws: updates::Flaws,
    check: Option<Launch<Task>>,
    update: Option<Launch<Task>>,
    list: Option<Launch<Task>>,
    /// Return: countdown, then `pkexec revert.sh` (targeted snapshot kept for the end sentence).
    count: Option<Count>,
    back: Option<(Launch<Task>, updates::Snapshot)>,
    note_back: String,
    /// Return set for the next boot: « Restart now » offered.
    restart: bool,
}

/// Now, UNIX seconds (clock before 1970 ⇒ 0: a pause then never runs).
pub(super) fn now_s() -> i64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| i64::try_from(d.as_secs()).unwrap_or(i64::MAX))
}

/// File of the update pause (gap 16/21); `None` = neither XDG_CONFIG_HOME nor HOME.
fn pause_path() -> Option<std::path::PathBuf> {
    Some(crate::xdg::config()?.join(updates::PAUSE_FILE))
}

/// Pause RUNNING now, read again on the disk at each call (never kept in memory: `coquille maj-auto` reads the
/// same file, a copy in memory would diverge).
pub(super) fn pause_now() -> Option<updates::Pause> {
    let text = pause_path().and_then(|f| std::fs::read_to_string(f).ok());
    updates::pause_running(text.as_deref().and_then(updates::read_pause), now_s())
}

impl PieceSettings {
    /// 🛑 Paused (gap 16/21) ⇒ NO search started (checkupdates synchronises a database copy: network traffic).
    pub(super) fn updates_enter(&mut self, ctx: &mut Context) {
        if !self.updates.state.busy() && pause_now().is_none() {
            self.updates_launch(Task::Search, ctx);
        }
        if self.updates.list.is_none() {
            self.updates_launch(Task::Snapshots, ctx);
        }
        self.updates_check_flaws(ctx);
        self.updates_display();
    }

    /// Known flaws read again: on entering the page, then once an installation changed the packages. Paused ⇒ nothing.
    fn updates_check_flaws(&mut self, ctx: &mut Context) {
        if self.updates.check.is_none() && pause_now().is_none() {
            self.updates_launch(Task::Flaws, ctx);
        }
    }

    pub(super) fn updates_run_search(&mut self, ctx: &mut Context) {
        if !self.updates.state.busy() && pause_now().is_none() {
            self.updates_launch(Task::Search, ctx);
        }
    }

    /// Pause of `days` (one of `updates::PAUSES`), or 0 = resume (file removed, then the search runs at once, like
    /// Windows' « Resume updates »). A length outside the list does nothing.
    pub(super) fn updates_pause(&mut self, days: i32, ctx: &mut Context) {
        let Some(f) = pause_path() else {
            return self.say(failure("settings", n_!("The update pause could not be saved."), &"neither XDG_CONFIG_HOME nor HOME"));
        };
        let done = if days == 0 {
            std::fs::remove_file(&f).or_else(|e| if e.kind() == std::io::ErrorKind::NotFound { Ok(()) } else { Err(e) }).map_err(|e| e.to_string())
        } else {
            let Some(p) = u32::try_from(days).ok().and_then(|d| updates::pause_from(now_s(), d)) else { return };
            crate::files::write_atomic(&f, updates::text_pause(&p).as_bytes())
        };
        if let Err(e) = done {
            return self.say(failure("settings", n_!("The update pause could not be saved."), &e));
        }
        eprintln!("coquille: settings: updates paused for {days} day(s)");
        if days == 0 && !self.updates.state.busy() {
            self.updates_launch(Task::Search, ctx);
        }
        self.updates_display();
    }

    /// Automatic update switch (gap 17/21): choice written (`switches` door) THEN the user timer enabled or disabled.
    /// 🛑 Never the timer without the choice: `coquille maj-auto` reads the switch again (single authority).
    pub(super) fn updates_auto_toggle(&mut self, ctx: &mut Context) {
        let i = Switch::AutoUpdate;
        let yes = !i.active();
        if let Err(e) = i.set(yes) {
            return self.say(failure("settings", n_!("The automatic update setting could not be saved."), &e));
        }
        match ctx.launch(&updates::auto_timer(yes)) {
            Ok(pid) => eprintln!("coquille: settings: automatic update {} (pid {pid})", if yes { "on" } else { "off" }),
            Err(e) => self.say(failure("settings", n_!("The automatic update could not be scheduled."), &e)),
        }
        self.updates_display();
    }

    pub(super) fn updates_installer(&mut self, ctx: &mut Context) {
        if !self.updates.state.busy() && !self.updates.packages.is_empty() {
            self.updates_launch(Task::Installation, ctx);
        }
    }

    /// Switch « Return to a snapshot from Settings »: off ⇒ countdown abandoned.
    pub(super) fn updates_back_toggle(&mut self) {
        let i = Switch::BackBack;
        let yes = !i.active();
        if let Err(e) = i.set(yes) {
            return self.say(failure("settings", n_!("The snapshot rollback setting could not be saved."), &e));
        }
        eprintln!("coquille: settings: return to a snapshot {}", if yes { "on" } else { "off" });
        if !yes {
            self.updates_back_cancel();
        }
        self.updates_display();
    }

    /// « Revert » on row `i`: countdown of `COUNTDOWN_S`, Cancel possible; at 0, password.
    /// 🛑 Switch READ AGAIN here (never the screen's state): off ⇒ nothing.
    pub(super) fn updates_revert(&mut self, i: i32, ctx: &mut Context) {
        if !Switch::BackBack.active() || self.updates.count.is_some() || self.updates.back.is_some() || self.updates.state.busy() {
            return;
        }
        let Some(targets) = usize::try_from(i).ok().and_then(|i| self.updates.snapshots.get(i)).cloned() else { return };
        let t = slint::Timer::default();
        let e = ctx.sender();
        t.start(slint::TimerMode::Repeated, std::time::Duration::from_secs(1), move || e.send(Action::UpdateBackSecond));
        eprintln!("coquille: settings: return to snapshot {} in {} s", targets.number, updates::COUNTDOWN_S);
        self.updates.count = Some(Count { targets, rest: updates::COUNTDOWN_S, _timer: t });
        self.updates.note_back.clear();
        self.updates.restart = false;
        self.updates_display();
    }

    /// Cancel (button, panel closed, switch off): timer dropped, nothing started.
    pub(super) fn updates_back_cancel(&mut self) {
        if let Some(c) = self.updates.count.take() {
            eprintln!("coquille: settings: return to snapshot {} cancelled", c.targets.number);
            self.updates_display();
        }
    }

    /// Panel closed: countdown abandoned; a FAILURE note falls with the window (never seen again on
    /// reopening, seen on the capture of 04/12), a SET return keeps its note and « Restart now ».
    pub(super) fn updates_close(&mut self) {
        self.updates_back_cancel();
        if !self.updates.restart {
            self.updates.note_back.clear();
        }
    }

    /// One second of the count elapsed; at 0: `pkexec revert.sh <n>` (the password window follows).
    pub(super) fn updates_back_second(&mut self, ctx: &mut Context) {
        let Some(c) = self.updates.count.as_mut() else { return };
        c.rest = c.rest.saturating_sub(1);
        if c.rest > 0 {
            return self.updates_display();
        }
        let Some(c) = self.updates.count.take() else { return };
        let n = c.targets.number.to_string();
        match Launch::launch(ctx, Task::Back, &["pkexec", updates::REVERT, &n], TOKEN_BACK, CAP_OUTPUT) {
            Ok(e) => {
                eprintln!("coquille: settings: return to snapshot {n}: password requested");
                self.updates.back = Some((e, c.targets));
            }
            Err(e) => {
                eprintln!("coquille: settings: return to snapshot {n}: {e}");
                self.updates.note_back = tr!("The rollback cannot be started: nothing was changed.").into();
            }
        }
        self.updates_display();
    }

    /// « Restart now », offered only after a set return.
    pub(super) fn updates_restart(&mut self, ctx: &mut Context) {
        if self.updates.restart
            && let Err(e) = ctx.launch(&["systemctl", "reboot"])
        {
            self.say(failure("settings", n_!("The computer could not restart."), &e));
        }
    }

    /// Program location of a token (`None` = not one of ours).
    fn updates_place(&mut self, token: u64) -> Option<&mut Option<Launch<Task>>> {
        match token {
            TOKEN_UPDATE => Some(&mut self.updates.update),
            TOKEN_SNAPSHOTS => Some(&mut self.updates.list),
            TOKEN_FLAWS => Some(&mut self.updates.check),
            _ => None,
        }
    }

    fn updates_launch(&mut self, t: Task, ctx: &mut Context) {
        let (argv, token) = match t {
            Task::Search => (updates::RUN_SEARCH, TOKEN_UPDATE),
            Task::Installation => (updates::PUT_A_DAY, TOKEN_UPDATE),
            Task::Snapshots => (updates::SNAPSHOTS, TOKEN_SNAPSHOTS),
            Task::Flaws => (updates::FLAWS, TOKEN_FLAWS),
            // Variable argument (number): started by `updates_back_second`, never from here.
            Task::Back => return,
        };
        match Launch::launch(ctx, t, argv, token, if t == Task::Flaws { CAP_FLAWS } else { CAP_OUTPUT }) {
            Ok(e) => {
                match t {
                    Task::Snapshots => self.updates.list = Some(e),
                    Task::Flaws => {
                        self.updates.flaws = updates::Flaws::Reading;
                        self.updates.check = Some(e);
                    }
                    _ => {
                        self.updates.state = if t == Task::Search { updates::State::Search } else { updates::State::Installation(tr!("Updating…").into()) };
                        self.updates.update = Some(e);
                    }
                }
            }
            Err(e) => {
                eprintln!("coquille: settings: updates: {e}");
                if t == Task::Flaws {
                    self.updates.flaws = updates::Flaws::Unreadable;
                } else if t != Task::Snapshots {
                    self.updates.state = updates::State::Error(tr!("The update search cannot be started.").into());
                }
            }
        }
        self.updates_display();
    }

    /// Sortie lisible (`Event::Fd`).
    pub(super) fn updates_fd(&mut self, token: u64, ctx: &mut Context) {
        if token == TOKEN_BACK {
            if let Some((e, _)) = self.updates.back.as_mut()
                && e.read(ctx)
            {
                self.updates_back_conclude(ctx);
            }
            return;
        }
        let progress = {
            let Some(place) = self.updates_place(token) else { return };
            let Some(e) = place.as_mut() else { return };
            if !e.read(ctx) {
                return;
            }
            if e.task == Task::Installation { updates::progression(&e.last_line()) } else { None }
        };
        if let Some(p) = progress {
            self.updates.state = updates::State::Installation(p);
        }
        self.updates_conclude(token, ctx);
        self.updates_display();
    }

    /// End of a program (`Event::ProcessFinished`); `false` = not one of ours.
    pub(super) fn updates_finished(&mut self, pid: u32, code: Option<i32>, ctx: &mut Context) -> bool {
        if let Some((e, _)) = self.updates.back.as_mut().filter(|(e, _)| e.pid == pid) {
            e.finish(code, ctx);
            self.updates_back_conclude(ctx);
            return true;
        }
        let token = if self.updates.update.as_ref().is_some_and(|e| e.pid == pid) {
            TOKEN_UPDATE
        } else if self.updates.list.as_ref().is_some_and(|e| e.pid == pid) {
            TOKEN_SNAPSHOTS
        } else if self.updates.check.as_ref().is_some_and(|e| e.pid == pid) {
            TOKEN_FLAWS
        } else {
            return false;
        };
        if let Some(Some(e)) = self.updates_place(token) {
            e.finish(code, ctx);
        }
        self.updates_conclude(token, ctx);
        self.updates_display();
        true
    }

    /// Return concluded (pipe closed AND code known): sentence in the user's language, restart offered if set.
    fn updates_back_conclude(&mut self, ctx: &mut Context) {
        if !self.updates.back.as_ref().is_some_and(|(e, _)| e.finished()) {
            return;
        }
        let Some((e, targets)) = self.updates.back.take() else { return };
        let code = e.code.flatten();
        eprintln!("coquille: settings: return to snapshot {} (code {code:?}): {}", targets.number, crate::output::last_line(&e.text));
        let r = updates::end_back(code, &targets);
        self.updates.restart = r.is_ok();
        self.updates.note_back = r.unwrap_or_else(|p| p);
        // Panel closed during the password request: the end is SAID (notification), never lost.
        if self.ui.is_none()
            && let Ok(c) = ctx.dbus(WhichBus::Session)
        {
            let _ = notifier::notifier(c, tr!("Rollback to a snapshot"), &self.updates.note_back, None, &[]);
        }
        self.updates_display();
    }

    /// Concludes when the pipe is closed AND the code known.
    fn updates_conclude(&mut self, token: u64, ctx: &mut Context) {
        let Some(place) = self.updates_place(token) else { return };
        if !place.as_ref().is_some_and(|e| e.finished()) {
            return;
        }
        let Some(e) = place.take() else { return };
        let code = e.code.flatten();
        match e.task {
            Task::Snapshots => {
                self.updates.snapshots = updates::read_snapshots(&e.text);
                self.updates.note_snapshots = if code == Some(0) {
                    if self.updates.snapshots.is_empty() { tr!("No snapshot yet.").into() } else { String::new() }
                } else {
                    eprintln!("coquille: settings: snapper (code {code:?}): {}", crate::output::last_line(&e.text));
                    tr!("Snapshots unreadable: snapper is not set up on this system.").into()
                };
            }
            Task::Flaws => {
                self.updates.flaws = updates::end_flaws(code, &e.text);
                match &self.updates.flaws {
                    updates::Flaws::Known(k) => eprintln!("coquille: settings: {} package(s) with a known flaw: {}", k.len(), k.iter().map(|x| x.package.as_str()).collect::<Vec<_>>().join(" ")),
                    _ => eprintln!("coquille: settings: arch-audit (code {code:?}): {}", crate::output::last_line(&e.text)),
                }
            }
            Task::Search => match updates::end_search(code, &e.text) {
                Ok(p) => {
                    eprintln!("coquille: settings: {} update(s): {}", p.len(), p.iter().map(|x| x.name.as_str()).collect::<Vec<_>>().join(" "));
                    self.updates.packages = p;
                    self.updates.state = updates::State::List;
                }
                Err(phrase) => {
                    eprintln!("coquille: settings: checkupdates (code {code:?}): {}", crate::output::last_line(&e.text));
                    self.updates.state = updates::State::Error(phrase);
                }
            },
            Task::Installation => {
                let r = updates::end_installation(code);
                if let Err(phrase) = &r {
                    eprintln!("coquille: settings: update (code {code:?}): {}", crate::output::last_line(&e.text));
                    self.updates.state = updates::State::Error(phrase.clone());
                } else {
                    eprintln!("coquille: settings: update installed");
                    self.updates.state = updates::State::List;
                    self.updates.packages.clear();
                }
                // Window closed during the installation: the end is SAID (notification), never lost.
                if self.ui.is_none()
                    && let Ok(c) = ctx.dbus(WhichBus::Session)
                {
                    let body = match &r {
                        Ok(()) => tr!("The system is up to date. A snapshot was taken before.").to_string(),
                        Err(p) => p.clone(),
                    };
                    let _ = notifier::notifier(c, tr!("Updates"), &body, None, &[]);
                }
                // Read again: list (empty if everything went through) and snapshots (the before/after pair was just taken).
                self.updates_launch(Task::Search, ctx);
                if self.updates.list.is_none() {
                    self.updates_launch(Task::Snapshots, ctx);
                }
                self.updates_check_flaws(ctx);
            }
            Task::Back => {}
        }
    }

    pub(super) fn updates_display(&self) {
        let Some(ui) = &self.ui else { return };
        let m = &self.updates;
        // Pause (gap 16/21): read again here, a pause that ended while the window was open stops being shown.
        let pause = pause_now();
        ui.set_update_paused(pause.is_some());
        ui.set_update_pause_note(updates::phrase_pause(pause, crate::hour::moment).into());
        // Automatic update (gap 17/21): switch and last pass, read again on the disk.
        let auto = Switch::AutoUpdate.active();
        let last = crate::xdg::state().and_then(|s| std::fs::read_to_string(s.join(updates::AUTO_STATE)).ok());
        ui.set_update_auto(auto);
        ui.set_update_auto_note(updates::note_auto(auto, last.as_deref().and_then(updates::read_auto_line), crate::hour::moment).into());
        ui.set_update_summary(updates::summary_with_pause(&m.state, &m.packages, pause.is_some()).into());
        ui.set_update_busy(m.state.busy());
        ui.set_update_error(matches!(m.state, updates::State::Error(_)));
        let packages: Vec<LineUpdate> = if matches!(m.state, updates::State::List | updates::State::Installation(_)) {
            m.packages.iter().map(|p| LineUpdate { title: p.name.as_str().into(), detail: format!("{}  →  {}", p.before, p.after).into() }).collect()
        } else {
            Vec::new()
        };
        super::replace(&self.models.update_packages, packages);
        ui.set_update_flaws_note(updates::phrase_flaws(&m.flaws, pause.is_some()).into());
        ui.set_update_flaws_found(matches!(&m.flaws, updates::Flaws::Known(k) if !k.is_empty()) || m.flaws == updates::Flaws::Unreadable);
        let flaws = updates::rows_flaws(&m.flaws).into_iter().map(|(p, d)| LineUpdate { title: p.into(), detail: d.into() }).collect::<Vec<_>>();
        super::replace(&self.models.update_flaws, flaws);
        let inst: Vec<LineUpdate> =
            m.snapshots.iter().map(|i| LineUpdate { title: i.readable().into(), detail: i.date.as_str().into() }).collect();
        super::replace(&self.models.update_snapshots, inst);
        ui.set_update_note_snapshots(m.note_snapshots.as_str().into());
        // Return to a snapshot (gap 5/21): « Revert » buttons only with the switch on.
        let active = Switch::BackBack.active();
        ui.set_update_back_active(active);
        ui.set_update_back_busy(m.count.is_some() || m.back.is_some() || m.state.busy());
        ui.set_update_count(m.count.as_ref().map(|c| updates::phrase_count(&c.targets, c.rest)).unwrap_or_default().into());
        ui.set_update_back_note(
            if m.back.is_some() { tr!("Waiting for the administrator password…") } else if active { m.note_back.as_str() } else { tr!("Off: no rollback possible from Settings.") }.into(),
        );
        ui.set_update_restart_proposed(m.restart);
    }
}

