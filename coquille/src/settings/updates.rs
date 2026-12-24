//! Settings > Updates: PURE decisions (tested here), the I/O lives in `reglages/mod.rs`.
//! - Search = `checkupdates` (pacman-contrib): package database COPIED and synchronised apart, the real database is
//!   never touched, no root right. Its copy lives on disk (`CHECKUPDATES_DB`, set by coquille.service),
//!   never in /tmp which is in RAM (8.8 MB left in memory, measured on 30/11/2026).
//! - Installation = `pkexec pacman -Syu --noconfirm`: polkit action `fr.coquille.paquets` (message of its .policy,
//!   password asked by the shell's window). snap-pac takes the snapshot BEFORE and AFTER (instantanes.sh).
//! - Snapshots read by `snapper --jsonout -c root list` (snapperd activated by D-Bus, wheel group allowed).
//! Choice (Pareto, 30/11): checkupdates 0.5 s and 0 at rest against PackageKit (daemon); snapper + snap-pac (standard,
//! terminal included, will serve backups again) against Timeshift (heavy) or a home-made btrfs hook (to redo).

mod flaws;
mod health;
pub use flaws::*;
pub use health::*;

use coquille_foundation::{tr, trf, trn};
use crate::json::Json;

/// Program for the search, the update, the reading of snapshots (declared in `programs::PROGRAMS`).
pub const RUN_SEARCH: &[&str] = &["checkupdates"];
pub const PUT_A_DAY: &[&str] = &["pkexec", "pacman", "-Syu", "--noconfirm"];
pub const SNAPSHOTS: &[&str] = &["snapper", "--jsonout", "-c", "root", "list"];
/// Snapshots shown (the most recent first).
pub const SNAPSHOTS_SHOWN: usize = 3;
/// Return to a snapshot (gap 5/21): `pkexec <REVERT> <number>` (polkit action fr.coquille.revenir). It is the
/// installer's `sudo revenir` script (single source outils/revenir.sh): current @ KEPT as `@casse-<date>`, @
/// recreated from the snapshot, effect at the NEXT boot; /home never touched. 🛑 Never `snapper rollback` (without
/// effect on the flat layout, measured on 01/12) nor `undochange` (rewrites the LIVE system, programs open).
pub const REVERT: &str = "/usr/lib/coquille/revenir.sh";
/// Countdown before the return (Cancel possible meanwhile; the password window follows, 2nd confirmation).
pub const COUNTDOWN_S: u32 = 10;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Package {
    pub name: String,
    pub before: String,
    pub after: String,
}

/// State of the page (one thing at a time: never a search during an installation).
#[derive(Clone, Debug, PartialEq, Eq, Default)]
pub enum State {
    #[default]
    Never,
    Search,
    List,
    Installation(String),
    Error(String),
}

impl State {
    pub fn busy(&self) -> bool {
        matches!(self, State::Search | State::Installation(_))
    }
}

// ---------------------------------------------------------------------------------------------------------------
// PAUSE (OS gap 16/21, like Windows 11 « Pause updates »). The search of this page AND the automatic update are
// SUSPENDED until the date. 🛑 Nothing runs to end it (no timer): the date is compared at each use (entering the
// page, Search, `coquille maj-auto`). ONE file `$XDG_CONFIG_HOME/<PAUSE_FILE>`, two lines rewritten whole (bounded).
// ---------------------------------------------------------------------------------------------------------------

/// Pause lengths offered, in days (1, 2 and 5 weeks; 5 weeks = Windows 11's longest pause).
pub const PAUSES: [u32; 3] = [7, 14, 35];
/// File of the pause under `$XDG_CONFIG_HOME`. ⚠️ DO NOT CHANGE a shipped name: a pause already set would be lost.
pub const PAUSE_FILE: &str = "coquille/pause-mises-a-jour";
const DAY_S: i64 = 24 * 3600;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Pause {
    /// End of the pause, UNIX seconds.
    pub until: i64,
    /// Length chosen (one of `PAUSES`): the value the key `updates-pause` reads back.
    pub days: u32,
}

/// Pause of `days` from `now`. A length outside `PAUSES` ⇒ `None`: 🛑 never an endless pause (security updates).
pub fn pause_from(now: i64, days: u32) -> Option<Pause> {
    PAUSES.contains(&days).then(|| Pause { until: now + i64::from(days) * DAY_S, days })
}

/// Content of the pause file.
pub fn text_pause(p: &Pause) -> String {
    format!("# Updates paused: written by Settings > Updates.\nuntil = {}\ndays = {}\n", p.until, p.days)
}

/// Pause file read back. Unreadable, partial, or a length outside the list ⇒ `None`: a broken file NEVER holds
/// the updates (fail-open on purpose: the pause is a comfort, the updates are the security).
pub fn read_pause(text: &str) -> Option<Pause> {
    let field = |k: &str| text.lines().filter_map(|l| l.split_once('=')).find(|(a, _)| a.trim() == k).map(|(_, v)| v.trim());
    let until: i64 = field("until")?.parse().ok()?;
    let days: u32 = field("days")?.parse().ok()?;
    PAUSES.contains(&days).then_some(Pause { until, days })
}

