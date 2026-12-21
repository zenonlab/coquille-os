//! Settings > Printers and scanners: CUPS and SANE commands started through the `output.rs` door, one at a time
//! (queue), read by `printers.rs` (PURE).
//! 🛑 Nothing at rest: queues, printers seen on the network (`lpstat -e`) and scanners read on ENTRY; USB on « Search »;
//! lists emptied on closing. An action in progress CONTINUES with the window closed (nothing read afterwards).

use coquille_foundation::{n_, tr, trf, trn};
use std::collections::VecDeque;
use std::path::PathBuf;

use super::{LinePrinter, PieceSettings, PrinterAction, printers as im};
use crate::piece::Context;
use crate::output::Launch;

pub const TOKEN_PRINTERS: u64 = 10;
const CAP_OUTPUT: usize = 64 * 1024;

#[derive(Clone, Debug, PartialEq)]
enum Task {
    Files,
    Default,
    /// Printers seen on the network (`lpstat -e`).
    Discovered,
    /// `device-uri` of a seen printer, read just before adding it.
    Address(String),
    Find,
    Scanners,
    /// Print queue: jobs waiting (`lpstat -o`).
    Jobs,
    /// The user's action: what (journal, message), command, file produced (scan).
    Gesture(GestureImp, Vec<String>, Option<PathBuf>),
}

/// A user gesture on printers. Each one has its WHOLE sentences (word order changes between languages: never a
/// label glued into a sentence).
#[derive(Clone, Copy, Debug, PartialEq)]
enum GestureImp {
    Default,
    PageTest,
    Removal,
    Addition,
    Scan,
}

impl GestureImp {
    fn in_progress(self) -> &'static str {
        match self {
            GestureImp::Default => tr!("Setting the default printer…"),
            GestureImp::PageTest => tr!("Printing a test page…"),
            GestureImp::Removal => tr!("Removing the printer…"),
            GestureImp::Addition => tr!("Adding the printer…"),
            GestureImp::Scan => tr!("Scanning…"),
        }
    }
    fn done(self) -> &'static str {
        match self {
            GestureImp::Default => tr!("Default printer set."),
            GestureImp::PageTest => tr!("Test page sent."),
            GestureImp::Removal => tr!("Printer removed."),
            GestureImp::Addition => tr!("Printer added."),
            GestureImp::Scan => tr!("Scan done."),
        }
    }
    fn failure(self) -> &'static str {
        match self {
            GestureImp::Default => tr!("The default printer could not be set."),
            GestureImp::PageTest => tr!("The test page could not be sent."),
            GestureImp::Removal => tr!("The printer could not be removed."),
            GestureImp::Addition => tr!("The printer could not be added."),
            GestureImp::Scan => tr!("The scan failed."),
        }
    }
}

#[derive(Default)]
pub struct Printers {
    files: Vec<String>,
    default: Option<String>,
    found: Vec<im::Device>,
    destinations: Vec<String>,
    usb: Vec<im::Device>,
    scanners: Vec<im::Device>,
    /// `scanimage -L` started and not read yet (the empty list then says NOTHING: `im::text_scanners`).
    scanners_in_progress: bool,
    /// Print queue read on entry and after each gesture (`lpstat -o`), shown after the scanners.
    jobs: Vec<im::Job>,
    find: bool,
    message: String,
    in_progress: Option<Launch<Task>>,
    file: VecDeque<Task>,
}

/// The user's Pictures folder (xdg-user-dirs, door `crate::xdg`), failing that $HOME as the spec says: the scans go
/// there. 🛑 NEVER read `user-dirs.dirs` here again nor fall back to a named folder (« ~/Images » until 07/12/2026).
fn folder_images() -> Option<PathBuf> {
    crate::xdg::user_dir_or_home(crate::xdg::UserDir::Pictures)
}

const SEARCH_SCANNERS: &str = n_!("Looking for scanners…");

impl PieceSettings {
    pub(super) fn imp_enter(&mut self, ctx: &mut Context) {
        // `scanimage -L` queries the NETWORK (airscan waits 5 s, magicolor, epson2, pixma ~3 s: 8.4 s measured in
        // the VM on 01/12): the screen MUST say it is searching, never a mute page.
        self.imp.message = crate::i18n::translate(SEARCH_SCANNERS).into();
        self.imp.scanners_in_progress = true;
        for t in [Task::Files, Task::Default, Task::Jobs, Task::Discovered, Task::Scanners] {
            self.imp_launch(t, ctx);
        }
    }

