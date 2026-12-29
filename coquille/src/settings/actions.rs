//! Each action of the screen carried out.
use super::*;

impl PieceSettings {
    pub(super) fn internal(&mut self, a: &Action, ctx: &mut Context) {
        match a {
            Action::Section(i) => {
                if let Some(s) = Section::ALL.get(*i as usize) {
                    self.enter(*s, ctx);
                }
            }
            Action::Close => self.close(ctx),
            Action::Volume(g, id, v) => {
                if self.sound.set_volume(self.pw.as_ref(), genre_sound(*g), *id as u32, *v) {
                    self.display();
                }
            }
            Action::Mute(g, id) => {
                let Some(n) = self.node(*g, *id) else { return };
                let mute = !n.mute;
                if let Some(pw) = &self.pw {
                    pw.set(*id as u32, n.volumes.len(), None, Some(mute));
                }
            }
            Action::Default(g, id) => {
                let Some(n) = self.node(*g, *id) else { return };
                if let Some(pw) = &self.pw {
                    pw.choose_default(n.genre, &n.name);
                }
            }
            Action::BtTurnOn(b) => {
                if let Some(a) = self.bt_adapter.clone() {
                    self.switch_radio(ctx, Radio::Bluetooth(a.path), *b);
                }
            }
            Action::BtRunSearch => {
                let Some(a) = self.bt_adapter.clone() else { return };
                self.call(ctx, BLUEZ, &a.path, BLUEZ_ADAPTER, "StartDiscovery", vec![], Wait::Action(n_!("Bluetooth search")));
                // The radio does not search endlessly: stop at 30 s (single-use timer, asked by the piece).
                let t = slint::Timer::default();
                let sender = ctx.sender();
                t.start(slint::TimerMode::SingleShot, std::time::Duration::from_secs(bluetooth::DURATION_SEARCH_S), move || sender.send(Action::BtEndSearch));
                self.search = Some(t);
            }
            Action::BtEndSearch => {
                self.search = None;
                self.stop_search(ctx);
            }
            Action::BtAct(c) => self.bt_act(c, ctx),
            Action::BtAnswer(c) => self.bt_answer(*c, ctx),
            Action::WifiTurnOn(b) => self.switch_radio(ctx, Radio::Wifi, *b),
            Action::WifiRefresh => self.enter(Section::Wifi, ctx),
            Action::WifiChoose(c) => self.wifi_choose(c, ctx),
            Action::WifiValidate => self.wifi_validate(ctx),
            Action::ProxyToggle(m) => self.px_toggle(*m, ctx),
            Action::ShareToggle => {
                let (name, pwd) = self.ui.as_ref().map(|u| (u.get_share_name().to_string(), u.get_share_pwd().to_string())).unwrap_or_default();
                self.pc_toggle(name, pwd, ctx);
            }
            Action::WifiCancel => {
                self.cancel_agent(ctx);
                self.target_pwd = None;
                if let Some(ui) = &self.ui {
                    ui.set_pwd("".into());
                    ui.set_pwd_error("".into());
                }
                self.display();
            }
            Action::WifiForget(c) => {
                // 🛑 Only a path NetworkManager gave as a saved Wi-Fi profile: never a path typed by the caller.
                // The line leaves the list on `ConnectionRemoved` (the service's word), never before.
                if self.ssid_connection.contains_key(c) {
                    self.call(ctx, NM, c, NM_CONNECTION, "Delete", vec![], Wait::Action(n_!("Forget network")));
                }
            }
            Action::ScreenMode(name, d) | Action::ScreenScale(name, d) => {
                let mode = matches!(a, Action::ScreenMode(..));
                if let Some(c) = self.screens.iter_mut().find(|c| &c.screen.name == name) {
                    if mode {
                        c.mode = screens::step(c.mode, c.screen.modes.len(), *d);
                    } else {
                        c.scale = screens::step(c.scale, screens::SCALES.len(), *d);
                    }
                }
                self.display();
            }
            Action::ScreenOption(name, 6, d) => {
                let others = view::others_at_desktop(&self.screens, name);
                if let Some(c) = self.screens.iter_mut().find(|c| &c.screen.name == name) {
                    let p = screens::placements(name, &others);
                    let r = c.rect();
                    let i = match screens::placement_of(r, &p, &others) {
                        Some(i) => screens::step(i, p.len(), *d),
                        None if *d > 0 => 0,
                        None => p.len().saturating_sub(1),
                    };
                    if let Some((side, n)) = p.get(i) {
                        if let Some((_, o)) = others.iter().find(|(a, _)| a == n) {
                            c.position = screens::paste(r.l, r.h, *o, *side);
                        }
                    }
                }
                self.display();
            }
            Action::ScreenMoved(name, dx, dy) => {
                let (_, f) = view::cases_screens(&self.screens);
                let others: Vec<screens::Rect> = view::others_at_desktop(&self.screens, name).into_iter().map(|(_, r)| r).collect();
                if let Some(c) = self.screens.iter_mut().find(|c| &c.screen.name == name) {
                    let r = c.rect();
                    let wanted = screens::Rect { x: r.x + (*dx / f).round() as i32, y: r.y + (*dy / f).round() as i32, ..r };
                    c.position = screens::snap(wanted, &others);
                }
                self.display();
            }
            Action::ScreenBrightness(name, v) => {
                // 🛑 Floor 1 %: 0 turns some backlights OFF (same floor as the keys, `brightness::stepped`).
                let p = ((*v).clamp(0.0, 1.0) * 100.0).round().max(1.0) as u32;
                self.brightness.set(ctx, TOKEN_BRIGHTNESS, name, p);
                self.display();
            }
            Action::ScreenBrightnessStep(name, d) => {
                self.brightness.step(ctx, TOKEN_BRIGHTNESS, name, *d);
                self.display();
            }
            Action::ScreenIdentifier => self.identifier(ctx),
            Action::ScreenIdentifierEnd => self.end_identifier(),
            Action::ScreenMain(name) => {
                if self.screen_main.as_deref() == Some(name.as_str()) {
                    // Windows: the main screen's box cannot be unticked, another one is chosen.
                    self.display();
                    return;
                }
                let (lua, shift) = match (screens::lua_main(name), screens::lua_desktop_1_to(name)) {
                    (Ok(l), Ok(b)) => (l, b),
                    (Err(m), _) | (_, Err(m)) => return self.say(failure("settings", n_!("The main display could not change."), &m)),
                };
                match ctx.set_hypr(screens::KEY_MAIN, &lua) {
                    Ok(()) => {
                        // Transient gesture (the rule only counts at the creation of the workspace): `dispatch`, never `eval`.
                        if let Err(e) = ctx.gesture_hypr(&shift) {
                            eprintln!("coquille: settings: desktop 1 not moved: {e}");
                        }
                        eprintln!("coquille: settings: main screen {name}");
                        self.screen_main = Some(name.clone());
                    }
                    Err(m) => self.say(failure("settings", n_!("The main display could not change."), &m)),
                }
                self.display();
            }
            Action::ScreenOption(name, k, d) => {
                let real: Vec<screens::Screen> = self.screens.iter().map(|c| c.screen.clone()).collect();
                if let Some(c) = self.screens.iter_mut().find(|c| &c.screen.name == name) {
                    let a = &mut c.advance;
                    match k {
                        2 => {
                            let t = &screens::Rotation::ALL;
                            a.rotation = t[screens::step(t.iter().position(|r| *r == a.rotation).unwrap_or(0), t.len(), *d)];
                        }
                        3 => {
                            let l = screens::uses(name, &real);
                            let i = l.iter().position(|u| *u == screens::Use::of(a)).unwrap_or(0);
                            l[screens::step(i, l.len(), *d)].set(a);
                        }
                        4 => {
                            let t = &screens::Variable::ALL;
                            a.variable = t[screens::step(t.iter().position(|v| *v == a.variable).unwrap_or(0), t.len(), *d)];
                        }
                        // HDR (gap 21/21, experimental): a choice like the others, applied as a TRIAL by « Apply ».
                        7 => a.hdr = !a.hdr,
                        _ => a.ten_bits = !a.ten_bits,
                    }
                }
                self.display();
            }
            Action::ScreenApply(name) => self.try_screen(name, ctx),
            Action::ScreenSecond => self.second_trial_screen(ctx),
            Action::ScreenKeep => self.finish_trial_screen(true, ctx),
            Action::ScreenRevert => self.finish_trial_screen(false, ctx),
            Action::BackgroundChoose(c) => self.choose_background(c, ctx),
            Action::BackgroundNext => self.thumbnail_next(ctx),
            // Dictation alone writes its choice: we ASK it, it answers with a new announcement.
            Action::DictationChoose(c) => ctx.open(NamePiece::Dictation, &format!("{CHOOSE_MODEL_DICTATION}{c}")),
            // Written AT ONCE (atomic): taken at the next start of the application, nothing to « apply ».
            Action::GpuDesktop(direction) => {
                let c = cards::desktop_next(&self.gpu_desktop, &self.cards, *direction);
                match crate::bus::hypr::desktop_cards(&cards::desktop_devices(&c, &self.gpu_screens)).and_then(|l| ctx.keep_hypr(cards::KEY_DESKTOP, &l)) {
                    Ok(()) => {
                        eprintln!("coquille: settings: desktop graphics card = {} (next session)", c.as_deref().unwrap_or("automatic"));
                        self.gpu_desktop = c;
                        self.gpu_desktop_changed = true;
                    }
                    Err(e) => self.say(failure("settings", n_!("The desktop's graphics card could not be saved."), &e)),
                }
                self.display();
            }
            Action::GpuSignOut => {
                if let Err(e) = ctx.launch(crate::bus::hypr::ARGV_QUIT) {
                    self.say(failure("settings", n_!("Could not sign out."), &e));
                }
            }
            Action::GpuChoice(id, direction) => {
                let c = cards::next(&self.gpu, id, &self.cards, *direction);
                cards::apply(&mut self.gpu, id, c);
                match crate::bus::gpu::save(&self.gpu) {
                    Ok(()) => eprintln!("coquille: settings: graphics card of {id} = {}", cards::label(&cards::current(&self.gpu, id), &self.cards)),
                    Err(e) => self.say(failure("settings", n_!("The graphics card choice could not be saved."), &e)),
                }
                self.display();
            }
            Action::InputCursor(which, v) => {
                let mut s = self.input.clone();
                let v = v.clamp(0.0, 1.0);
                match which {
                    0 => s.speed = ((v * 2.0 - 1.0) * 20.0).round() / 20.0,
                    1 => s.repetition = input::REPETITION.0 + (v * (input::REPETITION.1 - input::REPETITION.0) as f32).round() as i32,
                    3 => s.scroll = input::scroll_from_position(v),
                    _ => s.delay = input::DELAY.0 + ((v * (input::DELAY.1 - input::DELAY.0) as f32) / 50.0).round() as i32 * 50,
                }
                self.set_input(s, ctx);
            }
            Action::InputToggle(which) => {
                let mut s = self.input.clone();
                match which {
                    0 => s.mouse_natural = !s.mouse_natural,
                    1 => s.block_natural = !s.block_natural,
                    3 => s.follow_mouse = !s.follow_mouse,
                    _ => s.touch_click = !s.touch_click,
                }
                self.set_input(s, ctx);
            }
            Action::LookCursor(which, v) => {
                let w = (*which).clamp(0, 3) as usize;
                let mut l = self.look.clone();
                l.values[w] = window_look::from_position(w, *v);
                self.set_look(l, ctx);
            }
            Action::InputLayout(id) => self.choose_layout(id, ctx),
            Action::InputSearch(t) => {
                self.layout_search = t.clone();
                self.display();
            }
            Action::InputLogin => self.layout_at_login(ctx),
            Action::PhoneActivate(yes) => {
                self.phone.activate(ctx, *yes);
                self.display();
            }
            Action::PhoneAct(id, action) => self.phone.act(ctx, id, action),
            Action::PhoneSend(id) => self.phone.choose_files(ctx, id),
            Action::PhoneResend => self.phone.resend(ctx),
            // 🛑 `interactif = true`: polkit asks for the password through the agent (motdepasse piece) when the rule
            // is not enough (system language). With `false`, a silent refusal.
            Action::DateNtp(yes) => {
                self.call(ctx, date::TD, date::PATH_TD, date::TD, "SetNTP", vec![Value::Boolean(*yes), Value::Boolean(true)], Wait::Date(n_!("Automatic time")));
            }
            Action::DateSearch(t) => {
                self.date.search = t.clone();
                self.display();
            }
            Action::DateTimezone(z) => {
                if self.date.timezones.iter().any(|f| f == z) {
                    self.call(ctx, date::TD, date::PATH_TD, date::TD, "SetTimezone", vec![Value::Str(z.clone()), Value::Boolean(true)], Wait::Date(n_!("Time zone")));
                    self.date.search.clear();
                    if let Some(u) = &self.ui {
                        u.set_date_search("".into());
                    }
                }
            }
            Action::PowerProfile(pr) => {
                if *pr != self.power.profile {
                    let args = vec![Value::Str(power::PPD.into()), Value::Str("ActiveProfile".into()), variant(Value::Str(pr.clone()))];
                    self.call(ctx, power::PPD, power::PATH_PPD, PROPERTIES, "Set", args, Wait::Power(tr!("power profile")));
                }
            }
            Action::PowerDelay(which, direction) => {
                let v = power::offset(&self.power.sleep, *which, *direction);
                self.set_sleep(v, ctx);
            }
            Action::PowerBoot => {
                if self.power.boot_pid.is_none() {
                    let argv = [crate::boot_choice::SCRIPT[0], crate::boot_choice::SCRIPT[1], "defaut", power::boot_other(&self.power.boot)];
                    match ctx.launch(&argv) {
                        Ok(pid) => {
                            self.power.boot_pid = Some(pid);
                            self.power.boot_message.clear();
                        }
                        Err(e) => self.power.boot_message = failure("settings", n_!("The system started by default could not be changed."), &e).into(),
                    }
                    self.display();
                }
            }
            Action::DateLanguageNeighbor(direction) => {
                self.date.choice_language = date::language_neighbor(self.date.languages.len(), self.date.choice_language, *direction);
                self.display();
            }
            Action::UpdateRunSearch => self.updates_run_search(ctx),
            Action::UpdateInstaller => self.updates_installer(ctx),
            Action::UpdateBackToggle => self.updates_back_toggle(),
            Action::UpdateRevert(i) => self.updates_revert(*i, ctx),
            Action::KeysToggle => self.keys_toggle(ctx),
            Action::KeysModifier(i) => self.keys_modifier(*i, ctx),
            Action::KeysDefault(i) => self.keys_default(*i, ctx),
            Action::KeysKey(t, code, held) => self.keys_key(t, *code, *held, ctx),
            Action::KeysMouse(button, held) => self.keys_mouse(button.unsigned_abs(), *held, ctx),
            Action::KeysFind(t) => self.keys_find(t),
            Action::KeysAdd(id) => self.keys_add(id, ctx),
            Action::UpdateBackCancel => self.updates_back_cancel(),
            Action::UpdateBackSecond => self.updates_back_second(ctx),
            Action::UpdateRestart => self.updates_restart(ctx),
            Action::UpdatePause(d) => self.updates_pause(*d, ctx),
            Action::UpdateAutoToggle => self.updates_auto_toggle(ctx),
            Action::LogRunSearch(t) => self.software_run_search(t.clone(), ctx),
            Action::LogPackage(n, yes) => self.software_package(n.clone(), *yes, ctx),
            Action::LogDefault(c, s) => self.software_default(*c, *s),
            Action::LogStartup => ctx.open(NamePiece::Dashboard, software::OPEN_STARTUP),
            Action::GamesInstall => self.games_install(ctx),
            Action::GamesOpen(button) => self.games_open(*button, ctx),
            Action::GamesCard(d) => self.games_card(*d),
            Action::EspClean(i) => self.space_clean(*i, ctx),
            Action::EspAuto => self.space_auto_toggle(ctx),
            Action::BackgroundSlide => self.background_slide_toggle(ctx),
            Action::BackgroundSlideNeighbor(d) => self.background_slide_neighbor(*d, ctx),
            Action::BackgroundModeLight => self.background_mode_light(ctx),
            Action::FontNeighbor(w, d) => self.font_neighbor(*w, *d, ctx),
            Action::SaveRefresh => self.save_refresh(ctx),
            Action::SaveDiskNeighbor(s) => self.save_disk_neighbor(*s),
            Action::SaveToggle(c) => self.save_toggle(c.clone(), ctx),
            Action::SaveNow => self.save_now(ctx),
            Action::ConfRemove(i) => self.conf_remove(*i, ctx),
            Action::ConfCamera => self.conf_camera(ctx),
            Action::ConfWipeClipboard => self.conf_wipe_clipboard(ctx),
            Action::PnConnect(i) => self.pn_connect(*i, ctx),
            Action::PnAlways(i) => self.pn_always(*i, ctx),
            Action::PnImport(i) => self.pn_import(*i, ctx),
            Action::PnIdValidate => self.pn_id_validate(ctx),
            Action::PnIdCancel => self.pn_id_cancel(),
            Action::IkAdd => self.ik_add(ctx),
            Action::PnFirewall => self.pn_firewall(ctx),
            Action::RdToggle => self.rd_toggle(ctx),
            Action::TorToggle => self.tor_toggle(ctx),
            Action::ImpFind => self.imp_find(ctx),
            Action::ImpAct(q, i) => self.imp_act(*q, *i, ctx),
            Action::AcctChangePwd => self.acct_change_pwd(ctx),
            Action::AcctAdd => self.acct_add(ctx),
            Action::AcctNameChange => self.acct_name_change(),
            Action::AcctAct(q, i) => self.acct_act(*q, *i, ctx),
            // 🛑 `interactive = true`: polkit asks the administrator password through our agent (password piece).
            Action::ComputerName(n) => match computer_name::check(n) {
                Ok(n) => self.call(ctx, computer_name::HOSTNAME1, computer_name::PATH_HOSTNAME1, computer_name::HOSTNAME1, "SetStaticHostname",
                    vec![Value::Str(n), Value::Boolean(true)], Wait::Host(n_!("Computer name"))),
                Err(r) => self.say(r.text()),
            },
            Action::AcctFingerprint => self.fp_enroll(ctx),
            Action::AcctAutologin(on) => self.acct_autologin(*on, ctx),
            Action::AccNeighbor(q, s) => self.acc_neighbor(*q, *s, ctx),
            Action::AccToggle(i) => self.acc_toggle(*i, ctx),
            Action::AccFilter(i) => self.acc_filter(*i, ctx),
            // 🛑 Never the file written here: the notifications piece (owner) changes the rule and RE-ANNOUNCES it,
            // the switch follows the announcement (confirmed state, never optimistic).
            Action::NotifToggle(key, i) => {
                if let Some(l) = self.models.notif_apps.iter().find(|l| l.key.as_str() == key) {
                    let mut b = [l.allowed, l.banners, l.priority];
                    if let Some(x) = b.get_mut(*i as usize) {
                        *x = !*x;
                    }
                    let code: String = b.iter().map(|v| if *v { '1' } else { '0' }).collect();
                    ctx.open(NamePiece::Notifications, &format!("{}{code}:{key}", crate::bus::CHANGE_RULE_NOTIFICATIONS));
                }
            }
            Action::VeiNeighbor(q, s) => self.vei_neighbor(*q, *s, ctx),
            Action::VeiToggle => self.vei_toggle(ctx),
            Action::SoundsToggle => self.sounds_toggle(),
            Action::DockAlwaysToggle => self.dock_always_toggle(ctx),
            Action::CornerNeighbor(i, d) => self.corner_neighbor(*i, *d, ctx),
            Action::BaTick => self.ba_tic(ctx),
            Action::BaToggle => self.ba_toggle(ctx),
            Action::DndToggle => self.dnd_change(None, 0, ctx),
            Action::DndNeighbor(w, d) => self.dnd_change(Some(*w), *d, ctx),
            Action::DateLanguageApply => {
                // 🛑 SetLocale MERGES: the format read is written back, every other LC_* written equal to LANG (`locale_language`).
                if let Some(l) = self.date.languages.get(self.date.choice_language).cloned() {
                    let entries = date::locale_language(&self.date.locale, &l).into_iter().map(Value::Str).collect();
                    self.call(ctx, date::LC, date::PATH_LC, date::LC, "SetLocale", vec![Value::Array("s".into(), entries), Value::Boolean(true)], Wait::Date(n_!("System language")));
                }
            }
            Action::DateFormatNeighbor(direction) => {
                self.date.choice_format = date::language_neighbor(self.date.languages.len(), self.date.choice_format, *direction);
                self.display();
            }
            // Same door and same password as the language (locale1 `set-locale`, auth_admin_keep); the LANG read is kept.
            Action::DateFormatApply => {
                if let Some(f) = self.date.languages.get(self.date.choice_format).cloned() {
                    let entries = date::locale_format(&self.date.locale, &f).into_iter().map(Value::Str).collect();
                    self.call(ctx, date::LC, date::PATH_LC, date::LC, "SetLocale", vec![Value::Array("s".into(), entries), Value::Boolean(true)], Wait::Date(n_!("Regional format")));
                }
            }
        }
    }
}
