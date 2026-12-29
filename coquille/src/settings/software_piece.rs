//! Settings > Applications: programs started and read (the core's `output.rs` door), decisions in `software.rs`.
//! 🛑 Nothing at rest: the list of installed applications and the defaults are read on ENTERING the section; pacman only
//! runs on a gesture (search, install, uninstall). An installation CONTINUES with the window closed, its end is
//! then said by a notification (like the updates).

use coquille_foundation::{tr, trf};
use std::path::PathBuf;


use super::{LineDefault, LineSoftware, PieceSettings, games, software};
use crate::bus::WhichBus;
use crate::bus::notifier;
use crate::piece::Context;
use crate::output::Launch;

pub const TOKEN_SOFTWARE: u64 = 6;
const CAP_OUTPUT: usize = 256 * 1024;

#[derive(Clone, PartialEq, Debug)]
enum Task {
    Search,
    Installer(String),
    Uninstall(String),
    /// Settings > Games: Steam and the drivers (`jeux.sh`).
    Games,
}

/// Installed application shown: readable name, its package (the one uninstalled).
#[derive(Clone)]
pub struct Installed {
    pub name: String,
    pub package: String,
}

#[derive(Default)]
pub struct Software {
    pub search: String,
    pub results: Vec<software::Software>,
    pub installed: Vec<Installed>,
    /// Desktop applications (read on entry): candidates for the defaults.
    apps: Vec<crate::apps::App>,
    /// (category, id of the default application) in the order of `CATEGORYS`.
    pub defaults: Vec<Option<String>>,
    pub message: String,
    in_progress: Option<Launch<Task>>,
}

impl Software {
    pub(super) fn games_running(&self) -> bool {
        self.in_progress.as_ref().is_some_and(|l| l.task == Task::Games)
    }
}

/// `None` = neither XDG_CONFIG_HOME nor HOME: nothing is read or written (said to the user).
fn mimeapps() -> Option<PathBuf> {
    crate::xdg::config().map(|c| c.join("mimeapps.list"))
}

/// Fresh checkupdates database (CHECKUPDATES_DB of coquille.service); absent ⇒ the system's database.
/// Why a package click is ignored (journal reason), `None` when it goes on: never an option passed to pacman, never
/// a second pacman while one runs.
fn ignored_why(name: &str, busy: bool) -> Option<&'static str> {
    if busy {
        Some("pacman busy")
    } else if !software::name_valid(name) {
        Some("not a package name")
    } else {
        None
    }
}

fn base_packages() -> String {
    match std::env::var("CHECKUPDATES_DB").ok().map(PathBuf::from).filter(|b| b.join("sync").is_dir()) {
        Some(b) => b.to_string_lossy().into_owned(),
        None => "/var/lib/pacman".into(),
    }
}

impl PieceSettings {
    pub(super) fn software_enter(&mut self) {
        self.software_reread();
        self.software_display();
    }

    /// Installed applications (pacman's LOCAL database: which package lays which `.desktop`) and defaults (mimeapps.list).
    fn software_reread(&mut self) {
        let apps = crate::apps::load();
        let mut owner: std::collections::HashMap<String, String> = std::collections::HashMap::new();
        for (package, files) in crate::pacman::installed(|_| true) {
            for id in crate::pacman::apps_of_package(&files) {
                owner.insert(id.to_string(), package.clone());
            }
        }
        let mut inst: Vec<Installed> =
            apps.iter().filter(|a| a.visible).filter_map(|a| owner.get(&a.id).map(|p| Installed { name: a.name.clone(), package: p.clone() })).collect();
        inst.sort_by_key(|i| i.name.to_lowercase());
        inst.dedup_by(|a, b| a.package == b.package);
        let text = mimeapps().and_then(|c| std::fs::read_to_string(c).ok()).unwrap_or_default();
        self.software.defaults = software::CATEGORYS.iter().map(|(_, types)| software::default_read(&text, types[0])).collect();
        self.software.installed = inst;
        self.software.apps = apps;
    }

    /// Window closed: lists released (nothing at rest). A running pacman CONTINUES (its end will be notified).
    pub(super) fn software_empty(&mut self) {
        let l = &mut self.software;
        l.apps = Vec::new();
        l.installed = Vec::new();
        l.results = Vec::new();
        l.defaults = Vec::new();
        l.search.clear();
        l.message.clear();
        self.models.log_results.set_vec(Vec::new());
        self.models.log_installed.set_vec(Vec::new());
        self.models.log_defaults.set_vec(Vec::new());
    }

