//! Piece « motdepasse » (29/11/2026): the desktop's polkit AUTHENTICATION AGENT. Replaces hyprpolkitagent (116 MB
//! at rest, rendered by the graphics card; operator's decision: « it must eat nothing at all »).
//! - At startup: the user's GRAPHICAL session read from login1 (`User.Display`), then
//!   `RegisterAuthenticationAgent` for it (contract and sources: `polkit.rs`). Registered again if polkitd restarts,
//!   and at each login1 `SessionNew`/`SessionRemoved` if the graphical session CHANGED (session restarted: the
//!   service survives, it must follow; `polkit::registration`).
//! - `BeginAuthentication`: DEFERRED answer, window `coquille-motdepasse` CREATED, session opened with polkit's
//!   helper (socket). Success ⇒ empty answer to polkitd, window DESTROYED; wrong password ⇒ said, new session
//!   with the same cookie; Cancel / Esc / Super+Q ⇒ `Error.Cancelled`.
//! - 🛑 NOTHING at rest: no window, no descriptor, no timer between two requests (window destroyed,
//!   `release_memory`). The password is NEVER logged; the buffer written to the helper is zeroed.

pub mod polkit;
mod ui;

use coquille_foundation::{tr, trf};
use coquille_foundation::*;
pub use coquille_password_ui::{Targets, Password};
#[allow(unused_imports)]
use slint::{ComponentHandle as _, Global as _};

use std::io::Write;
use std::os::unix::net::UnixStream;

use crate::bus::dbus::Genre as GenreMessage;
use crate::bus::values::{self, field, integer, text};
use crate::bus::{Event, Message, WhichBus, Value};
use crate::piece::prelude::*;
use crate::bridge::spec::SpecWindow;
use polkit::Line;

pub const WIDTH: u32 = 480;
pub const HEIGHT: u32 = 300;
const TOKEN_HELPER: u64 = 1;
const LOGIN1: &str = "org.freedesktop.login1";
const PROPS: &str = "org.freedesktop.DBus.Properties";

pub fn spec() -> SpecWindow {
    SpecWindow::fixed("coquille-motdepasse", tr!("Authentication"), WIDTH, HEIGHT)
}

enum Wait {
    Session,
    Recording,
    Unregistration,
}

/// polkit `unix-session` subject (struct `(sa{sv})`).
fn subject_session(id: &str) -> Value {
    Value::Struct(vec![Value::Str("unix-session".into()), values::dict_sv(vec![("session-id", Value::Str(id.into()))])])
}

#[derive(Clone)]
enum Msg {
    Validate,
    Cancel,
}

/// polkitd's request in progress (only one at a time).
struct Request {
    call: Message,
    cookie: String,
    count: String,
}

#[derive(Default)]
pub struct PiecePassword {
    ui: Option<(IdSurface, Win<Password>)>,
    waits: crate::pending::Pending<Wait>,
    request: Option<Request>,
    helper: Option<UnixStream>,
    buffer: Vec<u8>,
    /// The helper waits for an answer (question received, not answered yet).
    question: bool,
    /// Graphical session the agent is registered for (`None`: not yet, or polkitd restarted).
    session: Option<String>,
    /// « Confirm » pressed BEFORE the helper asked its question again (after a failure, PAM makes us wait): sent as soon
    /// as it arrives. 🛑 Never ignored silently (29/11: 2nd attempt lost, route 40 red).
    send_en_wait: bool,
}

impl PiecePassword {
    fn call(&mut self, ctx: &mut Context, dest: &str, path: &str, iface: &str, method: &str, args: Vec<Value>, a: Wait) {
        if let Err(e) = self.waits.call(ctx, dest, path, iface, method, args, a) {
            eprintln!("coquille: password: {method}: {e}");
        }
    }

    /// Reads the user's graphical session, then registers for it (continued in `reply`).
    fn save(&mut self, ctx: &mut Context) {
        let path = format!("/org/freedesktop/login1/user/_{}", accounts::uid());
        let args = vec![Value::Str("org.freedesktop.login1.User".into()), Value::Str("Display".into())];
        self.call(ctx, LOGIN1, &path, PROPS, "Get", args, Wait::Session);
    }

