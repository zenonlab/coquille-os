//! PIECE « notifications »: `org.freedesktop.Notifications` server (« Desktop Notifications » specification 1.2)
//! that replaces mako, cards at the top right, history (Super+Shift+N), « do not disturb ».
//!
//! Map: `request.rs` (BOUNDED decoding of `Notify`, pure) · `state.rs` (waiting queue, groups, bounded history,
//! do not disturb: pure, tested) · `ui.slint` (surfaces) · this file (bus, surfaces, timer).
//!
//! CONTRAT D-Bus (bus de session) :
//! - `org.freedesktop.Notifications` on `/org/freedesktop/Notifications`: `Notify`, `CloseNotification`,
//!   `GetCapabilities` (actions, body, icon-static, persistence), `GetServerInformation` ; signaux
//!   `NotificationClosed(u id, u reason)` and `ActionInvoked(u id, s key)`.
//! - `fr.coquille.Notifications` on `/fr/coquille/Notifications` (name `fr.coquille.Coquille`), for the bar:
//!   `StateDoNotDisturb() -> (b active, b manual, b full_screen)`, `DefineDoNotDisturb(b manual)`,
//!   `ToggleDoNotDisturb() -> b active`, `OpenHistory()` ; signal `NePasDerangerChange(b actif, b manuel,
//!   b fullscreen)` at each change.
//! - `Ouvrir` (shortcuts): `historique` (or empty) = toggles the panel; `ne-pas-deranger` = toggles;
//!   `ne-pas-deranger:1|0`; `effacer` = empties the history; `fermer-tout` = closes the cards.
//!
//! 🛑 NAME `org.freedesktop.Notifications`: asked ONLY if mako cannot hold it. mako installed
//! (`mako` found in the PATH) ⇒ the piece does NOT ASK for it at start (otherwise, at the start of the session,
//! the shell started before mako would steal the name from it). The name is freed (mako stopped, signal `NameOwnerChanged`)
//! ⇒ the piece takes it at once (without queue: `DO_NOT_QUEUE`, never stolen from a live owner).
//! 🛑 Expirations: ONE `slint::Timer` set on the next deadline (`State::next_deadline`), never
//! polling. Countdown bar (timed card) = linear Slint animation (repaints 2 px per frame).
//! 🛑 « Do not disturb » exceptions: `$XDG_CONFIG_HOME/coquille/ne-pas-deranger.txt` (one application per line,
//! read at start, 64 KiB and `MAX_EXCEPTIONS` lines at most). Critical urgency: always goes through.

// Core seen under `crate::` (one crate per piece since 29/11/2026: the paths stay those of before).
// Global import: a `use crate::files;` of the piece masks it without conflict.
#[allow(unused_imports)]
use coquille_foundation::*;

pub mod request;
pub mod state;
pub mod rules;
#[cfg(test)]
mod preview;

// Interface = crate `coquille-notifications-ui` (src/notifications/ui.rs): never `slint!` here (tests/statique/11-crates-ui.sh).
pub use coquille_notifications_ui::{Card, Targets, GroupNotifs, History, Line};
// Traits that `slint!` brought into scope by itself (show, window, get::<Global>, map...): MUST stay here.
#[allow(unused_imports)]
use slint::{ComponentHandle as _, Global as _, ModelExt as _};

use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::time::Instant;

use slint::{Image, ModelRc, Rgba8Pixel, SharedPixelBuffer, SharedString, VecModel};

use crate::bus::dbus::Genre;
use crate::bus::{Announcement, CHECK_DND_SCHEDULE, TOGGLE_DO_NOT_DISTURB, Event, EventHypr, Message, WhichBus, Value};
use crate::piece::prelude::*;
use crate::bridge::spec::{Anchor, SurfaceLayer, SpecWindow, SpecSurface};
use request::{Delay, Request, Icon, Pixels, Urgency};
use state::{State, Group, Notif, Reason};

pub const NAME: &str = "org.freedesktop.Notifications";
pub const PATH: &str = "/org/freedesktop/Notifications";
pub const IFACE_COQUILLE: &str = "fr.coquille.Notifications";
pub const PATH_COQUILLE: &str = "/fr/coquille/Notifications";

/// Width of a card (mako.ini `width=360` + inner margin) and gaps.
pub const WIDTH: u32 = 380;
const MARGIN_TOP: i32 = 10;
const MARGIN_RIGHT: i32 = 10;
const GAP: i32 = 8;
const WIDTH_HISTORY: u32 = 400;
/// Height set as long as the content has not been painted (see `height_measured`).
pub const HEIGHT_TEMPORARY: u32 = 90;

/// Height wanted by the group, `None` as long as Slint has not created its `for`/`if` elements (which only happens at
/// PAINTING, measured on 28/11: before, only the 2 px frame counts).
pub fn height_measured(ui: &GroupNotifs) -> Option<u32> {
    let h = ui.get_height_wanted();
    if h > 2.5 { Some(h.ceil() as u32) } else { None }
}
/// Theme icons kept in memory (name ⇒ image); beyond, the table starts again from zero.
const MAX_CACHE_ICONS: usize = 64;
const MAX_BYTES_EXCEPTIONS: u64 = 64 * 1024;

fn spec_group(i: usize) -> SpecSurface {
    const NAMES: [&str; state::MAX_GROUPS_VISIBLE] = ["coquille-notif-1", "coquille-notif-2", "coquille-notif-3"];
    let mut s = SpecSurface::new(NAMES[i], SurfaceLayer::Superposition, Anchor::TOP_RIGHT, WIDTH, HEIGHT_TEMPORARY);
    s.margins = [MARGIN_TOP, MARGIN_RIGHT, 0, 0];
    s
}

/// Notification centre: NORMAL WINDOW (since 28/11; it was a full-height layer surface, square),
/// rounded and edged with neon by Hyprland. Height = that of the screen, given by the `size` rule of hyprland.lua
/// (`size_by_rule`); 640 = fallback. Closes on Esc, Super+N, Super+Q and when it loses the keyboard.
/// 🛑 Class `coquille-historique` ALSO written in hyprland.lua (floating, on the right under the bar): the two together.
pub fn spec_history() -> SpecWindow {
    SpecWindow { size_by_rule: true, ..SpecWindow::fixed("coquille-historique", "Notifications", WIDTH_HISTORY, 640) }
}

