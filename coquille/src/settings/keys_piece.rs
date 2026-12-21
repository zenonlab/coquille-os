//! Settings > a setting asked BY ITS KEY (goal step 5, 06/12/2026): D-Bus `fr.coquille.Reglages.Reglage(as) -> s`
//! on the session bus (path `/fr/coquille/Reglages`), called by `coquille reglage` and the MCP tools of
//! `coquille ordi mcp`. The window is NEVER shown.
//! - `liste` answers at once (value of the keys read without a section, `?` for the others: `lire` them);
//!   `lire` and `regler` load the key's section (the same `enter` as a click on it), then answer once the piece
//!   has nothing in flight (`busy`): its D-Bus calls answered, its private-network task ended, its gsettings and
//!   privacy readings done, PipeWire's round trip answered.
//! - `regler` plays the CLICK's actions (`keys::to_actions` ⇒ `internal`), waits again, reads the value back and
//!   answers it, or a named error when the system did not follow (polkit refusal, absent service).
//! - 🛑 A deferred reply ALWAYS leaves: `busy` only counts calls the bus answers or errors (dbus-daemon's reply
//!   timeout, `distant`), tasks whose process ends and round trips the server answers; an unknown key or value is
//!   refused at once. Single exception: the dictation model is confirmed by ITS owner's announcement
//!   (`Key::DictationModel`, the dictation piece announces every change).

use super::keys::{self, InputKey, Io, Key, Now, Request};
use super::*;

pub const PATH: &str = "/fr/coquille/Reglages";
const ERROR: &str = "fr.coquille.Reglages.Error";

/// A call waiting for its answer; `expected` = value the window shows once the actions are played.
pub(super) struct Asked {
    call: Message,
    request: Request,
    expected: Option<String>,
}

impl PieceSettings {
    pub(super) fn call_setting(&mut self, m: &Message, ctx: &mut Context) -> Option<Message> {
        let args: Vec<String> = match m.arguments().first() {
            Some(Value::Array(_, v)) => v.iter().filter_map(Value::string).map(str::to_string).collect(),
            _ => Vec::new(),
        };
        let request = match keys::request(&args) {
            Ok(r) => r,
            Err(e) => return m.error(ERROR, &e).ok(),
        };
        let (sections, profiles) = match &request {
            Request::List => return text_reply(m, &self.list_text(false)),
            // Every key with its value: each section entered ONCE (the same `enter` as a click on it), never Phone.
            Request::All => (keys::sections(), true),
            Request::Read(k, _) | Request::Set(k, _, _) => (k.section().into_iter().collect(), *k == Key::PowerProfile),
        };
        for s in sections {
            self.enter(s, ctx);
        }
        if profiles {
            // Entering Power never wakes the profiles daemon (display only); a key IS a gesture: its properties
            // are read (D-Bus activation), else a fresh session offers 0 profile (route 73, 06/12/2026).
            self.get_all(ctx, power::PPD, power::PATH_PPD, power::PPD, Wait::PpdProps);
        }
        self.asked.push(Asked { call: m.clone(), request, expected: None });
        ctx.defer_reply();
        self.answer_asked(ctx);
        None
    }

    /// `full` = `tout`: every value read (its sections entered before), the members of each family listed by name;
    /// otherwise `liste`: only the keys read without a section, `?` for the others.
    fn list_text(&self, full: bool) -> String {
        let mut t = String::new();
        for k in Key::ALL {
            let v = if full || k.section().is_none() { self.setting_value(k, None) } else { None };
            t.push_str(&keys::list_line(k.name(), v.as_deref(), k.values()));
        }
        for k in Key::FAMILIES {
            t.push_str(&format!("{}:<member> ? {} (members: lire {})\n", k.name(), k.values(), k.name()));
            if full {
                for v in self.pn.vpns.values() {
                    t.push_str(&keys::list_line(&full_name(k, Some(&v.name)), self.setting_value(k, Some(&v.name)).as_deref(), k.values()));
                }
            }
        }
        t
    }

    /// Something in flight: a D-Bus call not answered yet, a private-network task, a reading, a PipeWire round trip.
    fn busy(&self) -> bool {
        !self.waits.is_empty() || self.pn.busy() || self.acc_busy() || self.font_busy() || self.acct_busy() || self.conf_busy() || self.pw.as_ref().is_some_and(|p| !p.synced())
    }

