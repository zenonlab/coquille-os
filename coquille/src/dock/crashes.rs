//! THE ONLY PLACE that says « an application stopped by itself »: crash, or memory full. It is SAID, with a button to open it again, as macOS does (« quit unexpectedly », Reopen;
//! operator, 31/12/2026). 🛑 NEVER opened again by itself: the user decides. After a crash of the whole desktop it is
//! another road (`PieceDock::reopen`).
//! - Who knows: the kernel hands every crash to systemd-coredump, which leaves one file per crash; the folder is watched
//!   (`folder_watch`), nothing at rest. The report itself is never read nor sent.
//! - Told only for an application the user can open (`Index::reopens`): a helper or a service is not one.
//! - A helper named like its application (Discord) may die alone, windows still there: nothing to say. So the message
//!   waits for the LAST window, and only just after the crash (`JUST_AFTER`): closed by hand later, it is no crash.

//! - MEMORY FULL: systemd-oomd or the kernel closed the application (memoire/app-slice.conf). Both end the same way, a scope
//!   whose `Result` is `oom-kill` (measured on 31/12/2026), said by the user's systemd to whoever subscribed.

use std::fs::File;
use std::os::fd::OwnedFd;
use std::path::Path;
use std::time::{Duration, Instant};

use coquille_foundation::bus::names::{PROPERTIES, SYSTEMD, SYSTEMD_MANAGER, SYSTEMD_PATH};
use coquille_foundation::bus::notifier::{self, Notify};
use coquille_foundation::bus::values::{field, text};
use coquille_foundation::bus::{Event, Message, WhichBus};
use coquille_foundation::capped::{Capped, CappedMap};
use coquille_foundation::piece::Context;
use coquille_foundation::{folder_watch, scopes, tr, trf};

/// Where systemd-coredump leaves its reports (systemd-coredump(8), storage `external`, the default).
const REPORTS: &str = "/var/lib/systemd/coredump";
/// The dock watches one descriptor.
pub const TOKEN: u64 = 1;
/// Key of the button (`ActionInvoked(id, key)`).
const REOPEN: &str = "rouvrir";
/// The window goes when the report is finished, or a little before: beyond, the two facts are not linked.
const JUST_AFTER: Duration = Duration::from_secs(10);
const CAP: usize = 8;
const SCOPE: &str = "org.freedesktop.systemd1.Scope";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Cause {
    Crash,
    MemoryFull,
}

/// Unit closed for lack of memory, if this signal says so.
fn out_of_memory(m: &Message) -> Option<String> {
    let args = m.arguments();
    let said = m.interface().as_deref() == Some(PROPERTIES)
        && args.first().and_then(text) == Some(SCOPE)
        && args.get(1).and_then(|p| field(p, "Result")).and_then(text) == Some("oom-kill");
    if said { scopes::unit_of(&m.path()?) } else { None }
}

/// Program of a report, if it is one of this user (PURE): `core.<name>.<uid>.<boot>.<pid>.<time>[.zst]`, the name with
/// its `.`, `/`, `:`, space and `\` written `\xNN`.
fn program(file: &[u8], uid: u32) -> Option<String> {
    let file = std::str::from_utf8(file).ok()?;
    let mut p = file.strip_prefix("core.")?.split('.');
    let (name, owner) = (p.next()?, p.next()?);
    if owner.parse() != Ok(uid) || p.count() < 3 {
        return None;
    }
    let mut parts = name.split("\\x");
    let mut out = parts.next()?.to_string();
    for part in parts {
        let code = u8::from_str_radix(part.get(..2)?, 16).ok().filter(u8::is_ascii)?;
        out.push(char::from(code));
        out.push_str(&part[2..]);
    }
    (!out.is_empty()).then_some(out)
}

#[derive(Default)]
pub struct Crashes {
    watch: Option<File>,
    /// Crashed, a window still on screen: said when the last one goes.
    dying: CappedMap<String, Instant, CAP>,
    /// Call number of a message sent ⇒ application, then message ⇒ application.
    /// Units already said: systemd repeats the signal (three times, measured).
    closed: Capped<String, CAP>,
    waits: CappedMap<u32, String, CAP>,
    notes: CappedMap<u32, String, CAP>,
}

impl Crashes {
    pub fn start(&mut self, ctx: &mut Context) -> Result<(), String> {
        let fd: OwnedFd = folder_watch::watch_arrivals(Path::new(REPORTS)).map_err(|e| format!("{REPORTS}: {e}"))?;
        let kept = File::from(fd);
        ctx.watch_fd(kept.try_clone().map_err(|e| e.to_string())?.into(), TOKEN)?;
        self.watch = Some(kept);
        let bus = ctx.dbus(WhichBus::Session)?;
        bus.add_rule(notifier::RULE_ACTION)?;
        bus.add_rule(&format!("type='signal',sender='{SYSTEMD}',interface='{PROPERTIES}',member='PropertiesChanged',arg0='{SCOPE}'"))?;
        // Without a subscriber, systemd says nothing at all (org.freedesktop.systemd1(5), Subscribe).
        let mut m = Message::call(SYSTEMD, SYSTEMD_PATH, SYSTEMD_MANAGER, "Subscribe")?;
        m.no_reply();
        bus.send(&m).map(|_| ())
    }

    /// Unit closed for lack of memory, said once.
    pub fn memory_full(&mut self, m: &Message) -> Option<String> {
        let unit = out_of_memory(m)?;
        self.first_time(unit)
    }

    fn first_time(&mut self, unit: String) -> Option<String> {
        if self.closed.contains(&unit) {
            return None;
        }
        self.closed.push_back(unit.clone());
        Some(unit)
    }

