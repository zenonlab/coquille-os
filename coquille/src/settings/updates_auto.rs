//! `coquille maj-auto` (OS gap 17/21): SHORT process started by the user timer `coquille-maj-auto.timer` ONLY
//! (every hour, Persistent; enabled by the Settings > Updates switch, never by the package). Decisions in `updates.rs`
//! (pure, tested); here only the readings and the starts, in this order, each one able to STOP the pass:
//!   1. switch (`Switch::AutoUpdate`) and pause (gap 16/21) read again on the disk;
//!   2. a pass is DUE (one a day, `updates::due`) and nothing is disturbed: no heavy work in the memory door
//!      (`admit jobs`), no full-screen window (`updates::postpone`) ⇒ otherwise « postponed », next tick;
//!   3. Arch news (`curl`, 30 s at most: `distant`, no authority to ask) + last full upgrade (pacman.log);
//!   4. `checkupdates` (database copy, no root): nothing new ⇒ no snapshot, no password; held packages (Hyprland and
//!      its libraries, `[ignored]`) read from the same copy;
//!   5. `pkexec maj-auto.sh` (fixed root script, no argument): checks, snapshot BEFORE, pacman -Syu, snapshot after,
//!      observations on its standard output;
//!   6. HEALTH (`updates::health`): any sickness ⇒ `pkexec maj-auto-retour.sh` (fixed, no argument) ⇒ the system is
//!      the snapshot taken before at the next startup; journal + notification;
//!   7. held Hyprland update ⇒ `pkexec maj-hyprland.sh` (guarded path: OUR config checked by the new binary first).
//! `coquille maj-auto sante` = steps 6 only, on the observations read on standard input (the VM route pipes
//! `maj-auto.sh` into it; a wheel user could set the same return by hand anyway: it only ever targets the snapshot
//! the automatic update took itself).
//! The outcome goes to `$XDG_STATE_HOME/coquille/maj-auto` (ONE line, rewritten: bounded) and to the journal.
//! 🛑 NEVER start pacman from here without the news check and the script: Arch advises against unattended upgrades,
//!    the announced manual intervention is the case that breaks a system.
//! 🛑 NEVER a reboot, a `systemctl restart` of the session or a kill from here (guard tests/statique/132-maj-gardee.sh):
//!    what needs a restart is SAID once, the user restarts when it suits them.

use std::io::Read;

use coquille_foundation::{tr, trf};

use super::updates::{self, Outcome, Package};
use crate::switches::Switch;

/// Bound of the news download (curl `--max-time`): the server is `distant`, nothing local knows when it answers.
const NEWS_MAX_S: &str = "30";
/// The new coquille binary (its libraries must load after the update).
const COQUILLE_BINARY: &str = "/usr/bin/coquille";

/// Program run to its end: exit code, standard output, standard error. Start failure ⇒ `Err` (the caller decides
/// what a missing program means).
fn run_found(argv: &[&str]) -> std::io::Result<(Option<i32>, String, String)> {
    let o = coquille_foundation::core::signals_renders(&mut std::process::Command::new(argv[0])).args(&argv[1..]).env("LC_ALL", "C").output()?;
    Ok((o.status.code(), String::from_utf8_lossy(&o.stdout).into_owned(), String::from_utf8_lossy(&o.stderr).into_owned()))
}

/// 🛑 Every program here runs with `LC_ALL=C`: its output is PARSED, never shown (16/12/2026, route 93: in the French
/// session pacman translates the `[ignored]` mark, `held_updates` saw no held package and Hyprland could never be updated).
/// Program run to its end: (exit code, standard output); its standard error goes to the journal. Start failure ⇒
/// `(None, "")` (said in the journal).
pub(super) fn run(argv: &[&str]) -> (Option<i32>, String) {
    match coquille_foundation::core::signals_renders(&mut std::process::Command::new(argv[0])).args(&argv[1..]).env("LC_ALL", "C").stderr(std::process::Stdio::inherit()).output() {
        Ok(o) => (o.status.code(), String::from_utf8_lossy(&o.stdout).into_owned()),
        Err(e) => {
            eprintln!("coquille maj-auto: {}: {e}", argv[0]);
            (None, String::new())
        }
    }
}

/// Notification on the session bus (the coquille is the server). No session bus ⇒ journal only.
pub(super) fn notify(title: &str, body: &str) {
    use crate::bus::dbus::{BusConnection, WhichBus};
    let sent = BusConnection::open(WhichBus::Session).and_then(|c| crate::bus::notifier::notifier(&c, title, body, None, &[]));
    if let Err(e) = sent {
        eprintln!("coquille maj-auto: notification not sent: {e}");
    }
}

/// Last pass read back from the state file.
fn last_pass() -> Option<(i64, Outcome)> {
    let f = crate::xdg::state()?.join(updates::AUTO_STATE);
    updates::read_auto_line(&std::fs::read_to_string(f).ok()?)
}

