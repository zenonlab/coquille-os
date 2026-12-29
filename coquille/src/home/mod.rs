//! Piece « accueil » (feature 15, 30/11/2026): the LOGIN SCREEN. SEPARATE program (`coquille accueil`, a
//! single piece), started by greetd under the `greeter` account in a minimal Hyprland (`home.lua`), never in the
//! desktop. greetd contract: `greetd.rs` (greetd-ipc(7) of the official package).
//! - The core's human accounts (`accounts::humans_of_system`); arrows if several.
//! - « Sign in »: `create_session(login)`; SECRET question ⇒ the password; VISIBLE question ⇒ the login;
//!   PAM info or error ⇒ said, empty answer. `success` ⇒ `start_session` of the INSTALLED session
//!   (`/usr/share/wayland-sessions`, `greetd::session`); `success` ⇒ the program QUITS (`ctx.quit`) and
//!   accueil.lua closes the compositor: greetd starts the real session. Nothing stays in memory after login.
//! - Refusal ⇒ « Incorrect password. », `cancel_session`, start again.
//! - 🛑 Password NEVER logged; buffer zeroed after sending (like the motdepasse piece).

pub mod greetd;
mod ui;

use coquille_foundation::tr;
use coquille_foundation::*;
pub use coquille_home_ui::{Home, Targets};
#[allow(unused_imports)]
use slint::{ComponentHandle as _, Global as _};

use std::io::Write;
use std::os::unix::net::UnixStream;

use crate::accounts::Count;
use crate::piece::prelude::*;
use crate::bridge::spec::SpecWindow;
use greetd::{Question, Reply, Request};

pub const WIDTH: u32 = 440;
/// 🛑 Must CONTAIN the page (≈ 420 px computed): at 380 px, « Sign in » went out of the window, invisible and
/// inactivable (parcours 51 rouge, 01/12).
pub const HEIGHT: u32 = 460;
const TOKEN_GREETD: u64 = 1;
const SESSIONS: &str = "/usr/share/wayland-sessions";

pub fn spec() -> SpecWindow {
    SpecWindow { gives_way: false, ..SpecWindow::fixed("coquille-accueil", tr!("Sign in"), WIDTH, HEIGHT) }
}

#[derive(Clone)]
enum Msg {
    Validate,
    Cancel,
    Count(i32),
    TurnOff,
    Restart,
}

/// Where the conversation with greetd stands (one request at a time: greetd answers each). `None` = free.
#[derive(Clone, Copy, PartialEq, Debug)]
enum Step {
    Authentication,
    Startup,
    Cancellation,
}

#[derive(Default)]
pub struct PieceHome {
    ui: Option<(IdSurface, Win<Home>)>,
    accounts: Vec<Count>,
    chosen: usize,
    greetd: Option<UnixStream>,
    buffer: Vec<u8>,
    step: Option<Step>,
    /// Password taken from the field at « Sign in », sent to the secret question then zeroed.
    secret: Vec<u8>,
}

/// Did the last desktop of this boot die before its shell (`greetd::previous_died`, marks of share::session_marks)?
fn backup() -> bool {
    let date = |p: &str| std::fs::metadata(p).and_then(|m| m.modified()).ok();
    greetd::previous_died(date(coquille_foundation::share::session_marks::ATTEMPT), date(coquille_foundation::share::session_marks::REACHED))
}

/// Command of the installed session (`.desktop` files read on demand); `backup` skips Hyprland.
fn command_session(backup: bool) -> Option<Vec<String>> {
    let files: Vec<(String, String)> = std::fs::read_dir(SESSIONS)
        .ok()?
        .flatten()
        .filter(|e| e.path().extension().is_some_and(|x| x == "desktop"))
        .filter_map(|e| Some((e.file_name().to_string_lossy().into_owned(), std::fs::read_to_string(e.path()).ok()?)))
        .collect();
    greetd::session(&files, &apps::inside_the_path, backup)
}

impl PieceHome {
    fn erase_secret(&mut self) {
        self.secret.iter_mut().for_each(|o| *o = 0);
        std::hint::black_box(&self.secret);
        self.secret.clear();
    }

    fn display(&self) {
        let Some((_, ui)) = &self.ui else { return };
        let c = self.accounts.get(self.chosen);
        ui.set_name(c.map(|c| c.name.clone()).unwrap_or_else(|| tr!("No account").into()).into());
        ui.set_login(c.map(|c| c.login.clone()).unwrap_or_default().into());
        ui.set_several(self.accounts.len() > 1);
        ui.set_hour(hour::now().0.into());
    }

    fn say(&self, t: &str) {
        if let Some((_, ui)) = &self.ui {
            ui.set_error(t.into());
            ui.set_busy(false);
        }
    }

