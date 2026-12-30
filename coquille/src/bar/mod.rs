//! PIECE « barre »: top bar, replaces waybar (parity with waybar.jsonc/waybar.css on 28/11/2026).
//! Left: logo (click = launcher) + workspace dots (click = go to the workspace) + the ACTIVE WINDOW (window.rs: name
//! that opens its menu and is dragged, minimize, maximize, close). A right click offers a menu (menus.rs). Centre: time (date in the session's language on
//! hover, pinned on click) + MPRIS music (click = play/pause). Right: microphone/camera indicators, icon tray
//! (StatusNotifierItem), tools, notifications (right click = do not disturb), volume (PipeWire), Bluetooth (BlueZ), network (NetworkManager), power.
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
pub use coquille_bar_ui::{Bar, IconTray, Targets};
// Traits that `slint!` brought into scope by itself (show, window, get::<Global>, map...): MUST stay here.
#[allow(unused_imports)]
use slint::{ComponentHandle as _, Global as _, ModelExt as _};

mod icons;
mod menus;
mod mpris;
mod tray;
mod network;
mod sound;
mod window;

use std::collections::HashMap;

use slint::{ModelRc, VecModel};

use crate::bus::dbus::{BusConnection, Message};
use coquille_menu::{LineMenu, Menu, Place};
use menus::Choice;
use sound::DisplaySound;
use crate::bus::hypr::window::Gesture;
use crate::bus::{hypr::common, names::DBUS, Announcement, TOGGLE_DO_NOT_DISTURB, Event, EventHypr, WhichBus};
use crate::piece::prelude::*;
use crate::bridge::spec::{Anchor, SurfaceLayer, Output, SpecSurface, Zone};

/// Height of the bar, edge line included (= reserved zone: windows start below).
pub const HEIGHT: u32 = 32;
/// Wheel: one mouse notch = 15 units (wl_pointer axis) ⇒ one volume step; the touchpad accumulates.
const NOTCH: f32 = 15.0;

pub fn spec() -> SpecSurface {
    let mut s = SpecSurface::new("coquille-barre", SurfaceLayer::Top, Anchor::TOP_FULL_WIDTH, 0, HEIGHT);
    s.zone = Zone::Reserved(HEIGHT);
    s
}

/// Bars whose buttons can be named, in the order of their screens' names: every bar has the same buttons, so the FIRST of a
/// name must always be on the same screen, whatever screens came and went; a bar without a screen is not there. PURE.
fn named_in_order(screens: &[Option<&str>]) -> Vec<usize> {
    let mut shown: Vec<usize> = (0..screens.len()).filter(|&i| screens[i].is_some()).collect();
    shown.sort_by_key(|&i| screens[i]);
    shown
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
    Tray { bar: IdSurface, index: i32, button: i32, x: f32, right: f32 },
    Bell,
    DoNotDisturb,
    Recording,
    Volume,
    VolumeMute,
    Wheel(f32),
    Bluetooth,
    BluetoothToggle,
    BluetoothSettings,
    Network,
    NetworkToggle,
    NetworkSettings,
    Power,
    MenuChosen(i32),
    MenuClose,
    /// Asks for a menu next to what was clicked on this bar.
    Ask(Asked, IdSurface, f32),
    /// The bare bar.
    Bare,
    Minimize,
    Maximize,
    Close,
    Grab(IdSurface, f32, f32),
    Drag(f32, f32),
    Drop,
}

/// Which menu is open.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Asked {
    Tray,
    Tools,
    Desktops,
    Window,
    SendTo,
}

