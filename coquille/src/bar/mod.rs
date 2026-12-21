//! PIECE « barre »: top bar, replaces waybar (parity with waybar.jsonc/waybar.css on 28/11/2026).
//! Left: logo (click = launcher) + workspace dots (click = go to the workspace). Centre: time (date in the session's language on
//! hover, pinned on click) + MPRIS music (click = play/pause). Right: microphone/camera indicators, icon tray
//! (StatusNotifierItem), do not disturb, volume (PipeWire), Bluetooth (BlueZ), network (NetworkManager), power.
//! REMOVED (polled every 5 s, « no polling » law): waybar's `memory` and `cpu` modules.
//!
//! CONTRACT: `Piece` (piece.rs). Scope: this folder ONLY. Event sources, ALL without polling:
//! `Hypr(Desktop)`, `Minute`, session D-Bus (MPRIS, tray) and system D-Bus (NM, BlueZ), default sound read on the
//! core's ONE PipeWire connection (`Event::Sound`), `Announcement::DoNotDisturb` (published by the notifications piece).
//! Other pieces reached ONLY through `ctx.open`: launcher (logo; « alimentation »), settings (« son »,
//! « bluetooth », « wifi »), notifications (`TOGGLE_DO_NOT_DISTURB`).
//! Modules: heure (date in the session's language), icones (glyphs, images), mpris, plateau, reseau, son.
//! 🔑 ONE BAR PER SCREEN (29/11/2026): `bars` follows `ctx.screens()` at each `Event::ScreensChanges` (Wayland is
//! the authority); a bar of a removed screen is HIDDEN and will serve again (never one more surface per plugging).
//! Each display goes through `each()`: all bars show the same state.

// Core seen under `crate::` (one crate per piece since 29/11/2026: the paths stay those of before).
// Global import: a `use crate::files;` of the piece masks it without conflict.
#[allow(unused_imports)]
use coquille_foundation::*;

// Interface = crate `coquille-bar-ui` (src/bar/ui.rs): never `slint!` here (tests/statique/11-crates-ui.sh).
pub use coquille_bar_ui::{Bar, MenuTray, IconTray, LineMenu, Targets};
// Traits that `slint!` brought into scope by itself (show, window, get::<Global>, map...): MUST stay here.
#[allow(unused_imports)]
use slint::{ComponentHandle as _, Global as _, ModelExt as _};

mod icons;
mod mpris;
mod tray;
mod network;
mod sound;

use std::collections::HashMap;

use slint::{ModelRc, VecModel};

use crate::bus::dbus::{BusConnection, Message};
use sound::DisplaySound;
use crate::bus::hypr::common;
use crate::bus::{Announcement, TOGGLE_DO_NOT_DISTURB, Event, EventHypr, WhichBus};
use crate::piece::prelude::*;
use crate::bridge::spec::{Anchor, Keyboard, SurfaceLayer, Output, SpecSurface, Zone};

/// Height of the bar, edge line included (= reserved zone: windows start below).
pub const HEIGHT: u32 = 32;
/// Tray menu: geometry shared with ui.slint (`MenuTray`) — SAME values on both sides.
const MENU_WIDTH: u32 = 260;
const MENU_LINE: u32 = 28;
const MENU_SEPARATOR: u32 = 10;
const MENU_MARGIN: u32 = 6;
/// Cap of shown lines (hostile or giant menu): beyond, cut (the surface stays bounded).
const MENU_LINES_MAX: usize = 30;
/// Wheel: one mouse notch = 15 units (wl_pointer axis) ⇒ one volume step; the touchpad accumulates.
const NOTCH: f32 = 15.0;

pub fn spec() -> SpecSurface {
    let mut s = SpecSurface::new("coquille-barre", SurfaceLayer::Top, Anchor::TOP_FULL_WIDTH, 0, HEIGHT);
    s.zone = Zone::Reserved(HEIGHT);
    s
}

/// Screen of a bar: "" = the one the compositor chooses (no screen named by Wayland yet).
fn output(screen: &str) -> Output {
    if screen.is_empty() { Output::Compositor } else { Output::Named(screen.to_string()) }
}

/// Bars to free (indices) and screens without a bar, for the known list of screens (empty ⇒ one bar ""). PURE.
pub fn bring_near(screens: &[String], sets: &[Option<String>]) -> (Vec<usize>, Vec<String>) {
    let wanted: Vec<String> = if screens.is_empty() { vec![String::new()] } else { screens.to_vec() };
    let free = sets.iter().enumerate().filter(|(_, e)| e.as_ref().is_some_and(|e| !wanted.contains(e))).map(|(i, _)| i).collect();
    let missing = wanted.iter().filter(|e| !sets.iter().any(|p| p.as_ref() == Some(*e))).cloned().collect();
    (free, missing)
}

/// A bar: its surface, its interface, its screen (None = hidden, free for a screen plugged later).
struct OneBar {
    id: IdSurface,
    ui: Win<Bar>,
    screen: Option<String>,
}