    /// Programs of this user that crashed since the last call.
    pub fn programs(&self) -> Vec<String> {
        let uid = coquille_foundation::process::uid();
        self.watch.as_ref().map(folder_watch::changed).unwrap_or_default().iter().filter_map(|f| program(f, uid)).collect()
    }

    /// The application crashed: is it to be said now? (`open`: it still has a window.)
    pub fn crashed(&mut self, app: &str, open: bool, now: Instant) -> bool {
        if open {
            self.dying.insert(app.to_string(), now);
        }
        !open
    }

    /// Its last window is gone: because it crashed?
    pub fn gone(&mut self, app: &str, now: Instant) -> bool {
        self.dying.remove(app).is_some_and(|t| now.duration_since(t) < JUST_AFTER)
    }

    /// `app` = (key, name shown, icon); `None` = an application the desktop does not know: said without a button.
    pub fn say(&mut self, cause: Cause, app: Option<(&str, &str, &str)>, ctx: &mut Context) {
        let (key, name, icon) = app.unwrap_or(("", tr!("An application"), "application-x-executable"));
        match cause {
            Cause::Crash => eprintln!("coquille: dock: {key} crashed, said with a button to open it again"),
            Cause::MemoryFull => eprintln!("coquille: dock: « {key} » closed, the memory was full: said"),
        }
        let title = match cause {
            Cause::Crash => trf!("{} stopped unexpectedly", name),
            Cause::MemoryFull => trf!("{} was closed: the memory was full", name),
        };
        let again = [(REOPEN, tr!("Reopen"))];
        let m = Notify {
            app: name,
            replaces: 0,
            icon,
            title: &title,
            body: tr!("Work that was not saved may be lost."),
            actions: notifier::buttons(if app.is_some() { &again } else { &[] }),
            ..Default::default()
        }
        .message();
        match m.and_then(|m| ctx.dbus(WhichBus::Session)?.send(&m)) {
            Ok(n) => {
                if !key.is_empty() {
                    self.waits.insert(n, key.to_string());
                }
            }
            Err(e) => eprintln!("coquille: dock: the end of « {key} » not said: {e}"),
        }
    }

    /// The application whose « Reopen » was clicked.
    pub fn clicked(&mut self, m: &Message) -> Option<String> {
        if let Some((call, id)) = notifier::reply_notify(m)
            && let Some(app) = self.waits.remove(&call)
        {
            self.notes.insert(id, app);
        }
        let (id, key) = notifier::action_invoked(m)?;
        let app = self.notes.remove(&id)?;
        (key == REOPEN).then_some(app)
    }

    pub fn is_mine(ev: &Event) -> bool {
        matches!(ev, Event::Fd { token: TOKEN })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_report_names_the_program_of_this_user_only() {
        let f = |name: &str| format!("core.{name}.b5c575bb38ae4ef1a2f774cf5c0a5134.12864.1798044495744515.zst").into_bytes();
        assert_eq!(program(&f("thunar.1000"), 1000).as_deref(), Some("thunar"));
        assert_eq!(program(&f("org\\x2egnome\\x20L.1000"), 1000).as_deref(), Some("org.gnome L"));
        assert_eq!(program(&f("thunar.0"), 1000), None, "a service of the system: said by the health check");
        assert_eq!(program(&f("a\\xzz.1000"), 1000), None, "a broken name is never guessed");
        assert_eq!(program(&f("a\\x2.1000"), 1000), None);
        assert_eq!(program(&f(".1000"), 1000), None, "no name");
        for other in ["core.thunar.1000", ".#core.thunar.1000.a.b.c", "readme"] {
            assert_eq!(program(other.as_bytes(), 1000), None, "{other}");
        }
    }

    #[test]
    fn a_unit_closed_for_lack_of_memory_is_said_once() {
        use coquille_foundation::bus::Value;
        use coquille_foundation::bus::values::dict_sv;
        let path = "/org/freedesktop/systemd1/unit/app_2dcoquille_2da_5fb_2d1_2escope";
        let signal = |iface: &str, result: &str| {
            let args = [Value::Str(iface.into()), dict_sv(vec![("Result", Value::Str(result.into()))]), Value::Array("s".into(), vec![])];
            Message::signal_with(path, PROPERTIES, "PropertiesChanged", &args).unwrap()
        };
        assert_eq!(out_of_memory(&signal(SCOPE, "oom-kill")).as_deref(), Some("app-coquille-a_b-1.scope"));
        assert_eq!(out_of_memory(&signal(SCOPE, "success")), None, "closed by its user");
        assert_eq!(out_of_memory(&signal("org.freedesktop.systemd1.Unit", "oom-kill")), None);
        let mut c = Crashes::default();
        assert!(c.memory_full(&signal(SCOPE, "oom-kill")).is_some());
        assert_eq!(c.memory_full(&signal(SCOPE, "oom-kill")), None, "systemd repeats it");
    }

    #[test]
    fn said_when_the_last_window_goes_and_never_for_one_closed_later() {
        let (mut c, t) = (Crashes::default(), Instant::now());
        assert!(c.crashed("thunar", false, t), "no window left: said at once");
        assert!(!c.crashed("discord", true, t), "a helper may have died: wait");
        assert!(c.gone("discord", t + Duration::from_secs(1)));
        assert!(!c.gone("discord", t + Duration::from_secs(1)), "said once");
        assert!(!c.crashed("web", true, t));
        assert!(!c.gone("web", t + JUST_AFTER), "closed by hand later");
        assert!(!c.gone("other", t), "closed by hand, no crash");
    }
}