    pub(super) fn imp_empty(&mut self) {
        let e = &mut self.imp;
        e.files = Vec::new();
        e.default = None;
        e.found = Vec::new();
        e.destinations = Vec::new();
        e.usb = Vec::new();
        e.scanners = Vec::new();
        e.jobs = Vec::new();
        e.scanners_in_progress = false;
        e.find = false;
        e.message.clear();
        e.file.clear();
        self.models.imp_lines.set_vec(Vec::new());
    }

    pub(super) fn imp_find(&mut self, ctx: &mut Context) {
        self.imp.find = true;
        self.imp.message = tr!("Looking for printers…").into();
        self.imp_launch(Task::Discovered, ctx);
        self.imp_launch(Task::Find, ctx);
    }

    /// Printers offered for adding: seen on the network + USB, minus the queues already added.
    fn imp_found(&mut self) {
        let e = &mut self.imp;
        let mut v = im::views_non_added(&e.destinations, &e.files);
        v.extend(e.usb.iter().filter(|a| !e.files.contains(&im::name_of_file(&a.name))).cloned());
        e.found = v;
    }

    /// Button `quoi` of line `i` (order shown: queues, printers found, scanners).
    pub(super) fn imp_act(&mut self, what: PrinterAction, i: i32, ctx: &mut Context) {
        let Ok(i) = usize::try_from(i) else { return };
        let e = &self.imp;
        let (nf, nt) = (e.files.len(), e.found.len());
        let t = match what {
            PrinterAction::SetDefault | PrinterAction::TestPage | PrinterAction::Remove if i < nf => {
                let n = &e.files[i];
                match what {
                    PrinterAction::SetDefault => Task::Gesture(GestureImp::Default, im::default(n), None),
                    PrinterAction::TestPage => Task::Gesture(GestureImp::PageTest, im::page_test(n), None),
                    _ => Task::Gesture(GestureImp::Removal, im::remove(n), None),
                }
            }
            PrinterAction::Add if (nf..nf + nt).contains(&i) => {
                let a = &e.found[i - nf];
                if a.address.contains("://") {
                    Task::Gesture(GestureImp::Addition, im::add(&im::name_of_file(&a.name), &a.address), None)
                } else {
                    Task::Address(a.address.clone())
                }
            }
            PrinterAction::Scan if i >= nf + nt && i - nf - nt < e.scanners.len() => {
                let s = &e.scanners[i - nf - nt];
                let Some(d) = folder_images() else { return };
                if let Err(err) = std::fs::create_dir_all(&d) {
                    eprintln!("coquille: settings: printers: {}: {err}", d.display());
                }
                let f = d.join(trf!("Scan {}.png", crate::hour::timestamp_file()));
                Task::Gesture(GestureImp::Scan, im::scan(&s.address, &f.to_string_lossy()), Some(f))
            }
            _ => return,
        };
        match &t {
            Task::Gesture(l, ..) => self.imp.message = l.in_progress().into(),
            Task::Address(_) => self.imp.message = GestureImp::Addition.in_progress().into(),
            _ => {}
        }
        self.imp_launch(t, ctx);
    }

    fn imp_launch(&mut self, t: Task, ctx: &mut Context) {
        if self.imp.in_progress.is_some() {
            if !self.imp.file.contains(&t) {
                self.imp.file.push_back(t);
            }
            return;
        }
        let argv: Vec<String> = match &t {
            Task::Files => im::FILES.map(String::from).to_vec(),
            Task::Default => im::DEFAULT.map(String::from).to_vec(),
            Task::Discovered => im::DISCOVERED.map(String::from).to_vec(),
            Task::Address(d) => im::options(d),
            Task::Find => im::FIND.map(String::from).to_vec(),
            Task::Scanners => im::SCANNERS.map(String::from).to_vec(),
            Task::Jobs => im::JOBS.map(String::from).to_vec(),
            Task::Gesture(_, a, _) => a.clone(),
        };
        let a: Vec<&str> = argv.iter().map(String::as_str).collect();
        match Launch::launch(ctx, t, &a, TOKEN_PRINTERS, CAP_OUTPUT) {
            Ok(l) => self.imp.in_progress = Some(l),
            Err(e) => {
                eprintln!("coquille: settings: printers: {e}");
                self.imp.message = tr!("The printing service cannot be started.").into();
            }
        }
    }

    pub(super) fn imp_fd(&mut self, ctx: &mut Context) {
        if let Some(e) = self.imp.in_progress.as_mut() {
            e.read(ctx);
        }
    }

