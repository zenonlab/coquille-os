//! Settings > Devices, Mouse and keyboard, window look, sleep, date: read again on entry, written through the core doors.

use super::*;

/// What the login screen types with (locale1).
#[derive(Default)]
pub(super) struct Login {
    pub layout: String,
    pub model: String,
}

impl PieceSettings {
    /// Reads all the hardware (sysfs) and puts it in lines. Called at entry and at each kernel message.
    pub(super) fn reread_hardware(&mut self) {
        self.hardware = crate::hardware::list(std::path::Path::new("/"));
        let l = peripherals::lines(&self.hardware);
        self.models.peripherals.set_vec(
            l.into_iter()
                .map(|x| LinePeripheral { header: x.header, title: x.title.into(), detail: x.detail.into(), alert: x.alert })
                .collect::<Vec<_>>(),
        );
        if let Some(ui) = &self.ui {
            ui.set_peripherals_summary(peripherals::summary(&self.hardware).into());
        }
        eprintln!("coquille: settings: {} device(s) read", self.hardware.len());
    }

    /// Mouse and keyboard: a CHANGED value is applied (hyprctl eval) then kept (door reglages_hypr), the
    /// same Lua line for both. Unchanged (slider moving within the same step): nothing, no process started.
    /// Sleep delays changed: WHOLE config rewritten (atomic) then hypridle restarted (it never reads its
    /// config again by itself: no signal nor option for that, `hypridle --help` read on 29/11).
    pub(super) fn set_sleep(&mut self, v: power::Sleep, ctx: &mut Context) {
        if v == self.power.sleep {
            return;
        }
        let c = path_hypridle();
        if let Some(d) = c.parent() {
            let _ = std::fs::create_dir_all(d);
        }
        if let Err(e) = crate::files::write_atomic(&c, power::conf_hypridle(&v).as_bytes()) {
            self.say(failure("settings", n_!("The sleep setting could not be saved."), &e));
            return;
        }
        if let Err(e) = ctx.launch(&["systemctl", "--user", "restart", "hypridle.service"]) {
            self.say(failure("settings", n_!("The sleep setting could not be applied."), &e));
        }
        eprintln!("coquille: settings: sleep: lock {} s, screens {} s, sleep {} s", v.lock, v.screen, v.sleep);
        self.power.sleep = v;
        self.display();
    }

    pub(super) fn reread_date(&mut self, ctx: &mut Context) {
        self.get_all(ctx, date::TD, date::PATH_TD, date::TD, Wait::TdProps);
        self.get_all(ctx, date::LC, date::PATH_LC, date::LC, Wait::LcProps);
    }

    pub(super) fn set_input(&mut self, s: input::Input, ctx: &mut Context) {
        if s == self.input {
            return;
        }
        let Some(lua) = input::lua_chosen(&self.input, &s, crate::settings_hypr::get(input::KEY).as_deref()) else { return };
        if let Err(e) = ctx.set_hypr(input::KEY, &lua) {
            self.say(failure("settings", n_!("The mouse and keyboard setting could not be applied."), &e));
            return;
        }
        eprintln!("coquille: settings: mouse and keyboard kept: {}", lua.text());
        if let Some(c) = s.layout.as_ref().filter(|_| s.layout != self.input.layout) {
            let (layout, variant, _) = c.xkb();
            self.acc_keyboard_layout(&layout, &variant, ctx);
        }
        self.input = input::Input { system_options: input::options(&s), ..s };
        self.display();
    }

    /// A layout of the system's list; one XKB cannot build is refused, one without Latin letters keeps US beside it.
    pub(super) fn choose_layout(&mut self, id: &str, ctx: &mut Context) {
        if !self.layouts.iter().any(|l| l.id == id) {
            return;
        }
        let (code, variant) = layouts::split(id);
        let Some(latin) = crate::bridge::keyboard::types_latin(code, variant) else {
            self.say(failure("settings", n_!("This keyboard layout cannot be used."), &id));
            return;
        };
        self.layout_search.clear();
        self.set_input(input::Input { layout: Some(layouts::Chosen { id: id.into(), latin }), ..self.input.clone() }, ctx);
        self.display();
    }

    /// The layout in use, for the login screen too (locale1, administrator password): its own files, read by
    /// /usr/lib/coquille/pc.lua. The console keymap follows (`convert`).
    pub(super) fn layout_at_login(&mut self, ctx: &mut Context) {
        let id = input::layout_shown(&self.input);
        let (code, variant) = layouts::split(id);
        let Some(latin) = crate::bridge::keyboard::types_latin(code, variant) else { return };
        let chosen = layouts::Chosen { id: id.into(), latin };
        let (layout, variant, _) = chosen.xkb();
        let options = input::options(&input::Input { layout: Some(chosen), ..self.input.clone() });
        let words = [layout, self.login.model.clone(), variant, options].map(Value::Str);
        let args = words.into_iter().chain([Value::Boolean(true), Value::Boolean(true)]).collect();
        self.call(ctx, date::LC, date::PATH_LC, date::LC, "SetX11Keyboard", args, Wait::Date(n_!("Login screen keyboard")));
    }

    /// Window corners, gaps, border: a CHANGED value is applied then kept through the door `set_hypr` (one Lua
    /// line, key `window_look::KEY`). Unchanged (slider within the same pixel): nothing started.
    pub(super) fn set_look(&mut self, l: window_look::Look, ctx: &mut Context) {
        if l == self.look {
            return;
        }
        let Some(lua) = window_look::lua_chosen(&self.look, &l, crate::settings_hypr::get(window_look::KEY).as_deref()) else { return };
        if let Err(e) = ctx.set_hypr(window_look::KEY, &lua) {
            self.say(failure("settings", n_!("The window look setting could not be applied."), &e));
            return;
        }
        eprintln!("coquille: settings: window look kept: {}", lua.text());
        self.look = l;
        self.display();
    }

    /// Section left or panel closed: kernel listening closed, list emptied (nothing at rest).
    pub(super) fn release_hardware(&mut self, ctx: &mut Context) {
        if self.listening_hardware.take().is_some() {
            ctx.forget_fd(TOKEN_HARDWARE);
        }
        self.hardware = Vec::new();
        self.models.peripherals.set_vec(Vec::new());
    }
}
