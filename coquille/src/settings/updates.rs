//! Settings > Updates: PURE decisions (tested here), the I/O lives in `reglages/mod.rs`.
//! - Search = `checkupdates` (pacman-contrib): package database COPIED and synchronised apart, the real database is
//!   never touched, no root right. Its copy lives on disk (`CHECKUPDATES_DB`, set by coquille.service),
//!   never in /tmp which is in RAM (8.8 MB left in memory, measured on 30/11/2026).
//! - Installation = `pkexec pacman -Syu --noconfirm`: polkit action `fr.coquille.paquets` (message of its .policy,
//!   password asked by the shell's window). snap-pac takes the snapshot BEFORE and AFTER (instantanes.sh).
//! - Snapshots read by `snapper --jsonout -c root list` (snapperd activated by D-Bus, wheel group allowed).
//! Choice (Pareto, 30/11): checkupdates 0.5 s and 0 at rest against PackageKit (daemon); snapper + snap-pac (standard,
//! terminal included, will serve backups again) against Timeshift (heavy) or a home-made btrfs hook (to redo).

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

/// What the root script observed, one `key value` line each on its standard output (pacman's own output goes to
/// the journal): `pre N`, `pacman CODE`, `dk CODE`, `failed-before UNIT`, `failed-after UNIT`.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Observed {
    pub pre: Option<u32>,
    pub pacman: Option<i32>,
    pub dk: Option<i32>,
    pub failed_before: Vec<String>,
    pub failed_after: Vec<String>,
}

/// Standard output of maj-auto.sh ⇒ what it observed; unknown lines ignored (pacman's are on stderr). PURE.
pub fn read_observed(t: &str) -> Observed {
    let mut o = Observed::default();
    for l in t.lines() {
        let Some((k, v)) = l.trim().split_once(' ') else { continue };
        let v = v.trim();
        match k {
            "pre" => o.pre = v.parse().ok(),
            "pacman" => o.pacman = v.parse().ok(),
            "dk" => o.dk = v.parse().ok(),
            "failed-before" => o.failed_before.push(v.to_string()),
            "failed-after" => o.failed_after.push(v.to_string()),
            _ => {}
        }
    }
    o
}

/// What the user side checked once the root script returned. `None` = nothing to ask (no graphical session).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Checked {
    /// `/usr/bin/coquille --version` of the NEW binary ended with 0 (its libraries load).
    pub coquille_starts: bool,
    /// coquille.service still active (Type=dbus: its name is on the bus).
    pub coquille_answers: Option<bool>,
    /// Hyprland's socket answers `j/clients`.
    pub hyprland_answers: Option<bool>,
    /// The installed Hyprland binary (with the libraries just updated) still accepts OUR config.
    pub hyprland_config: Option<bool>,
}

/// One reason the system is not healthy after the update.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Sickness {
    /// pacman's code is not 0 (or unreadable: `None`).
    Pacman(Option<i32>),
    /// `pacman -Dk` reports a missing dependency or a conflict (or was not read).
    Dependencies,
    /// Units failed AFTER the update that had not failed before.
    FailedUnits(Vec<String>),
    CoquilleStarts,
    CoquilleAnswers,
    HyprlandAnswers,
    HyprlandConfig,
}

impl Sickness {
    /// Journal word (English, read by the VM routes).
    pub fn word(&self) -> String {
        match self {
            Sickness::Pacman(c) => format!("pacman code {c:?}"),
            Sickness::Dependencies => "pacman -Dk unclean".into(),
            Sickness::FailedUnits(u) => format!("failed units {}", u.join(",")),
            Sickness::CoquilleStarts => "new coquille binary does not start".into(),
            Sickness::CoquilleAnswers => "coquille does not answer".into(),
            Sickness::HyprlandAnswers => "Hyprland does not answer".into(),
            Sickness::HyprlandConfig => "Hyprland refuses the config".into(),
        }
    }
}