/// Messages of the Slint callbacks (and of the timer) to the piece itself.
enum Msg {
    Close(u32),
    CloseGroup(String),
    Action(u32, usize),
    Clicked(u32),
    Toggle(String),
    OpenHistory,
    Deadline,
    HistClose,
    HistErase,
    HistDnd,
    HistToggle(String),
    /// A group surface was painted and its wanted height changed: place the stack again.
    Height,
}

/// Pixels of `image-data` (RGB or RGBA non-premultiplied, with a row stride) ⇒ Slint image.
/// Nested loop O(width × height) = a pixel copy, bounded by `request::MAX_BYTES_IMAGE`.
pub fn image_pixels(p: &Pixels) -> Image {
    let (l, h, step) = (p.width as usize, p.height as usize, p.step as usize);
    let channels = if p.alpha { 4 } else { 3 };
    let mut buffer = SharedPixelBuffer::<Rgba8Pixel>::new(p.width, p.height);
    let dst = buffer.make_mut_slice();
    for y in 0..h {
        let line = &p.bytes[y * step..y * step + l * channels];
        for x in 0..l {
            let s = &line[x * channels..x * channels + channels];
            dst[y * l + x] = Rgba8Pixel { r: s[0], g: s[1], b: s[2], a: if p.alpha { s[3] } else { 255 } };
        }
    }
    Image::from_rgba8(buffer)
}

fn image_svg(p: &std::path::Path) -> Option<Image> {
    if p.extension().and_then(|e| e.to_str()) != Some("svg") {
        return None;
    }
    std::fs::read(p).ok().and_then(|o| Image::load_from_svg_data(&o).ok())
}

/// Longest side of an `image-path` PNG thumbnail (2 × the 40 px vignette: sharp after reduction).
pub const SIDE_THUMBNAIL: u32 = 80;
/// Maximum size of a PNG file read for a thumbnail (beyond: the application's icon, never 100 MB in memory).
pub const MAX_FILE_PNG: u64 = 32 << 20;

/// Thumbnail of an image file (`image-path`): SVG as is, PNG decoded by the core (`png_read`) then REDUCED
/// (source pixels released at once). Other format, file too big or unreadable: `None` (the application's icon),
/// said in the journal.
pub fn image_file(p: &std::path::Path) -> Option<Image> {
    if p.extension().and_then(|e| e.to_str()).is_some_and(|e| e.eq_ignore_ascii_case("png")) {
        if std::fs::metadata(p).ok()?.len() > MAX_FILE_PNG {
            eprintln!("coquille: notifications: {}: too big for a thumbnail", p.display());
            return None;
        }
        let o = std::fs::read(p).ok()?;
        return match crate::png_read::read(&o) {
            Ok(i) => {
                let m = crate::png_read::thumbnail(&i, SIDE_THUMBNAIL);
                drop(i);
                Some(coquille_foundation::image_rgba(&m))
            }
            Err(e) => {
                eprintln!("coquille: notifications: {}: {e}", p.display());
                None
            }
        };
    }
    image_svg(p)
}

/// Resolved icons: theme (bounded cache) and notification images (by id, removed on closing).
#[derive(Default)]
pub struct Icons {
    theme: HashMap<String, Option<Image>>,
    pixels: HashMap<u32, Image>,
}

impl Icons {
    fn named(&mut self, name: &str) -> Option<Image> {
        if let Some(i) = self.theme.get(name) {
            return i.clone();
        }
        if self.theme.len() >= MAX_CACHE_ICONS {
            self.theme.clear();
        }
        let i = crate::icons::find(&[name], &crate::icons::NOTIFICATIONS, None).and_then(|p| image_svg(&p));
        self.theme.insert(name.to_string(), i.clone());
        i
    }

    /// Image of a live notification (`id` Some) or of a history entry (`id` None: no cache).
    pub fn image(&mut self, id: Option<u32>, icon: &Icon, input_desktop: Option<&str>) -> Option<Image> {
        let found = match icon {
            Icon::Pixels(p) => match id {
                Some(id) => Some(self.pixels.entry(id).or_insert_with(|| image_pixels(p)).clone()),
                None => Some(image_pixels(p)),
            },
            // File: read ONCE per live notification (cache by id, like the pixels), never at each
            // repaint; the history (id None) reads the file again.
            Icon::Path(c) => match id {
                Some(id) => match self.pixels.get(&id) {
                    Some(i) => Some(i.clone()),
                    None => {
                        let i = image_file(std::path::Path::new(c));
                        if let Some(i) = &i {
                            self.pixels.insert(id, i.clone());
                        }
                        i
                    }
                },
                None => image_file(std::path::Path::new(c)),
            },
            Icon::Name(n) => self.named(n),
            Icon::None => None,
        };
        found.or_else(|| input_desktop.and_then(|e| self.named(e)))
    }

    fn forget(&mut self, id: u32) {
        self.pixels.remove(&id);
    }
}

pub fn initial(app: &str) -> String {
    app.chars().find(|c| c.is_alphanumeric()).map(|c| c.to_uppercase().collect()).unwrap_or_else(|| "•".into())
}

fn labels_actions(d: &Request) -> Vec<&(String, String)> {
    d.actions.iter().filter(|(key, _)| key != "default").collect()
}