/// Pause still running at `now`: before its end AND never longer than its own length from now (clock put back by
/// hand: the pause ends rather than holding the updates for months).
pub fn pause_running(p: Option<Pause>, now: i64) -> Option<Pause> {
    p.filter(|p| now < p.until && p.until - now <= i64::from(p.days) * DAY_S)
}

/// Value of the key `updates-pause`: the length chosen while it runs, `0` otherwise.
pub fn pause_value(p: Option<Pause>) -> String {
    p.map_or(0, |p| p.days).to_string()
}

/// Sentence of the pause card; `moment` = date in words (core `hour::moment`).
pub fn phrase_pause(p: Option<Pause>, moment: fn(i64) -> String) -> String {
    match p {
        Some(p) => trf!("Paused until {}: no search and no automatic update until then.", moment(p.until)),
        None => tr!("Not paused. A pause holds the search and the automatic update for 7, 14 or 35 days.").into(),
    }
}

// ---------------------------------------------------------------------------------------------------------------
// AUTOMATIC UPDATE (OS gap 17/21). OFF by default (`Switch::AutoUpdate`). On, the user systemd timer
// `coquille-maj-auto.timer` (daily, Persistent) runs `coquille maj-auto` (updates_auto.rs), a SHORT process:
//   switch off or pause running ⇒ nothing · Arch news read (NEWS_URL): unreadable ⇒ NOTHING (fail-closed), a news
//   item announcing a MANUAL INTERVENTION published after the last full upgrade (pacman.log) ⇒ NOTHING, said in
//   Settings · checkupdates: nothing new ⇒ nothing (no snapshot for nothing) · otherwise `pkexec AUTO_SCRIPT`, a
//   FIXED root script without argument: snapper snapshot BEFORE (refused without snapper), `pacman -Syu`, snapshot
//   after. 🛑 Arch advises against unattended upgrades: the news check and the snapshot are the conditions, never
//   optional. Outcome = ONE line in `$XDG_STATE_HOME/<AUTO_STATE>` (rewritten), shown under the switch.
// ---------------------------------------------------------------------------------------------------------------

/// Arch Linux news feed (RSS 2.0), the official channel of announced manual interventions.
pub const NEWS_URL: &str = "https://archlinux.org/feeds/news/";
/// Root script of the automatic update (package; polkit action fr.coquille.maj-auto, no argument).
pub const AUTO_SCRIPT: &str = "/usr/lib/coquille/maj-auto.sh";
/// Description of the snapshots the script takes: ⚠️ SAME text as `maj-auto.sh` (test `auto_snapshot_named_by_the_script`).
pub const AUTO_SNAPSHOT: &str = "coquille: automatic update";
/// Outcome of the last pass, under `$XDG_STATE_HOME`.
pub const AUTO_STATE: &str = "coquille/maj-auto";
/// pacman's log, readable by every user: the last full upgrade is read there.
pub const PACMAN_LOG: &str = "/var/log/pacman.log";

/// User timer of the automatic update (package, NEVER enabled by it): on ⇒ enabled and started, off ⇒ disabled and stopped.
pub fn auto_timer(active: bool) -> [&'static str; 5] {
    ["systemctl", "--user", if active { "enable" } else { "disable" }, "--now", "coquille-maj-auto.timer"]
}

/// A news item of the feed: title, publication (UNIX seconds), manual intervention announced.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct News {
    pub title: String,
    pub date: i64,
    pub manual: bool,
}