    /// Called after each event of the piece: answers what can be answered now.
    pub(super) fn answer_asked(&mut self, ctx: &mut Context) {
        if self.asked.is_empty() || self.busy() {
            return;
        }
        let mut played = false;
        for mut a in std::mem::take(&mut self.asked) {
            match (&a.request, &a.expected) {
                (Request::Set(k, member, v), None) => {
                    let (k, member, v) = (*k, member.clone(), v.clone());
                    match self.play(k, member.as_deref(), &v, ctx) {
                        Err(e) => self.send_session(ctx, a.call.error(ERROR, &e)),
                        Ok(expected) => {
                            a.expected = Some(expected);
                            played = true;
                            self.asked.push(a);
                        }
                    }
                }
                (Request::Set(k, member, _), Some(expected)) => {
                    let now = self.setting_value(*k, member.as_deref());
                    let r = if now.as_deref() == Some(expected.as_str()) {
                        text_reply_result(&a.call, expected)
                    } else if matches!(*k, Key::DictationModel | Key::Wifi | Key::Bluetooth) {
                        // Confirmed by the OWNER's announcement, on a later event: the dictation piece; NetworkManager
                        // and BlueZ switch a radio only once the kernel's rfkill event comes back, AFTER their reply
                        // and after a read again (route 73, 06/12/2026: nmcli said enabled, the read said off). The
                        // wait is bounded by the caller's reply timeout (computer.rs, `distant`), never a delay here.
                        self.asked.push(a);
                        continue;
                    } else {
                        a.call.error(ERROR, &format!("{} is still {} (the system did not follow: see the coquille's journal)", full_name(*k, member.as_deref()), now.as_deref().unwrap_or("unknown")))
                    };
                    self.send_session(ctx, r);
                }
                (Request::Read(k, None), _) if k.family() => {
                    let t = self.members_text(*k);
                    self.send_session(ctx, text_reply_result(&a.call, &t));
                }
                (Request::Read(k, member), _) => {
                    let r = match self.setting_value(*k, member.as_deref()) {
                        Some(v) => text_reply_result(&a.call, &v),
                        None => a.call.error(ERROR, &format!("{} could not be read (its service or member is absent)", full_name(*k, member.as_deref()))),
                    };
                    self.send_session(ctx, r);
                }
                (Request::All, _) => {
                    let t = self.list_text(true);
                    self.send_session(ctx, text_reply_result(&a.call, &t));
                }
                (Request::List, _) => {}
            }
        }
        // An action that started nothing (a switch file written at once) is answered in the same event.
        if played && !self.busy() {
            self.answer_asked(ctx);
        }
    }

    /// Plays the click's actions for `k` = `value`; returns the value the window will show.
    fn play(&mut self, k: Key, member: Option<&str>, value: &str, ctx: &mut Context) -> Result<String, String> {
        let offered = self.offered(k);
        let now_value = self.setting_value(k, member);
        let target = self.target(k, member, value)?;
        let (actions, expected) = keys::to_actions(k, value, &Now { value: now_value.as_deref(), offered: &offered, target })?;
        if k == Key::Wallpaper {
            // `choose_background` only applies a LISTED image: the list the window would have loaded.
            self.backgrounds = background::list(&background::folder(&home()));
        }
        for a in &actions {
            eprintln!("coquille: settings: setting {} = {value} asked by key", full_name(k, member));
            self.internal(a, ctx);
        }
        if !actions.is_empty() && matches!(k, Key::Volume(_) | Key::Mute(_) | Key::SoundDevice(_)) {
            if let Some(p) = &mut self.pw {
                p.resync();
            }
        }
        Ok(expected)
    }

    /// Number the click's action carries (see `keys::Now::target`); a member that does not exist is refused.
    fn target(&self, k: Key, member: Option<&str>, value: &str) -> Result<Option<i32>, String> {
        Ok(match k {
            Key::Volume(io) | Key::Mute(io) => self.default_node(io).map(|n| n.id as i32),
            Key::SoundDevice(io) => self.sound.list(genre(io)).into_iter().find(|n| n.title == value).map(|n| n.id as i32),
            Key::Input(InputKey::Layout) => Some(self.input.layout as i32),
            Key::Language => Some(self.date.choice_language as i32),
            Key::Format => Some(self.date.choice_format as i32),
            Key::DesktopCard => cards::desktop_options(&self.cards).iter().position(|o| *o == self.gpu_desktop).map(|i| i as i32),
            Key::Vpn | Key::VpnAlways => {
                let m = member.unwrap_or_default();
                let i = self.pn.vpns.values().position(|v| v.name == m).ok_or_else(|| format!("no private-network connection named '{m}' (lire {})", k.name()))?;
                let v = self.pn.vpns.values().nth(i).cloned();
                // A connection that asks a login opens a FORM in the window: an agent cannot fill it by key.
                if k == Key::Vpn && value == "on" && v.as_ref().is_some_and(|v| v.username_required && !self.vpn_up(&v.uuid)) {
                    return Err(format!("vpn:{m} asks a login: fill it in Settings > Private network (ordi_taper)"));
                }
                Some(i as i32)
            }
            _ => None,
        })
    }