#[derive(Default)]
pub struct PieceBar {
    bars: Vec<OneBar>,
    /// State replayed on a new bar (the other displays are recomputed from their sources).
    active: i32,
    recording: bool,
    sound_known: bool,
    /// The ONE menu of the bar (brick `menu`), created at start without a window.
    menu: Option<Menu>,
    /// What it shows, the bar that opened it, its place.
    opened: Option<(Asked, IdSurface, Place)>,
    /// What each of its lines does (the tray's lines are its own).
    choices: Vec<Option<Choice>>,
    window: window::ActiveWindow,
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
        on!(on_bell_click, Msg::Bell);
        on!(on_npd_click, Msg::DoNotDisturb);
        on!(on_bare_click, Msg::Bare);
        on!(on_window_minimize, Msg::Minimize);
        on!(on_window_maximize, Msg::Maximize);
        on!(on_window_close, Msg::Close);
        on!(on_window_drop, Msg::Drop);
        on!(on_recording_click, Msg::Recording);
        on!(on_volume_click, Msg::Volume);
        on!(on_volume_right, Msg::VolumeMute);
        on!(on_bt_left, Msg::Bluetooth);
        on!(on_bt_switch, Msg::BluetoothToggle);
        on!(on_bt_right, Msg::BluetoothSettings);
        on!(on_network_left, Msg::Network);
        on!(on_network_switch, Msg::NetworkToggle);
        on!(on_network_right, Msg::NetworkSettings);
        on!(on_power_click, Msg::Power);
        let e = ctx.sender();
        ui.on_desktop_click(move |n| e.send(Msg::Desktop(n)));
        let e = ctx.sender();
        ui.on_volume_wheel(move |d| e.send(Msg::Wheel(d)));
        let e = ctx.sender();
        ui.on_tray_click(move |index, button, x, right| e.send(Msg::Tray { bar: id, index, button, x, right }));
        let e = ctx.sender();
        ui.on_tools_click(move |right| e.send(Msg::Ask(Asked::Tools, id, right)));
        let e = ctx.sender();
        ui.on_desktops_menu(move |left| e.send(Msg::Ask(Asked::Desktops, id, left)));
        let e = ctx.sender();
        ui.on_window_menu(move |left| e.send(Msg::Ask(Asked::Window, id, left)));
        let e = ctx.sender();
        ui.on_window_grab(move |x, y| e.send(Msg::Grab(id, x, y)));
        let e = ctx.sender();
        ui.on_window_drag(move |x, y| e.send(Msg::Drag(x, y)));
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

    /// The active window, on the bar of its screen only.
    fn display_window(&self) {
        let w = self.window.shown.as_ref();
        for b in &self.bars {
            let here = w.filter(|w| self.bars.len() == 1 || w.screen.is_none() || w.screen == b.screen);
            if let Some(w) = here {
                b.ui.set_window_name(w.name.as_str().into());
                b.ui.set_window_maximised(w.maximised);
            }
            b.ui.set_window_visible(here.is_some());
        }
    }

    /// The active window may have changed: read again; its open menu speaks of another one ⇒ closed.
    fn follow_window(&mut self, ctx: &mut Context) {
        let before = self.window.shown.as_ref().map(|w| w.address.clone());
        if self.window.read(ctx) {
            self.display_window();
            let same = before == self.window.shown.as_ref().map(|w| w.address.clone());
            if !same && matches!(self.opened, Some((Asked::Window | Asked::SendTo, ..))) {
                self.close_menu(ctx);
            }
        }
    }