/// Days since 1970-01-01 of a civil date (proleptic Gregorian; Howard Hinnant's `days_from_civil`). PURE.
fn days_from_civil(y: i64, m: i64, d: i64) -> i64 {
    let y = if m <= 2 { y - 1 } else { y };
    let era = (if y >= 0 { y } else { y - 399 }) / 400;
    let yoe = y - era * 400;
    let mp = (m + 9) % 12;
    let doy = (153 * mp + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe - 719_468
}

/// UNIX seconds of a date, time and `+hhmm` offset; out of range ⇒ `None`.
fn unix(y: i64, mo: i64, d: i64, h: i64, mi: i64, s: i64, offset: &str) -> Option<i64> {
    if !(1..=12).contains(&mo) || !(1..=31).contains(&d) || !(0..24).contains(&h) || !(0..60).contains(&mi) || !(0..=60).contains(&s) {
        return None;
    }
    let (sign, hhmm) = match offset.as_bytes().first()? {
        b'+' => (1, &offset[1..]),
        b'-' => (-1, &offset[1..]),
        _ if offset == "GMT" || offset == "UT" || offset == "Z" => (1, "0000"),
        _ => return None,
    };
    if hhmm.len() != 4 || !hhmm.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    let off = sign * (hhmm[..2].parse::<i64>().ok()? * 3600 + hhmm[2..].parse::<i64>().ok()? * 60);
    Some(days_from_civil(y, mo, d) * 86_400 + h * 3600 + mi * 60 + s - off)
}

/// `h:m:s` ⇒ its three numbers.
fn clock(t: &str) -> Option<(i64, i64, i64)> {
    let mut p = t.split(':').map(|x| x.parse::<i64>().ok());
    Some((p.next()??, p.next()??, p.next().unwrap_or(Some(0))?))
}

/// RFC 2822 date of the feed (`Tue, 02 Dec 2025 14:03:10 +0000`) ⇒ UNIX seconds. PURE.
pub fn date_rfc2822(t: &str) -> Option<i64> {
    let t = t.trim();
    let t = t.split_once(", ").map_or(t, |(_, r)| r);
    let w: Vec<&str> = t.split_whitespace().collect();
    let [d, mo, y, hms, off] = w.as_slice() else { return None };
    const MONTHS: [&str; 12] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
    let mo = MONTHS.iter().position(|m| m == mo)? as i64 + 1;
    let (h, mi, s) = clock(hms)?;
    unix(y.parse().ok()?, mo, d.parse().ok()?, h, mi, s, off)
}

/// Text between `<tag>` and `</tag>` (CDATA unwrapped), the first one in `t`.
fn element<'a>(t: &'a str, tag: &str) -> Option<&'a str> {
    let start = t.find(&format!("<{tag}>"))? + tag.len() + 2;
    let end = start + t[start..].find(&format!("</{tag}>"))?;
    let v = t[start..end].trim();
    Some(v.strip_prefix("<![CDATA[").and_then(|v| v.strip_suffix("]]>")).unwrap_or(v))
}

/// RSS feed ⇒ its news items (an item without a readable date is LEFT OUT of the list, `read_news_complete`
/// says whether the feed was read whole). Manual intervention = « manual intervention » in the title or the text,
/// any case (the wording of every such Arch news since 2012). PURE.
pub fn read_news(feed: &str) -> Vec<News> {
    feed.split("<item>")
        .skip(1)
        .filter_map(|item| {
            let item = item.split("</item>").next().unwrap_or(item);
            let title = element(item, "title")?.to_string();
            let date = date_rfc2822(element(item, "pubDate")?)?;
            let text = format!("{} {}", title, element(item, "description").unwrap_or("")).to_lowercase();
            Some(News { title, date, manual: text.contains("manual intervention") })
        })
        .collect()
}

/// Every `<item>` of the feed was read (title and date). 🛑 One unreadable item ⇒ `false`: an announcement we cannot
/// date could be the one that matters, the pass does nothing.
pub fn read_news_complete(feed: &str, news: &[News]) -> bool {
    feed.contains("<feed") && feed.matches("<item>").count() == news.len()
}

/// Last FULL upgrade in pacman.log (`[2026-12-01T10:00:00+0100] [PACMAN] starting full system upgrade`), UNIX
/// seconds; none ⇒ `None`. PURE.
pub fn last_upgrade(log: &str) -> Option<i64> {
    log.lines().rev().filter(|l| l.contains("starting full system upgrade")).find_map(|l| {
        let stamp = l.strip_prefix('[')?.split(']').next()?;
        let (day, rest) = stamp.split_once('T')?;
        let mut dp = day.split('-').map(|x| x.parse::<i64>().ok());
        let (y, mo, d) = (dp.next()??, dp.next()??, dp.next()??);
        let cut = rest.find(['+', '-', 'Z'])?;
        let (h, mi, s) = clock(&rest[..cut])?;
        unix(y, mo, d, h, mi, s, &rest[cut..])
    })
}

/// What a pass decides (`coquille maj-auto`) or how it ended: written in the state file by its WORD.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Outcome {
    /// Switch off: nothing (the timer should not run; the switch is read again, single authority).
    Off,
    Paused,
    /// News feed unreadable or incomplete: nothing (fail-closed).
    NoNews,
    /// No full upgrade in pacman.log: a first update by hand is needed (the news cannot be dated against it).
    NoLastUpgrade,
    /// A manual intervention was announced after the last upgrade: nothing until the user updates by hand.
    Intervention,
    /// Search failed (checkupdates code 1: network, mirror).
    SearchFailed,
    UpToDate,
    /// Ready: the root script is started.
    Go,
    Updated,
    /// Script refused: no snapper (code 3) or snapshot failed (code 4), nothing changed.
    NoSnapshot,
    /// pkexec refused (126, 127): polkit rule absent.
    Refused,
    /// pacman failed (code 5 or other): the snapshot before stays.
    Failed,
    /// Heavy work running (`admit jobs`) or a full-screen window: nothing, tried again at the next hourly tick.
    Postponed,
    /// The health check after pacman failed: the system goes back to the snapshot taken before, at the next startup.
    RolledBack,
    /// The health check failed AND the return could not be set (layout without @, snapshot missing): said loudly.
    RollbackFailed,
    /// pacman.conf does not hold Hyprland and its libraries (IgnorePkg): nothing (script code 7).
    NotHeld,
    /// `pacman -Dk` already unclean BEFORE the update: nothing (script code 8), the system needs a look by hand.
    Inconsistent,
}

