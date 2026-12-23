//! Settings opened, a section entered, the window closed.
use super::*;

impl PieceSettings {
    /// Creates the window and plugs its interface (models kept by the piece, callbacks, AT-SPI targets). Called at
    /// opening only: nothing at rest.
    pub(super) fn create_window_settings(&mut self, ctx: &mut Context) -> Result<(), String> {
        let (id, ui) = PanelSettings::create(ctx, spec())?;
        // Targets: names and places collected ON REQUEST (contract in the core, targets.rs).
        ui.on_targets_note(coquille_foundation::targets::callback("coquille-reglages", id));
        self.models.plug(&ui);
        Self::plug_callbacks(&ui, ctx);
        self.id = Some(id);
        self.ui = Some(ui);
        self.display();
        Ok(())
    }

    pub(super) fn open(&mut self, s: Section, ctx: &mut Context) {
        if self.ui.is_none()
            && let Err(e) = self.create_window_settings(ctx)
        {
            self.say(failure("settings", n_!("The Settings window could not open."), &e));
            return;
        }
        let (Some(ui), Some(id)) = (&self.ui, self.id) else { return };
        ui.set_section(s.index());
        if let Err(e) = ctx.show(id) {
            self.say(failure("settings", n_!("The Settings window could not open."), &e));
        }
        self.enter(s, ctx);
    }

    pub(super) fn enter(&mut self, s: Section, ctx: &mut Context) {
        // The status line speaks of the section on screen: another one starts without it (23/12/2026: « Ethernet
        // unavailable » stayed under every section).
        if let Some(u) = &self.ui {
            u.set_status("".into());
        }
        // The window presents the group window that shows `s` (sidebar click or opening).
        if let (Some(u), Some(id)) = (&self.ui, self.id) {
            u.present(ctx, id, s.index());
        }
        // 🛑 Changing section ends the capture of a shortcut (otherwise the desktop would stay without shortcuts).
        self.keys_end_input(ctx);
        if s != Section::Power {
            self.ba_stop(ctx);
        }
        if s != Section::Peripherals {
            self.release_hardware(ctx);
        }
        match s {
            Section::Sound => {
                if let Some(u) = &self.ui {
                    u.set_sounds_active(crate::switches::Switch::Sounds.active());
                }
                self.connect_pw(ctx)
            }
            Section::Wifi => {
                if let Some(d) = self.nm_device.clone() {
                    self.call(ctx, NM, &d, wifi::IFACE_WITHOUT_THREAD, "RequestScan", vec![values::dict_sv(vec![])], Wait::Action("__recherche"));
                }
                self.pc_enter(ctx);
                self.pc_fields();
                // Ethernet: read again at each entry (nothing followed at rest).
                self.ethernet = None;
                self.call(ctx, NM, NM_PATH, NM, "GetDevices", vec![], Wait::EthernetDevices);
            }
            Section::Screens => {
                self.vei_enter();
                match screens_real(ctx) {
                    Ok(v) => self.screens = v.into_iter().map(view::ScreenChosen::from).collect(),
                    Err(e) => self.say(failure("settings", n_!("The displays could not be read."), &e)),
                }
                let guards = crate::settings_hypr::path().and_then(|c| std::fs::read_to_string(c).ok()).map(|t| crate::settings_hypr::read(&t)).unwrap_or_default();
                self.screen_main = screens::main_read(&guards, ctx.desktops_hypr().as_deref());
                // Brightness: ddcutil detect + backlight, then one reading per screen (once per session).
                self.brightness.probe(ctx, TOKEN_BRIGHTNESS);
            }
            Section::Background => {
                // Read at entry, never at rest: the REAL state of Hyprland (same rule as Mouse and keyboard).
                let mut l = window_look::Look::default();
                for o in window_look::OPTIONS {
                    if let Some(v) = ctx.option_hypr(o) {
                        window_look::read_option(&mut l, o, &v);
                    }
                }
                // 🛑 Then the KEPT line over it (window_look::read_kept): the live value lags an `eval` just sent.
                if let Some(k) = crate::settings_hypr::get(window_look::KEY) {
                    window_look::read_kept(&mut l, &k);
                }
                self.look = l;
                if let Some(u) = &self.ui {
                    u.set_dock_always(crate::switches::Switch::DockAlwaysShown.active());
                }
                self.load_backgrounds(ctx);
                self.font_enter(ctx);
            }
            Section::Phone => {
                self.phone.open = true;
                self.phone.refresh(ctx);
            }
            Section::Cards => {
                self.cards = crate::bus::gpu::cards();
                self.gpu = crate::bus::gpu::load();
                let mut a: Vec<(String, String)> = crate::apps::load().into_iter().map(|a| (a.id, a.name)).collect();
                a.sort_by_key(|(_, n)| n.to_lowercase());
                a.dedup_by(|x, y| x.0 == y.0);
                self.gpu_apps = a;
                self.gpu_desktop = crate::settings_hypr::get(cards::KEY_DESKTOP).and_then(|l| crate::bus::hypr::desktop_cards_read(&l).into_iter().next());
                self.gpu_screens = crate::bus::gpu::cards_with_screen();
                self.gpu_desktop_changed = false;
                eprintln!("coquille: settings: desktop graphics card = {}, screens on {}", self.gpu_desktop.as_deref().unwrap_or("automatic"), self.gpu_screens.join(", "));
                eprintln!("coquille: settings: {} graphics card(s): {}", self.cards.len(), self.cards.iter().map(|c| c.address.as_str()).collect::<Vec<_>>().join(", "));
            }
            Section::Bluetooth => {}
            Section::Power => {
                // Delays: the REAL hypridle config (absent ⇒ factory settings). Profile: the one the daemon
                // saved; the daemon is only asked if it already runs (NameHasOwner), never woken to display.
                self.power.sleep = std::fs::read_to_string(path_hypridle()).map(|t| power::read_hypridle(&t)).unwrap_or(power::SLEEP_DEFAULT);
                self.power.profile = profile_saved();
                self.power.profiles.clear();
                self.call(ctx, DBUS, DBUS_PATH, DBUS, "NameHasOwner", vec![Value::Str(power::PPD.into())], Wait::PpdPresent);
                self.ba_enter(ctx);
                self.get_all(ctx, UPOWER, power::PATH_BATTERY, power::IFACE_DEVICE, Wait::Battery);
                // Health: read again at each entry (worst of the computer's batteries, power::health_merge).
                self.power.health = None;
                self.call(ctx, UPOWER, UPOWER_PATH, UPOWER, "EnumerateDevices", vec![], Wait::BatteryDevices);
                // Startup: efivars files (no process); the card shows only with a Windows entry.
                self.power.boot = crate::boot_choice::read();
                self.power.boot_message.clear();
            }
            Section::PutsADay => self.updates_enter(ctx),
            Section::Applications => self.software_enter(),
            Section::Storage => self.space_enter(ctx),
            Section::Backup => self.save_enter(ctx),
            Section::Privacy => {
                self.connect_pw(ctx);
                self.conf_enter(ctx);
            }
            Section::NetworkPrivate => {
                self.pn_enter(ctx);
                self.px_enter(ctx);
            }
            Section::Printers => self.imp_enter(ctx),
            Section::Accounts => {
                self.acct_enter();
                self.get_all(ctx, computer_name::HOSTNAME1, computer_name::PATH_HOSTNAME1, computer_name::HOSTNAME1, Wait::HostProps);
                self.fp_enter(ctx);
            }
            Section::Accessibility => self.acc_enter(ctx),
            // Per-app list held by the announcement of the notifications piece (owner); the schedule is read on the disk.
            Section::Notifications => self.dnd_reread(),
            Section::Date => {
                self.date.languages = date::machine_languages();
                self.reread_date(ctx);
                if self.date.timezones.is_empty() {
                    self.call(ctx, date::TD, date::PATH_TD, date::TD, "ListTimezones", vec![], Wait::TdTimezones);
                }
            }
            Section::Input => {
                // Read at entry, never at rest: the REAL state of Hyprland, not a kept copy.
                let mut s = input::Input::default();
                for o in input::OPTIONS {
                    if let Some(v) = ctx.option_hypr(o) {
                        input::read_option(&mut s, o, &v);
                    }
                }
                // 🛑 Then the KEPT line over it (input::read_kept): the live value lags an `eval` just sent.
                if let Some(k) = crate::settings_hypr::get(input::KEY) {
                    input::read_kept(&mut s, &k);
                }
                self.input = s;
                self.layouts = layouts::offered();
                self.get_all(ctx, date::LC, date::PATH_LC, date::LC, Wait::LcProps);
                self.keys_enter(ctx);
            }
            Section::Peripherals => {
                if self.listening_hardware.is_none() {
                    match crate::hardware::Listening::open() {
                        Ok((e, copy)) => match ctx.watch_fd(copy, TOKEN_HARDWARE) {
                            Ok(()) => self.listening_hardware = Some(e),
                            Err(e) => self.say(failure("settings", n_!("Device changes cannot be followed."), &e)),
                        },
                        Err(e) => self.say(failure("settings", n_!("Device changes cannot be followed."), &e)),
                    }
                }
                self.reread_hardware();
            }
        }
        self.display();
    }