/// Height the tray menu is CREATED with, hidden: never seen, every opening re-specifies it (`height_menu` of its
/// lines, `ctx.adjust` before `show`). A computed height here would claim a meaning it does not have.
const MENU_UNSHOWN: u32 = 1;

/// Tray menu: Overlay layer, under the bar (it respects its reserved zone), exclusive keyboard (Esc).
pub fn spec_menu(height: u32, right: u32) -> SpecSurface {
    let mut s = SpecSurface::new("coquille-barre-menu", SurfaceLayer::Superposition, Anchor::TOP_RIGHT, MENU_WIDTH, height.max(1));
    s.zone = Zone::None;
    s.keyboard = Keyboard::Exclusive;
    s.margins = [4, right as i32, 0, 0];
    s
}

/// Height of the menu for these lines (separator or not): PURE, same constants as ui.slint.
pub fn height_menu(separators: &[bool], back: bool) -> u32 {
    2 * MENU_MARGIN + back as u32 * MENU_LINE + separators.iter().map(|s| if *s { MENU_SEPARATOR } else { MENU_LINE }).sum::<u32>()
}

/// Wheel accumulation: (remainder, whole steps). Positive = raise the volume. PURE.
pub fn step_wheel(rest: f32, delta: f32) -> (f32, i32) {
    let total = rest + delta;
    let step = (total / NOTCH).trunc();
    (total - step * NOTCH, step as i32)
}

/// Interface callbacks (without `Context`) ⇒ message to oneself, handled at once with the `Context`.
#[derive(Clone, Copy, Debug)]
enum Msg {
    Logo,
    Desktop(i32),
    Music,
    Tray { index: i32, button: i32, x: f32, right: f32 },
    DoNotDisturb,
    Recording,
    Volume,
    VolumeMute,
    Wheel(f32),
    BluetoothToggle,
    BluetoothSettings,
    NetworkToggle,
    NetworkSettings,
    Power,
    MenuChosen(i32),
    MenuClose,
}

#[derive(Default)]
pub struct PieceBar {
    bars: Vec<OneBar>,
    /// State replayed on a new bar (the other displays are recomputed from their sources).
    active: i32,
    recording: bool,
    sound_known: bool,
    menu: Option<(IdSurface, Win<MenuTray>)>,
    /// Distance from the right edge of the clicked icon to the right edge of the screen (the menu aligns on it).
    menu_right: f32,
    mpris: mpris::Mpris,
    tray: tray::Tray,
    network: network::Network,
    /// Last default sound sent by the core (`Event::Sound`): the bar never opens PipeWire itself.
    sound: sound::StateSound,
    wheel: f32,
    do_not_disturb: bool,
    /// Tray images already resolved (key = icon + theme + id + pixmap); bounded to the present icons.
    images: HashMap<String, slint::Image>,
}

fn session<'a>(ctx: &'a mut Context) -> Option<&'a BusConnection> {
    ctx.dbus(WhichBus::Session).map_err(|e| eprintln!("coquille: bar: session bus: {e}")).ok()
}

fn system<'a>(ctx: &'a mut Context) -> Option<&'a BusConnection> {
    ctx.dbus(WhichBus::System).map_err(|e| eprintln!("coquille: bar: system bus: {e}")).ok()
}

impl PieceBar {
    fn plug(&self, id: IdSurface, ui: &Bar, ctx: &Context) {
        // Every button of the bar BY NAME (AT-SPI, `coquille ordi`, guard 130): collected on request, nothing at rest.
        ui.global::<Targets>().on_note(coquille_foundation::targets::callback("coquille-barre", id));
        macro_rules! on {
            ($method:ident, $msg:expr) => {{
                let e = ctx.sender();
                ui.$method(move || e.send($msg));
            }};
        }
        on!(on_logo_click, Msg::Logo);
        on!(on_music_click, Msg::Music);
        on!(on_npd_click, Msg::DoNotDisturb);
        on!(on_recording_click, Msg::Recording);
        on!(on_volume_click, Msg::Volume);
        on!(on_volume_right, Msg::VolumeMute);
        on!(on_bt_left, Msg::BluetoothToggle);
        on!(on_bt_right, Msg::BluetoothSettings);
        on!(on_network_left, Msg::NetworkToggle);
        on!(on_network_right, Msg::NetworkSettings);
        on!(on_power_click, Msg::Power);
        let e = ctx.sender();
        ui.on_desktop_click(move |n| e.send(Msg::Desktop(n)));
        let e = ctx.sender();
        ui.on_volume_wheel(move |d| e.send(Msg::Wheel(d)));
        let e = ctx.sender();
        ui.on_tray_click(move |index, button, x, right| e.send(Msg::Tray { index, button, x, right }));
    }

    /// Applies `f` to EACH bar (one per screen).
    fn each(&self, f: impl Fn(&Bar)) {
        self.bars.iter().for_each(|b| f(&b.ui));
    }