impl Outcome {
    /// Exit code of `coquille maj-auto`, read by systemd: 1 marks the unit FAILED, which the health check (`coquille
    /// sante`) reports as a sick system. ⚠️ OBLIGATORY: 1 ONLY when THIS computer needs a look (pacman, snapshot,
    /// polkit, rollback, pacman.conf, database). An unreachable network (news feed, mirror) is the world, not the
    /// system: the pass holds back by design, says it in Settings and tries again at the next hourly tick ⇒ 0. Measured
    /// 15/12/2026: an offline pass left `coquille-maj-auto.service` failed and the health check red.
    pub fn exit_code(&self) -> i32 {
        match self {
            Outcome::Failed
            | Outcome::Refused
            | Outcome::NoSnapshot
            | Outcome::RollbackFailed
            | Outcome::NotHeld
            | Outcome::Inconsistent => 1,
            Outcome::Off
            | Outcome::Paused
            | Outcome::NoNews
            | Outcome::NoLastUpgrade
            | Outcome::Intervention
            | Outcome::SearchFailed
            | Outcome::UpToDate
            | Outcome::Go
            | Outcome::Updated
            | Outcome::Postponed
            | Outcome::RolledBack => 0,
        }
    }

    /// Word of the state file. ⚠️ DO NOT CHANGE a shipped word: the last pass would no longer be read.
    pub fn word(&self) -> &'static str {
        match self {
            Outcome::Off => "off",
            Outcome::Paused => "paused",
            Outcome::NoNews => "no-news",
            Outcome::NoLastUpgrade => "no-last-upgrade",
            Outcome::Intervention => "intervention",
            Outcome::SearchFailed => "search-failed",
            Outcome::UpToDate => "up-to-date",
            Outcome::Go => "go",
            Outcome::Updated => "updated",
            Outcome::NoSnapshot => "no-snapshot",
            Outcome::Refused => "refused",
            Outcome::Failed => "failed",
            Outcome::Postponed => "postponed",
            Outcome::RolledBack => "rolled-back",
            Outcome::RollbackFailed => "rollback-failed",
            Outcome::NotHeld => "not-held",
            Outcome::Inconsistent => "inconsistent",
        }
    }

    pub const ALL: [Outcome; 17] = [
        Outcome::Off,
        Outcome::Paused,
        Outcome::NoNews,
        Outcome::NoLastUpgrade,
        Outcome::Intervention,
        Outcome::SearchFailed,
        Outcome::UpToDate,
        Outcome::Go,
        Outcome::Updated,
        Outcome::NoSnapshot,
        Outcome::Refused,
        Outcome::Failed,
        Outcome::Postponed,
        Outcome::RolledBack,
        Outcome::RollbackFailed,
        Outcome::NotHeld,
        Outcome::Inconsistent,
    ];

    /// Sentence for the user.
    pub fn text(&self) -> &'static str {
        match self {
            Outcome::Off => tr!("off"),
            Outcome::Paused => tr!("skipped: updates are paused"),
            Outcome::NoNews => tr!("skipped: the Arch news could not be read"),
            Outcome::NoLastUpgrade => tr!("skipped: update once by hand first"),
            Outcome::Intervention => tr!("skipped: an Arch news item asks for a manual intervention, update by hand after reading it"),
            Outcome::SearchFailed => tr!("the search failed"),
            Outcome::UpToDate => tr!("already up to date"),
            Outcome::Go => tr!("in progress"),
            Outcome::Updated => tr!("updated, snapshot taken before"),
            Outcome::NoSnapshot => tr!("skipped: no snapshot could be taken, nothing was changed"),
            Outcome::Refused => tr!("refused by the system"),
            Outcome::Failed => tr!("the update failed, the snapshot taken before stays"),
            Outcome::Postponed => tr!("postponed: heavy work or a full-screen app was running"),
            Outcome::RolledBack => tr!("the check after the update failed: the system goes back to the snapshot taken before at the next startup"),
            Outcome::RollbackFailed => tr!("the check after the update failed and the return to the snapshot could not be set: roll back by hand"),
            Outcome::NotHeld => tr!("skipped: Hyprland is not held back in pacman.conf"),
            Outcome::Inconsistent => tr!("skipped: the installed packages are inconsistent, check them by hand"),
        }
    }
}

/// Decision of a pass BEFORE any search. `news` = `None` when the feed is unreadable or incomplete. PURE.
pub fn decide(on: bool, paused: bool, news: Option<&[News]>, last: Option<i64>) -> Outcome {
    if !on {
        return Outcome::Off;
    }
    if paused {
        return Outcome::Paused;
    }
    let Some(news) = news else { return Outcome::NoNews };
    let Some(last) = last else { return Outcome::NoLastUpgrade };
    if news.iter().any(|n| n.manual && n.date > last) { Outcome::Intervention } else { Outcome::Go }
}