    fn reply(&mut self, a: Wait, m: &Message, ctx: &mut Context) {
        match a {
            Wait::Session => {
                // Display = (so) : identifiant de session, chemin.
                let session = match m.arguments().first().map(values::nu) {
                    Some(Value::Struct(c)) => c.first().and_then(text).unwrap_or("").to_string(),
                    _ => String::new(),
                };
                if session.is_empty() && self.session.is_none() {
                    return eprintln!("coquille: password: no graphical session at login1: agent NOT registered");
                }
                match polkit::registration(self.session.as_deref(), &session) {
                    polkit::Registration::Keep => return,
                    polkit::Registration::Register => {}
                    polkit::Registration::Replace(old) => {
                        eprintln!("coquille: password: graphical session changed ({old} ⇒ {session}): new registration");
                        let args = vec![subject_session(old), Value::Str(polkit::PATH_AGENT.into())];
                        self.call(ctx, polkit::AUTHORITY, polkit::PATH_AUTHORITY, polkit::IFACE_AUTHORITY, "UnregisterAuthenticationAgent", args, Wait::Unregistration);
                    }
                }
                let args = vec![subject_session(&session), Value::Str(polkit::language_announced(crate::i18n::current_code()).into()), Value::Str(polkit::PATH_AGENT.into())];
                eprintln!("coquille: password: registering for session {session}");
                self.session = Some(session);
                self.call(ctx, polkit::AUTHORITY, polkit::PATH_AUTHORITY, polkit::IFACE_AUTHORITY, "RegisterAuthenticationAgent", args, Wait::Recording);
            }
            Wait::Recording => eprintln!("coquille: password: polkit agent registered"),
            Wait::Unregistration => {}
        }
    }

    // ------------------------------------------------------------------ demande

    fn begin(&mut self, m: &Message, ctx: &mut Context) -> Option<Message> {
        if self.request.is_some() {
            return m.error(polkit::ERROR_FAILURE, "a password request is already open").ok();
        }
        let a = m.arguments();
        let action = a.first().and_then(text).unwrap_or("");
        // polkitd only passes `polkit.caller-pid` and `polkit.subject-pid` (measured on 29/11/2026): the command is read
        // in the requester's /proc, to SHOW it only (nothing is decided on it). pkexec is the caller
        // (`caller-pid`); the subject is its PARENT.
        let command = ["polkit.caller-pid", "polkit.subject-pid"].iter().find_map(|key| {
            let pid = a.get(3).and_then(|d| field(d, key)).and_then(text)?;
            polkit::command_pkexec(&std::fs::read(format!("/proc/{pid}/cmdline")).ok()?)
        });
        let message = polkit::message_a_show(action, a.get(1).and_then(text).unwrap_or(""), command.as_deref());
        let cookie = a.get(4).and_then(text).unwrap_or("").to_string();
        let proposed: Vec<u32> = match a.get(5).map(values::nu) {
            Some(Value::Array(_, l)) => l
                .iter()
                .filter_map(|i| match i {
                    Value::Struct(c) if c.first().and_then(text) == Some("unix-user") => c.get(1).and_then(|d| field(d, "uid")).and_then(integer),
                    _ => None,
                })
                .collect(),
            _ => Vec::new(),
        };
        let Some(uid) = polkit::choose_count(&proposed, accounts::uid()) else {
            return m.error(polkit::ERROR_FAILURE, "no account offered").ok();
        };
        let Some(count) = accounts::name_of(uid) else {
            return m.error(polkit::ERROR_FAILURE, "account unknown to the account database").ok();
        };
        if cookie.is_empty() {
            return m.error(polkit::ERROR_FAILURE, "request without a cookie").ok();
        }
        eprintln!("coquille: password: request « {} » for {count}", a.first().and_then(text).unwrap_or(""));
        ctx.defer_reply();
        self.request = Some(Request { call: m.clone(), cookie, count: count.clone() });
        if let Err(e) = self.open(&message, &count, uid, ctx) {
            eprintln!("coquille: password: window: {e}");
            self.finish(Err(polkit::ERROR_FAILURE), ctx);
            return None;
        }
        self.session(ctx);
        None
    }