    fn display_music(&self) {
        let a = self.mpris.readers.display();
        self.each(|ui| match &a {
            Some((icon, title)) => {
                ui.set_music_icon((*icon).into());
                ui.set_music_title(title.clone().into());
                ui.set_music_visible(true);
            }
            None => ui.set_music_visible(false),
        });
    }

    fn display_network(&self) {
        let (r, b) = (self.network.nm.button(), self.network.bt.button());
        self.each(|ui| {
            ui.set_network_icon(r.icon.into());
            ui.set_network_text(r.text.clone().into());
            ui.set_network_on(r.on);
            ui.set_bt_visible(b.visible);
            ui.set_bt_icon(b.icon.into());
            ui.set_bt_text(b.text.clone().into());
            ui.set_bt_on(b.on);
        });
    }

    fn display_sound(&mut self) {
        let e = self.sound.clone();
        // Observability: the audio output appears or disappears (one line per change, never at each wake-up).
        if e.known != self.sound_known {
            eprintln!("coquille: bar: audio output {}", if e.known { "known" } else { "unknown" });
            self.sound_known = e.known;
        }
        self.each(|ui| {
            ui.set_volume_known(e.known);
            ui.set_volume_icon(e.icon().into());
            ui.set_volume_text(e.text().into());
            ui.set_volume_mute(e.mute);
            ui.set_micro(e.micro);
            ui.set_camera(e.camera);
        });
    }

    fn display_npd(&self) {
        let npd = self.do_not_disturb;
        self.each(|ui| {
            ui.set_npd(npd);
            ui.set_npd_icon(if npd { icons::BELL_OFF } else { icons::BELL }.into());
        });
    }

    fn display_tray(&mut self) {
        let mut views = HashMap::new();
        let mut model = Vec::new();
        for i in self.tray.registry.visible_items() {
            let weight: usize = i.pixmaps.iter().map(|p| p.2.len()).sum();
            let key = format!("{}|{}|{}|{}|{}", i.key, i.icon, i.path_theme, i.id, weight);
            let image = match self.images.get(&key) {
                Some(im) => im.clone(),
                None => resolve_image(i),
            };
            views.insert(key, image.clone());
            model.push(IconTray { image, name: i.title.clone().into() });
        }
        self.images = views; // eviction: only the present icons stay
        let model = ModelRc::new(VecModel::from(model));
        self.each(|ui| ui.set_tray(model.clone()));
    }

    fn hour(&self) {
        let (h, d) = hour::now();
        self.each(|ui| {
            ui.set_hour(h.clone().into());
            ui.set_date(d.clone().into());
        });
    }

    /// Bars set on the CURRENT list of screens: a bar of a removed screen is hidden (free), a screen without
    /// a bar receives a free bar (screen changed while it is hidden, the only way allowed by `adjust`) or
    /// a new one. A new bar receives the whole current state.
    /// 🛑 Served screens = WAYLAND outputs (only authority: a screen turned off by `disabled = true` loses its output, measured
    /// on 29/11 in the VM; Hyprland's `j/monitors` arrives AFTER the output when turned back on, DO NOT cross it there).
    fn follow_screens(&mut self, ctx: &mut Context) {
        let sets: Vec<Option<String>> = self.bars.iter().map(|b| b.screen.clone()).collect();
        let screens = ctx.screens();
        let (free, missing) = bring_near(&screens, &sets);
        if !free.is_empty() || !missing.is_empty() {
            eprintln!("coquille: bar: screens {screens:?}, bars removed {}, to place {missing:?}", free.len());
        }
        for i in free {
            ctx.hide(self.bars[i].id);
            self.bars[i].screen = None;
        }
        let mut new = false;
        for e in missing {
            let i = match self.bars.iter().position(|b| b.screen.is_none()) {
                Some(i) => i,
                None => match ctx.create_surface(spec(), Bar::new) {
                    Ok(ui) => {
                        let id = ui.id();
                        ui.set_nb_desktops(common::NB_DESKTOPS);
                        ui.set_logo(icons::LOGO.into());
                        ui.set_micro_icon(icons::MICRO.into());
                        ui.set_camera_icon(icons::CAMERA.into());
                        ui.set_power_icon(icons::POWER.into());
                        ui.set_recording_icon(icons::RECORDING.into());
                        self.plug(id, &ui, ctx);
                        self.bars.push(OneBar { id, ui, screen: None });
                        new = true;
                        self.bars.len() - 1
                    }
                    Err(e) => {
                        eprintln!("coquille: bar: {e}");
                        continue;
                    }
                },
            };
            let b = &mut self.bars[i];
            let s = output(&e);
            if let Err(err) = ctx.adjust(b.id, |sp| sp.output = s) {
                eprintln!("coquille: bar: screen « {e} »: {err}");
                continue;
            }
            match ctx.show(b.id) {
                Ok(()) => b.screen = Some(e),
                Err(err) => eprintln!("coquille: bar: screen « {e} »: {err}"),
            }
        }
        if new {
            let (active, rec) = (self.active, self.recording);
            self.each(|ui| {
                ui.set_active(active);
                ui.set_recording(rec);
            });
            self.hour();
            self.display_npd();
            self.display_network();
            self.display_music();
            self.display_sound();
            self.display_tray();
        }
    }