/// Notification ⇒ Slint card (countdown computed at `maintenant`).
pub fn card(n: &Notif, icons: &mut Icons, now: Instant) -> Card {
    let image = icons.image(Some(n.id), &n.d.icon, n.d.input_desktop.as_deref());
    let (timed, rest, remaining) = match (n.d.delay, n.deadline()) {
        (Delay::Minute(total), Some(end)) if total > 0 => {
            let r = end.saturating_duration_since(now).as_millis().min(total as u128) as u32;
            (true, r as f32 / total as f32, r as i32)
        }
        _ => (false, 0.0, 0),
    };
    let actions: Vec<SharedString> = labels_actions(&n.d).into_iter().map(|(_, l)| SharedString::from(l.as_str())).collect();
    Card {
        id: n.id as i32,
        title: n.d.title.as_str().into(),
        body: n.d.body.as_str().into(),
        hour: n.hour.as_str().into(),
        a_icon: image.is_some(),
        icon: image.unwrap_or_default(),
        initial: initial(&n.d.app).into(),
        urgent: n.d.urgency == Urgency::Critical,
        timed,
        rest,
        remaining_ms: remaining,
        actions: ModelRc::new(VecModel::from(actions)),
        click_default: n.d.actions.iter().any(|(c, _)| c == "default"),
    }
}

/// Fills the surface of a group. `attente` = queued notifications (said under the last group only).
pub fn fill_group(ui: &GroupNotifs, g: &Group<'_>, wait: usize, icons: &mut Icons, now: Instant) {
    let shown = if g.notifs.len() > 1 && g.open { state::MAX_CARDS_GROUP_OPEN } else { 1 };
    let cards: Vec<Card> = g.notifs.iter().take(shown).map(|n| card(n, icons, now)).collect();
    let app = if g.app.is_empty() { "Notification" } else { g.app.as_str() };
    ui.set_app(app.into());
    ui.set_key(g.key.as_str().into());
    ui.set_number(g.notifs.len() as i32);
    ui.set_open(g.open);
    ui.set_masks(g.notifs.len().saturating_sub(cards.len()) as i32);
    ui.set_wait(wait as i32);
    ui.set_urgent(cards.iter().any(|c| c.urgent));
    ui.set_cards(ModelRc::new(VecModel::from(cards)));
}

/// Lines of the history panel (header per application, entries if expanded).
pub fn lines_history(e: &State, icons: &mut Icons) -> Vec<Line> {
    let mut v = Vec::new();
    for (key, collapsed, inputs) in e.groups_history() {
        let app = inputs.first().map(|x| x.app.as_str()).filter(|a| !a.is_empty()).unwrap_or("Notification");
        v.push(Line { genre: 0, key: key.as_str().into(), app: app.into(), number: inputs.len() as i32, collapsed, ..Default::default() });
        if collapsed {
            continue;
        }
        for x in inputs {
            let image = icons.image(None, &x.icon, None);
            v.push(Line {
                genre: 1,
                key: key.as_str().into(),
                app: x.app.as_str().into(),
                title: x.title.as_str().into(),
                body: x.body.as_str().into(),
                hour: x.hour.as_str().into(),
                a_icon: image.is_some(),
                icon: image.unwrap_or_default(),
                initial: initial(&x.app).into(),
                urgent: x.urgency == Urgency::Critical,
                missed: x.missed,
                ..Default::default()
            });
        }
    }
    v
}

/// Is the program `nom` installed (in the PATH)? One-off reading of the file system.
fn installed(name: &str) -> bool {
    std::env::var_os("PATH").is_some_and(|p| std::env::split_paths(&p).any(|d| d.join(name).is_file()))
}

fn read_file_exceptions() -> Vec<String> {
    use std::io::Read;
    let Some(path) = xdg::config().map(|b| b.join("coquille/ne-pas-deranger.txt")) else { return Vec::new() };
    let mut text = String::new();
    match std::fs::File::open(&path) {
        Ok(f) => {
            if let Err(e) = f.take(MAX_BYTES_EXCEPTIONS).read_to_string(&mut text) {
                eprintln!("coquille: {} unreadable: {e}", path.display());
            }
        }
        Err(_) => return Vec::new(),
    }
    state::read_exceptions(&text)
}

const INTROSPECTION: &str = r#"<!DOCTYPE node PUBLIC "-//freedesktop//DTD D-BUS Object Introspection 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/introspect.dtd">
<node>
 <interface name="org.freedesktop.Notifications">
  <method name="Notify"><arg type="s" direction="in"/><arg type="u" direction="in"/><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="as" direction="in"/><arg type="a{sv}" direction="in"/><arg type="i" direction="in"/><arg type="u" direction="out"/></method>
  <method name="CloseNotification"><arg type="u" direction="in"/></method>
  <method name="GetCapabilities"><arg type="as" direction="out"/></method>
  <method name="GetServerInformation"><arg type="s" direction="out"/><arg type="s" direction="out"/><arg type="s" direction="out"/><arg type="s" direction="out"/></method>
  <signal name="NotificationClosed"><arg type="u"/><arg type="u"/></signal>
  <signal name="ActionInvoked"><arg type="u"/><arg type="s"/></signal>
 </interface>
 <interface name="fr.coquille.Notifications">
  <method name="EtatNePasDeranger"><arg type="b" direction="out"/><arg type="b" direction="out"/><arg type="b" direction="out"/></method>
  <method name="DefinirNePasDeranger"><arg type="b" direction="in"/></method>
  <method name="BasculerNePasDeranger"><arg type="b" direction="out"/></method>
  <method name="OuvrirHistorique"/>
  <signal name="NePasDerangerChange"><arg type="b"/><arg type="b"/><arg type="b"/></signal>
 </interface>
 <interface name="org.freedesktop.DBus.Introspectable"><method name="Introspect"><arg type="s" direction="out"/></method></interface>
</node>
"#;

#[derive(Default)]
pub struct PieceNotifications {
    state: State,
    icons: Icons,
    /// One entry per visible group (`MAX_GROUPS_VISIBLE`): a card surface exists ONLY while it shows a group.
    slots: Vec<Option<(IdSurface, Win<GroupNotifs>)>>,
    history: Option<(IdSurface, Win<History>)>,
    /// True = the piece holds `org.freedesktop.Notifications`.
    server: bool,
    timer: Option<slint::Timer>,
    /// Ids of the « do not disturb » summaries (internal notifications: click = history, no D-Bus signal).
    summarys: HashSet<u32>,
    /// Number of occupied slots and last known height of each.
    places: usize,
    heights: Vec<u32>,
    /// Last « do not disturb » state ANNOUNCED to the other pieces (`Announcement::DoNotDisturb`); None = never.
    announcement: Option<bool>,
    /// Side of the do-not-disturb SCHEDULE at the last look (inside = true); None = never looked or schedule off.
    /// 🛑 Only a change of side flips the state (`dnd_schedule::transition`): a manual change is kept until then.
    schedule_last: Option<bool>,
}