/// THE health verdict after pacman: empty = healthy, otherwise every reason. 🛑 A unit that had ALREADY failed before
/// the update is not the update's doing (otherwise one old failure would roll every update back forever); a check that
/// could not be asked (`None`: no session) is not a sickness, `Some(false)` is. PURE.
pub fn health(o: &Observed, c: &Checked) -> Vec<Sickness> {
    let mut s = vec![];
    if o.pacman != Some(0) {
        s.push(Sickness::Pacman(o.pacman));
    }
    if o.dk != Some(0) {
        s.push(Sickness::Dependencies);
    }
    let new: Vec<String> = o.failed_after.iter().filter(|u| !o.failed_before.contains(u)).cloned().collect();
    if !new.is_empty() {
        s.push(Sickness::FailedUnits(new));
    }
    if !c.coquille_starts {
        s.push(Sickness::CoquilleStarts);
    }
    if c.coquille_answers == Some(false) {
        s.push(Sickness::CoquilleAnswers);
    }
    if c.hyprland_answers == Some(false) {
        s.push(Sickness::HyprlandAnswers);
    }
    if c.hyprland_config == Some(false) {
        s.push(Sickness::HyprlandConfig);
    }
    s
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

/// A folder of pacman's local database (`name-version-release`) ⇒ its package when the update announced it (`names`):
/// the only folders whose `files` `late` reads. PURE.
pub fn announced<'a>(folder: &'a str, names: &[String]) -> Option<&'a str> {
    super::software::name_of_folder(folder).filter(|n| names.iter().any(|x| x == n))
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
mod tests {
    use super::*;

    #[test]
    fn an_offline_pass_never_fails_its_unit_a_sick_computer_does() {
        let failing: Vec<_> = Outcome::ALL.iter().filter(|o| o.exit_code() != 0).map(|o| o.word()).collect();
        assert_eq!(failing, ["no-snapshot", "refused", "failed", "rollback-failed", "not-held", "inconsistent"]);
        assert_eq!(Outcome::NoNews.exit_code(), 0);
        assert_eq!(Outcome::SearchFailed.exit_code(), 0);
    }

    #[test]
    fn install_from_file_or_url_shows_the_name() {
        assert_eq!(what_readable("pacman -U --noconfirm https://archive.archlinux.org/packages/p/pacman-contrib/pacman-contrib-1.13.0-2-x86_64.pkg.tar.zst"), "Install: pacman-contrib");
        assert_eq!(what_readable("pacman -U /tmp/a-b-c-1:2.0-3-any.pkg.tar.xz"), "Install: a-b-c");
        assert_eq!(what_readable("pacman -S foo"), "Install: foo");
        assert_eq!(what_readable("/usr/bin/pacman -Syu --noconfirm"), "System update");
        assert_eq!(what_readable("/usr/bin/pacman -Rns bar"), "Uninstall: bar");
    }

    #[test]
    fn pause_lengths_file_and_end() {
        let p = pause_from(1_000, 7).expect("7 days offered");
        assert_eq!(p, Pause { until: 1_000 + 7 * 86_400, days: 7 });
        assert_eq!(pause_from(1_000, 8), None, "a length outside the list is refused");
        assert_eq!(read_pause(&text_pause(&p)), Some(p), "round trip");
        assert_eq!(read_pause(""), None, "file absent or empty: no pause");
        assert_eq!(read_pause("until = 5\ndays = 9\n"), None, "length outside the list: no pause");
        assert_eq!(read_pause("until = x\ndays = 7\n"), None);
        assert_eq!(pause_running(Some(p), 1_000), Some(p));
        assert_eq!(pause_running(Some(p), p.until - 1), Some(p));
        assert_eq!(pause_running(Some(p), p.until), None, "ends at its date");
        assert_eq!(pause_running(Some(p), 0), None, "clock put back: never longer than its length");
        assert_eq!(pause_running(None, 0), None);
        assert_eq!(pause_value(pause_running(Some(p), 2_000)), "7");
        assert_eq!(pause_value(None), "0");
        assert!(phrase_pause(Some(p), |_| "D".to_string()).contains("until D"));
        assert!(phrase_pause(None, |_| String::new()).starts_with("Not paused"));
        assert!(summary_with_pause(&State::Never, &[], true).starts_with("Updates are paused"));
        assert_eq!(summary_with_pause(&State::Never, &[], false), summary(&State::Never, &[]));
        assert_eq!(summary_with_pause(&State::List, &[], true), "Your system is up to date.", "a list read before the pause stays");
    }