    /// Opens the core's sound connection if it is closed (start, gesture following a lost connection), then shows
    /// the state the core knows. Its changes arrive as `Event::Sound`.
    fn open_sound(&mut self, ctx: &mut Context) {
        ctx.sound_connect();
        self.sound = ctx.sound();
        self.display_sound();
    }

    /// Gesture on the volume: reopens PipeWire if the connection was lost, then starts `wpctl`. The command is written
    /// `launch(&["wpctl"...` at the call: form read by tests/verifier.sh (started program ⇒ paquets.txt).
    fn wpctl(&mut self, ctx: &mut Context, launches: impl FnOnce(&mut Context) -> Result<u32, String>) {
        self.open_sound(ctx);
        if let Err(e) = launches(ctx) {
            eprintln!("coquille: bar: {e}");
        }
    }

    fn close_menu(&mut self, ctx: &mut Context) {
        self.tray.menu = None;
        if let Some((id, _)) = &self.menu {
            ctx.hide(*id);
        }
    }

    /// Shows the tray menu as described by `tray.menu` (nothing ⇒ hides it).
    fn display_menu(&mut self, ctx: &mut Context) {
        let Some((id, ui)) = &self.menu else { return };
        let Some(m) = &self.tray.menu else {
            ctx.hide(*id);
            return;
        };
        let Some(root) = &m.root else { return }; // layout not received yet
        let level = root.level(&m.battery);
        let lines: Vec<LineMenu> = level
            .lines()
            .into_iter()
            .take(MENU_LINES_MAX)
            .map(|n| LineMenu {
                text: n.text.clone().into(),
                separator: n.separator,
                active: n.active,
                checked: n.checked.map_or(-1, |c| c as i32),
                sub_menu: !n.children.is_empty(),
            })
            .collect();
        if lines.is_empty() && m.battery.is_empty() {
            ctx.hide(*id);
            return;
        }
        let back = !m.battery.is_empty();
        let seps: Vec<bool> = lines.iter().map(|l| l.separator).collect();
        ui.set_back(back);
        ui.set_column_checked(lines.iter().any(|l| l.checked >= 0));
        ui.set_lines(ModelRc::new(VecModel::from(lines)));
        ctx.hide(*id);
        let menu = spec_menu(height_menu(&seps, back), self.menu_right.max(0.0) as u32);
        if let Err(e) = ctx.adjust(*id, |s| *s = menu) {
            eprintln!("coquille: bar: menu: {e}");
            return;
        }
        match ctx.show(*id) {
            Ok(()) => ui.invoke_take_keyboard(),
            Err(e) => eprintln!("coquille: bar: menu: {e}"),
        }
    }

    fn message_session(&mut self, ctx: &mut Context, m: &Message) {
        let Some(c) = session(ctx) else { return };
        let (mut music, mut icons, mut menu) = (false, false, false);
        if m.member().as_deref() == Some("NameOwnerChanged") && m.interface().as_deref() == Some("org.freedesktop.DBus") {
            let a = m.arguments();
            let s = |i: usize| a.get(i).and_then(crate::bus::values::text).unwrap_or_default();
            music |= self.mpris.name_change(c, &s(0), &s(2));
            icons |= self.tray.name_change(c, &s(0), &s(2));
            menu |= icons;
        } else {
            music |= self.mpris.message(c, m);
            let (i, me) = self.tray.message(c, m);
            icons |= i;
            menu |= me;
        }
        if music {
            self.display_music();
        }
        if icons {
            self.display_tray();
        }
        if menu {
            self.display_menu(ctx);
        }
    }