    fn send(&mut self, r: &Request, ctx: &mut Context) -> bool {
        if self.greetd.is_none() {
            let Some(path) = std::env::var_os("GREETD_SOCK") else {
                eprintln!("coquille: greeter: GREETD_SOCK missing (started outside greetd)");
                self.say(tr!("The login service is not responding."));
                return false;
            };
            let r = UnixStream::connect(&path).and_then(|s| {
                s.set_nonblocking(true)?;
                Ok(s)
            });
            let r = r.map_err(|e| format!("greetd ({}): {e}", path.to_string_lossy())).and_then(|s| {
                ctx.watch_fd(s.try_clone().map_err(|e| format!("socket copy: {e}"))?.into(), TOKEN_GREETD)?;
                Ok(s)
            });
            match r {
                Ok(s) => self.greetd = Some(s),
                Err(e) => {
                    eprintln!("coquille: greeter: {e}");
                    self.say(tr!("The login service is not responding."));
                    return false;
                }
            }
        }
        let mut frame = greetd::frame(r);
        let ok = self.greetd.as_mut().is_some_and(|s| s.write_all(&frame).is_ok());
        frame.iter_mut().for_each(|o| *o = 0);
        std::hint::black_box(&frame);
        if !ok {
            eprintln!("coquille: greeter: sending to greetd impossible");
            self.close(ctx);
            self.say(tr!("The login service is not responding."));
        }
        ok
    }

    fn close(&mut self, ctx: &mut Context) {
        if self.greetd.take().is_some() {
            ctx.forget_fd(TOKEN_GREETD);
        }
        self.buffer.clear();
        self.step = None;
        self.erase_secret();
    }

    fn validate(&mut self, ctx: &mut Context) {
        let Some(login) = self.accounts.get(self.chosen).map(|c| c.login.clone()) else { return };
        if self.step.is_some() || self.ui.is_none() {
            return;
        }
        self.erase_secret();
        let Some((_, ui)) = &self.ui else { return };
        self.secret = ui.get_pwd().as_bytes().to_vec();
        ui.set_pwd("".into());
        ui.set_error("".into());
        ui.set_busy(true);
        eprintln!("coquille: greeter: login of {login}");
        if self.send(&Request::Create(login), ctx) {
            self.step = Some(Step::Authentication);
        } else {
            self.erase_secret();
        }
    }

    fn cancel(&mut self, ctx: &mut Context) {
        if let Some((_, ui)) = &self.ui {
            ui.set_pwd("".into());
        }
        self.erase_secret();
        if matches!(self.step, Some(Step::Authentication)) && self.send(&Request::Cancel, ctx) {
            self.step = Some(Step::Cancellation);
        }
    }

    fn read(&mut self, ctx: &mut Context) {
        let end = self.greetd.as_mut().is_some_and(|s| crate::output::read_ready(s, &mut self.buffer));
        while let Some(r) = greetd::extract(&mut self.buffer) {
            match r {
                Ok(rep) => self.reply(rep, ctx),
                Err(e) => eprintln!("coquille: greeter: {e}"),
            }
        }
        if end {
            eprintln!("coquille: greeter: greetd closed the connection");
            self.close(ctx);
            self.say(tr!("The login service stopped: try again."));
        }
    }

    fn reply(&mut self, rep: Reply, ctx: &mut Context) {
        let step = self.step;
        match (step, rep) {
            (Some(Step::Authentication), Reply::Question(q, text)) => {
                let send = match q {
                    Question::Secret => Some(String::from_utf8_lossy(&self.secret).into_owned()),
                    Question::Visible => self.accounts.get(self.chosen).map(|c| c.login.clone()),
                    Question::Info | Question::Error => {
                        eprintln!("coquille: greeter: message from the system: {text}");
                        None
                    }
                };
                let secret = matches!(q, Question::Secret);
                self.send(&Request::Answer(send), ctx);
                if secret {
                    self.erase_secret();
                }
            }
            (Some(Step::Authentication), Reply::Success) => {
                let Some(cmd) = command_session(backup()) else {
                    eprintln!("coquille: greeter: no session in {SESSIONS}");
                    self.say(tr!("No desktop installed."));
                    if self.send(&Request::Cancel, ctx) {
                        self.step = Some(Step::Cancellation);
                    }
                    return;
                };
                eprintln!("coquille: greeter: authentication succeeded, session {}", cmd.join(" "));
                // The attempt is dated BEFORE the start: a desktop that dies before its shell leaves it newer than REACHED.
                if let Err(e) = std::fs::write(coquille_foundation::share::session_marks::ATTEMPT, cmd.join(" ")) {
                    eprintln!("coquille: greeter: {} not written: {e}", coquille_foundation::share::session_marks::ATTEMPT);
                }
                if self.send(&Request::Start(cmd), ctx) {
                    self.step = Some(Step::Startup);
                }
            }
            (Some(Step::Startup), Reply::Success) => {
                eprintln!("coquille: greeter: session started, the greeter closes");
                self.close(ctx);
                let Err(e) = ctx.quit(0);
                eprintln!("coquille: greeter: {e}");
            }
            (Some(Step::Cancellation), _) => {
                self.step = None;
                if let Some((_, ui)) = &self.ui {
                    ui.set_busy(false);
                }
            }
            (_, Reply::Error { refusal, description }) => {
                eprintln!("coquille: greeter: greetd refusal ({}): {description}", if refusal { "authentication" } else { "error" });
                self.erase_secret();
                self.say(if refusal { tr!("Incorrect password.") } else { tr!("Login failed.") });
                if self.send(&Request::Cancel, ctx) {
                    self.step = Some(Step::Cancellation);
                    if let Some((_, ui)) = &self.ui {
                        ui.set_busy(true);
                    }
                }
            }
            (e, r) => eprintln!("coquille: greeter: unexpected reply {r:?} at step {e:?}"),
        }
    }
}