    pub(super) fn software_run_search(&mut self, term: String, ctx: &mut Context) {
        let term = term.trim().to_string();
        if term.is_empty() || self.software.in_progress.is_some() {
            return;
        }
        self.software.search = term.clone();
        let argv = software::run_search(&term, &base_packages());
        self.software_launch(Task::Search, argv, ctx);
    }

    pub(super) fn software_package(&mut self, name: String, installer: bool, ctx: &mut Context) {
        // 🛑 Name refused if it is not a package name (never an option passed to pacman).
        if let Some(why) = ignored_why(&name, self.software.in_progress.is_some()) {
            // ⚠️ NEVER a silent drop: a click ignored here was the unreadable red of route 42 (05/12); its `ko` greps
            // this journal line (« software »). Test `ignored_click_says_why`.
            eprintln!("coquille: settings: software: « {name} » ignored ({why})");
            return;
        }
        let (t, argv) = if installer {
            (Task::Installer(name.clone()), software::installer(&name))
        } else {
            (Task::Uninstall(name.clone()), software::uninstall(&name))
        };
        self.software.message = if installer { trf!("Installing “{}”…", name) } else { trf!("Uninstalling “{}”…", name) };
        self.software_launch(t, argv, ctx);
    }

    /// Settings > Games: installation of Steam through the SAME slot (never two pacman). Answers what the page says.
    pub(super) fn software_games(&mut self, ctx: &mut Context) -> String {
        if self.software.in_progress.is_some() {
            return tr!("Another installation is running: try again when it ends.").into();
        }
        self.software_launch(Task::Games, games::INSTALL.map(String::from).to_vec(), ctx);
        if self.software.games_running() { tr!("Installing Steam and Lutris… This takes a few minutes.").into() } else { std::mem::take(&mut self.software.message) }
    }

    fn software_launch(&mut self, t: Task, argv: Vec<String>, ctx: &mut Context) {
        let a: Vec<&str> = argv.iter().map(String::as_str).collect();
        match Launch::launch(ctx, t, &a, TOKEN_SOFTWARE, CAP_OUTPUT) {
            Ok(l) => self.software.in_progress = Some(l),
            Err(e) => {
                eprintln!("coquille: settings: software: {e}");
                self.software.message = tr!("The package manager cannot be started.").into();
            }
        }
        self.software_display();
    }

    pub(super) fn software_fd(&mut self, ctx: &mut Context) {
        let Some(e) = self.software.in_progress.as_mut() else { return };
        if !e.read(ctx) {
            return;
        }
        self.software_conclude(ctx);
    }

    /// `false` = not one of ours.
    pub(super) fn software_finished(&mut self, pid: u32, code: Option<i32>, ctx: &mut Context) -> bool {
        let Some(e) = self.software.in_progress.as_mut().filter(|e| e.pid == pid) else { return false };
        e.finish(code, ctx);
        self.software_conclude(ctx);
        true
    }

    fn software_conclude(&mut self, ctx: &mut Context) {
        if !self.software.in_progress.as_ref().is_some_and(|e| e.finished()) {
            return;
        }
        let Some(e) = self.software.in_progress.take() else { return };
        let code = e.code.flatten();
        match e.task {
            Task::Search => {
                // pacman -Ss: 0 = found, 1 = nothing found (not an error).
                self.software.results = software::read_search(&e.text);
                let names: Vec<&str> = self.software.results.iter().map(|l| l.name.as_str()).collect();
                eprintln!("coquille: settings: software: {} result(s) for « {} »: {}", names.len(), self.software.search, names.join(" "));
                self.software.message = match (code, names.len()) {
                    (Some(0 | 1), 0) => trf!("No software found for “{}”.", self.software.search),
                    (Some(0 | 1), _) => String::new(),
                    _ => {
                        eprintln!("coquille: settings: pacman -Ss (code {code:?}): {}", crate::output::last_line(&e.text));
                        tr!("The search failed.").into()
                    }
                };
            }
            Task::Games => self.games_concluded(code, &e.text, ctx),
            Task::Installer(ref n) | Task::Uninstall(ref n) => {
                let set = matches!(e.task, Task::Installer(_));
                self.software.message = match code {
                    Some(0) => {
                        eprintln!("coquille: settings: software {}: {n}", if set { "installed" } else { "uninstalled" });
                        if set { trf!("“{}” is installed. A snapshot was taken before.", n) } else { trf!("“{}” is uninstalled. A snapshot was taken before.", n) }
                    }
                    Some(126 | 127) => {
                        eprintln!("coquille: settings: software (code {code:?}): cancelled");
                        tr!("Cancelled: nothing was changed.").into()
                    }
                    _ => {
                        eprintln!("coquille: settings: software (code {code:?}): {}", crate::output::last_line(&e.text));
                        if set { trf!("“{}” could not be installed.", n) } else { trf!("“{}” could not be uninstalled.", n) }
                    }
                };
                if self.ui.is_none()
                    && let Ok(c) = ctx.dbus(WhichBus::Session)
                {
                    let _ = notifier::notifier(c, tr!("Applications"), &self.software.message, None, &[]);
                }
                // Window closed: nothing read again (nothing kept at rest).
                if self.ui.is_none() {
                    return;
                }
                self.software_reread();
                // The search shown is read again: the installed state of each result changes.
                let t = self.software.search.clone();
                let m = std::mem::take(&mut self.software.message);
                if !t.is_empty() {
                    self.software_run_search(t, ctx);
                }
                self.software.message = m;
            }
        }
        self.software_display();
    }