    fn action(&mut self, msg: Msg, ctx: &mut Context) {
        // Any gesture elsewhere than in the menu or on a tray icon closes the open menu.
        if !matches!(msg, Msg::Tray { .. } | Msg::MenuChosen(_)) && self.tray.menu.is_some() {
            self.close_menu(ctx);
            if matches!(msg, Msg::MenuClose) {
                return;
            }
        }
        match msg {
            Msg::Logo => ctx.open(NamePiece::Launcher, ""),
            Msg::Power => ctx.open(NamePiece::Launcher, "alimentation"),
            Msg::Desktop(n) => {
                if ctx.gesture_hypr(&crate::bus::hypr::go_desktop(n)).is_err() {
                    eprintln!("coquille: bar: Hyprland unreachable (desktop {n})");
                }
            }
            Msg::Music => {
                if let Some(c) = session(ctx) {
                    self.mpris.toggle(c);
                }
            }
            Msg::DoNotDisturb => ctx.open(NamePiece::Notifications, TOGGLE_DO_NOT_DISTURB),
            // Red indicator clicked = stop the recording (same argument as Super+Alt+R).
            Msg::Recording => ctx.open(NamePiece::Dashboard, "enregistrer"),
            Msg::Volume => ctx.open(NamePiece::Settings, "son"),
            Msg::VolumeMute => self.wpctl(ctx, |c| c.launch(&["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])),
            Msg::Wheel(d) => {
                let (rest, step) = step_wheel(self.wheel, d);
                self.wheel = rest;
                if step != 0 {
                    let v = format!("{}%{}", 5 * step.unsigned_abs(), if step > 0 { '+' } else { '-' });
                    // `-l 1.0`: cap at 100 % (waybar: max-volume 100 by default).
                    self.wpctl(ctx, |c| c.launch(&["wpctl", "set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", v.as_str()]));
                }
            }
            Msg::BluetoothToggle => {
                if let Some(c) = system(ctx) {
                    self.network.toggle_bluetooth(c);
                }
            }
            Msg::BluetoothSettings => ctx.open(NamePiece::Settings, "bluetooth"),
            Msg::NetworkToggle => {
                if let Some(c) = system(ctx) {
                    self.network.toggle_wifi(c);
                }
            }
            Msg::NetworkSettings => ctx.open(NamePiece::Settings, "wifi"),
            Msg::Tray { index, button, x, right } => {
                let Some(c) = session(ctx) else { return };
                let menu = self.tray.click(c, index.max(0) as usize, button, x as i32);
                if menu {
                    self.menu_right = right;
                } else if self.tray.menu.is_none()
                    && let Some((id, _)) = &self.menu
                {
                    ctx.hide(*id);
                }
            }
            Msg::MenuChosen(i) => {
                let Some(c) = session(ctx) else { return };
                self.tray.choose(c, i);
                self.display_menu(ctx);
            }
            Msg::MenuClose => self.close_menu(ctx),
        }
    }
}

/// Image of a tray icon: given pixmap, otherwise file of the theme (`IconName`, `IconThemePath`, `Id`).
fn resolve_image(i: &tray::Item) -> slint::Image {
    if let Some((l, h, rgba)) = icons::choose_pixmap(&i.pixmaps, tray::SIZE) {
        return icons::image_rgba(l, h, &rgba);
    }
    let names = icons::names_tried(&i.icon, &i.id);
    match icons::find(&names, Some(i.path_theme.as_str())).and_then(|p| icons::load(&p)) {
        Some(im) => im,
        None => {
            eprintln!("coquille: bar: tray icon not found: {names:?}");
            slint::Image::default()
        }
    }
}

impl Piece for PieceBar {
    fn name(&self) -> NamePiece {
        NamePiece::Bar
    }

    fn start_when(&self) -> StartWhen {
        StartWhen::AtLogin
    }

    fn subscriptions(&self) -> Subscriptions {
        Subscriptions { hypr: true, minute: true, calls: &[WhichBus::Session], sound: true }
    }

    fn start(&mut self, ctx: &mut Context) -> Result<(), String> {
        // 🛑 AtLogin: NO request here (Hyprland, D-Bus, PipeWire): the bars are drawn first, the sources are asked in
        // `after_first_image` (route 54, 16/12/2026).
        let menu = ctx.create_surface(spec_menu(MENU_UNSHOWN, 0), MenuTray::new)?;
        let mid = menu.id();
        let e = ctx.sender();
        menu.on_chosen(move |i| e.send(Msg::MenuChosen(i)));
        menu.on_dismiss(ctx.sender().callback(Msg::MenuClose));
        menu.global::<Targets>().on_note(coquille_foundation::targets::callback("coquille-barre-menu", mid));
        self.menu = Some((mid, menu));
        self.follow_screens(ctx);
        if self.bars.is_empty() {
            return Err("no bar could be placed".into());
        }
        Ok(())
    }

    /// The sources, asked once the first image is out: SINGLE question to Hyprland, the rest arrives through the events.
    fn after_first_image(&mut self, ctx: &mut Context) {
        // Login sound (off by default; once per session, never at a restart: core `sons`).
        crate::sounds::connection(ctx);
        match common::desktop_active() {
            Some(n) => self.active = n,
            None => eprintln!("coquille: bar: Hyprland unreachable, active desktop unknown"),
        }
        // Each missing source is SAID and the bar goes on without it (never a missing bar for a bus).
        if let Some(c) = session(ctx) {
            let r = c
                .add_rule("type='signal',sender='org.freedesktop.DBus',interface='org.freedesktop.DBus',member='NameOwnerChanged'")
                .and_then(|_| self.mpris.start(c))
                .and_then(|_| self.tray.start(c));
            if let Err(e) = r {
                eprintln!("coquille: bar: session D-Bus: {e}");
            }
        }
        if let Some(c) = system(ctx)
            && let Err(e) = self.network.start(c)
        {
            eprintln!("coquille: bar: system D-Bus: {e}");
        }
        self.open_sound(ctx);
        let active = self.active;
        self.each(|ui| ui.set_active(active));
    }

    fn event(&mut self, ev: &Event, ctx: &mut Context) {
        if self.bars.is_empty() {
            return;
        }
        match ev {
            Event::ScreensChanges => self.follow_screens(ctx),
            // Bar closed by the compositor (screen removed or off): FREE, will serve again at the next EcransChanges.
            // ⚠️ DO NOT set it again here: the screen may still be announced (off), it would be closed at once.
            Event::WindowClosed(id) => {
                if let Some(b) = self.bars.iter_mut().find(|b| b.id == *id) {
                    b.screen = None;
                }
            }
            Event::Hypr(EventHypr::Desktop { id, .. }) => {
                self.active = *id;
                self.each(|ui| ui.set_active(*id));
            }
            Event::Minute => self.hour(),
            Event::CollectTargets => {
                for b in &self.bars {
                    coquille_foundation::collect_targets!(ctx, b.id, b.ui);
                }
                if let Some((id, menu)) = &self.menu {
                    coquille_foundation::collect_targets!(ctx, *id, menu);
                }
            }
            Event::MessageDBus { bus: WhichBus::Session, message } => self.message_session(ctx, message),
            Event::MessageDBus { bus: WhichBus::System, message } => {
                if let Some(c) = system(ctx)
                    && self.network.message(c, message)
                {
                    self.display_network();
                }
            }
            // Connection lost: the core says it and sends `known: false`; made again at the next gesture on the volume.
            Event::Sound(s) => {
                self.sound = s.clone();
                self.display_sound();
            }
            Event::Announcement(Announcement::DoNotDisturb(b)) => {
                self.do_not_disturb = *b;
                self.display_npd();
            }
            Event::Announcement(Announcement::Recording(b)) => {
                self.recording = *b;
                self.each(|ui| ui.set_recording(*b));
            }
            // The date (month and day names) is built in Rust: redone in the new language at once.
            Event::Announcement(Announcement::LanguageChanged) => self.hour(),
            Event::Internal(m) => {
                if let Some(msg) = m.downcast_ref::<Msg>() {
                    self.action(*msg, ctx);
                }
            }
            _ => {}
        }
    }

    fn call_dbus(&mut self, _bus: WhichBus, call: &Message, ctx: &mut Context) -> Option<Message> {
        let c = session(ctx)?;
        let r = self.tray.call(c, call);
        if r.is_some() {
            self.display_tray();
        }
        r
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn specs_valid_and_opaque() {
        use crate::bridge::spec::Corners;
        assert_eq!(spec().validate(), Ok(()));
        let m = spec_menu(200, 40);
        assert_eq!(m.validate(), Ok(()));
        assert_eq!(m.corners, Corners::Opaques, "square-cornered menu: no transparency");
        assert_eq!(spec_menu(0, 0).height, 1, "never a height 0 (stretched) without top+bottom anchoring");
        assert_eq!(spec_menu(100, 0).adjustment_valid(&spec_menu(300, 80), false), Ok(()), "the menu follows its icon");
    }

    #[test]
    fn one_bar_per_screen_and_hidden_bars_reused() {
        let e = |v: &[&str]| v.iter().map(|s| s.to_string()).collect::<Vec<_>>();
        let p = |v: &[Option<&str>]| v.iter().map(|o| o.map(String::from)).collect::<Vec<_>>();
        // No named screen: one bar set by the compositor.
        assert_eq!(bring_near(&[], &[]), (vec![], e(&[""])));
        // The screens arrive: the « compositor » bar is freed, one bar per screen.
        assert_eq!(bring_near(&e(&["DP-1", "HDMI-A-1"]), &p(&[Some("")])), (vec![0], e(&["DP-1", "HDMI-A-1"])));
        // Screen removed: its bar alone is freed; nothing to set.
        assert_eq!(bring_near(&e(&["DP-1"]), &p(&[Some("DP-1"), Some("HDMI-A-1")])), (vec![1], vec![]));
        // Plugged again: the screen is missing, a free bar exists (the reuse happens in suivre_ecrans).
        assert_eq!(bring_near(&e(&["DP-1", "HDMI-A-1"]), &p(&[Some("DP-1"), None])), (vec![], e(&["HDMI-A-1"])));
        assert_eq!(output(""), Output::Compositor);
    }

    #[test]
    fn height_of_menu() {
        // Read from the constants, never written again: they follow the grid of the theme (21/12/2026, 9 ⇒ 10).
        assert_eq!(height_menu(&[false, true, false], false), 2 * MENU_MARGIN + MENU_LINE + MENU_SEPARATOR + MENU_LINE);
        assert_eq!(height_menu(&[], true), 2 * MENU_MARGIN + MENU_LINE);
        assert_eq!((MENU_MARGIN, MENU_LINE, MENU_SEPARATOR), (6, 28, 10), "the menu's sizes of ui.slint (Theme.dim-*)");
    }

    #[test]
    fn wheel_by_notches_and_touchpad_accumulated() {
        assert_eq!(step_wheel(0.0, 15.0), (0.0, 1));
        assert_eq!(step_wheel(0.0, -30.0), (0.0, -2));
        let (r, p) = step_wheel(0.0, 4.0);
        assert_eq!(p, 0);
        let (r, p) = step_wheel(r, 4.0);
        assert_eq!(p, 0);
        let (_, p) = step_wheel(r, 8.0);
        assert_eq!(p, 1, "4 + 4 + 8 = 16: one step");
    }

    #[test]
    fn wired_glyphs_are_the_constants() {
        // Wiring guard: the bar writes no hard-coded glyph, everything comes from icons.rs.
        assert_eq!(sound::StateSound { known: true, percent: 80, mute: false, micro: false, camera: false }.icon(), icons::VOLUME_TOP);
    }

    // ------------------------------------------------------------ software rendering (visual proof)

    use slint::Rgb8Pixel;
    use slint::platform::software_renderer::{MinimalSoftwareWindow, RepaintBufferType};
    use slint::platform::{Platform, WindowAdapter, WindowEvent};
    use std::cell::RefCell;
    use std::rc::Rc;

    thread_local! {
        /// Last software window created (same principle as `bridge::ShellPlatform::last`).
        static LAST: RefCell<Option<Rc<MinimalSoftwareWindow>>> = const { RefCell::new(None) };
    }

    struct PlatformTrial;
    impl Platform for PlatformTrial {
        fn create_window_adapter(&self) -> Result<Rc<dyn WindowAdapter>, slint::PlatformError> {
            let f = MinimalSoftwareWindow::new(RepaintBufferType::NewBuffer);
            LAST.with(|d| *d.borrow_mut() = Some(f.clone()));
            Ok(f)
        }
    }

    fn take() -> Rc<MinimalSoftwareWindow> {
        LAST.with(|d| d.borrow_mut().take()).expect("window created by the test platform")
    }

    /// Renders the window into an RGB buffer (Slint's SOFTWARE rendering, the shell's).
    fn render(f: &MinimalSoftwareWindow, l: u32, h: u32) -> Vec<Rgb8Pixel> {
        f.window().set_size(slint::PhysicalSize::new(l, h));
        f.request_redraw();
        let mut t = vec![Rgb8Pixel::new(0, 0, 0); (l * h) as usize];
        f.draw_if_needed(|r| {
            r.render(&mut t, l as usize);
        });
        t
    }

    fn ppm(path: &std::path::Path, buffer: &[Rgb8Pixel], l: u32, h: u32) {
        let mut o = format!("P6\n{l} {h}\n255\n").into_bytes();
        for p in buffer {
            o.extend_from_slice(&[p.r, p.g, p.b]);
        }
        std::fs::write(path, o).expect("PPM write");
    }

    fn colors_distinct(t: &[Rgb8Pixel]) -> usize {
        let mut v: Vec<(u8, u8, u8)> = t.iter().map(|p| (p.r, p.g, p.b)).collect();
        v.sort_unstable();
        v.dedup();
        v.len()
    }

    /// Renders the bar (realistic state) and the tray menu in SOFTWARE rendering; writes PPMs if
    /// `APERCU` is set (converted to PNG by `magick`: visual proof). Always: the image is not
    /// plain (text and glyphs really drawn).
    /// The bar in a REALISTIC state (every icon of the right side, music, tray, recording): ONE copy for the render
    /// tests (software rendering below, square judge `every_window_of_the_piece_is_square`).
    fn fill_realistic(b: &Bar) {
        b.set_active(2);
        b.set_logo(icons::LOGO.into());
        b.set_hour("14:32".into());
        b.set_date(hour::date_long(5, 28, 11, 2026).into());
        b.set_music_visible(true);
        b.set_music_icon(icons::READING.into());
        b.set_music_title(mpris::truncate("Nujabes — Aruarian Dance", mpris::LENGTH_TITLE).into());
        let icons_tray: Vec<IconTray> = ["discord-tray", "steam_tray_mono"]
            .iter()
            .filter_map(|n| icons::find(&[n.to_string()], None).and_then(|p| icons::load(&p)))
            .map(|image| IconTray { image, name: "".into() })
            .collect();
        b.set_tray(ModelRc::new(VecModel::from(icons_tray)));
        b.set_npd_icon(icons::BELL.into());
        let e = sound::StateSound { known: true, percent: 45, mute: false, micro: true, camera: false };
        b.set_volume_known(true);
        b.set_volume_icon(e.icon().into());
        b.set_volume_text(e.text().into());
        b.set_micro(true);
        b.set_micro_icon(icons::MICRO.into());
        b.set_recording(true);
        b.set_recording_icon(icons::RECORDING.into());
        b.set_camera_icon(icons::CAMERA.into());
        b.set_bt_visible(true);
        b.set_bt_icon(icons::BLUETOOTH_CONNECTED.into());
        b.set_bt_text("1".into());
        b.set_bt_on(true);
        b.set_network_icon(icons::WIFI.into());
        b.set_network_text("62\u{202F}%".into());
        b.set_network_on(true);
        b.set_power_icon(icons::POWER.into());
    }

    #[test]
    fn bar_software_rendering() {
        let _ = slint::platform::set_platform(Box::new(PlatformTrial));
        let b = Bar::new().unwrap();
        let fb = take();
        fill_realistic(&b);
        b.show().unwrap();
        let (l, h) = (1920u32, HEIGHT);
        let t = render(&fb, l, h);
        assert!(colors_distinct(&t) > 20, "plain bar: nothing is drawn");

        // Hover on the time: the date in the session's language replaces the time.
        b.window().dispatch_event(WindowEvent::PointerMoved { position: slint::LogicalPosition::new(l as f32 / 2.0, 15.0) });
        let t2 = render(&fb, l, h);
        assert_ne!(t.iter().map(|p| (p.r, p.g, p.b)).collect::<Vec<_>>(), t2.iter().map(|p| (p.r, p.g, p.b)).collect::<Vec<_>>(), "hovering the time changes nothing");

        let m = MenuTray::new().unwrap();
        let fm = take();
        let lines = vec![
            LineMenu { text: "Ouvrir Discord".into(), separator: false, active: true, checked: -1, sub_menu: false },
            LineMenu { text: "".into(), separator: true, active: true, checked: -1, sub_menu: false },
            LineMenu { text: "Mute the microphone".into(), separator: false, active: true, checked: 1, sub_menu: false },
            LineMenu { text: "Mettre en sourdine".into(), separator: false, active: false, checked: 0, sub_menu: false },
            LineMenu { text: "Amis".into(), separator: false, active: true, checked: -1, sub_menu: true },
            LineMenu { text: "".into(), separator: true, active: true, checked: -1, sub_menu: false },
            LineMenu { text: "Quitter Discord".into(), separator: false, active: true, checked: -1, sub_menu: false },
        ];
        let seps: Vec<bool> = lines.iter().map(|l| l.separator).collect();
        m.set_lines(ModelRc::new(VecModel::from(lines)));
        m.show().unwrap();
        m.set_column_checked(true);
        let mh = height_menu(&seps, false);
        let _ = render(&fm, MENU_WIDTH, mh); // size set BEFORE the hover (otherwise no element touched)
        m.window().dispatch_event(WindowEvent::PointerMoved { position: slint::LogicalPosition::new(100.0, 6.0 + 28.0 + 9.0 + 14.0) });
        let tm = render(&fm, MENU_WIDTH, mh);
        assert!(colors_distinct(&tm) > 10, "plain menu: nothing is drawn");

        if let Some(d) = crate::preview_memory::folder() {
            ppm(&d.join("piece-barre.ppm"), &t, l, h);
            ppm(&d.join("piece-barre-date.ppm"), &t2, l, h);
            ppm(&d.join("piece-barre-menu.ppm"), &tm, MENU_WIDTH, mh);
        }
    }

    /// EXACT leak judge of every window this piece creates (16/12/2026, src/preview_memory.rs): opened and closed
    /// again and again, each one gives back every block, to the block. Guard `every_window_judged_without_leak`.
    #[test]
    fn every_window_of_the_piece_leaks_nothing() {
        crate::preview_memory::window_without_leak("Bar", crate::Bar::new, |_| ());
        crate::preview_memory::window_without_leak("MenuTray", crate::MenuTray::new, |_| ());
    }

    /// 🛑 Every window of the piece rendered SQUARE (18/12/2026, operator: « every screen square, nothing cut »): real
    /// and pseudo-language texts (+40 %), 1x and 2x, judged by the ONE layout judge. Guard `every_window_judged_square`.
    #[test]
    fn every_window_of_the_piece_is_square() {
        crate::preview_memory::window_judged_square("Bar", crate::Bar::new, fill_realistic, [1920, HEIGHT]);
        crate::preview_memory::window_judged_square("MenuTray", crate::MenuTray::new, |m| {
            let line = |text: &str, checked: i32, sub_menu: bool| LineMenu { text: text.into(), separator: false, active: true, checked, sub_menu };
            m.set_lines(ModelRc::new(VecModel::from(vec![
                line("Show the main window of the application", -1, false),
                LineMenu { separator: true, ..Default::default() },
                line("Start with the session", 1, false),
                line("Do not disturb", 0, false),
                line("Status", -1, true),
                LineMenu { active: false, ..line("Quit", -1, false) },
            ])));
            m.set_back(true);
            m.set_column_checked(true);
        }, [MENU_WIDTH, height_menu(&[false, true, false, false, false, false], true)]);
    }
}