    /// `false` = not one of ours.
    pub(super) fn imp_finished(&mut self, pid: u32, code: Option<i32>, ctx: &mut Context) -> bool {
        if self.imp.in_progress.as_ref().is_none_or(|e| e.pid != pid) {
            return false;
        }
        let mut e = self.imp.in_progress.take().expect("checked");
        e.finish(code, ctx);
        let ok = code == Some(0);
        match e.task {
            Task::Files => {
                self.imp.files = if ok { im::read_files(&e.text) } else { Vec::new() };
                self.imp_found();
            }
            Task::Discovered => {
                self.imp.destinations = if ok { im::read_destinations(&e.text) } else { Vec::new() };
                self.imp_found();
            }
            Task::Address(d) => match im::read_uri(&e.text) {
                Some(uri) => self.imp_launch(Task::Gesture(GestureImp::Addition, im::add(&d, &uri), None), ctx),
                None => {
                    eprintln!("coquille: settings: printers: {d}: address not found ({})", e.text.trim());
                    self.imp.message = tr!("Printer unreachable: address not found.").into();
                }
            },
            Task::Default => self.imp.default = im::read_default(&e.text),
            Task::Jobs => self.imp.jobs = if ok { im::read_jobs(&e.text) } else { Vec::new() },
            Task::Find => {
                self.imp.usb = if ok { im::read_found(&e.text) } else { Vec::new() };
                self.imp_found();
                self.imp.message = if self.imp.found.is_empty() { tr!("No printer found on the network or through USB.").into() } else { String::new() };
                eprintln!("coquille: settings: printers: found: {}", self.imp.found.iter().map(|a| a.address.as_str()).collect::<Vec<_>>().join(" "));
            }
            Task::Scanners => {
                self.imp.scanners = im::read_scanners(&e.text);
                eprintln!("coquille: settings: printers: scanners: {}", self.imp.scanners.len());
                self.imp.scanners_in_progress = false;
                // The « none » result is said by `im::text_scanners` ALONE, never also as a message (duplicate of 30/11).
                if self.imp.message == crate::i18n::translate(SEARCH_SCANNERS) {
                    self.imp.message.clear();
                }
            }
            Task::Gesture(l, _, f) => {
                eprintln!("coquille: settings: printers: {l:?} (code {code:?}) {}", e.text.trim());
                self.imp.message = match (ok, f) {
                    (true, Some(f)) => trf!("Scan saved: {}", f.display()),
                    (true, None) => l.done().into(),
                    (false, _) => l.failure().into(),
                };
                if ok && l != GestureImp::Scan {
                    for t in [Task::Files, Task::Default, Task::Jobs, Task::Discovered] {
                        self.imp_launch(t, ctx);
                    }
                }
            }
        }
        if let Some(t) = self.imp.file.pop_front() {
            self.imp_launch(t, ctx);
        }
        self.display();
        true
    }

    pub(super) fn imp_display(&self) {
        let e = &self.imp;
        let lines: Vec<LinePrinter> = e
            .files
            .iter()
            .map(|n| {
                let d = e.default.as_deref() == Some(n.as_str());
                let waiting = im::jobs_in(&e.jobs, n);
                // Whole sentences per case (word order changes between languages): never a count glued to a label.
                let detail: String = match (d, waiting) {
                    (true, 0) => tr!("Default printer").into(),
                    (false, 0) => tr!("Ready").into(),
                    (true, w) => trn!("Default printer, {} document waiting", "Default printer, {} documents waiting", w),
                    (false, w) => trn!("{} document waiting", "{} documents waiting", w),
                };
                LinePrinter { name: n.as_str().into(), detail: detail.into(), default: d, genre: 0 }
            })
            .chain(e.found.iter().map(|a| LinePrinter { name: a.name.as_str().into(), detail: a.address.as_str().into(), default: false, genre: 1 }))
            .chain(e.scanners.iter().map(|a| LinePrinter { name: a.name.as_str().into(), detail: a.address.as_str().into(), default: false, genre: 2 }))
            // 🛑 Jobs come LAST: `imp_act` numbers the lines queues, found, scanners; a line put before would shift them.
            .chain(e.jobs.iter().map(|j| LinePrinter { name: j.id.as_str().into(), detail: j.user.as_str().into(), default: false, genre: 3 }))
            .collect();
        super::replace(&self.models.imp_lines, lines);
        if let Some(u) = &self.ui {
            u.set_imp_message(e.message.as_str().into());
            u.set_imp_busy(e.in_progress.is_some());
            u.set_imp_nb_files(e.files.len() as i32);
            u.set_imp_nb_scanners(e.scanners.len() as i32);
            u.set_imp_scanners_empty(im::text_scanners(e.scanners_in_progress, e.scanners.len()).into());
        }
    }
}