    /// Default application of a category: the neighbour (`direction` ±1) among those that open its type, written at
    /// once in mimeapps.list (read by GTK, Qt, gio, xdg-open: immediate effect, no service).
    pub(super) fn software_default(&mut self, category: i32, direction: i32) {
        let Some((title, types)) = software::CATEGORYS.get(category as usize) else { return };
        let cands = software::candidates(&self.software.apps, types);
        if cands.is_empty() {
            return;
        }
        let current = self.software.defaults.get(category as usize).cloned().flatten();
        let i = current.as_ref().and_then(|a| cands.iter().position(|c| &c.id == a));
        let n = cands.len() as i32;
        let j = match i {
            Some(i) => (i as i32 + direction).rem_euclid(n),
            None => if direction > 0 { 0 } else { n - 1 },
        } as usize;
        let chosen = cands[j].id.clone();
        // ATOMIC write (core): GTK, Qt and gio read this file at any moment, never half written.
        let written = mimeapps().ok_or_else(|| "neither XDG_CONFIG_HOME nor HOME".to_string()).and_then(|path| {
            let text = std::fs::read_to_string(&path).unwrap_or_default();
            if let Some(d) = path.parent() {
                std::fs::create_dir_all(d).map_err(|e| e.to_string())?;
            }
            crate::files::write_atomic(&path, software::default_written(&text, types, &chosen).as_bytes())
        });
        match written {
            Ok(()) => {
                eprintln!("coquille: settings: default « {title} »: {chosen}");
                if let Some(d) = self.software.defaults.get_mut(category as usize) {
                    *d = Some(chosen);
                }
            }
            Err(e) => {
                eprintln!("coquille: settings: mimeapps.list: {e}");
                self.software.message = tr!("The default application cannot be saved.").into();
            }
        }
        self.software_display();
    }

    pub(super) fn software_display(&self) {
        let Some(ui) = &self.ui else { return };
        let l = &self.software;
        ui.set_log_busy(l.in_progress.is_some());
        ui.set_log_message(l.message.as_str().into());
        let res: Vec<LineSoftware> = l
            .results
            .iter()
            .map(|r| LineSoftware { title: r.name.as_str().into(), detail: r.description.as_str().into(), name: r.name.as_str().into(), installed: r.installed })
            .collect();
        super::replace(&self.models.log_results, res);
        let inst: Vec<LineSoftware> =
            l.installed.iter().map(|i| LineSoftware { title: i.name.as_str().into(), detail: i.package.as_str().into(), name: i.package.as_str().into(), installed: true }).collect();
        super::replace(&self.models.log_installed, inst);
        let name_of = |id: &str| l.apps.iter().find(|a| a.id == id).map(|a| a.name.clone()).unwrap_or_else(|| id.trim_end_matches(".desktop").to_string());
        let defs: Vec<LineDefault> = software::CATEGORYS
            .iter()
            .enumerate()
            .map(|(i, (title, _))| LineDefault {
                category: crate::i18n::translate(*title).into(),
                app: l.defaults.get(i).cloned().flatten().map(|id| name_of(&id)).unwrap_or_else(|| tr!("None").into()).into(),
            })
            .collect();
        super::replace(&self.models.log_defaults, defs);
        self.games_display(l.in_progress.is_some());
    }
}


#[cfg(test)]
mod tests {
    use super::ignored_why;

    #[test]
    fn ignored_click_says_why() {
        assert_eq!(ignored_why("mousepad", false), None);
        assert_eq!(ignored_why("mousepad", true), Some("pacman busy"), "a second pacman is never started");
        assert_eq!(ignored_why("--noconfirm", false), Some("not a package name"), "an option never reaches pacman");
        assert_eq!(ignored_why("", false), Some("not a package name"));
    }
}