    #[test]
    fn dates_of_the_feed_and_of_pacman_log() {
        // 2025-12-02 14:03:10 UTC = 1764684190 (date -d @1764684190 -u).
        assert_eq!(date_rfc2822("Tue, 02 Dec 2025 14:03:10 +0000"), Some(1_764_684_190));
        assert_eq!(date_rfc2822("02 Dec 2025 15:03:10 +0100"), Some(1_764_684_190), "offset applied, weekday optional");
        assert_eq!(date_rfc2822("Tue, 02 Dec 2025 14:03:10 GMT"), Some(1_764_684_190));
        assert_eq!(date_rfc2822("Tue, 02 Foo 2025 14:03:10 +0000"), None);
        assert_eq!(date_rfc2822("not a date"), None);
        assert_eq!(days_from_civil(1970, 1, 1), 0);
        assert_eq!(days_from_civil(2000, 3, 1), 11_017);
        let log = "[2025-12-01T10:00:00+0100] [PACMAN] starting full system upgrade\n\
                   [2025-12-01T10:00:05+0100] [ALPM] upgraded shadow (1-1 -> 2-1)\n\
                   [2025-12-02T15:03:10+0100] [PACMAN] starting full system upgrade\n\
                   [2025-12-03T09:00:00+0100] [PACMAN] Running 'pacman -S foo'\n";
        assert_eq!(last_upgrade(log), Some(1_764_684_190), "the LAST full upgrade, a later install ignored");
        assert_eq!(last_upgrade("[2025-12-03T09:00:00+0100] [PACMAN] Running 'pacman -S foo'\n"), None);
    }

    #[test]
    fn news_read_and_manual_intervention_holds_the_update() {
        let feed = r#"<?xml version="1.0"?><feed version="2.0"><channel><title>Arch Linux: Recent news updates</title>
            <item><title>glibc 2.43 requires manual intervention</title><description>&lt;p&gt;Run this first.&lt;/p&gt;</description>
            <pubDate>Tue, 02 Dec 2025 14:03:10 +0000</pubDate></item>
            <item><title>New mirror</title><description><![CDATA[A Manual Intervention is not needed... it says it anyway]]></description>
            <pubDate>Mon, 01 Dec 2025 08:00:00 +0000</pubDate></item>
            <item><title>Plain news</title><description>Nothing to do.</description><pubDate>Sun, 30 Nov 2025 08:00:00 +0000</pubDate></item>
            </channel></feed>"#;
        let n = read_news(feed);
        assert_eq!(n.len(), 3);
        assert!(read_news_complete(feed, &n));
        assert_eq!(n[0], News { title: "glibc 2.43 requires manual intervention".into(), date: 1_764_684_190, manual: true });
        assert!(n[1].manual, "found in the text too, any case");
        assert!(!n[2].manual);
        // An item without a readable date: the feed is NOT complete (fail-closed).
        let broken = feed.replace("Sun, 30 Nov 2025 08:00:00 +0000", "someday");
        assert!(!read_news_complete(&broken, &read_news(&broken)));
        assert!(!read_news_complete("<html>captive portal</html>", &[]));
        // Decision: off, paused, unreadable news, no upgrade in the log, intervention after/before the last upgrade.
        assert_eq!(decide(false, false, Some(&n), Some(0)), Outcome::Off);
        assert_eq!(decide(true, true, Some(&n), Some(0)), Outcome::Paused);
        assert_eq!(decide(true, false, None, Some(0)), Outcome::NoNews);
        assert_eq!(decide(true, false, Some(&n), None), Outcome::NoLastUpgrade);
        assert_eq!(decide(true, false, Some(&n), Some(1_764_684_190 - 1)), Outcome::Intervention, "announced after the last upgrade");
        assert_eq!(decide(true, false, Some(&n[..1]), Some(1_764_684_190)), Outcome::Go, "announced before the last upgrade: handled by hand");
        assert_eq!(decide(true, false, Some(&n[2..]), Some(0)), Outcome::Go, "plain news never holds");
    }