/// Outcome kept for Settings (one line) and said in the journal; the process code follows (0 = nothing wrong).
fn end(o: Outcome) -> i32 {
    eprintln!("coquille maj-auto: {}", o.word());
    let line = updates::auto_line(super::updates_piece::now_s(), &o);
    if let Some(f) = crate::xdg::state().map(|s| s.join(updates::AUTO_STATE))
        && let Err(e) = crate::files::write_atomic(&f, line.as_bytes())
    {
        eprintln!("coquille maj-auto: outcome not written: {e}");
        return 1;
    }
    o.exit_code()
}

/// Heavy work holds the memory door, or a window is full screen. `admit` not installed = no door, no heavy work
/// registered; admit present but failing = unknown ⇒ wait (fail-closed). Hyprland declared but silent ⇒ wait.
fn busy() -> bool {
    let jobs = match run_found(&["admit", "jobs"]) {
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Some(String::new()),
        Ok((Some(0), out, _)) => Some(out),
        _ => None,
    };
    let fullscreen = crate::bus::hypr::session().then(|| crate::bus::hypr::windows().is_none_or(|w| w.iter().any(|c| c.fullscreen)));
    let busy = updates::postpone(jobs.as_deref(), fullscreen);
    if busy {
        eprintln!("coquille maj-auto: postponed (admit jobs: {:?}, full screen: {fullscreen:?})", jobs.as_deref().map(str::trim));
    }
    busy
}

/// The user side of the health check (the root side came in the script's observations).
fn check_user() -> updates::Checked {
    let session = crate::bus::hypr::session();
    let config = crate::xdg::config().map(|c| c.join("hypr").join("hyprland.lua")).filter(|c| c.exists());
    let hyprland_config = config.and_then(|c| {
        let c = c.to_string_lossy().into_owned();
        // `config ok` may come on either stream: both are read.
        run_found(&crate::bus::hypr::argv_verify(crate::bus::hypr::PROGRAM, &c)).ok().map(|(_, out, err)| crate::bus::hypr::verify_ok(&format!("{out}\n{err}")))
    });
    updates::Checked {
        coquille_starts: run(&[COQUILLE_BINARY, "--version"]).0 == Some(0),
        coquille_answers: session.then(|| run(&["systemctl", "--user", "is-active", "--quiet", "coquille.service"]).0 == Some(0)),
        hyprland_answers: session.then(|| crate::bus::hypr::windows().is_some()),
        hyprland_config,
    }
}

/// After the root script RAN pacman: health, and the return to the snapshot taken before on any sickness.
/// `names` = the packages the search announced (for the « restart when convenient » notice).
fn after_update(observed: &str, names: &[String]) -> Outcome {
    let o = updates::read_observed(observed);
    let sick = updates::health(&o, &check_user());
    if sick.is_empty() {
        let late = late(names);
        if !late.is_empty() {
            // Said ONCE: this pass updated them; the next pass has nothing of them left to say.
            notify(tr!("Restart when convenient"), &trf!("Updated: {}. They take effect at the next startup; nothing restarts by itself.", late.join(", ")));
        }
        return Outcome::Updated;
    }
    for s in &sick {
        eprintln!("coquille maj-auto: health: {}", s.word());
    }
    let (code, _) = run(&["pkexec", updates::BACK_SCRIPT]);
    eprintln!("coquille maj-auto: return to the snapshot taken before ({:?}): code {code:?}", o.pre);
    let end = updates::end_back_auto(code);
    match end {
        Outcome::RolledBack => notify(
            tr!("Update rolled back"),
            tr!("A check failed after the automatic update. Your system goes back to the snapshot taken before it at the next startup."),
        ),
        _ => notify(
            tr!("Update check failed"),
            tr!("A check failed after the automatic update and the return could not be set. Open Settings > Updates to roll back by hand."),
        ),
    }
    end
}

/// The updated packages that act only at the next startup (`updates::needs_restart`): their files from pacman's local
/// database, the replaced files still mapped by the running processes this user may read (`/proc/*/maps`; others are
/// refused by the kernel and skipped). Read ONCE per update, never at rest.
fn late(names: &[String]) -> Vec<String> {
    let mut packages = Vec::new();
    if let Ok(rd) = std::fs::read_dir("/var/lib/pacman/local") {
        for d in rd.flatten() {
            let folder = d.file_name().to_string_lossy().into_owned();
            let Some(name) = updates::announced(&folder, names) else { continue };
            if let Ok(db) = std::fs::read_to_string(d.path().join("files")) {
                packages.push((name.to_string(), db));
            }
        }
    }
    let maps: Vec<String> = std::fs::read_dir("/proc")
        .map(|rd| rd.flatten().filter_map(|p| std::fs::read_to_string(p.path().join("maps")).ok()).collect())
        .unwrap_or_default();
    let deleted: std::collections::HashSet<&str> = maps.iter().flat_map(|m| updates::deleted_mappings(m)).collect();
    updates::needs_restart(&packages, &deleted)
}