    fn open(&mut self, message: &str, count: &str, uid: u32, ctx: &mut Context) -> Result<(), String> {
        let ui = ctx.create_window(spec(), Password::new)?;
        let id = ui.id();
        ui.global::<Targets>().on_note(coquille_foundation::targets::callback("coquille-motdepasse", id));
        ui.on_validate(ctx.sender().callback(Msg::Validate));
        ui.on_cancel(ctx.sender().callback(Msg::Cancel));
        ui.set_message(message.into());
        ui.set_count(if uid == 0 { trf!("Administrator account: {}", count) } else { trf!("Account: {}", count) }.into());
        ui.set_busy(true);
        ctx.show(id)?;
        self.ui = Some((id, ui));
        Ok(())
    }

    /// Opens a session with polkit's helper: account then cookie, one line each.
    fn session(&mut self, ctx: &mut Context) {
        self.close_helper(ctx);
        let Some(d) = &self.request else { return };
        let r = UnixStream::connect(polkit::SOCKET_HELPER).and_then(|mut s| {
            s.write_all(format!("{}\n{}\n", d.count, d.cookie).as_bytes())?;
            s.set_nonblocking(true)?;
            Ok(s)
        });
        let r = r.map_err(|e| format!("polkit helper ({}): {e}", polkit::SOCKET_HELPER)).and_then(|s| {
            let copy = s.try_clone().map_err(|e| format!("socket copy: {e}"))?;
            ctx.watch_fd(copy.into(), TOKEN_HELPER)?;
            Ok(s)
        });
        match r {
            Ok(s) => self.helper = Some(s),
            Err(e) => {
                eprintln!("coquille: password: {e}");
                self.say(tr!("The system's password service is not responding."));
                self.finish(Err(polkit::ERROR_FAILURE), ctx);
            }
        }
    }

    fn close_helper(&mut self, ctx: &mut Context) {
        if self.helper.take().is_some() {
            ctx.forget_fd(TOKEN_HELPER);
        }
        self.buffer.clear();
        self.question = false;
        if self.request.is_none() {
            self.send_en_wait = false;
        }
    }

    fn read_helper(&mut self, ctx: &mut Context) {
        let end = self.helper.as_mut().is_some_and(|s| crate::output::read_ready(s, &mut self.buffer));
        for l in polkit::lines_complete(&mut self.buffer) {
            match polkit::read_line(&l) {
                Some(Line::Question { text, visible }) => {
                    self.question = true;
                    if let Some((_, ui)) = &self.ui {
                        ui.set_prompt(polkit::label_question(&text).into());
                        ui.set_visible_pwd(visible);
                        ui.set_busy(false);
                    }
                    if std::mem::take(&mut self.send_en_wait) {
                        self.validate(ctx);
                    }
                }
                Some(Line::Error(t)) | Some(Line::Info(t)) => self.say(&polkit::phrase_pam(&t)),
                Some(Line::Succeeded) => {
                    eprintln!("coquille: password: authentication succeeded");
                    return self.finish(Ok(()), ctx);
                }
                Some(Line::Failure) => {
                    // Password refused: said, then a NEW session (same cookie, valid until the answer).
                    eprintln!("coquille: password: refused by the system");
                    self.say(tr!("Incorrect password."));
                    return self.session(ctx);
                }
                None => {}
            }
        }
        if end {
            eprintln!("coquille: password: the polkit helper stopped without a reply");
            self.say(tr!("The password service stopped: try again."));
            self.session(ctx);
        }
    }