    #[test]
    fn auto_codes_state_line_and_note() {
        assert_eq!(after_search(Some(0)), Outcome::Go);
        assert_eq!(after_search(Some(2)), Outcome::UpToDate);
        assert_eq!(after_search(Some(1)), Outcome::SearchFailed);
        assert_eq!(after_search(None), Outcome::SearchFailed);
        assert_eq!(end_auto(Some(0)), Outcome::Updated);
        assert_eq!(end_auto(Some(3)), Outcome::NoSnapshot);
        assert_eq!(end_auto(Some(4)), Outcome::NoSnapshot);
        assert_eq!(end_auto(Some(126)), Outcome::Refused);
        assert_eq!(end_auto(Some(5)), Outcome::Failed);
        assert_eq!(end_auto(None), Outcome::Failed);
        let words: std::collections::BTreeSet<_> = Outcome::ALL.iter().map(Outcome::word).collect();
        assert_eq!(words.len(), Outcome::ALL.len(), "two outcomes share a word");
        for o in Outcome::ALL {
            assert_eq!(read_auto_line(&auto_line(42, &o)), Some((42, o.clone())), "{o:?}");
        }
        assert_eq!(read_auto_line("42 nope"), None);
        assert!(note_auto(false, None, |_| String::new()).starts_with("Off."));
        assert_eq!(note_auto(true, None, |_| String::new()), "On: first pass during the day.");
        assert_eq!(note_auto(true, Some((1, Outcome::UpToDate)), |_| "today".into()), "On. Last pass today: already up to date.");
    }

    #[test]
    fn health_after_the_update_rolls_back_on_any_sickness() {
        let out = "pre 41\nfailed-before old.service\npacman 0\ndk 0\nfailed-after old.service\nnoise line\n";
        let o = read_observed(out);
        assert_eq!(o, Observed { pre: Some(41), pacman: Some(0), dk: Some(0), failed_before: vec!["old.service".into()], failed_after: vec!["old.service".into()] });
        let fine = Checked { coquille_starts: true, coquille_answers: Some(true), hyprland_answers: Some(true), hyprland_config: Some(true) };
        assert!(health(&o, &fine).is_empty(), "an old failure is not the update's doing");
        assert!(health(&o, &Checked { coquille_answers: None, hyprland_answers: None, hyprland_config: None, ..fine.clone() }).is_empty(), "no session: nothing to ask, not a sickness");
        // Each criterion alone turns the verdict.
        assert_eq!(health(&Observed { pacman: Some(1), ..o.clone() }, &fine), vec![Sickness::Pacman(Some(1))]);
        assert_eq!(health(&Observed { pacman: None, ..o.clone() }, &fine), vec![Sickness::Pacman(None)], "unreadable code = sick");
        assert_eq!(health(&Observed { dk: Some(1), ..o.clone() }, &fine), vec![Sickness::Dependencies]);
        assert_eq!(health(&Observed { dk: None, ..o.clone() }, &fine), vec![Sickness::Dependencies], "-Dk not read = sick");
        let mut f = o.clone();
        f.failed_after.push("broken.service".into());
        assert_eq!(health(&f, &fine), vec![Sickness::FailedUnits(vec!["broken.service".into()])]);
        assert_eq!(health(&o, &Checked { coquille_starts: false, ..fine.clone() }), vec![Sickness::CoquilleStarts]);
        assert_eq!(health(&o, &Checked { coquille_answers: Some(false), ..fine.clone() }), vec![Sickness::CoquilleAnswers]);
        assert_eq!(health(&o, &Checked { hyprland_answers: Some(false), ..fine.clone() }), vec![Sickness::HyprlandAnswers]);
        assert_eq!(health(&o, &Checked { hyprland_config: Some(false), ..fine.clone() }), vec![Sickness::HyprlandConfig]);
        assert_eq!(Sickness::FailedUnits(vec!["a.service".into()]).word(), "failed units a.service", "journal word read by route 93");
        assert_eq!(end_back_auto(Some(0)), Outcome::RolledBack);
        assert_eq!(end_back_auto(Some(3)), Outcome::RollbackFailed, "flat layout (VM): the return cannot be set");
        assert_eq!(end_back_auto(None), Outcome::RollbackFailed);
        assert_eq!(end_auto(Some(7)), Outcome::NotHeld);
        assert_eq!(end_auto(Some(8)), Outcome::Inconsistent);
    }