/// The announcement to publish: at start (nothing announced), then at EACH change of the active state, whatever
/// its cause (shortcut, bar, panel, D-Bus, fullscreen). PURE, tested.
pub fn announcement_due(last: Option<bool>, active: bool) -> Option<Announcement> {
    (last != Some(active)).then_some(Announcement::DoNotDisturb(active))
}

/// « +N waiting » shown on the LAST visible card only (the one nearest the queue); every other card shows 0.
/// Pure, so a test sees it (11/12/2026: the inline `i == last` mutated to `!=` was seen by no route).
fn waiting_shown(i: usize, last: usize, wait: usize) -> usize {
    if i == last { wait } else { 0 }
}

impl PieceNotifications {
    /// Asks for the name if mako cannot hold it. `release` = called because the name was just freed.
    fn attempt_name(&mut self, ctx: &mut Context, release: bool) {
        if self.server {
            return;
        }
        if !release && installed("mako") {
            eprintln!("coquille: mako is installed, it keeps {NAME}; the notifications piece takes over if it stops");
            return;
        }
        match ctx.dbus(WhichBus::Session).and_then(|c| c.ask_name(NAME)) {
            Ok(true) => {
                self.server = true;
                eprintln!("coquille: notification server ({NAME})");
            }
            Ok(false) => eprintln!("coquille: {NAME} is held by another server"),
            Err(e) => eprintln!("coquille: {NAME}: {e}"),
        }
    }

    fn signal(&self, ctx: &mut Context, path: &str, iface: &str, name: &str, values: &[Value]) {
        let r = Message::signal(path, iface, name).and_then(|mut m| {
            m.add(values)?;
            ctx.dbus(WhichBus::Session)?.send(&m)
        });
        if let Err(e) = r {
            eprintln!("coquille: signal {name}: {e}");
        }
    }

    fn closed(&mut self, ctx: &mut Context, id: u32, reason: Reason) {
        self.icons.forget(id);
        if self.summarys.remove(&id) {
            return;
        }
        self.signal(ctx, PATH, NAME, "NotificationClosed", &[Value::U32(id), Value::U32(reason as u32)]);
    }

    /// Dismisses the visible notifications: all (`None`) or those of the group `key`. ONE copy (guard 90).
    fn reject_visible(&mut self, ctx: &mut Context, key: Option<&str>) {
        let ids: Vec<u32> =
            self.state.groups_visible().iter().filter(|g| key.is_none_or(|c| g.key == c)).flat_map(|g| g.notifs.iter().map(|n| n.id)).collect();
        for id in ids {
            self.close(ctx, id, Reason::Rejected);
        }
    }

    fn close(&mut self, ctx: &mut Context, id: u32, reason: Reason) {
        if self.state.close(id, reason) {
            self.closed(ctx, id, reason);
        }
    }

    fn action(&mut self, ctx: &mut Context, id: u32, key: &str) {
        if !self.summarys.contains(&id) {
            self.signal(ctx, PATH, NAME, "ActionInvoked", &[Value::U32(id), Value::Str(key.into())]);
        }
        self.close(ctx, id, Reason::Rejected);
    }

    fn receive(&mut self, ctx: &mut Context, d: Request) -> u32 {
        if d.urgency == Urgency::Critical {
            // Alert sound (off by default, core `sons`): critical = shown even in « do not disturb ».
            crate::sounds::play(ctx, crate::sounds::Sound::Alert);
        }
        let hour = chrono::Local::now().format("%H:%M").to_string();
        let r = self.state.receive(d, hour, Instant::now());
        for id in r.evicted {
            self.closed(ctx, id, Reason::Undefined);
        }
        if !r.shown {
            // Put into the history (do not disturb, banners off) or dropped (application muted): closed for the
            // client (reason 4, « undefined »).
            self.closed(ctx, r.id, Reason::Undefined);
        }
        if r.new_app {
            self.keep_apps(ctx);
        }
        r.id
    }

    /// Per-application settings file: `$XDG_CONFIG_HOME/coquille/notifications-applis.txt` (bounded: `rules`).
    fn file_apps() -> Option<PathBuf> {
        xdg::config().map(|c| c.join("coquille").join(rules::FILE))
    }

    /// Writes the list (atomic write) and announces it to Settings.
    fn keep_apps(&mut self, ctx: &mut Context) {
        if let Some(f) = Self::file_apps()
            && let Err(e) = f.parent().map(std::fs::create_dir_all).transpose().map_err(|e| e.to_string()).and_then(|_| files::write_atomic(&f, rules::write(&self.state.apps).as_bytes()))
        {
            eprintln!("coquille: notifications: {}: {e}", f.display());
        }
        ctx.announce(rules::announcement(&self.state.apps));
    }

    /// 🛑 Contract `bus::Announcement::DoNotDisturb` (owner: this piece): MUST be called at start and
    /// after any change. Reader: the bar (bell).
    fn announce_dnd(&mut self, ctx: &Context) {
        let active = self.state.do_not_disturb();
        if let Some(a) = announcement_due(self.announcement, active) {
            ctx.announce(a);
            self.announcement = Some(active);
        }
    }

    /// Scheduled do not disturb (`dnd_schedule.rs`, switch `DndSchedule`): read again on the disk at each look (the
    /// core's aligned minute, the start, or Settings' `CHECK_DND_SCHEDULE`); a boundary crossed sets the MANUAL state,
    /// exactly as the shortcut would (bell, gauge and summary follow the same door).
    /// `true` = the state was changed (the caller redraws).
    fn check_schedule(&mut self, ctx: &mut Context) -> bool {
        if !crate::switches::Switch::DndSchedule.active() {
            self.schedule_last = None;
            return false;
        }
        let now = crate::dnd_schedule::active_at(&crate::dnd_schedule::load(), crate::dnd_schedule::minute_now());
        let wanted = crate::dnd_schedule::transition(self.schedule_last, now);
        self.schedule_last = Some(now);
        if let Some(b) = wanted
            && b != self.state.manual
        {
            eprintln!("coquille: notifications: do not disturb schedule ⇒ {}", if b { "on" } else { "off" });
            self.change_dnd(ctx, Some(b), None);
            return true;
        }
        false
    }

