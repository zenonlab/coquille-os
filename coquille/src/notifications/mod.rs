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
//! 🛑 NOTIFICATIONS `org.freedesktop.Notifications`: asked ONLY if mako cannot hold it. mako installed
//! (`mako` found in the NOTIFICATIONS_PATH) ⇒ the piece does NOT ASK for it at start (otherwise, at the start of the session,
//! the shell started before mako would steal the name from it). The name is freed (mako stopped, signal `NameOwnerChanged`)
//! ⇒ the piece takes it at once (without queue: `DO_NOT_QUEUE`, never stolen from a live owner).
//! 🛑 Expirations: ONE `slint::Timer` set on the next deadline (`State::next_deadline`), never
//! polling. Countdown bar (timed card) = linear Slint animation (repaints 2 px per frame).
//! 🛑 « Do not disturb » exceptions: `$XDG_CONFIG_HOME/coquille/ne-pas-deranger.txt` (one application per line,
//! read at start, 64 KiB and `MAX_EXCEPTIONS` lines at most). Critical urgency: always goes through.

mod images;
pub use images::*;

// Core seen under `crate::` (one crate per piece since 29/11/2026: the paths stay those of before).
// Global import: a `use crate::files;` of the piece masks it without conflict.
#[allow(unused_imports)]
use crate::bus::names::{DBUS, ERROR_INVALID_ARGS, ERROR_UNKNOWN_METHOD, INTROSPECTABLE, NOTIFICATIONS, NOTIFICATIONS_PATH, owner_rule};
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

pub const IFACE_COQUILLE: &str = "fr.coquille.Notifications";
pub const PATH_COQUILLE: &str = "/fr/coquille/Notifications";

/// Width of a card (mako.ini `width=360` + inner margin) and gaps.
pub const WIDTH: u32 = 380;
const MARGIN_TOP: i32 = 10;
const MARGIN_RIGHT: i32 = 10;
const GAP: i32 = 8;
const WIDTH_HISTORY: u32 = 400;

/// Right margin of the cards: beside the open centre, never over it.
const fn cards_right(center_open: bool) -> i32 {
    if center_open { MARGIN_RIGHT + WIDTH_HISTORY as i32 + MARGIN_RIGHT } else { MARGIN_RIGHT }
}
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

pub fn initial(app: &str) -> String {
    app.chars().find(|c| c.is_alphanumeric()).map(|c| c.to_uppercase().collect()).unwrap_or_else(|| "•".into())
}

fn labels_actions(d: &Request) -> Vec<&(String, String)> {
    d.actions.iter().filter(|(key, _)| key != "default").collect()
}

/// Notification ⇒ Slint card (countdown computed at `maintenant`).
pub fn card(n: &Notif, icons: &mut Icons, now: Instant) -> Card {
    let image = icons.image(Some(n.id), &n.d.icon, n.d.input_desktop.as_deref(), &n.d.app);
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
            let image = icons.image(None, &x.icon, None, &x.app);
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

/// Is the program `nom` installed (in the NOTIFICATIONS_PATH)? One-off reading of the file system.
fn installed(name: &str) -> bool {
    std::env::var_os("NOTIFICATIONS_PATH").is_some_and(|p| std::env::split_paths(&p).any(|d| d.join(name).is_file()))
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
 <interface name=NOTIFICATIONS>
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
 <interface name=INTROSPECTABLE><method name="Introspect"><arg type="s" direction="out"/></method></interface>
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
            eprintln!("coquille: mako is installed, it keeps {NOTIFICATIONS}; the notifications piece takes over if it stops");
            return;
        }
        match ctx.dbus(WhichBus::Session).and_then(|c| c.ask_name(NOTIFICATIONS)) {
            Ok(true) => {
                self.server = true;
                eprintln!("coquille: notification server ({NOTIFICATIONS})");
            }
            Ok(false) => eprintln!("coquille: {NOTIFICATIONS} is held by another server"),
            Err(e) => eprintln!("coquille: {NOTIFICATIONS}: {e}"),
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
        self.signal(ctx, NOTIFICATIONS_PATH, NOTIFICATIONS, "NotificationClosed", &[Value::U32(id), Value::U32(reason as u32)]);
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
            self.signal(ctx, NOTIFICATIONS_PATH, NOTIFICATIONS, "ActionInvoked", &[Value::U32(id), Value::Str(key.into())]);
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
        // Cards reachable BY NOTIFICATIONS too (guard 130): actions, close, group header, collected when the card is shown.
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
            if let Err(e) = ctx.adjust(*id, |s| (s.width, s.height, s.margins) = (WIDTH, h, [y, cards_right(self.history.is_some()), 0, 0])).and_then(|_| ctx.show(*id)) {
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
        self.place(ctx);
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
                Err(e) => m.error(ERROR_INVALID_ARGS, &e),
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
            _ => m.error(ERROR_UNKNOWN_METHOD, "methods: Notify, CloseNotification, GetCapabilities, GetServerInformation"),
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
                _ => m.error(ERROR_INVALID_ARGS, "DefinirNePasDeranger attend (b)"),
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
            _ => m.error(ERROR_UNKNOWN_METHOD, "methods: EtatNePasDeranger, DefinirNePasDeranger(b), BasculerNePasDeranger, OuvrirHistorique"),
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
        c.add_rule(&owner_rule(NOTIFICATIONS))?;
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
                if member.as_deref() == Some("NameOwnerChanged") && message.interface().as_deref() == Some(DBUS) {
                    let a = message.arguments();
                    let text = |i: usize| a.get(i).and_then(Value::string).unwrap_or("").to_string();
                    if text(0) == NOTIFICATIONS && text(2).is_empty() {
                        self.attempt_name(ctx, true);
                    }
                } else if member.as_deref() == Some("NameLost") && message.arguments().first().and_then(Value::string) == Some(NOTIFICATIONS) {
                    self.server = false;
                    eprintln!("coquille: {NOTIFICATIONS} lost");
                }
            }
            _ => {}
        }
    }

    fn call_dbus(&mut self, _bus: WhichBus, call: &Message, ctx: &mut Context) -> Option<Message> {
        let path = call.path();
        let iface = call.interface();
        let r = match (path.as_deref(), iface.as_deref()) {
            (Some(NOTIFICATIONS_PATH), Some(NOTIFICATIONS)) => self.call_notifications(call, ctx),
            (Some(PATH_COQUILLE), Some(IFACE_COQUILLE)) => self.call_coquille(call, ctx),
            (Some(NOTIFICATIONS_PATH | PATH_COQUILLE), Some(INTROSPECTABLE)) => call.reply().and_then(|mut r| {
                r.add(&[Value::Str(INTROSPECTION.into())])?;
                Ok(r)
            }),
            _ => return None,
        };
        r.map_err(|e| eprintln!("coquille: notifications: D-Bus reply: {e}")).ok()
    }
}

#[cfg(test)]
mod tests;