    #[test]
    fn pass_never_disturbs_running_work() {
        assert!(!postpone(Some(""), None), "no job, no session");
        assert!(!postpone(Some("\n"), Some(false)));
        assert!(postpone(Some("4242\t1\ty\t30\tcoquille build\n"), Some(false)), "a job holds the memory door");
        assert!(postpone(None, Some(false)), "admit present but unreadable: wait (fail-closed)");
        assert!(postpone(Some(""), Some(true)), "a full-screen window");
        // Once a day, tried every hour: a pass that did not end is tried again at once.
        let now = 1_000_000;
        assert!(due(None, now));
        assert!(!due(Some(&(now - 3600, Outcome::UpToDate)), now));
        assert!(due(Some(&(now - PASS_GAP_S, Outcome::UpToDate)), now));
        assert!(due(Some(&(now - 60, Outcome::Postponed)), now), "postponed: next tick");
        assert!(due(Some(&(now - 60, Outcome::NoNews)), now), "network down: next tick");
        assert!(!due(Some(&(now - 60, Outcome::RolledBack)), now));
        assert!(due(Some(&(now + 60, Outcome::Updated)), now), "clock put back");
        // Asked to the system: what the package lays, what the running processes still map.
        let db = |files: &[&str]| format!("%NAME%\nx\n\n%FILES%\n{}\n\n%BACKUP%\netc/x\n", files.join("\n"));
        let p = |n: &str, files: &[&str]| (n.to_string(), db(files));
        let packages = [
            p("kernel-any-name", &["usr/", "usr/lib/modules/7.0.1/vmlinuz"]),
            p("microcode-of-any-vendor", &["boot/", "boot/cpu-ucode.img"]),
            p("firmware-blobs", &["usr/lib/firmware/x/fw.bin"]),
            p("graphics-library", &["usr/lib/libEGL.so.1.1.0", "usr/share/doc/x"]),
            p("viewer", &["usr/bin/viewer", "usr/lib/libviewer.so"]),
            p("headers", &["usr/include/linux/x.h", "usr/lib/"]),
        ];
        let maps = "7f00-7f10 r-xp 00000000 00:1a 42 /usr/lib/libEGL.so.1.1.0 (deleted)\n7f20-7f30 r--p 0 00:1a 43 /usr/lib/libc.so.6\n7f40-7f50 rw-p 0 00:00 0 \n";
        let deleted: std::collections::HashSet<&str> = deleted_mappings(maps).collect();
        assert_eq!(deleted, ["/usr/lib/libEGL.so.1.1.0"].into_iter().collect());
        assert_eq!(needs_restart(&packages, &deleted), ["kernel-any-name", "microcode-of-any-vendor", "firmware-blobs", "graphics-library"]);
        assert!(needs_restart(&packages[4..], &deleted).is_empty(), "nothing at startup, nothing mapped: no restart");
        assert_eq!(package_files(&db(&["usr/", "usr/bin/x"])), ["usr/bin/x"], "folders left out, other sections ignored");
        let names = ["viewer".to_string(), "kernel-any-name".to_string()];
        assert_eq!(announced("kernel-any-name-7.0.1-2", &names), Some("kernel-any-name"), "a package the update announced");
        assert_eq!(announced("headers-7.0.1-2", &names), None, "a package it did not announce is never read");
        assert_eq!(announced("ALPM_DB_VERSION", &names), None, "a file of the database is no package");
    }