    fn gesture(&self, ctx: &mut Context, lua: Option<crate::bus::hypr::Lua>) {
        if let Some(Err(e)) = lua.map(|l| ctx.gesture_hypr(&l)) {
            eprintln!("coquille: bar: {e}");
        }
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
                        ui.set_tools_icon(icons::TOOLS.into());
                        ui.set_minimize_icon(icons::MINIMIZE.into());
                        ui.set_maximize_icon(icons::MAXIMIZE.into());
                        ui.set_restore_icon(icons::RESTORE.into());
                        ui.set_close_icon(icons::CLOSE.into());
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
        self.display_window();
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

    /// Closes the open menu, if any: what it was and on which bar.
    fn close_menu(&mut self, ctx: &mut Context) -> Option<(Asked, IdSurface)> {
        self.tray.menu = None;
        self.choices.clear();
        if let Some(m) = &mut self.menu {
            m.hide(ctx);
        }
        self.opened.take().map(|(asked, bar, _)| (asked, bar))
    }

    fn show_menu(&mut self, ctx: &mut Context, lines: Vec<LineMenu>, back: bool) {
        let (Some(m), Some((_, bar, place))) = (&mut self.menu, self.opened) else { return };
        let screen = self.bars.iter().find(|b| b.id == bar).and_then(|b| b.screen.clone()).unwrap_or_default();
        m.show(ctx, Some(bar), (place, output(&screen)), lines, back);
    }

    /// Opens one of the bar's own menus.
    fn open_menu(&mut self, ctx: &mut Context, asked: Asked, bar: IdSurface, place: Place) {
        let lines = match (asked, &self.window.shown) {
            (Asked::Tools, _) => menus::tools(self.do_not_disturb),
            (Asked::Desktops, _) => menus::desktops(),
            (Asked::Window, Some(w)) => menus::window(w, self.bars.iter().filter(|b| b.screen.is_some()).count()),
            (Asked::SendTo, Some(_)) => menus::send_to(),
            _ => return,
        };
        self.opened = Some((asked, bar, place));
        let (lines, choices) = lines.into_iter().unzip();
        self.choices = choices;
        self.show_menu(ctx, lines, asked == Asked::SendTo);
    }

    /// Line `i` of the bar's own menu (-1 = « Back »).
    fn chosen(&mut self, ctx: &mut Context, i: i32) {
        let choice = usize::try_from(i).ok().and_then(|i| self.choices.get(i).copied().flatten());
        let Some((asked, bar, place)) = self.opened else { return };
        self.close_menu(ctx);
        match choice {
            Some(Choice::Window(g)) => self.gesture(ctx, self.window.gesture(g)),
            Some(Choice::Open(piece, argument)) => ctx.open(piece, argument),
            Some(Choice::Desktop(lua)) => self.gesture(ctx, Some(lua())),
            Some(Choice::SendTo) => self.open_menu(ctx, Asked::SendTo, bar, place),
            None if asked == Asked::SendTo => self.open_menu(ctx, Asked::Window, bar, place),
            None => {}
        }
    }

    /// Shows the tray menu as described by `tray.menu` (nothing ⇒ hides it).
    fn display_menu(&mut self, ctx: &mut Context) {
        if !tray_open(&self.opened) {
            return;
        }
        let Some(m) = &self.tray.menu else {
            self.close_menu(ctx);
            return;
        };
        let Some(root) = &m.root else { return }; // layout not received yet
        let back = !m.battery.is_empty();
        let lines: Vec<LineMenu> = root
            .level(&m.battery)
            .lines()
            .into_iter()
            .map(|n| LineMenu {
                text: n.text.clone().into(),
                separator: n.separator,
                active: n.active,
                checked: n.checked.map_or(-1, |c| c as i32),
                sub_menu: !n.children.is_empty(),
            })
            .collect();
        self.show_menu(ctx, lines, back);
    }

    fn message_session(&mut self, ctx: &mut Context, m: &Message) {
        let Some(c) = session(ctx) else { return };
        let (mut music, mut icons, mut menu) = (false, false, false);
        if m.member().as_deref() == Some("NameOwnerChanged") && m.interface().as_deref() == Some(DBUS) {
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
        // Any gesture on the bar closes the open menu; the button that opened it does nothing more. The tray keeps its own.
        let tray = matches!(msg, Msg::Tray { .. }) && tray_open(&self.opened);
        let closed = if tray || matches!(msg, Msg::MenuChosen(_)) { None } else { self.close_menu(ctx) };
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
            Msg::Bell => ctx.open(NamePiece::Notifications, "historique"),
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
            // On: its settings, never cut by a click that only wanted to see.
            Msg::Bluetooth if self.network.bt.button().on => ctx.open(NamePiece::Settings, "bluetooth"),
            Msg::Network if self.network.nm.button().on => ctx.open(NamePiece::Settings, "wifi"),
            Msg::Bluetooth | Msg::BluetoothToggle => {
                if let Some(c) = system(ctx) {
                    self.network.toggle_bluetooth(c);
                }
            }
            Msg::BluetoothSettings => ctx.open(NamePiece::Settings, "bluetooth"),
            Msg::Network | Msg::NetworkToggle => {
                if let Some(c) = system(ctx) {
                    self.network.toggle_wifi(c);
                }
            }
            Msg::NetworkSettings => ctx.open(NamePiece::Settings, "wifi"),
            Msg::Tray { bar, index, button, x, right } => {
                let Some(c) = session(ctx) else { return };
                if self.tray.click(c, index.max(0) as usize, button, x as i32) {
                    self.opened = Some((Asked::Tray, bar, Place::UnderFromRight(right as i32)));
                } else if self.tray.menu.is_none() {
                    self.close_menu(ctx);
                }
            }
            Msg::MenuChosen(i) if tray_open(&self.opened) => {
                let Some(c) = session(ctx) else { return };
                self.tray.choose(c, i);
                self.display_menu(ctx);
            }
            Msg::MenuChosen(i) => self.chosen(ctx, i),
            Msg::Ask(asked, bar, _) if closed == Some((asked, bar)) => {}
            Msg::Ask(asked, bar, x) => {
                let place = if asked == Asked::Tools { Place::UnderFromRight(x as i32) } else { Place::UnderFromLeft(x as i32) };
                self.open_menu(ctx, asked, bar, place);
            }
            Msg::Minimize => self.gesture(ctx, self.window.gesture(Gesture::Minimize)),
            Msg::Maximize => {
                let maximised = self.window.shown.as_ref().is_some_and(|w| w.maximised);
                self.gesture(ctx, self.window.gesture(if maximised { Gesture::Restore } else { Gesture::Maximize }));
            }
            Msg::Close => self.gesture(ctx, self.window.gesture(Gesture::Close)),
            Msg::Grab(bar, x, y) => {
                let screen = self.bars.iter().find(|b| b.id == bar).and_then(|b| b.screen.clone()).unwrap_or_default();
                self.window.grab(ctx, &screen, (x as i32, y as i32));
            }
            Msg::Drag(x, y) => self.window.drag_to(ctx, (x as i32, y as i32)),
            Msg::Drop => {
                let focus = self.window.drop();
                self.gesture(ctx, focus);
                self.follow_window(ctx);
            }
            Msg::MenuClose | Msg::Bare => {}
        }
    }
}

fn tray_open(opened: &Option<(Asked, IdSurface, Place)>) -> bool {
    matches!(opened, Some((Asked::Tray, ..)))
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
        let (chosen, dismiss) = (ctx.sender(), ctx.sender());
        self.menu = Some(Menu::new("coquille-barre-menu", move |i| chosen.send(Msg::MenuChosen(i)), move || dismiss.send(Msg::MenuClose)));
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
                .add_rule(&format!("type='signal',sender='{DBUS}',interface='{DBUS}',member='NameOwnerChanged'"))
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
        self.follow_window(ctx);
    }

    fn event(&mut self, ev: &Event, ctx: &mut Context) {
        if self.bars.is_empty() {
            return;
        }
        if self.menu.as_mut().is_some_and(|m| m.left(ev, ctx)) {
            self.close_menu(ctx);
        }
        if matches!(ev, Event::Hypr(e) if window::concerns(e)) {
            self.follow_window(ctx);
        }
        match ev {
            Event::ScreensChanges => {
                self.follow_screens(ctx);
                self.follow_window(ctx);
            }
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
                for i in named_in_order(&self.bars.iter().map(|b| b.screen.as_deref()).collect::<Vec<_>>()) {
                    coquille_foundation::collect_targets!(ctx, self.bars[i].id, self.bars[i].ui);
                }
                if let Some(menu) = &self.menu {
                    menu.collect(ctx);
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
            Event::Announcement(Announcement::LanguageChanged) => {
                self.hour();
                self.window.forget_names();
                self.follow_window(ctx);
            }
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
mod tests;