    fn change_dnd(&mut self, ctx: &mut Context, manual: Option<bool>, full_screen: Option<bool>) {
        let before = (self.state.manual, self.state.full_screen);
        if let Some(summary) = self.state.set_do_not_disturb(manual, full_screen) {
            let d = Request {
                app: "Notifications".into(),   // the piece that speaks, never a setting name (list per application, 30/11)
                replaces: 0,
                icon: Icon::Name("preferences-system-notifications".into()),
                title: summary.title(),
                body: summary.body(),
                actions: vec![("default".into(), tr!("Show").into())],
                urgency: Urgency::Normal,
                delay: Delay::Minute(10_000),
                transient: true,
                input_desktop: None,
            };
            let id = self.receive(ctx, d);
            self.summarys.insert(id);
        }
        if before == (self.state.manual, self.state.full_screen) {
            return;
        }
        self.announce_dnd(ctx);
        let (a, m, p) = (self.state.do_not_disturb(), self.state.manual, self.state.full_screen);
        self.signal(ctx, PATH_COQUILLE, IFACE_COQUILLE, "NePasDerangerChange", &[Value::Boolean(a), Value::Boolean(m), Value::Boolean(p)]);
        // Gauge only for a WANTED change (shortcut, bar, panel): never when entering a game.
        if manual.is_some() && before.0 != m {
            ctx.open(NamePiece::Osd, if m { "ne-pas-deranger:1" } else { "ne-pas-deranger:0" });
        }
    }

    /// 🛑 A card surface exists ONLY while it shows a group (10/12/2026, heaptrack on a fresh coquille: the 3 cards
    /// created hidden at start held memory at rest for life, route 20 red at 3,408 KiB for 3,400). NEVER create
    /// them in `start` again (guard 40).
    fn slot_create(ctx: &mut Context, i: usize) -> Result<(IdSurface, Win<GroupNotifs>), String> {
        let sender = ctx.sender();
        let ui = ctx.create_surface(spec_group(i), GroupNotifs::new)?;
        let id = ui.id();
        // Cards reachable BY NAME too (guard 130): actions, close, group header, collected when the card is shown.
        ui.global::<Targets>().on_note(coquille_foundation::targets::callback("coquille-notification", id));
        let e = sender.clone();
        ui.on_dismiss(move |id| e.send(Msg::Close(id as u32)));
        let e = sender.clone();
        ui.on_close_group(move |c| e.send(Msg::CloseGroup(c.to_string())));
        let e = sender.clone();
        ui.on_action(move |id, n| e.send(Msg::Action(id as u32, n.max(0) as usize)));
        let e = sender.clone();
        ui.on_clicked(move |id| e.send(Msg::Clicked(id as u32)));
        let e = sender.clone();
        ui.on_toggle(move |c| e.send(Msg::Toggle(c.to_string())));
        let e = sender.clone();
        ui.on_open_history(move || e.send(Msg::OpenHistory));
        let e = sender.clone();
        ui.on_height_changed(move || e.send(Msg::Height));
        Ok((id, ui))
    }

    /// Recomputes the screen: visible groups ⇒ stacked surfaces, timer set, history if it is open.
    fn refresh(&mut self, ctx: &mut Context) {
        let now = Instant::now();
        self.state.display(now);
        let wait = self.state.en_wait();
        let groups = self.state.groups_visible();
        let last = groups.len().saturating_sub(1);
        let n = groups.len();
        for (i, slot) in self.slots.iter_mut().enumerate() {
            match groups.get(i) {
                Some(g) => {
                    if slot.is_none() {
                        match Self::slot_create(ctx, i) {
                            Ok(c) => *slot = Some(c),
                            Err(e) => eprintln!("coquille: notification card: {e}"),
                        }
                    }
                    if let Some((_, ui)) = slot {
                        fill_group(ui, g, waiting_shown(i, last, wait), &mut self.icons, now);
                    }
                }
                // Nothing at rest: dropping the `Win` destroys the window at the end of the turn (src/bridge/mod.rs).
                None => *slot = None,
            }
        }
        drop(groups);
        self.places = n;
        self.place(ctx);
        self.arm(ctx);
        self.refresh_history();
    }

    /// Stacks the visible surfaces, each at its MEASURED height (`height_measured`); not measured yet (content
    /// never painted) ⇒ last known height of the slot. Called again by `height-changed` after painting.
    fn place(&mut self, ctx: &mut Context) {
        let mut y = MARGIN_TOP;
        for (i, (id, ui)) in self.slots.iter().enumerate().take(self.places).filter_map(|(i, s)| s.as_ref().map(|s| (i, s))) {
            let h = height_measured(ui).unwrap_or(self.heights[i]);
            self.heights[i] = h;
            if let Err(e) = ctx.adjust(*id, |s| (s.width, s.height, s.margins) = (WIDTH, h, [y, MARGIN_RIGHT, 0, 0])).and_then(|_| ctx.show(*id)) {
                eprintln!("coquille: notification card: {e}");
            }
            y += h as i32 + GAP;
        }
    }

    /// ONE timer, set on the next deadline (no deadline = no timer).
    fn arm(&mut self, ctx: &mut Context) {
        self.timer = self.state.next_deadline().map(|end| {
            let wait = end.saturating_duration_since(Instant::now()) + std::time::Duration::from_millis(1);
            let sender = ctx.sender();
            let t = slint::Timer::default();
            t.start(slint::TimerMode::SingleShot, wait, move || sender.send(Msg::Deadline));
            t
        });
    }