    /// A program whose output is PARSED runs in the C locale (16/12/2026, route 93: the French session's pacman wrote
    /// a translated `[ignored]` mark, no held update was ever seen, Hyprland could never be updated). Sabotage: one `.env("LC_ALL", "C")`
    /// removed from updates_auto.rs, or `export LC_ALL=C` removed from maj-hyprland.sh.
    #[test]
    fn parsed_programs_run_in_the_c_locale() {
        let auto = include_str!("updates_auto.rs");
        let launched = auto.matches(["std::process::Command", "::new("].concat().as_str()).count();
        assert!(launched > 0, "updates_auto.rs launches programs");
        assert_eq!(auto.matches(".env(\"LC_ALL\", \"C\")").count(), launched, "every program of updates_auto.rs in the C locale");
        assert!(include_str!("../../maj-hyprland.sh").lines().any(|l| l == "export LC_ALL=C"), "maj-hyprland.sh in the C locale");
    }

    #[test]
    fn hyprland_guarded_path_said_once() {
        let qu = "hyprland 0.57.2-1 -> 0.58.0-1 [ignored]\nfirefox 1-1 -> 2-1\nhyprutils 0.10-1 -> 0.11-1 [ignored]\n";
        let h = held_updates(qu);
        assert_eq!(h.iter().map(|p| (p.name.as_str(), p.after.as_str())).collect::<Vec<_>>(), [("hyprland", "0.58.0-1"), ("hyprutils", "0.11-1")]);
        assert!(held_updates("firefox 1-1 -> 2-1\n").is_empty(), "a plain update is not held");
        assert_eq!(end_hyprland(Some(0)), HyprlandEnd::Installed);
        assert_eq!(end_hyprland(Some(6)), HyprlandEnd::ConfigRefused);
        assert_eq!(end_hyprland(Some(10)), HyprlandEnd::NotNow);
        assert_eq!(end_hyprland(Some(11)), HyprlandEnd::NotNow);
        assert_eq!(end_hyprland(Some(12)), HyprlandEnd::Failed);
        assert_eq!(end_hyprland(None), HyprlandEnd::Failed);
        assert!(hyprland_due(None, "0.58.0-1"));
        assert!(!hyprland_due(Some("0.58.0-1 refused"), "0.58.0-1"), "a refused version is never tried again");
        assert!(!hyprland_due(Some("0.58.0-1 installed"), "0.58.0-1"));
        assert!(hyprland_due(Some("0.58.0-1 refused"), "0.58.1-1"), "a newer version is tried");
        assert!(hyprland_due(Some("0.58.0-1 failed"), "0.58.0-1"), "a failed download is tried again");
        assert_eq!(hyprland_line("0.58.0-1", &HyprlandEnd::ConfigRefused), "0.58.0-1 refused\n");
    }