/// checkupdates' code (0 = updates, 2 = none, other = failure) ⇒ outcome before the root script.
pub fn after_search(code: Option<i32>) -> Outcome {
    match code {
        Some(0) => Outcome::Go,
        Some(2) => Outcome::UpToDate,
        _ => Outcome::SearchFailed,
    }
}

/// End of `pkexec maj-auto.sh` (its codes: 0 done, 3 no snapper config, 4 snapshot failed, 5 pacman failed,
/// 7 Hyprland not held, 8 `pacman -Dk` unclean before: nothing changed).
pub fn end_auto(code: Option<i32>) -> Outcome {
    match code {
        Some(0) => Outcome::Updated,
        Some(3) | Some(4) => Outcome::NoSnapshot,
        Some(7) => Outcome::NotHeld,
        Some(8) => Outcome::Inconsistent,
        Some(126) | Some(127) => Outcome::Refused,
        _ => Outcome::Failed,
    }
}

// ---------------------------------------------------------------------------------------------------------------
// SAFE BY CONSTRUCTION (operator 07/12/2026: « sûr et certain, sinon ça passe pas »). Every decision below is PURE
// and tested; updates_auto.rs only reads and starts.
//   - WHEN: a pass is due once a day (`due`), tried every hour by the timer; postponed while heavy work holds the
//     memory door (`admit jobs`) or a window is full screen (`postpone`). NEVER a reboot anywhere in this path
//     (guard tests/statique/132-maj-gardee.sh): kernel, mesa, Hyprland act at the user's next startup, said ONCE
//     per update in a notification (`needs_restart`).
//   - AFTER pacman: `health` (pacman 0, no NEW failed unit, `pacman -Dk` clean, the new coquille binary starts and
//     the running one answers, Hyprland answers and the installed binary still accepts OUR config). Any sickness
//     ⇒ `pkexec maj-auto-retour.sh` (fixed, no argument) ⇒ revenir.sh <snapshot taken before>: the system is that
//     snapshot at the next startup (revenir.sh never rewrites the running system).
//   - NEXT BOOT: maj-auto.sh arms /var/lib/coquille/essai; the initramfs hook `coquille-essai` counts the boots that
//     do not reach the session and swaps @ back by itself (doc coquille-maj-auto.md).
//   - HYPRLAND: held in IgnorePkg with its hypr* libraries; moved ONLY by maj-hyprland.sh, which checks OUR config
//     with the NEW binary unpacked aside before installing anything (`end_hyprland`, `hyprland_due`).
// ---------------------------------------------------------------------------------------------------------------

/// A done pass waits this long before the next one (the timer ticks every hour: a postponed pass is retried soon).
pub const PASS_GAP_S: i64 = 20 * 3600;

/// Root script that sets the return to the snapshot taken before the LAST automatic update (no argument: it reads
/// the number the update script wrote itself in /var/lib/coquille, never one from the caller).
pub const BACK_SCRIPT: &str = "/usr/lib/coquille/maj-auto-retour.sh";
/// Root script of the guarded Hyprland update (no argument).
pub const HYPRLAND_SCRIPT: &str = "/usr/lib/coquille/maj-hyprland.sh";
/// What the guarded path said last, under `$XDG_STATE_HOME` (`<version> <word>`, ONE line, rewritten: bounded).
pub const HYPRLAND_STATE: &str = "coquille/maj-hyprland";

/// The outcome ENDED a pass (it counts for the daily gap). Not done = tried again at the next tick.
pub fn pass_done(o: &Outcome) -> bool {
    !matches!(o, Outcome::Off | Outcome::Paused | Outcome::Postponed | Outcome::NoNews | Outcome::SearchFailed | Outcome::Go)
}

/// A pass is due: never done, the last one did not end, PASS_GAP_S elapsed, or the clock went back. PURE.
pub fn due(last: Option<&(i64, Outcome)>, now: i64) -> bool {
    match last {
        None => true,
        Some((when, o)) => !pass_done(o) || now - when >= PASS_GAP_S || now < *when,
    }
}

/// Why a pass waits. `jobs` = output of `admit jobs` (`None`: admit present but its answer unreadable ⇒ WAIT,
/// fail-closed; admit not installed ⇒ the caller passes `Some("")`: no memory door, no heavy work registered).
/// `fullscreen` = a shown window is full screen (`None`: no Hyprland session to ask, nothing on screen). PURE.
pub fn postpone(jobs: Option<&str>, fullscreen: Option<bool>) -> bool {
    let heavy = jobs.is_none_or(|j| j.lines().any(|l| !l.trim().is_empty()));
    heavy || fullscreen == Some(true)
}

/// End of `pkexec maj-auto-retour.sh` (revenir.sh's codes: 0 set for the next startup; 3 layout without @, 2 snapshot
/// missing, 4 copy failed, 9 no number written by the update): only 0 is a return.
pub fn end_back_auto(code: Option<i32>) -> Outcome {
    if code == Some(0) { Outcome::RolledBack } else { Outcome::RollbackFailed }
}