    fn refresh_history(&mut self) {
        let Some((_, ui)) = &self.history else { return };
        let lines = lines_history(&self.state, &mut self.icons);
        ui.set_total(self.state.history().count() as i32);
        ui.set_do_not_disturb(self.state.do_not_disturb());
        ui.set_fullscreen_on(self.state.full_screen);
        ui.set_lines(ModelRc::new(VecModel::from(lines)));
    }

    /// Centre window created at OPENING (never in `start`); already there ⇒ nothing.
    fn create_history(&mut self, ctx: &mut Context) -> Result<(), String> {
        if self.history.is_some() {
            return Ok(());
        }
        let sender = ctx.sender();
        let ui = ctx.create_window(spec_history(), History::new)?;
        let id = ui.id();
        // Targets: surveyed ON DEMAND (AT-SPI, `coquille ordi`; contract in the core, targets.rs).
        ui.global::<Targets>().on_note(coquille_foundation::targets::callback("coquille-historique", id));
        let e = sender.clone();
        ui.on_dismiss(move || e.send(Msg::HistClose));
        let e = sender.clone();
        ui.on_erase(move || e.send(Msg::HistErase));
        let e = sender.clone();
        ui.on_toggle_dnd(move || e.send(Msg::HistDnd));
        let e = sender;
        ui.on_toggle(move |c| e.send(Msg::HistToggle(c.to_string())));
        self.history = Some((id, ui));
        Ok(())
    }

    fn toggle_history(&mut self, ctx: &mut Context, open: Option<bool>) {
        let visible = self.history.as_ref().is_some_and(|(id, _)| ctx.visible(*id));
        if open.unwrap_or(!visible) {
            if let Err(e) = self.create_history(ctx) {
                return eprintln!("coquille: history: {e}");
            }
            self.refresh_history();
            if let Some((id, _)) = &self.history
                && let Err(e) = ctx.show(*id)
            {
                eprintln!("coquille: history: {e}");
            }
        } else {
            // 🛑 Nothing at rest: dropping the `Win` destroys the window at the end of the turn (src/bridge/mod.rs).
            self.history = None;
        }
    }

    fn handle(&mut self, m: &Msg, ctx: &mut Context) {
        if let Msg::Height = m {
            self.place(ctx);
            return;
        }
        match m {
            Msg::Close(id) => self.close(ctx, *id, Reason::Rejected),
            Msg::CloseGroup(key) => self.reject_visible(ctx, Some(key.as_str())),
            Msg::Action(id, i) => {
                let key = self.state.active(*id).and_then(|n| labels_actions(&n.d).get(*i).map(|(c, _)| c.clone()));
                if let Some(key) = key {
                    self.action(ctx, *id, &key);
                }
            }
            Msg::Clicked(id) => {
                if self.summarys.contains(id) {
                    self.toggle_history(ctx, Some(true));
                    self.close(ctx, *id, Reason::Rejected);
                } else if self.state.active(*id).is_some_and(|n| n.d.actions.iter().any(|(c, _)| c == "default")) {
                    self.action(ctx, *id, "default");
                } else {
                    self.close(ctx, *id, Reason::Rejected);
                }
            }
            Msg::Toggle(key) => self.state.toggle_group(key),
            Msg::OpenHistory => self.toggle_history(ctx, Some(true)),
            Msg::Deadline => {
                for id in self.state.expire(Instant::now()) {
                    self.closed(ctx, id, Reason::Expired);
                }
            }
            Msg::HistClose => self.toggle_history(ctx, Some(false)),
            Msg::HistErase => self.state.erase_history(),
            Msg::HistDnd => {
                let m = !self.state.manual;
                self.change_dnd(ctx, Some(m), None);
            }
            Msg::HistToggle(key) => self.state.toggle_group_history(key),
            Msg::Height => {}
        }
        self.refresh(ctx);
    }

    fn open(&mut self, argument: &str, ctx: &mut Context) {
        match argument {
            "" | "historique" => self.toggle_history(ctx, None),
            TOGGLE_DO_NOT_DISTURB => {
                let m = !self.state.manual;
                self.change_dnd(ctx, Some(m), None);
            }
            "ne-pas-deranger:1" => self.change_dnd(ctx, Some(true), None),
            "ne-pas-deranger:0" => self.change_dnd(ctx, Some(false), None),
            CHECK_DND_SCHEDULE => {
                self.check_schedule(ctx);
            }
            "effacer" => self.state.erase_history(),
            "fermer-tout" => self.reject_visible(ctx, None),
            a if a.starts_with(rules::CHANGE) => {
                if rules::change(&mut self.state.apps, a) {
                    eprintln!("coquille: notifications: rule changed « {a} »");
                    self.keep_apps(ctx);
                }
            }
            other => eprintln!("coquille: notifications: unknown argument « {other} » (historique, ne-pas-deranger[:1|:0], effacer, fermer-tout, regle:<abp>:<clé>)"),
        }
        self.refresh(ctx);
    }

    fn call_notifications(&mut self, m: &Message, ctx: &mut Context) -> Result<Message, String> {
        match m.member().as_deref() {
            Some("Notify") => match request::decoder_notify(&m.arguments()) {
                Ok(d) => {
                    let id = self.receive(ctx, d);
                    self.refresh(ctx);
                    let mut r = m.reply()?;
                    r.add(&[Value::U32(id)])?;
                    Ok(r)
                }
                Err(e) => m.error("org.freedesktop.DBus.Error.InvalidArgs", &e),
            },
            Some("CloseNotification") => {
                if let Some(Value::U32(id)) = m.arguments().first() {
                    self.close(ctx, *id, Reason::Closed);
                    self.refresh(ctx);
                }
                m.reply()
            }
            Some("GetCapabilities") => {
                let caps = ["actions", "body", "icon-static", "persistence"].iter().map(|c| Value::Str((*c).into())).collect();
                let mut r = m.reply()?;
                r.add(&[Value::Array("s".into(), caps)])?;
                Ok(r)
            }
            Some("GetServerInformation") => {
                let mut r = m.reply()?;
                r.add(&[
                    Value::Str("coquille".into()),
                    Value::Str("coquille".into()),
                    Value::Str(env!("CARGO_PKG_VERSION").into()),
                    Value::Str("1.2".into()),
                ])?;
                Ok(r)
            }
            _ => m.error("org.freedesktop.DBus.Error.UnknownMethod", "methods: Notify, CloseNotification, GetCapabilities, GetServerInformation"),
        }
    }