    /// Drift: the root scripts print and return what `read_observed`, `end_auto`, `end_back_auto`, `end_hyprland`
    /// read; the paths Rust starts are the ones the PKGBUILD installs.
    #[test]
    fn root_scripts_speak_what_the_pass_reads() {
        let f = |n: &str| std::fs::read_to_string(crate::preview_memory::repo().join("coquille").join(n)).unwrap_or_default();
        let auto = f("maj-auto.sh");
        for said in ["echo \"pre $pre\"", "echo \"pacman $r\"", "echo \"dk $?\"", "\"failed-before \" $1", "\"failed-after \" $1", "exit 7", "exit 8", "pacman -Syu --noconfirm >&2"] {
            assert!(auto.contains(said), "maj-auto.sh no longer says `{said}`");
        }
        assert!(auto.find("exit 7").unwrap_or(usize::MAX) < auto.find("--type pre").unwrap_or(0), "Hyprland held is checked BEFORE the snapshot");
        assert!(f("maj-auto-retour.sh").contains("/usr/lib/coquille/revenir.sh \"$pre\""), "the return goes through revenir.sh");
        let h = f("maj-hyprland.sh");
        for said in ["exit 6", "exit 10", "exit 11", "--verify-config", "--type pre"] {
            assert!(h.contains(said), "maj-hyprland.sh no longer says `{said}`");
        }
        assert!(h.find("--verify-config").unwrap_or(usize::MAX) < h.find("--type pre").unwrap_or(0), "the config is checked BEFORE anything is installed");
        let pkg = f("PKGBUILD");
        for p in [AUTO_SCRIPT, BACK_SCRIPT, HYPRLAND_SCRIPT, "/usr/lib/coquille/maj-demarrage-ok.sh", "/usr/lib/initcpio/install/coquille-essai"] {
            assert!(pkg.contains(p), "PKGBUILD does not install {p}");
        }
        assert!(f("coquille.service").contains("pkexec /usr/lib/coquille/maj-demarrage-ok.sh"), "the session disarms the next-boot trial");
    }

    /// Drift: the root script names its snapshots with `AUTO_SNAPSHOT` (shown « Automatic update ») and runs without
    /// argument; Settings and the script read the same text.
    #[test]
    fn auto_snapshot_named_by_the_script() {
        let script = std::fs::read_to_string(crate::preview_memory::repo().join("coquille").join("maj-auto.sh")).expect("maj-auto.sh");
        assert!(script.contains(&format!("--description \"{AUTO_SNAPSHOT}\"")), "maj-auto.sh no longer names its snapshots {AUTO_SNAPSHOT}");
        assert!(script.contains("--type pre") && script.contains("--type post"), "snapshot BEFORE and after");
        let pre = script.find("--type pre").unwrap_or(usize::MAX);
        let pacman = script.find("pacman -Syu").unwrap_or(0);
        assert!(pre < pacman, "the snapshot MUST be taken before pacman");
        assert_eq!(what_readable(AUTO_SNAPSHOT), "Automatic update");
        // The timer the switch turns on is the one the package ships, and its service runs `coquille maj-auto`.
        let unit = |f: &str| std::fs::read_to_string(crate::preview_memory::repo().join("coquille").join(f)).unwrap_or_default();
        assert_eq!(auto_timer(true)[4], "coquille-maj-auto.timer");
        assert_eq!(auto_timer(false)[2], "disable");
        assert!(unit("coquille-maj-auto.timer").contains("Persistent=true"));
        assert!(unit("coquille-maj-auto.service").contains("ExecStart=/usr/bin/coquille maj-auto"));
        assert!(unit("PKGBUILD").contains("coquille-maj-auto.timer") && unit("PKGBUILD").contains("maj-auto.sh"));
    }

    #[test]
    fn search_read_and_codes() {
        let s = "luajit 2.1.1-1 -> 2.1.2-1\nshadow 4.20.0.arch1-1 -> 4.20.4.arch1-1\n==> ERREUR bidon\n";
        let p = read_search(s);
        assert_eq!(p.len(), 2);
        assert_eq!(p[1], Package { name: "shadow".into(), before: "4.20.0.arch1-1".into(), after: "4.20.4.arch1-1".into() });
        assert_eq!(end_search(Some(2), "").unwrap(), vec![]);
        assert!(end_search(Some(1), "").is_err());
        assert!(end_search(None, "").is_err());
        assert_eq!(summary(&State::List, &p), "2 updates available.");
        assert_eq!(summary(&State::List, &[]), "Your system is up to date.");
        assert_eq!(summary(&State::List, &p[..1]), "1 update available.");
    }