    fn default_node(&self, io: Io) -> Option<&sound::Node> {
        self.sound.list(genre(io)).into_iter().find(|n| self.sound.is_default(n))
    }

    fn vpn_up(&self, uuid: &str) -> bool {
        self.pn.actives.values().any(|(u, _)| u == uuid)
    }

    /// The value the window shows, from the state the piece holds; `None` = not known.
    fn setting_value(&self, k: Key, member: Option<&str>) -> Option<String> {
        let on = |b: bool| keys::text_on_off(b).to_string();
        match k {
            Key::Switch(s) => Some(on(s.active())),
            Key::Wifi => self.nm_device.as_ref().map(|_| on(self.nm_on)),
            Key::Bluetooth => self.bt_adapter.as_ref().map(|a| on(a.on)),
            Key::PowerProfile => (!self.power.profile.is_empty()).then(|| self.power.profile.clone()),
            Key::TimeAuto => (!self.date.timezone.is_empty()).then(|| on(self.date.ntp)),
            Key::TimeZone => (!self.date.timezone.is_empty()).then(|| self.date.timezone.clone()),
            Key::Firewall => self.pn.firewall.map(on),
            Key::DefaultSystem => self.power.boot.windows.then(|| super::power::boot_name(&self.power.boot).to_ascii_lowercase()),
            Key::Volume(io) => self.default_node(io).map(|n| format!("{}", (spa::cursor_average(&n.volumes) * 100.0).round() as i32)),
            Key::Mute(io) => self.default_node(io).map(|n| on(n.mute)),
            Key::SoundDevice(io) => self.default_node(io).map(|n| n.title.clone()),
            Key::Input(InputKey::Speed) => Some(format!("{:.2}", self.input.speed)),
            Key::Input(InputKey::RepeatRate) => Some(self.input.repetition.to_string()),
            Key::Input(InputKey::RepeatDelay) => Some(self.input.delay.to_string()),
            Key::Input(InputKey::NaturalMouse) => Some(on(self.input.mouse_natural)),
            Key::Input(InputKey::NaturalTouchpad) => Some(on(self.input.block_natural)),
            Key::Input(InputKey::TapToClick) => Some(on(self.input.touch_click)),
            Key::Input(InputKey::Layout) => input::LAYOUTS.get(self.input.layout).map(|(c, _)| (*c).to_string()),
            Key::Input(InputKey::FollowMouse) => Some(on(self.input.follow_mouse)),
            Key::Input(InputKey::ScrollSpeed) => Some(format!("{:.1}", self.input.scroll)),
            Key::Look(i) => Some(self.look.values[usize::from(i.min(3))].to_string()),
            Key::Delay(w) => Some(match w {
                0 => self.power.sleep.lock,
                1 => self.power.sleep.screen,
                _ => self.power.sleep.sleep,
            }
            .to_string()),
            Key::Language => (!self.date.language.is_empty()).then(|| self.date.language.clone()),
            Key::Format => (!self.date.format.is_empty()).then(|| self.date.format.clone()),
            Key::Access(i) => Some(on(match i {
                0 => self.acc.state.without_animations,
                1 => self.acc.state.contrast,
                3 => self.acc.state.keyboard,
                _ => self.acc.state.reader,
            })),
            Key::NightLight => Some(on(self.vei.state.scheduled)),
            Key::Camera => Some(on(self.conf_camera_on())),
            Key::Wallpaper => background::background_current(&home().join(background::BACKGROUND_KEPT)).map(|p| p.to_string_lossy().into_owned()),
            Key::DictationModel => self.models.dictation.iter().find(|l| l.chosen).map(|l| l.code.to_string()),
            Key::DesktopCard => Some(cards::desktop_value(&self.gpu_desktop)),
            Key::ComputerName => self.computer_name.clone(),
            Key::UpdatePause => Some(updates::pause_value(updates_piece::pause_now())),
            Key::ColourFilter => access::FILTERS.get(self.acc.state.filter).map(|(c, _)| (*c).to_string()),
            Key::Vpn => self.pn.vpns.values().find(|v| Some(v.name.as_str()) == member).map(|v| on(self.vpn_up(&v.uuid))),
            Key::VpnAlways => self.pn.vpns.values().find(|v| Some(v.name.as_str()) == member).map(|v| on(v.always)),
            Key::AutoLogin => Some(on(self.acct.autologin)),
            Key::Font(0) => (!self.fonts.interface.is_empty()).then(|| self.fonts.interface.clone()),
            Key::Font(_) => (!self.fonts.terminal.is_empty()).then(|| self.fonts.terminal.clone()),
            // The positions the accessibility page read (gsettings, getoption), said as the fixed list's text.
            Key::AccessStep(0) => access::TEXTS.get(self.acc.state.text).map(f64::to_string),
            Key::AccessStep(1) => access::POINTERS.get(self.acc.state.pointer).map(u32::to_string),
            Key::AccessStep(_) => access::MAGNIFIER.get(self.acc.state.magnifier).map(f64::to_string),
            Key::NightLightStep(0) => Some(crate::hour::hhmm(self.vei.state.start)),
            Key::NightLightStep(1) => Some(crate::hour::hhmm(self.vei.state.end)),
            Key::NightLightStep(_) => Some(self.vei.state.warmth.to_string()),
            // Read on the disk at each use, the same file `dnd_change` writes and reads back.
            Key::DndHour(w) => {
                let h = crate::dnd_schedule::load();
                Some(crate::hour::hhmm(if w == 0 { h.start } else { h.end }))
            }
            Key::SlideshowInterval => Some(Self::background_slide_interval().to_string()),
            // Read on the disk at each use, the same door `corner_neighbor` writes (hot_corners::load).
            Key::HotCorner(i) => crate::hot_corners::Angle::ALL.get(usize::from(i)).map(|a| crate::hot_corners::load().get(*a).word().to_string()),
        }
    }