    fn call_coquille(&mut self, m: &Message, ctx: &mut Context) -> Result<Message, String> {
        match m.member().as_deref() {
            Some("EtatNePasDeranger") => {
                let mut r = m.reply()?;
                r.add(&[Value::Boolean(self.state.do_not_disturb()), Value::Boolean(self.state.manual), Value::Boolean(self.state.full_screen)])?;
                Ok(r)
            }
            Some("DefinirNePasDeranger") => match m.arguments().first() {
                Some(Value::Boolean(b)) => {
                    self.change_dnd(ctx, Some(*b), None);
                    self.refresh(ctx);
                    m.reply()
                }
                _ => m.error("org.freedesktop.DBus.Error.InvalidArgs", "DefinirNePasDeranger attend (b)"),
            },
            Some("BasculerNePasDeranger") => {
                let v = !self.state.manual;
                self.change_dnd(ctx, Some(v), None);
                self.refresh(ctx);
                let mut r = m.reply()?;
                r.add(&[Value::Boolean(self.state.do_not_disturb())])?;
                Ok(r)
            }
            Some("OuvrirHistorique") => {
                self.toggle_history(ctx, Some(true));
                m.reply()
            }
            _ => m.error("org.freedesktop.DBus.Error.UnknownMethod", "methods: EtatNePasDeranger, DefinirNePasDeranger(b), BasculerNePasDeranger, OuvrirHistorique"),
        }
    }
}

impl Piece for PieceNotifications {
    fn name(&self) -> NamePiece {
        NamePiece::Notifications
    }

    fn subscriptions(&self) -> Subscriptions {
        // Fullscreen ⇒ automatic « do not disturb »; the core's ALIGNED minute ⇒ its schedule (`check_schedule`; the
        // bar already subscribes it: no extra wake-up of the process, one file read per minute).
        Subscriptions { hypr: true, minute: true, calls: &[WhichBus::Session], sound: false }
    }

    fn start(&mut self, ctx: &mut Context) -> Result<(), String> {
        self.state = State::new(read_file_exceptions());
        self.state.apps = Self::file_apps().and_then(|f| std::fs::read_to_string(f).ok()).map(|t| rules::read(&t)).unwrap_or_default();
        ctx.announce(rules::announcement(&self.state.apps));
        // 🛑 Cards created when a group SHOWS, destroyed when it leaves (`refresh`): nothing at rest (route 20).
        self.slots = (0..state::MAX_GROUPS_VISIBLE).map(|_| None).collect();
        self.heights = vec![HEIGHT_TEMPORARY; state::MAX_GROUPS_VISIBLE];
        // Centre (history): window created at OPENING only (`create_history`), nothing at rest.
        let c = ctx.dbus(WhichBus::Session)?;
        c.add_rule(&format!("type='signal',sender='org.freedesktop.DBus',interface='org.freedesktop.DBus',member='NameOwnerChanged',arg0='{NAME}'"))?;
        self.attempt_name(ctx, false);
        self.announce_dnd(ctx);
        // Session opened inside the scheduled window ⇒ on at once (never at the next minute).
        self.check_schedule(ctx);
        Ok(())
    }

    fn event(&mut self, ev: &Event, ctx: &mut Context) {
        match ev {
            Event::Internal(m) => {
                if let Some(m) = m.downcast_ref::<Msg>() {
                    self.handle(m, ctx);
                }
            }
            Event::Open { argument } => self.open(argument, ctx),
            Event::CollectTargets => {
                if let Some((id, ui)) = &self.history {
                    coquille_foundation::collect_targets!(ctx, *id, ui);
                }
                for (id, ui) in self.slots.iter().flatten() {
                    coquille_foundation::collect_targets!(ctx, *id, ui);
                }
            }
            // Notification centre: Super+Q (already hidden by the core) or click elsewhere ⇒ closed.
            Event::WindowClosed(id) | Event::WindowLeft(id) if self.history.as_ref().is_some_and(|(i, _)| i == id) => {
                self.toggle_history(ctx, Some(false));
            }
            // Redraw ONLY when the schedule flipped the state (never a repaint per minute).
            Event::Minute => {
                if self.check_schedule(ctx) {
                    self.refresh(ctx);
                }
            }
            Event::Hypr(EventHypr::FullScreen(p)) => {
                self.change_dnd(ctx, None, Some(*p));
                self.refresh(ctx);
            }
            Event::MessageDBus { bus: WhichBus::Session, message } if message.genre() == Genre::Signal => {
                let member = message.member();
                if member.as_deref() == Some("NameOwnerChanged") && message.interface().as_deref() == Some("org.freedesktop.DBus") {
                    let a = message.arguments();
                    let text = |i: usize| a.get(i).and_then(Value::string).unwrap_or("").to_string();
                    if text(0) == NAME && text(2).is_empty() {
                        self.attempt_name(ctx, true);
                    }
                } else if member.as_deref() == Some("NameLost") && message.arguments().first().and_then(Value::string) == Some(NAME) {
                    self.server = false;
                    eprintln!("coquille: {NAME} lost");
                }
            }
            _ => {}
        }
    }