impl Piece for PieceHome {
    fn name(&self) -> NamePiece {
        NamePiece::Home
    }

    fn subscriptions(&self) -> Subscriptions {
        Subscriptions { minute: true, ..Default::default() }
    }

    fn start(&mut self, ctx: &mut Context) -> Result<(), String> {
        self.accounts = accounts::humans_of_system();
        eprintln!("coquille: greeter: {} account(s): {}", self.accounts.len(), self.accounts.iter().map(|c| c.login.as_str()).collect::<Vec<_>>().join(" "));
        let ui = ctx.create_window(spec(), Home::new)?;
        let id = ui.id();
        ui.global::<Targets>().on_note(coquille_foundation::targets::callback("coquille-accueil", id));
        ui.on_validate(ctx.sender().callback(Msg::Validate));
        ui.on_cancel(ctx.sender().callback(Msg::Cancel));
        let e = ctx.sender();
        ui.on_count(move |d| {
            eprintln!("coquille: greeter: account click {d:+}");
            e.send(Msg::Count(d))
        });
        ui.on_turn_off(ctx.sender().callback(Msg::TurnOff));
        ui.on_restart(ctx.sender().callback(Msg::Restart));
        self.ui = Some((id, ui));
        // The graphical welcome EXISTS: accueil.sh (greetd's command) must not fall back to the text login.
        if let Err(e) = std::fs::write(coquille_foundation::share::session_marks::GREETER_SHOWN, b"") {
            eprintln!("coquille: greeter: {} not written: {e}", coquille_foundation::share::session_marks::GREETER_SHOWN);
        }
        self.display();
        if backup() {
            eprintln!("coquille: greeter: the last desktop session died before its shell: backup session");
            self.say(tr!("The desktop did not start last time: the backup desktop opens instead. Restart the computer to try again."));
        }
        ctx.show(id)
    }

