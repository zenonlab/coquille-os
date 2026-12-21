//! Settings > Private network > Proxy (OS gap 9/21): the piece above the PURE model `proxy.rs`.
//! 🛑 Nothing at rest: state read on ENTERING the section (`gsettings list-recursively`, a process that ends); nothing
//!    runs afterwards, proxy on or not.
//! 🛑 An action applies EVERYWHERE, in the same turn (otherwise part of the applications ignores the proxy silently):
//!    1. dconf (`dconf load`, one write): GLib applications, live, kept by dconf;
//!    2. Hyprland (`set_hypr`, key `proxy`): applications started by a shortcut, kept and read again at startup, then
//!       imported into systemd by hyprland.lua (`import-environment`);
//!    3. systemd (`systemctl --user set-environment`): services started afterwards, the shell restarted included;
//!    4. the shell (`set_env_launched`): applications started by the dock, the launcher, a notification.

use coquille_foundation::{failure, n_, tr, trf};
use super::{PieceSettings, proxy as px};
use crate::piece::Context;
use crate::output::Output;

pub const TOKEN_PROXY: u64 = 13;
const CAP_OUTPUT: usize = 16 * 1024;
/// Key of the line kept by the `settings_hypr` door.
const KEY_HYPR: &str = "proxy";

#[derive(Default)]
pub struct ProxyPiece {
    /// `None` = not read yet (switches inactive).
    pub state: Option<px::Proxy>,
    reading: Option<Output>,
    /// `dconf load` in progress (its exit code says whether the write took).
    writing: Option<u32>,
    pub message: String,
}

impl PieceSettings {
    pub(super) fn px_enter(&mut self, ctx: &mut Context) {
        self.px.message.clear();
        if self.px.reading.is_some() {
            return;
        }
        match Output::launch(ctx, &["gsettings", "list-recursively", px::SCHEMA], TOKEN_PROXY, CAP_OUTPUT) {
            Ok(l) => self.px.reading = Some(l),
            Err(e) => {
                eprintln!("coquille: settings: proxy: {e}");
                self.px.message = tr!("Proxy: settings unreadable.").into();
            }
        }
    }

    pub(super) fn px_empty(&mut self) {
        self.px.state = None;
        self.px.message.clear();
    }

    pub(super) fn px_fd(&mut self, ctx: &mut Context) {
        if self.px.reading.as_mut().is_some_and(|s| s.read()) {
            self.px_read(ctx);
        }
    }

    fn px_read(&mut self, ctx: &mut Context) {
        let Some(s) = self.px.reading.take() else { return };
        let p = px::read(&s.close(ctx));
        self.px.state = Some(p);
        self.px_fields();
        self.display();
    }

    /// `false` = not one of ours.
    pub(super) fn px_finished(&mut self, pid: u32, code: Option<i32>, ctx: &mut Context) -> bool {
        if self.px.writing == Some(pid) {
            self.px.writing = None;
            if code != Some(0) {
                eprintln!("coquille: settings: proxy: dconf load ended with {code:?}");
                self.px.message = tr!("Proxy: GTK apps settings not written (see the journal).").into();
            }
            return true;
        }
        if self.px.reading.as_ref().is_some_and(|s| s.pid == pid) {
            if let Some(s) = self.px.reading.as_mut() {
                s.read();
            }
            self.px_read(ctx);
            return true;
        }
        false
    }

    pub(super) fn px_display(&self) {
        let Some(u) = &self.ui else { return };
        let p = self.px.state.as_ref();
        u.set_px_known(p.is_some());
        u.set_px_manual(p.is_some_and(|p| p.mode == px::Mode::Manual));
        u.set_px_script_active(p.is_some_and(|p| p.mode == px::Mode::Script));
        u.set_px_state(p.map_or_else(|| tr!("Reading…").to_string(), px::state).into());
        u.set_px_message(self.px.message.as_str().into());
    }

    /// Fields set from the state read. 🛑 Only on reading, NEVER in `display` (it would overwrite the typing).
    fn px_fields(&self) {
        let (Some(u), Some(p)) = (&self.ui, &self.px.state) else { return };
        u.set_px_host(p.host.as_str().into());
        u.set_px_port(if p.port == 0 { String::new() } else { p.port.to_string() }.into());
        u.set_px_exceptions(p.exceptions.join(", ").into());
        u.set_px_script(p.script.as_str().into());
    }

    /// « Proxy server » or « Configuration script » switch: toggles with the typed fields, then applies
    /// everywhere. Named refusal ⇒ nothing applied.
    pub(super) fn px_toggle(&mut self, target: px::Mode, ctx: &mut Context) {
        let (Some(current), Some(u)) = (self.px.state.clone(), &self.ui) else { return };
        let (h, p, e, s) = (u.get_px_host(), u.get_px_port(), u.get_px_exceptions(), u.get_px_script());
        let n = match px::toggle(&current, target, &h, &p, &e, &s) {
            Ok(n) => n,
            Err(e) => {
                self.px.message = trf!("Proxy: {}.", e);
                return self.display();
            }
        };
        self.px.message.clear();
        if let Err(e) = self.px_apply(&n, ctx) {
            self.px.message = failure("settings", n_!("The proxy could not be applied."), &e).into();
        }
        self.px.state = Some(n);
        self.px_fields();
        self.display();
    }

    fn px_apply(&mut self, n: &px::Proxy, ctx: &mut Context) -> Result<(), String> {
        let env = px::env(n);
        ctx.set_env_launched(env.iter().map(|(k, v)| (k.to_string(), v.clone())).collect());
        let mut argv = vec!["systemctl".to_string(), "--user".into(), "set-environment".into()];
        argv.extend(env.iter().map(|(k, v)| format!("{k}={v}")));
        ctx.launch(&argv.iter().map(String::as_str).collect::<Vec<_>>())?;
        ctx.set_hypr(KEY_HYPR, &px::lua(n)?)?;
        self.px.writing = Some(ctx.launch_text(&["dconf", "load", px::PATH_DCONF], &px::dconf(n))?);
        Ok(())
    }
}