    /// `lire vpn`: one line per member, `<name> <value>`.
    fn members_text(&self, k: Key) -> String {
        self.pn.vpns.values().map(|v| format!("{} {}\n", v.name, self.setting_value(k, Some(&v.name)).unwrap_or_else(|| "?".into()))).collect()
    }

    fn offered(&self, k: Key) -> Vec<String> {
        if let Some(fixed) = k.fixed_offered() {
            return fixed;
        }
        match k {
            Key::PowerProfile => self.power.profiles.clone(),
            Key::TimeZone => self.date.timezones.clone(),
            Key::SoundDevice(io) => self.sound.list(genre(io)).into_iter().map(|n| n.title.clone()).collect(),
            Key::Input(InputKey::Layout) => input::LAYOUTS.iter().map(|(c, _)| (*c).to_string()).collect(),
            Key::Delay(_) => power::DELAYS.iter().map(u32::to_string).collect(),
            Key::Language | Key::Format => self.date.languages.clone(),
            Key::Wallpaper => background::list(&background::folder(&home())).iter().map(|p| p.to_string_lossy().into_owned()).collect(),
            Key::DictationModel => self.models.dictation.iter().map(|l| l.code.to_string()).collect(),
            Key::DesktopCard => cards::desktop_options(&self.cards).iter().map(cards::desktop_value).collect(),
            Key::Font(0) => self.fonts.all.clone(),
            Key::Font(_) => self.fonts.mono.clone(),
            _ => Vec::new(),
        }
    }

    fn send_session(&self, ctx: &mut Context, m: Result<Message, String>) {
        if let Err(e) = m.and_then(|m| ctx.dbus(WhichBus::Session)?.send(&m)) {
            eprintln!("coquille: settings: setting reply not sent: {e}");
        }
    }
}

fn genre(io: Io) -> sound::Genre {
    match io {
        Io::Output => sound::Genre::Output,
        Io::Input => sound::Genre::Input,
    }
}

fn full_name(k: Key, member: Option<&str>) -> String {
    match member {
        Some(m) => format!("{}:{m}", k.name()),
        None => k.name().to_string(),
    }
}

fn text_reply_result(m: &Message, t: &str) -> Result<Message, String> {
    let mut r = m.reply()?;
    r.add(&[Value::Str(t.into())])?;
    Ok(r)
}

fn text_reply(m: &Message, t: &str) -> Option<Message> {
    text_reply_result(m, t).ok()
}