    fn validate(&mut self, ctx: &mut Context) {
        let Some((_, ui)) = &self.ui else { return };
        if !self.question {
            self.send_en_wait = true;
            ui.set_busy(true);
            return;
        }
        let mut bytes = ui.get_pwd().as_bytes().to_vec();
        bytes.push(b'\n');
        ui.set_pwd("".into());
        ui.set_busy(true);
        ui.set_error("".into());
        let written = self.helper.as_mut().map(|s| s.write_all(&bytes));
        // 🛑 Buffer zeroed before being released: the password does not linger in freed memory.
        bytes.iter_mut().for_each(|o| *o = 0);
        std::hint::black_box(&bytes);
        self.question = false;
        if !matches!(written, Some(Ok(()))) {
            eprintln!("coquille: password: sending to the helper impossible");
            self.session(ctx);
        }
    }

    fn say(&self, t: &str) {
        if let Some((_, ui)) = &self.ui {
            ui.set_error(t.into());
            ui.set_busy(false);
        }
    }

    /// End of the request: answer to polkitd (empty = authenticated, otherwise the named error), helper closed, window
    /// DESTROYED (component dropped BEFORE), memory released.
    fn finish(&mut self, r: Result<(), &str>, ctx: &mut Context) {
        self.close_helper(ctx);
        if let Some(d) = self.request.take() {
            let rep = match r {
                Ok(()) => d.call.reply(),
                Err(name) => d.call.error(name, if name == polkit::ERROR_CANCELLED { "cancelled by the user" } else { "agent failure" }),
            };
            if let Err(e) = rep.and_then(|m| ctx.dbus(WhichBus::System)?.send(&m)) {
                eprintln!("coquille: password: reply to polkit: {e}");
            }
        }
        // Nothing at rest: dropping the `Win` destroys the window at the end of the turn (src/bridge/mod.rs).
        self.ui = None;
    }
}

impl Piece for PiecePassword {
    fn name(&self) -> NamePiece {
        NamePiece::Password
    }

    fn start(&mut self, ctx: &mut Context) -> Result<(), String> {
        // polkitd restarted (update): it forgets the agents ⇒ we register again on its return.
        let r = "type='signal',sender='org.freedesktop.DBus',member='NameOwnerChanged',arg0='org.freedesktop.PolicyKit1'";
        ctx.dbus(WhichBus::System)?.add_rule(r)?;
        // Session restarted (the service survives): login1 announces the new one and the old one leaving ⇒ Display read again.
        for member in ["SessionNew", "SessionRemoved"] {
            let r = format!("type='signal',sender='{LOGIN1}',interface='org.freedesktop.login1.Manager',member='{member}'");
            ctx.dbus(WhichBus::System)?.add_rule(&r)?;
        }
        self.save(ctx);
        Ok(())
    }

    fn event(&mut self, ev: &Event, ctx: &mut Context) {
        match ev {
            Event::MessageDBus { bus: WhichBus::System, message } => match self.waits.answer(message) {
                Some((a, Ok(m))) => self.reply(a, m, ctx),
                Some((_, Err((name, text)))) => eprintln!("coquille: password: {name}: {text}"),
                None => match message.genre() {
                GenreMessage::Signal if message.member().as_deref() == Some("NameOwnerChanged") => {
                    let a = message.arguments();
                    let new = a.get(2).and_then(|v| v.string()).unwrap_or("");
                    if a.first().and_then(|v| v.string()) == Some(polkit::AUTHORITY) && !new.is_empty() {
                        eprintln!("coquille: password: polkitd restarted: new registration");
                        self.session = None;
                        self.save(ctx);
                    }
                }
                GenreMessage::Signal if matches!(message.member().as_deref(), Some("SessionNew" | "SessionRemoved")) => self.save(ctx),
                _ => {}
                },
            },
            Event::Fd { token: TOKEN_HELPER } => self.read_helper(ctx),
            Event::Internal(b) => match b.downcast_ref::<Msg>() {
                Some(Msg::Validate) => self.validate(ctx),
                Some(Msg::Cancel) => self.finish(Err(polkit::ERROR_CANCELLED), ctx),
                None => {}
            },
            // Super+Q: the window is already hidden by the core ⇒ request cancelled (polkitd must never wait).
            Event::WindowClosed(id) if self.ui.as_ref().is_some_and(|(i, _)| i == id) => self.finish(Err(polkit::ERROR_CANCELLED), ctx),
            Event::CollectTargets => {
                if let Some((id, ui)) = &self.ui {
                    coquille_foundation::collect_targets!(ctx, *id, ui);
                }
            }
            _ => {}
        }
    }