/// Files a package lays, read from its `files` in pacman's local database (`%FILES%` section, paths without the
/// leading `/`; folders left out). PURE.
pub fn package_files(db: &str) -> Vec<&str> {
    db.lines().skip_while(|l| *l != "%FILES%").skip(1).take_while(|l| !l.is_empty()).filter(|l| !l.ends_with('/')).collect()
}

/// Files a running process still maps although they were replaced on the disk: `/proc/<pid>/maps` lines ending in
/// ` (deleted)` (proc(5)), path from its first `/`. PURE.
pub fn deleted_mappings(maps: &str) -> impl Iterator<Item = &str> {
    maps.lines().filter_map(|l| l.strip_suffix(" (deleted)")).filter_map(|l| l.find('/').map(|i| &l[i..]))
}

/// Folders whose files the kernel or the boot loader reads only at startup (kernel and its modules, firmware,
/// microcode images): where every distribution lays them (FHS, modprobe(8), the kernel's firmware loader).
pub const STARTUP_FOLDERS: [&str; 3] = ["boot/", "usr/lib/modules/", "usr/lib/firmware/"];

/// Updated packages (name, `files` of pacman's local database) ⇒ the ones to name in the « restart when convenient »
/// notification, ASKED TO THE SYSTEM, never a list of names (operator 09/12: any PC, any vendor): a package acts only
/// at the next startup when it lays a file in a startup folder, or when a running process still maps one of its files
/// replaced on the disk (`deleted`, absolute paths: the method of needrestart). PURE.
pub fn needs_restart(packages: &[(String, String)], deleted: &std::collections::HashSet<&str>) -> Vec<String> {
    packages
        .iter()
        .filter(|(_, db)| {
            package_files(db).iter().any(|f| STARTUP_FOLDERS.iter().any(|d| f.starts_with(d)) || deleted.contains(format!("/{f}").as_str()))
        })
        .map(|(n, _)| n.clone())
        .collect()
}

/// Did the update announce this package (`names`)? The only ones whose `files` `late` reads. PURE.
pub fn announced(package: &str, names: &[String]) -> bool {
    names.iter().any(|n| n == package)
}

/// `pacman -Qu` (fresh database copy) ⇒ the HELD packages with an update (lines ending in `[ignored]`). PURE.
pub fn held_updates(output: &str) -> Vec<Package> {
    // Same line form as checkupdates plus the marker: ONE reader (`read_search`), never a copy (guard 90).
    let held: Vec<&str> = output.lines().filter_map(|l| l.trim_end().strip_suffix("[ignored]")).collect();
    read_search(&held.join("
"))
}

/// End of `pkexec maj-hyprland.sh`: what the guarded path did.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum HyprlandEnd {
    /// Checked with OUR config, snapshot taken, installed: effective at the next startup (code 0).
    Installed,
    /// The new binary refuses OUR config: NOTHING installed (code 6).
    ConfigRefused,
    /// Nothing held to update, or the rest of the system is not up to date first (codes 10, 11): nothing said.
    NotNow,
    /// Download, unpack, snapshot or pacman failed (other codes): nothing installed or the snapshot stays.
    Failed,
}

impl HyprlandEnd {
    /// Word of the state file. ⚠️ DO NOT CHANGE a shipped word.
    pub fn word(&self) -> &'static str {
        match self {
            HyprlandEnd::Installed => "installed",
            HyprlandEnd::ConfigRefused => "refused",
            HyprlandEnd::NotNow => "not-now",
            HyprlandEnd::Failed => "failed",
        }
    }
}

pub fn end_hyprland(code: Option<i32>) -> HyprlandEnd {
    match code {
        Some(0) => HyprlandEnd::Installed,
        Some(6) => HyprlandEnd::ConfigRefused,
        Some(10) | Some(11) => HyprlandEnd::NotNow,
        _ => HyprlandEnd::Failed,
    }
}

/// The guarded path runs for `version` unless it already ended on THIS version (installed or refused: a refused
/// version is never downloaded again; a newer one is tried). PURE.
pub fn hyprland_due(last: Option<&str>, version: &str) -> bool {
    let Some(l) = last else { return true };
    let mut m = l.split_whitespace();
    !(m.next() == Some(version) && matches!(m.next(), Some("installed") | Some("refused")))
}

/// Line of the Hyprland state file; written only when the end is said (installed, refused), so said ONCE.
pub fn hyprland_line(version: &str, e: &HyprlandEnd) -> String {
    format!("{version} {}\n", e.word())
}

/// Line of the state file: `<timestamp> <word>`.
pub fn auto_line(when: i64, o: &Outcome) -> String {
    format!("{when} {}\n", o.word())
}