    /// Closing (Escape, Super+Q): every pending question receives its « cancelled » reply; memory given back.
    pub(super) fn close(&mut self, ctx: &mut Context) {
        if let Some(TargetPwd::Agent { call, .. }) = self.target_pwd.take() {
            self.send(ctx, call.error(wifi::ERROR_CANCELLED, "panel closed"));
        }
        if let Some((_, call)) = self.bt_question.take() {
            self.send(ctx, call.error(bluetooth::ERROR_CANCELLED, "panel closed"));
        }
        if self.search.take().is_some() {
            self.stop_search(ctx);
        }
        self.backgrounds_timer = None;
        self.ba_stop(ctx);
        // 🛑 Never a return started with the panel closed: the countdown falls with the window (failure note too).
        self.updates_close();
        self.keys_end_input(ctx);
        if let Some(l) = self.backgrounds_video.take() {
            l.output.close(ctx);
        }
        self.models.backgrounds.set_vec(Vec::new());
        self.models.gpu.set_vec(Vec::new());
        self.layouts = Vec::new();
        self.layout_search = String::new();
        self.models.input_results.set_vec(Vec::new());
        self.cards = Vec::new();
        self.gpu_apps = Vec::new();
        self.gpu_screens = Vec::new();
        self.gpu_desktop_changed = false;
        self.phone.empty();
        self.models.phone.set_vec(Vec::new());
        self.release_hardware(ctx);
        self.software_empty();
        self.space_empty();
        self.save_empty();
        self.conf_empty();
        self.pn_empty();
        self.px_empty();
        self.imp_empty();
        self.acct_empty();
        self.acc_empty();
        self.font_empty();
        // 🛑 PipeWire connection CLOSED with the window (kept for life before 30/11: wake-ups at each sound event).
        if self.pw.take().is_some() {
            ctx.forget_fd(TOKEN_PIPEWIRE);
        }
        self.sound = Default::default();
        self.sound_connected = false;
        // 🛑 Nothing at rest, the typed password leaves with it: dropping the `Win` destroys the window at the end of the turn (src/bridge/mod.rs).
        self.ui = None;
        self.id = None;
    }

    // ------------------------------------------------------------------ D-Bus messages received
}