    fn call_dbus(&mut self, _bus: WhichBus, call: &Message, ctx: &mut Context) -> Option<Message> {
        let path = call.path();
        let iface = call.interface();
        let r = match (path.as_deref(), iface.as_deref()) {
            (Some(PATH), Some(NAME)) => self.call_notifications(call, ctx),
            (Some(PATH_COQUILLE), Some(IFACE_COQUILLE)) => self.call_coquille(call, ctx),
            (Some(PATH | PATH_COQUILLE), Some("org.freedesktop.DBus.Introspectable")) => call.reply().and_then(|mut r| {
                r.add(&[Value::Str(INTROSPECTION.into())])?;
                Ok(r)
            }),
            _ => return None,
        };
        r.map_err(|e| eprintln!("coquille: notifications: D-Bus reply: {e}")).ok()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::bridge::spec::{Keyboard, Corners};
    use std::rc::Rc;

    /// Only the last visible card carries the waiting count, the others none.
    #[test]
    fn waiting_count_on_the_last_card_only() {
        assert_eq!(waiting_shown(2, 2, 5), 5, "last card shows the queue");
        assert_eq!(waiting_shown(0, 2, 5), 0, "first card shows nothing");
        assert_eq!(waiting_shown(1, 2, 5), 0, "middle card shows nothing");
        assert_eq!(waiting_shown(0, 0, 3), 3, "a single card is the last one");
    }

    /// « Do not disturb » contract: announced at start (even « off »), then only on changes.
    #[test]
    fn announced_at_start_then_on_changes() {
        assert_eq!(announcement_due(None, false), Some(Announcement::DoNotDisturb(false)), "start: initial state announced");
        assert_eq!(announcement_due(Some(false), false), None);
        assert_eq!(announcement_due(Some(false), true), Some(Announcement::DoNotDisturb(true)));
        assert_eq!(announcement_due(Some(true), false), Some(Announcement::DoNotDisturb(false)));
    }

    /// ONE toggle: the word of the shortcut (hyprland.lua) and of the bar is the bus's constant.
    #[test]
    fn one_only_toggle() {
        assert_eq!(TOGGLE_DO_NOT_DISTURB, "ne-pas-deranger");
    }

    #[test]
    fn surfaces_opaque_and_valid() {
        for i in 0..state::MAX_GROUPS_VISIBLE {
            let s = spec_group(i);
            assert_eq!(s.corners, Corners::Opaques);
            assert_eq!(s.validate(), Ok(()));
            assert_eq!(s.keyboard, Keyboard::None);
        }
        // Centre: normal window (rounded by Hyprland), height given by the rule of hyprland.lua.
        let h = spec_history();
        assert_eq!((h.app_id, h.size_by_rule, h.validate()), ("coquille-historique", true, Ok(())));
        let lua = std::fs::read_to_string(crate::preview_memory::repo().join("hyprland.lua")).unwrap();
        let rule = lua.lines().find(|l| l.contains("class = \"^coquille-historique$\"")).expect("centre rule absent from hyprland.lua");
        assert!(rule.contains("float = true") && rule.contains("size =") && rule.contains("move ="), "{rule}");
    }

    #[test]
    fn initials() {
        assert_eq!(initial("discord"), "D");
        assert_eq!(initial("  élan"), "É");
        assert_eq!(initial(""), "•");
    }

    #[test]
    fn rgb_pixels_with_stride_to_rgba() {
        let p = Pixels { width: 2, height: 2, step: 8, alpha: false, bytes: Rc::new(vec![1, 2, 3, 4, 5, 6, 0, 0, 7, 8, 9, 10, 11, 12]) };
        let img = image_pixels(&p);
        let b = img.to_rgba8().unwrap();
        let v: Vec<(u8, u8, u8, u8)> = b.as_slice().iter().map(|x| (x.r, x.g, x.b, x.a)).collect();
        assert_eq!(v, vec![(1, 2, 3, 255), (4, 5, 6, 255), (7, 8, 9, 255), (10, 11, 12, 255)]);
    }

    /// EXACT leak judge of every window this piece creates (16/12/2026, src/preview_memory.rs): opened and closed
    /// again and again, each one gives back every block, to the block. Guard `every_window_judged_without_leak`.
    #[test]
    fn every_window_of_the_piece_leaks_nothing() {
        crate::preview_memory::window_without_leak("GroupNotifs", crate::GroupNotifs::new, |_| ());
        crate::preview_memory::window_without_leak("History", crate::History::new, |_| ());
    }

    /// 🛑 Every window of the piece rendered SQUARE (18/12/2026, operator: « every screen square, nothing cut »): real
    /// and pseudo-language texts (+40 %), 1x and 2x, judged by the ONE layout judge. Guard `every_window_judged_square`.
    #[test]
    fn every_window_of_the_piece_is_square() {
        crate::preview_memory::window_judged_square("GroupNotifs", crate::GroupNotifs::new, |g| {
            let card = |id, title: &str, body: &str| crate::Card { id, title: title.into(), body: body.into(), hour: "14:32".into(), initial: "D".into(), ..Default::default() };
            g.set_app("Discord".into());
            g.set_key("discord".into());
            g.set_number(3);
            g.set_open(true);
            g.set_masks(1);
            g.set_cards(slint::ModelRc::new(slint::VecModel::from(vec![
                crate::Card {
                    actions: slint::ModelRc::new(slint::VecModel::from(vec![slint::SharedString::from("Reply"), slint::SharedString::from("Mark as read")])),
                    click_default: true,
                    ..card(1, "Alice in #general", "Are we still on for the release review tomorrow at ten? I moved the slides to the shared folder.")
                },
                crate::Card { timed: true, rest: 0.5, remaining_ms: 3000, ..card(2, "Bob", "ok") },
                crate::Card { urgent: true, ..card(3, "Server alert from the monitoring bot with a very long title", "Disk almost full on /var: 97 %") },
            ])));
        }, [0, 0]);
        crate::preview_memory::window_judged_square("History", crate::History::new, |h| {
            let head = |key: &str, app: &str, number, collapsed| crate::Line { genre: 0, key: key.into(), app: app.into(), number, collapsed, ..Default::default() };
            let card = |title: &str, body: &str| crate::Line { genre: 1, title: title.into(), body: body.into(), hour: "14:32".into(), initial: "D".into(), ..Default::default() };
            h.set_lines(slint::ModelRc::new(slint::VecModel::from(vec![
                head("discord", "Discord", 2, false),
                card("Alice in #general", "Are we still on for the release review tomorrow at ten? I moved the slides to the shared folder."),
                crate::Line { missed: true, ..card("Bob", "ok") },
                head("updates", "System updates and maintenance of the computer", 1, true),
            ])));
            h.set_do_not_disturb(true);
            h.set_total(3);
        }, [400, 1028]);
    }
}