    fn event(&mut self, ev: &Event, ctx: &mut Context) {
        match ev {
            Event::Fd { token: TOKEN_GREETD } => self.read(ctx),
            Event::Minute => self.display(),
            Event::Internal(b) => match b.downcast_ref::<Msg>() {
                Some(Msg::Validate) => self.validate(ctx),
                Some(Msg::Cancel) => self.cancel(ctx),
                Some(Msg::Count(d)) if self.step.is_none() && !self.accounts.is_empty() => {
                    let n = self.accounts.len() as i32;
                    self.chosen = (self.chosen as i32 + d).rem_euclid(n) as usize;
                    self.display();
                    eprintln!("coquille: greeter: account shown {}", self.accounts[self.chosen].login);
                }
                // Never a click ignored silently (red of 30/11: 4 « Next account » without effect or trace).
                Some(Msg::Count(_)) => eprintln!("coquille: greeter: next account ignored (step {:?}, {} account(s))", self.step, self.accounts.len()),
                Some(Msg::TurnOff) | Some(Msg::Restart) => {
                    let argv = if matches!(b.downcast_ref::<Msg>(), Some(Msg::TurnOff)) { share::power::TURN_OFF } else { share::power::RESTART };
                    if let Err(e) = ctx.launch(argv) {
                        eprintln!("coquille: greeter: {e}");
                        self.say(tr!("The computer cannot be shut down."));
                    }
                }
                _ => {}
            },
            Event::CollectTargets => {
                if let Some((id, ui)) = &self.ui {
                    coquille_foundation::collect_targets!(ctx, *id, ui);
                }
            }
            _ => {}
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::rc::Rc;

    /// 🛑 greetd's wrapper and the greeter share ONE mark: renamed on one side only, every login would fall back to
    /// the text screen (or a dead card would loop black again). The wrapper is greetd's command.
    #[test]
    fn greeter_fallback_reads_the_shown_mark() {
        let sh = include_str!("../../accueil.sh");
        let mark = coquille_foundation::share::session_marks::GREETER_SHOWN;
        assert!(sh.contains(&format!("marque={mark}\n")), "accueil.sh reads another mark than {mark}");
        assert!(sh.contains("[ -e \"$marque\" ] && exit"), "accueil.sh no longer trusts the mark");
        assert!(include_str!("../../greetd.toml").contains("command = \"/usr/lib/coquille/accueil.sh\""), "greetd does not start the wrapper");
    }

    /// 🛑 Every clickable element INSIDE the window (width AND height): at 380 px high, « Sign in » went out of
    /// the screen, invisible and not activatable (route 51 red, 01/12). Real rendering (same software rendering as the bridge).
    #[test]
    fn everything_fits_in_the_window() {
        use slint::platform::software_renderer::MinimalSoftwareWindow;
        let last = Rc::new(std::cell::RefCell::new(None::<Rc<MinimalSoftwareWindow>>));
        slint::platform::set_platform(Box::new(crate::bridge::ShellPlatform { last: last.clone() })).expect("plateforme");
        // 🛑 Slint's `@tr` texts go through OUR catalogue (pont::Traducteur, src/slint_tr.rs): 05/12/2026, without a
        // translator every screen stayed English under a French session (4 VM routes red). A test session (never the
        // process one, shared by the other tests) translates one text; the screen MUST say it.
        static FR: [crate::i18n::Compiled; 1] = [crate::i18n::Compiled {
            code: "fr",
            plural: "nplurals=2; plural=(n > 1);",
            entries: &[("Previous account", &["Compte précédent"])],
        }];
        let (session, _) = crate::i18n::Session::choose(|k| (k == "LANG").then(|| "fr_FR.UTF-8".to_string()), &FR);
        crate::bridge::translate_l_interface(Box::leak(Box::new(session)));
        let ui = Home::new().expect("composant");
        let window = last.borrow_mut().take().expect("window");
        let (l, h) = (WIDTH, HEIGHT);
        window.set_size(slint::PhysicalSize::new(l, h));
        ui.show().expect("montrer");
        ui.set_name("Élise Martin-Durand".into());
        ui.set_login("elise".into());
        ui.set_several(true);
        ui.set_hour("23:59".into());
        ui.set_error("Mot de passe incorrect.".into());
        let reading = Rc::new(std::cell::RefCell::new(Vec::<(String, f32, f32, f32, f32)>::new()));
        let r = reading.clone();
        ui.global::<Targets>().on_note(move |name, _genre, _active, x, y, lg, ht| r.borrow_mut().push((name.to_string(), x, y, lg, ht)));
        let g = ui.global::<Targets>();
        let collect = || {
            reading.borrow_mut().clear();
            g.set_request(g.get_request() + 1);
            slint::platform::update_timers_and_animations();
            reading.borrow().clone()
        };
        slint::platform::update_timers_and_animations();
        crate::preview_memory::render_rgb(&window, l, h);
        let seen = collect();
        // "Account: elise" = the account shown, readable by name (AI, route 51).
        // "Compte précédent" = the screen's `@tr("Previous account")` said by the catalogue, never the English source.
        for expected in ["Sign in", "Password", "Next account", "Compte précédent", "Account: elise", "Shut down", "Restart"] {
            assert!(seen.iter().any(|v| v.0 == expected), "« {expected} » missing from the survey: {:?}", seen.iter().map(|v| &v.0).collect::<Vec<_>>());
        }
        // The ONE render test of every window (preview_memory::judge_window, 18/12/2026): real and pseudo-language
        // texts, 1x and 2x; inside, no overlap, no cut glyph, no cut text. `APERCU=<folder>` ⇒ accueil-*.ppm.
        let faults = crate::preview_memory::judge_window(&window, l, h, true, "accueil", &collect);
        assert!(faults.is_empty(), "greeter layout: {faults:#?}");
    }

    /// EXACT leak judge of every window this piece creates (16/12/2026, src/preview_memory.rs): opened and closed
    /// again and again, each one gives back every block, to the block. Guard `every_window_judged_without_leak`.
    #[test]
    fn every_window_of_the_piece_leaks_nothing() {
        crate::preview_memory::window_without_leak("Home", crate::Home::new, |_| ());
    }
}