    fn subscriptions(&self) -> Subscriptions {
        Subscriptions { calls: &[WhichBus::System], ..Default::default() }
    }

    fn call_dbus(&mut self, _bus: WhichBus, m: &Message, ctx: &mut Context) -> Option<Message> {
        if m.path().as_deref() != Some(polkit::PATH_AGENT) || m.interface().as_deref() != Some(polkit::IFACE_AGENT) {
            return None;
        }
        match m.member().as_deref() {
            Some("BeginAuthentication") => self.begin(m, ctx),
            Some("CancelAuthentication") => {
                let cookie = m.arguments().first().and_then(text).unwrap_or("").to_string();
                if self.request.as_ref().is_some_and(|d| d.cookie == cookie) {
                    eprintln!("coquille: password: request cancelled by polkitd");
                    self.finish(Err(polkit::ERROR_CANCELLED), ctx);
                }
                m.reply().ok()
            }
            _ => m.error("org.freedesktop.DBus.Error.UnknownMethod", "method unknown to the agent").ok(),
        }
    }
}

#[cfg(test)]
mod tests {
    /// EXACT leak judge of every window this piece creates (16/12/2026, src/preview_memory.rs): opened and closed
    /// again and again, each one gives back every block, to the block. Guard `every_window_judged_without_leak`.
    #[test]
    fn every_window_of_the_piece_leaks_nothing() {
        crate::preview_memory::window_without_leak("Password", crate::Password::new, |_| ());
    }

    /// 🛑 The password window is SQUARE (18/12/2026, operator: « the little eye… nothing cut »): every element inside,
    /// none over another, the eye's glyph whole, with a long message, an error and the eye in both states. Same
    /// software rendering as the bridge; `APERCU=<folder>` writes the two images.
    #[test]
    fn the_window_is_square_eye_included() {
        use slint::platform::software_renderer::MinimalSoftwareWindow;
        use slint::ComponentHandle as _;
        use std::rc::Rc;
        let last = Rc::new(std::cell::RefCell::new(None::<Rc<MinimalSoftwareWindow>>));
        slint::platform::set_platform(Box::new(crate::bridge::ShellPlatform { last: last.clone() })).expect("platform");
        let ui = crate::Password::new().expect("component");
        let window = last.borrow_mut().take().expect("window");
        let (l, h) = (super::WIDTH, super::HEIGHT);
        window.set_size(slint::PhysicalSize::new(l, h));
        ui.show().expect("show");
        ui.set_message("An application wants to change the date, the time and the language of this computer for every account.".into());
        ui.set_error("Wrong password.".into());
        ui.set_pwd("secret".into());
        let reading = Rc::new(std::cell::RefCell::new(Vec::<crate::preview_memory::Seen>::new()));
        let r = reading.clone();
        ui.global::<crate::Targets>().on_note(move |name, _genre, _active, x, y, w, ht| r.borrow_mut().push((name.to_string(), x, y, w, ht)));
        let g = ui.global::<crate::Targets>();
        let collect = || {
            reading.borrow_mut().clear();
            g.set_request(g.get_request() + 1);
            slint::platform::update_timers_and_animations();
            let seen = reading.borrow().clone();
            assert!(seen.len() >= 3, "password window: targets missing: {:?}", seen.iter().map(|v| &v.0).collect::<Vec<_>>());
            seen
        };
        for visible in [false, true] {
            ui.set_visible_pwd(visible);
            let name = if visible { "motdepasse-oeil-ouvert" } else { "motdepasse-oeil-ferme" };
            let faults = crate::preview_memory::judge_window(&window, l, h, true, name, &collect);
            assert!(faults.is_empty(), "password window (eye shown {visible}): {faults:#?}");
        }
    }
}