/// State file read back ⇒ (timestamp, outcome); unknown word ⇒ `None`.
pub fn read_auto_line(t: &str) -> Option<(i64, Outcome)> {
    let mut m = t.split_whitespace();
    let when = m.next()?.parse().ok()?;
    let w = m.next()?;
    Some((when, Outcome::ALL.into_iter().find(|o| o.word() == w)?))
}

/// Sentence under the switch; `moment` = date in words (core `hour::moment`). PURE.
pub fn note_auto(active: bool, last: Option<(i64, Outcome)>, moment: fn(i64) -> String) -> String {
    match (active, last) {
        (false, _) => tr!("Off. When on, the system updates itself once a day, after a snapshot, unless an Arch news item asks for a manual intervention.").into(),
        (true, None) => tr!("On: first pass during the day.").into(),
        (true, Some((when, o))) => trf!("On. Last pass {}: {}.", moment(when), o.text()),
    }
}

/// checkupdates output: one line `name old -> new` per package; any other line is ignored.
pub fn read_search(output: &str) -> Vec<Package> {
    output
        .lines()
        .filter_map(|l| {
            let m: Vec<&str> = l.split_whitespace().collect();
            match m.as_slice() {
                [name, before, "->", after] => Some(Package { name: name.to_string(), before: before.to_string(), after: after.to_string() }),
                _ => None,
            }
        })
        .collect()
}

/// checkupdates exit codes (its help): 0 = updates, 2 = none, 1 = failure.
pub fn end_search(code: Option<i32>, output: &str) -> Result<Vec<Package>, String> {
    match code {
        Some(0) | Some(2) => Ok(read_search(output)),
        _ => Err(tr!("The search failed: check the Internet connection.").into()),
    }
}

/// State sentence under the title.
pub fn summary(state: &State, packages: &[Package]) -> String {
    match state {
        State::Never => tr!("Looking for updates…").into(),
        State::Search => tr!("Looking for updates…").into(),
        State::Installation(p) => p.clone(),
        State::Error(e) => e.clone(),
        State::List => match packages.len() {
            0 => tr!("Your system is up to date.").into(),
            n => trn!("{} update available.", "{} updates available.", n),
        },
    }
}

/// Sentence under the title, pause included: paused before any search ⇒ said, never « Looking for updates… » forever
/// (the search does not run during a pause).
pub fn summary_with_pause(state: &State, packages: &[Package], paused: bool) -> String {
    match state {
        State::Never if paused => tr!("Updates are paused: no search until the end of the pause.").into(),
        _ => summary(state, packages),
    }
}

/// Readable progress of a pacman line `( 3/12) upgrading xxx` ⇒ « Installing: 3 of 12 »; other ⇒ None.
pub fn progression(line: &str) -> Option<String> {
    let l = line.trim_start().strip_prefix('(')?;
    let (fraction, _) = l.split_once(')')?;
    let (a, b) = fraction.split_once('/')?;
    let (a, b): (u32, u32) = (a.trim().parse().ok()?, b.trim().parse().ok()?);
    (a >= 1 && a <= b).then(|| trf!("Installing: {} of {}…", a, b))
}

/// End of `pkexec pacman -Syu`: sentence in the session's language (pacman's detail goes to the journal).
/// pkexec: 126 = request refused or cancelled, 127 = not authorised (pkexec's manual page).
pub fn end_installation(code: Option<i32>) -> Result<(), String> {
    match code {
        Some(0) => Ok(()),
        Some(126) | Some(127) => Err(tr!("Update cancelled: nothing was changed.").into()),
        _ => Err(tr!("The update failed. The system stayed as it was before (snapshot taken).").into()),
    }
}

/// Snapshot shown: date and what took it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Snapshot {
    /// snapper number of the « before »: the one `revert.sh` receives.
    pub number: i64,
    pub date: String,
    pub what: String,
    /// Description of the paired « after » snapshot (`pre-number`): snap-pac writes the NAMES of the touched packages there.
    pub packages: String,
}

impl Snapshot {
    /// 🛑 snap-pac CUTS the « before » description (a `pacman -U` URL arrived as « ffmpegthu », seen on
    /// 30/11): the names are taken from the « after » when it exists; the full update keeps its name.
    pub fn readable(&self) -> String {
        match (what(&self.what), self.packages.is_empty()) {
            (What::Installation(_), false) => What::Installation(self.packages.clone()).text(),
            (What::Uninstall(_), false) => What::Uninstall(self.packages.clone()).text(),
            (q, _) => q.text(),
        }
    }
}