/// Held packages with an update, read from checkupdates' fresh database copy (`CHECKUPDATES_DB` of the unit).
fn held() -> Vec<Package> {
    let Ok(db) = std::env::var("CHECKUPDATES_DB") else { return vec![] };
    updates::held_updates(&run(&["pacman", "-Qu", "--dbpath", &db]).1)
}

/// Guarded Hyprland path: once per new version set, said once (installed or refused), never by plain pacman.
fn hyprland_step(held: &[Package]) {
    if !held.iter().any(|p| p.name == "hyprland" || p.name.starts_with("hypr") || p.name == "aquamarine") {
        return;
    }
    let key = held.iter().map(|p| format!("{}={}", p.name, p.after)).collect::<Vec<_>>().join(",");
    let file = crate::xdg::state().map(|s| s.join(updates::HYPRLAND_STATE));
    let last = file.as_ref().and_then(|f| std::fs::read_to_string(f).ok());
    if !updates::hyprland_due(last.as_deref(), &key) {
        return;
    }
    let (code, _) = run(&["pkexec", updates::HYPRLAND_SCRIPT]);
    let ended = updates::end_hyprland(code);
    eprintln!("coquille maj-auto: Hyprland guarded path {key}: {} (code {code:?})", ended.word());
    match ended {
        updates::HyprlandEnd::Installed => notify(tr!("Hyprland updated"), &trf!("{} accepted your configuration and is installed. It takes effect at the next startup.", key)),
        updates::HyprlandEnd::ConfigRefused => notify(tr!("Hyprland update held back"), &trf!("{} does not accept your configuration: nothing was installed.", key)),
        _ => return,
    }
    if let Some(f) = file
        && let Err(e) = crate::files::write_atomic(&f, updates::hyprland_line(&key, &ended).as_bytes())
    {
        eprintln!("coquille maj-auto: Hyprland outcome not written: {e}");
    }
}

pub fn main() -> i32 {
    // `coquille maj-auto sante`: the health step alone, on maj-auto.sh's observations (standard input).
    if std::env::args().nth(2).as_deref() == Some("sante") {
        let mut observed = String::new();
        if let Err(e) = std::io::stdin().read_to_string(&mut observed) {
            eprintln!("coquille maj-auto: observations unreadable: {e}");
        }
        return end(after_update(&observed, &[]));
    }
    let on = Switch::AutoUpdate.active();
    let paused = super::updates_piece::pause_now().is_some();
    // Off or paused: decided BEFORE any network access.
    if !on || paused {
        return end(updates::decide(on, paused, None, None));
    }
    // One pass a day: a done pass leaves the hourly ticks quiet (nothing written, nothing started).
    if !updates::due(last_pass().as_ref(), super::updates_piece::now_s()) {
        return 0;
    }
    if busy() {
        return end(Outcome::Postponed);
    }
    let (code, feed) = run(&["curl", "-fsSL", "--max-time", NEWS_MAX_S, updates::NEWS_URL]);
    let news = updates::read_news(&feed);
    let complete = code == Some(0) && updates::read_news_complete(&feed, &news);
    if !complete {
        eprintln!("coquille maj-auto: news feed unreadable (curl code {code:?}, {} items read)", news.len());
    }
    let last = std::fs::read_to_string(updates::PACMAN_LOG).ok().as_deref().and_then(updates::last_upgrade);
    let o = updates::decide(on, paused, complete.then_some(news.as_slice()), last);
    if o == Outcome::Intervention
        && let Some(n) = news.iter().find(|n| n.manual && last.is_some_and(|l| n.date > l))
    {
        eprintln!("coquille maj-auto: manual intervention announced: {}", n.title);
    }
    if o != Outcome::Go {
        return end(o);
    }
    let (code, list) = run(updates::RUN_SEARCH);
    let o = updates::after_search(code);
    let held = held();
    if o == Outcome::UpToDate {
        hyprland_step(&held);
        return end(o);
    }
    if o != Outcome::Go {
        return end(o);
    }
    let names: Vec<String> = updates::read_search(&list).into_iter().map(|p| p.name).collect();
    eprintln!("coquille maj-auto: {} package(s) to update", names.len());
    let (code, observed) = run(&["pkexec", updates::AUTO_SCRIPT]);
    let o = match updates::end_auto(code) {
        // pacman RAN (done, failed, or the script broke after it): the health check decides, a return on any doubt.
        Outcome::Updated | Outcome::Failed if code.is_some() => after_update(&observed, &names),
        other => other,
    };
    if o == Outcome::Updated {
        hyprland_step(&held);
    }
    end(o)
}