    #[test]
    fn progression_and_end() {
        assert_eq!(progression("( 3/12) upgrading shadow").as_deref(), Some("Installing: 3 of 12…"));
        assert_eq!(progression("(1/1) checking keys in keyring"), Some("Installing: 1 of 1…".into()));
        assert_eq!(progression(":: Synchronizing package databases..."), None);
        assert_eq!(progression("(0/3) x"), None);
        assert_eq!(progression("(4/3) x"), None);
        assert!(end_installation(Some(0)).is_ok());
        assert!(end_installation(Some(126)).unwrap_err().contains("cancelled"));
        assert!(end_installation(Some(1)).unwrap_err().contains("failed"));
        assert!(State::Search.busy() && State::Installation(String::new()).busy() && !State::List.busy());
    }

    #[test]
    fn snapshots_in_measured_format() {
        // Form taken in the VM on 30/11/2026 (snapper 0.13.2).
        let j = r#"{"root":[{"number":0,"type":"single","pre-number":null,"date":"","description":"current"},
            {"number":1,"type":"pre","pre-number":null,"date":"2026-11-29 23:09:48","description":"pacman -S --noconfirm pacman-contrib"},
            {"number":2,"type":"post","pre-number":1,"date":"2026-11-29 23:09:49","description":"pacman-contrib"},
            {"number":3,"type":"pre","pre-number":null,"date":"2026-11-30 08:01:02","description":"pacman -Syu --noconfirm"}]}"#;
        let v = read_snapshots(j);
        assert_eq!(v.len(), 2);
        assert_eq!(v[1].number, 1);
        assert_eq!(v[0], Snapshot { number: 3, date: "2026-11-30 at 08:01".into(), what: "pacman -Syu --noconfirm".into(), packages: String::new() });
        assert_eq!(v[0].readable(), "System update");
        assert_eq!(v[1].readable(), "Install: pacman-contrib");
        // Description of the « before » CUT by snap-pac (measured on 30/11): the name comes from the « after ».
        let off = Snapshot { number: 0, date: String::new(), what: "/usr/bin/pacman -U --noconfirm https://archive.archlinux.org/packages/f/ffmpegthu".into(), packages: "ffmpegthumbnailer".into() };
        assert_eq!(off.readable(), "Install: ffmpegthumbnailer");
        let syu = Snapshot { number: 0, date: String::new(), what: "/usr/bin/pacman -Syu --noconfirm".into(), packages: "a b c".into() };
        assert_eq!(syu.readable(), "System update");
        assert_eq!(what_readable("pacman -Rns gimp"), "Uninstall: gimp");
        assert!(read_snapshots("not json").is_empty());
    }

    #[test]
    fn rollback_count_and_end() {
        let i = Snapshot { number: 7, date: "2026-12-04 at 17:10".into(), what: "/usr/bin/pacman -Syu --noconfirm".into(), packages: String::new() };
        assert_eq!(phrase_count(&i, 10), "Back to the state before “System update” (2026-12-04 at 17:10) in 10 s.");
        assert!(end_back(Some(0), &i).unwrap().contains("2026-12-04 at 17:10"));
        assert!(end_back(Some(126), &i).unwrap_err().contains("cancelled"));
        assert!(end_back(Some(127), &i).unwrap_err().contains("cancelled"));
        assert!(end_back(Some(3), &i).unwrap_err().contains("subvolumes"));
        assert!(end_back(Some(2), &i).unwrap_err().contains("failed"));
        assert!(end_back(Some(4), &i).unwrap_err().contains("failed"));
        assert!(end_back(None, &i).unwrap_err().contains("failed"));
    }
}