/// `snapper --jsonout -c root list` ⇒ the « before » snapshots (type `pre`), the most recent first.
pub fn read_snapshots(json: &str) -> Vec<Snapshot> {
    let Ok(j) = Json::read(json) else { return Vec::new() };
    let all = j.field("root").map(|r| r.list()).unwrap_or_default();
    let text = |s: &Json, c: &str| s.field(c).and_then(Json::text).unwrap_or("").to_string();
    // Index of the « after » by the number of their « before »: one single pass, never a search per snapshot.
    let after: std::collections::HashMap<i64, String> = all
        .iter()
        .filter(|s| s.field("type").and_then(Json::text) == Some("post"))
        .filter_map(|s| Some((s.field("pre-number")?.integer()?, text(s, "description"))))
        .collect();
    let mut v: Vec<Snapshot> = all
        .iter()
        .filter(|s| s.field("type").and_then(Json::text) == Some("pre"))
        .filter_map(|s| Some((s, s.field("number")?.integer()?)))
        .map(|(s, number)| Snapshot {
            number,
            date: date_readable(&text(s, "date")),
            what: text(s, "description"),
            packages: after.get(&number).cloned().unwrap_or_default(),
        })
        .collect();
    v.reverse();
    v.truncate(SNAPSHOTS_SHOWN);
    v
}

/// Countdown sentence: `reste` seconds before the password request.
pub fn phrase_count(i: &Snapshot, rest: u32) -> String {
    trf!("Back to the state before “{}” ({}) in {} s.", i.readable(), i.date, rest)
}

/// End of `pkexec revert.sh <n>`: sentence in the session's language (the script's output goes to the journal). revenir.sh codes:
/// 0 set, 2 usage refusal, 3 layout without @, 4 copy failed (system put back); pkexec 126/127 = cancelled.
/// Ok = restart to offer.
pub fn end_back(code: Option<i32>, i: &Snapshot) -> Result<String, String> {
    match code {
        Some(0) => Ok(trf!("At the next start, the system will be back to its state of {}. The current system is kept, your files are not touched.", i.date)),
        Some(126) | Some(127) => Err(tr!("Rollback cancelled: nothing was changed.").into()),
        Some(3) => Err(tr!("Rollback impossible here: this system is not installed on subvolumes. Nothing was changed.").into()),
        _ => Err(tr!("The rollback failed: the current system stayed in place.").into()),
    }
}

/// `2026-11-29 23:09:48` ⇒ `2026-11-29 at 23:09` (format translated by the catalogue); any other form returned as is.
pub fn date_readable(d: &str) -> String {
    let (day, hour) = d.split_once(' ').unwrap_or((d, ""));
    let p: Vec<&str> = day.split('-').collect();
    match (p.as_slice(), hour.get(..5)) {
        ([a, m, j], Some(h)) => trf!("{}-{}-{} at {}", a, m, j, h),
        _ => d.to_string(),
    }
}

/// What took a snapshot, typed: the sentence is built from it in the session's language, never cut out of a
/// translated text.
#[derive(Debug, PartialEq)]
pub enum What {
    Update,
    /// Snapshot of the automatic update (gap 17/21), description `AUTO_SNAPSHOT`.
    AutoUpdate,
    Installation(String),
    Uninstall(String),
    Other(String),
}

impl What {
    pub fn text(&self) -> String {
        match self {
            What::Update => tr!("System update").into(),
            What::AutoUpdate => tr!("Automatic update").into(),
            What::Installation(p) => trf!("Install: {}", p),
            What::Uninstall(p) => trf!("Uninstall: {}", p),
            What::Other(d) => d.clone(),
        }
    }
}

/// `pacman -Syu --noconfirm` ⇒ `What::Update`.
pub fn what(description: &str) -> What {
    if description == AUTO_SNAPSHOT {
        return What::AutoUpdate;
    }
    let words: Vec<&str> = description.split_whitespace().collect();
    // 🛑 snap-pac writes the program's PATH (« /usr/bin/pacman -Syu --noconfirm », measured on 30/11): we compare
    // its name alone, otherwise the page showed the raw command.
    match words.first().map(|m| m.rsplit('/').next().unwrap_or(m)) {
        Some("pacman") if words.iter().any(|m| m.starts_with("-S") && m.contains('u')) => What::Update,
        Some("pacman") if words.iter().any(|m| m.starts_with("-R")) => What::Uninstall(words.iter().skip(2).copied().collect::<Vec<_>>().join(" ")),
        Some("pacman") => What::Installation(words.iter().skip(1).filter(|m| !m.starts_with('-')).map(|m| name_of_package(m)).collect::<Vec<_>>().join(" ")),
        _ => What::Other(description.to_string()),
    }
}

/// What took the snapshot, said for the user: `pacman -Syu --noconfirm` ⇒ "System update".
pub fn what_readable(description: &str) -> String {
    what(description).text()
}

/// `pacman -U` receives a file or a URL: we show only the package NAME of it
/// (`…/ffmpegthumbnailer-2.3.0-2-x86_64.pkg.tar.zst` ⇒ `ffmpegthumbnailer`). The name may contain dashes:
/// we remove the THREE last fields (version, release, architecture), never « everything after the 1st dash ».
fn name_of_package(word: &str) -> &str {
    let file = word.rsplit('/').next().unwrap_or(word);
    let Some(i) = file.find(".pkg.tar") else { return file };
    let mut base = &file[..i];
    for _ in 0..3 {
        match base.rfind('-') {
            Some(j) => base = &base[..j],
            None => return file,
        }
    }
    base
}

#[cfg(test)]
mod tests;
