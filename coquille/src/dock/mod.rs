//! PIECE « dock »: bottom dock (replaces nwg-dock-hyprland). nwg-dock parity + ideas kept from 28/11
//! (doc hyprland-coquille-ux.md) :
//! - PINNED applications (the user's file, migrates `~/.cache/nwg-dock-pinned`, bounded writing: files.rs);
//! - OPEN applications: `j/clients` at startup, then events `openwindow`/`closewindow`/`activewindowv2`/
//!   `movewindowv2` (never polling); cyan dot below, number of windows if there are several;
//! - ADAPTIVE CLICK (start / show / go from one window to the next: state.rs), middle click = new window,
//!   right click = its menu (choices.rs: windows, new one, pin, close);
//! - ≤ 3 RECENT separated by a line, then the LAUNCHER (round-dot icon drawn by ui.slint);
//! - SMART HIDING (masquage.rs): unfolded on an empty desktop, folded into a strip when a window takes its place,
//!   unfolded again after 250 ms at the edge. The surface is never destroyed: it changes size (`Context::adjust`);
//! - KEYBOARD: `Ouvrir(dock)` (the core's D-Bus) ⇒ exclusive keyboard, ←/→/Home/End, Enter/Space, P = pin, Esc;
//! - Papirus-Dark icons from the `.desktop` files (applis.rs). Special workspace `special:terminal` ignored.
//!
//! CONTRACT: `Piece` (see piece.rs). The only desktop surface with transparent corners (`ExceptionCorners`).
//! Scope: this folder ALONE. The decisions are PURE and tested (etat, masquage, applis, fichiers, json); this
//! file only links them to the core.
//! 🛑 The area is NO LONGER reserved (`Zone::None`): it is the condition of smart hiding (windows
//! go down to the bottom, the dock folds when one of them takes its place).

// Core seen under `crate::` (one crate per piece since 29/11/2026: the paths stay those of before).
// Global import: a `use coquille_foundation::files;` of the piece masks it without conflict.
#[allow(unused_imports)]
use coquille_foundation::*;

// Interface = crate `coquille-dock-ui` (src/dock/ui.rs): never `slint!` here (tests/statique/11-crates-ui.sh).
pub use coquille_dock_ui::{CaseDock, Dock, DockKey, Targets};
// Traits that `slint!` brought into scope by itself (show, window, get::<Global>, map...): MUST stay here.
#[allow(unused_imports)]
use slint::{ComponentHandle as _, Global as _, ModelExt as _};

mod apps;
mod choices;
mod crashes;
#[cfg(test)]
mod preview;
mod state;
mod files;
mod hiding;
mod places;

use crate::bus::hypr::{self, place::Place as WindowPlace, Client};
use crate::bus::monitors::Monitor;
use std::collections::{HashMap, HashSet};
use std::rc::Rc;

use slint::Model;

use crate::piece::prelude::*;
use crate::bridge::spec::{Anchor, Keyboard, Corners, SurfaceLayer, ExceptionCorners, SpecSurface, Zone};
use apps::Index;
use choices::Choice;
use coquille_menu::{Menu, Place};
use crate::bridge::spec::Output;
use crate::bus::WhichBus;
use crate::bus::hypr::window::{lua, Gesture};
use state::{Action, Case, Target, State, Window, Key};
use hiding::{Hiding, Timer};

/// Geometry: 🛑 MUST stay equal to ui.slint (border 1 + padding 10, cell 48, line 9, spacing 4).
pub const CASE: u32 = 48;
pub const TRAIT: u32 = 10;
pub const SPACE: u32 = 4;
pub const EDGES: u32 = 2 * 12;
pub use crate::share::dock::{HEIGHT, MARGIN_BOTTOM};
/// Strip of the folded dock, stuck to the edge: area where the pointer brings it back.
pub const HEIGHT_COLLAPSED: u32 = 3;
/// Rediscoveries of `.desktop` files caused by unknown classes, per session (bound: an application without `.desktop`
/// does not read the disk again at each window).
const CAP_REDISCOVERED: usize = 64;

/// Width of the surface for these cells (PURE, tested).
pub fn width(cases: &[Case]) -> u32 {
    let n = cases.len() as u32;
    EDGES + cases.iter().map(|c| if c.target == Target::Trait { TRAIT } else { CASE }).sum::<u32>() + SPACE * n.saturating_sub(1)
}

/// Declaration of the surface (unfolded, default pinned: the width then follows the cells).
pub fn spec() -> SpecSurface {
    let default = State::new(files::PINS_DEFAULT.map(String::from).to_vec(), vec![], |_| true);
    let mut s = SpecSurface::new("coquille-dock", SurfaceLayer::Top, Anchor::BOTTOM, width(&default.cases()), HEIGHT);
    s.margins = [0, 0, MARGIN_BOTTOM as i32, 0];
    s.zone = Zone::None;
    s.corners = Corners::Rounded(ExceptionCorners::DockGrantedOn28_11);
    s
}

/// Messages of the Slint callbacks to the piece.
enum Msg {
    Click(usize),
    ClickRight(usize, f32),
    MenuChosen(i32),
    MenuClose,
    ClickMiddle(usize),
    Hover(bool),
    Key(DockKey),
    Timer(Timer),
}

/// An application's icon (cache per key: a file is read only once; bounded by the number of applications met).
fn icon(index: &Index, key: &str, cache: &mut HashMap<String, slint::Image>) -> slint::Image {
    if let Some(i) = cache.get(key) {
        return i.clone();
    }
    let name_icon = index.find(key).map(|a| a.icon.clone()).unwrap_or_default();
    let low = key.to_lowercase();
    let image = crate::image_file::application("dock", &[name_icon.as_str(), key, &low, "application-default-icon"])
        .unwrap_or_else(|| {
            eprintln!("coquille: dock: icon not found for « {key} »");
            slint::Image::default()
        });
    cache.insert(key.to_string(), image.clone());
    image
}

/// The state's cells ⇒ rows of the Slint model (also used by the preview test: same rendering as the real dock).
fn to_slint(cases: &[Case], index: &Index, cache: &mut HashMap<String, slint::Image>) -> Vec<CaseDock> {
    cases
        .iter()
        .map(|c| CaseDock {
            icon: match &c.target {
                Target::App(a) => icon(index, a, cache),
                _ => slint::Image::default(),
            },
            windows: c.windows.min(99) as i32,
            active: c.active,
            separator: c.target == Target::Trait,
            launcher: c.target == Target::Launcher,
            // AT-SPI name (guard 130): the application's name, else its key; the launcher cell; nothing for a line.
            name: match &c.target {
                Target::App(a) => index.find(a).map_or_else(|| a.clone(), |x| x.name.clone()).into(),
                Target::Launcher => coquille_foundation::tr!("Applications").into(),
                Target::Trait => slint::SharedString::default(),
            },
        })
        .collect()
}

#[derive(Default)]
pub struct PieceDock {
    ui: Option<Win<Dock>>,
    id: Option<IdSurface>,
    model: Rc<slint::VecModel<CaseDock>>,
    state: State,
    index: Index,
    icons: HashMap<String, slint::Image>,
    unknown: HashSet<String>,
    cases: Vec<Case>,
    mask: Hiding,
    /// (width, unfolded, keyboard) set on the surface: adjust only what changes.
    set: Option<(u32, bool, bool)>,
    timer: slint::Timer,
    /// Screen where the dock was set (the focus's at the moment of `montrer`).
    screen: Option<String>,
    selection: Option<usize>,
    /// Menu of an icon (brick `menu`): the application it speaks of, what each line does.
    menu: Option<Menu>,
    menu_app: String,
    choices: Vec<Option<Choice>>,
    /// Windows written as open (`write_open`): the file is touched only when they change.
    open_written: Vec<places::Entry>,
    /// Windows a crash of the desktop closed, expected back in their place.
    returning: places::Returning,
    crashes: crashes::Crashes,
}

impl PieceDock {
    /// Application key of a window class; unknown class ⇒ reads the `.desktop` files again once (application installed since).
    fn key(&mut self, class: &str) -> String {
        if self.index.find(class).is_none() && self.unknown.len() < CAP_REDISCOVERED && self.unknown.insert(class.to_string()) {
            self.index = Index::load();
            self.icons.remove(class);
        }
        self.index.key(class)
    }

    fn open_window(&mut self, address: &str, class: &str, desktop: &str) {
        if class.is_empty() {
            return;
        }
        let app = self.key(class);
        if state::transient(class, self.index.find(class).is_some()) {
            return;
        }
        self.state.open(Window { address: state::address(address), app, desktop: desktop.to_string() });
    }

    /// Initial state of the windows: ONE `j/clients` request (+ `j/activewindow`), then everything arrives by events.
    /// The screen Hyprland gives first, before any choice of ours.
    fn find_screen(&mut self, ctx: &Context) {
        self.screen = ctx.screens_hypr(crate::piece::Which::Lit).ok().and_then(|m| hiding::screen(&m, None)).map(|e| e.name);
    }

    fn read_clients(&mut self, ctx: &Context) {
        let Some(clients) = ctx.windows_hypr() else {
            eprintln!("coquille: dock: j/clients unreadable (Hyprland missing?)");
            return;
        };
        for c in &clients {
            self.open_window(&c.address, &c.class, &c.desktop);
        }
        // Recency: activated from the oldest to the most recent (`clients` returns the most recent first).
        for c in clients.iter().rev() {
            self.state.activate(Some(c.address.as_str()));
        }
        let active = ctx.window_active_hypr().map(|c| c.address);
        self.state.activate(active.as_deref());
    }

    fn refresh(&mut self, ctx: &mut Context) {
        self.cases = self.state.cases();
        let lines = to_slint(&self.cases, &self.index, &mut self.icons);
        // IN-PLACE update (partial rendering: only the changed cells are repainted).
        for (i, l) in lines.iter().enumerate() {
            if i < self.model.row_count() {
                self.model.set_row_data(i, l.clone());
            } else {
                self.model.push(l.clone());
            }
        }
        while self.model.row_count() > lines.len() {
            self.model.remove(self.model.row_count() - 1);
        }
        if let Some(s) = self.selection {
            // The cells changed under the selection: keep it if it still falls on a cell, otherwise the first.
            let s = s.min(self.cases.len().saturating_sub(1));
            let ok = self.cases.get(s).is_some_and(|c| c.target != Target::Trait);
            self.selection = if ok { Some(s) } else { state::navigate(&self.cases, s, Key::Start) };
        }
        self.show_selection(ctx);
    }

    /// The cell the keyboard is on, shown; then the surface as it must be.
    fn show_selection(&mut self, ctx: &mut Context) {
        if let Some(ui) = &self.ui {
            ui.set_selection(self.selection.map_or(-1, |s| s as i32));
        }
        self.set(ctx);
    }

    /// Sets on the surface the current width, unfolded/folded state and keyboard (only what changes).
    fn set(&mut self, ctx: &mut Context) {
        let (Some(id), Some(ui)) = (self.id, &self.ui) else { return };
        let wanted = (width(&self.cases), self.mask.expanded(), self.mask.keyboard);
        if self.set == Some(wanted) {
            return;
        }
        let (l, expanded, keyboard) = wanted;
        ui.set_collapsed(!expanded);
        let r = ctx.adjust(id, |s| {
            s.width = l;
            s.height = if expanded { HEIGHT } else { HEIGHT_COLLAPSED };
            s.margins = [0, 0, if expanded { MARGIN_BOTTOM as i32 } else { 0 }, 0];
            s.keyboard = if keyboard { Keyboard::Exclusive } else { Keyboard::None };
        });
        match r {
            Ok(()) => self.set = Some(wanted),
            Err(e) => eprintln!("coquille: dock: {e}"),
        }
        if keyboard && let Some(ui) = &self.ui {
            ui.invoke_take_focus();
        }
    }

    /// Does a window take the dock's place? ONE-OFF requests, called on events only.
    fn recompute(&mut self, ctx: &mut Context) {
        let (Ok(m), Some(c)) = (ctx.screens_hypr(crate::piece::Which::Lit), ctx.windows_hypr()) else { return };
        self.write_open(&c, &m);
        let Some(e) = hiding::screen(&m, self.screen.as_deref()) else { return };
        let r = hiding::rect_dock(&e, width(&self.cases), HEIGHT, MARGIN_BOTTOM);
        self.mask.occupy(hiding::busy(&c, &e.desktops, &r));
        self.set(ctx);
    }

    fn arm(&mut self, m: Timer, ctx: &Context) {
        let duration = match m {
            Timer::None => {
                self.timer.stop();
                return;
            }
            Timer::Reveal => hiding::REVEAL,
            Timer::Collapse => hiding::COLLAPSE,
        };
        let sender = ctx.sender();
        // ⚠️ LEGITIMATE timer (one-shot, asked by the piece): delay wanted by the user, not polling.
        self.timer.start(slint::TimerMode::SingleShot, duration, move || sender.send(Msg::Timer(m)));
    }

    fn launch_app(&self, key: &str, ctx: &mut Context) {
        // The CORE's command (terminal ⇒ `foot -e`), the same as the launcher's.
        let argv: Vec<String> = match self.index.find(key) {
            Some(a) => coquille_foundation::apps::command(a),
            None => vec![key.to_string()],
        };
        if let Err(e) = ctx.launch_app(&argv, key) {
            eprintln!("coquille: dock: {e}");
        }
    }

    fn act(&mut self, i: usize, ctx: &mut Context) {
        let r = match self.cases.get(i).map(|c| c.target.clone()) {
            Some(Target::App(a)) => match self.state.click(&a) {
                Action::Launch(a) => {
                    self.launch_app(&a, ctx);
                    Ok(())
                }
                Action::Show(adr) => bring_forward(&adr, ctx),
                Action::Minimize(adr) => on_window(&adr, Gesture::Minimize, ctx),
            },
            // Launcher: the « lanceur » piece (applications mode), never an external program (wofi removed on 28/11).
            Some(Target::Launcher) => {
                ctx.open(NamePiece::Launcher, "applications");
                Ok(())
            }
            _ => Ok(()),
        };
        if let Err(e) = r {
            eprintln!("coquille: dock: {e}");
        }
    }

    /// Menu of the icon `i`, whose left edge is at `x` in the dock.
    fn open_menu(&mut self, i: usize, x: f32, ctx: &mut Context) {
        let Some(Target::App(app)) = self.cases.get(i).map(|c| c.target.clone()) else { return };
        let screen = ctx.screens_hypr(crate::piece::Which::Lit).ok().and_then(|m| hiding::screen(&m, self.screen.as_deref()));
        let Some(e) = screen else { return };
        let mine: Vec<String> = self.state.windows_of(&app).iter().map(|w| w.address.clone()).collect();
        let lines = choices::lines(&mine, &ctx.windows_hypr().unwrap_or_default(), self.state.pins.contains(&app));
        let (lines, choices) = lines.into_iter().unzip();
        self.menu_app = app;
        self.choices = choices;
        self.mask.menu = true;
        let place = Place::Above(menu_left(e.rect.l as i32, width(&self.cases) as i32, x as i32), (MARGIN_BOTTOM + HEIGHT) as i32 + 4);
        if let Some(m) = &mut self.menu {
            m.show(ctx, self.id, (place, Output::Named(e.name)), lines, false);
        }
        self.set(ctx);
    }

    fn close_menu(&mut self, ctx: &mut Context) {
        if let Some(m) = &mut self.menu {
            m.hide(ctx);
        }
        self.choices.clear();
        self.mask.menu = false;
        self.set(ctx);
    }

    fn chosen(&mut self, i: i32, ctx: &mut Context) {
        let choice = usize::try_from(i).ok().and_then(|i| self.choices.get(i).cloned().flatten());
        self.close_menu(ctx);
        let app = self.menu_app.clone();
        let r = match choice {
            Some(Choice::Show(a)) => bring_forward(&a, ctx),
            Some(Choice::Launch) => {
                self.launch_app(&app, ctx);
                Ok(())
            }
            Some(Choice::Pin) => {
                self.pin(&app, ctx);
                Ok(())
            }
            Some(Choice::Close(windows)) => windows.iter().try_for_each(|a| on_window(a, Gesture::Close, ctx)),
            None => Ok(()),
        };
        if let Err(e) = r {
            eprintln!("coquille: dock: {e}");
        }
    }

    fn pin(&mut self, a: &str, ctx: &mut Context) {
        match self.state.toggle_pinned(a) {
            Ok(_) => {
                if let Some(c) = files::path_pins()
                    && let Err(e) = files::write(&c, &self.state.pins, files::CAP_PINS)
                {
                    eprintln!("coquille: dock: pins not written: {e}");
                }
                self.write_recent();
                self.refresh(ctx);
            }
            Err(e) => eprintln!("coquille: dock: {e}"),
        }
    }

    fn write_recent(&self) {
        if let Some(c) = files::path_recent()
            && let Err(e) = files::write(&c, &self.state.recent.iter().cloned().collect::<Vec<_>>(), files::CAP_RECENT)
        {
            eprintln!("coquille: dock: recents not written: {e}");
        }
    }

    /// What is open and where, for the day the desktop crashes: read with what `recompute` has just asked, nothing more.
    fn write_open(&mut self, clients: &[Client], screens: &[Monitor]) {
        let entry = |w: &state::Window| {
            let c = clients.iter().find(|c| c.address == w.address)?;
            let terminal = if self.index.is_terminal(&w.app) { places::terminal_of(c.pid) } else { String::new() };
            Some(places::Entry { app: w.app.clone(), terminal, active: self.state.is_active(&w.address), place: WindowPlace::of(c, screens) })
        };
        let l: Vec<places::Entry> = self.state.windows().iter().filter(|w| self.index.keeps_its_place(&w.app)).filter_map(entry).collect();
        if l == self.open_written {
            return;
        }
        if let Some(c) = places::path_open()
            && let Err(e) = places::write(&c, &l)
        {
            eprintln!("coquille: dock: open windows not written: {e}");
        }
        self.open_written = l;
    }

    fn say_stopped(&mut self, cause: crashes::Cause, app: &str, ctx: &mut Context) {
        let known = self.index.find(app).map(|a| (app, a.name.as_str(), a.icon.as_str()));
        self.crashes.say(cause, known, ctx);
    }

    /// Back after a crash of the desktop: what it closed is opened again, once, except what is already there.
    fn reopen(&mut self, ctx: &mut Context) {
        let l = crate::xdg::execution().map(|d| places::take_to_reopen(&d)).unwrap_or_default();
        let mut open = self.state.apps_open();
        for e in &l {
            if self.index.comes_back(&e.app) && !open.contains(&e.app) {
                eprintln!("coquille: dock: {} opened again after a crash of the desktop", e.app);
                self.launch_app(&e.app, ctx);
                open.push(e.app.clone());
            }
        }
        self.returning.start(l, std::time::Instant::now());
        for w in self.state.windows().to_vec() {
            self.put_back(&w.address, ctx);
        }
    }

    /// A window that opens after a crash goes back to its desktop, its screen, its size; the user to the one they were in.
    fn put_back(&mut self, address: &str, ctx: &mut Context) {
        let Some(app) = self.state.app_at(&state::address(address)) else { return };
        if !self.returning.expects(&app, std::time::Instant::now()) {
            return;
        }
        let (Ok(screens), Some(clients)) = (ctx.screens_hypr(crate::piece::Which::Lit), ctx.windows_hypr()) else { return };
        let Some(c) = clients.iter().find(|c| c.address == state::address(address)) else { return };
        let terminal = if self.index.is_terminal(&app) { places::terminal_of(c.pid) } else { String::new() };
        let Some(e) = self.returning.next(&app, &terminal) else { return };
        let mut gestures = e.place.map(|p| p.gestures(c, &screens)).unwrap_or_default();
        gestures.extend(hypr::lua_focus(&c.address).filter(|_| e.active));
        for g in gestures {
            if let Err(e) = ctx.gesture_hypr(&g) {
                eprintln!("coquille: dock: {app} not put back in its place: {e}");
            }
        }
    }

    fn quit_keyboard(&mut self, ctx: &mut Context) {
        self.mask.keyboard = false;
        self.selection = None;
        if let Some(ui) = &self.ui {
            ui.set_selection(-1);
        }
        self.set(ctx);
    }

    fn key_pressed(&mut self, t: DockKey, ctx: &mut Context) {
        let salt = self.selection.unwrap_or(0);
        let nav = match t {
            DockKey::Left => Key::Left,
            DockKey::Right => Key::Right,
            DockKey::Home => Key::Start,
            DockKey::End => Key::End,
            DockKey::Activate => {
                self.quit_keyboard(ctx);
                return self.act(salt, ctx);
            }
            DockKey::Pin => {
                if let Some(Target::App(a)) = self.cases.get(salt).map(|c| c.target.clone()) {
                    self.pin(&a, ctx);
                }
                return;
            }
            DockKey::Escape => return self.quit_keyboard(ctx),
        };
        self.selection = state::navigate(&self.cases, salt, nav);
        if let Some(ui) = &self.ui {
            ui.set_selection(self.selection.map_or(-1, |s| s as i32));
        }
    }
}

/// Left edge of an icon's menu: centred on the icon, whole on the screen. PURE.
fn menu_left(screen: i32, dock: i32, icon: i32) -> i32 {
    let menu = coquille_menu::WIDTH as i32;
    ((screen - dock) / 2 + icon + CASE as i32 / 2 - menu / 2).clamp(4, (screen - menu - 4).max(4))
}

fn bring_forward(a: &str, ctx: &mut Context) -> Result<(), String> {
    let lua = crate::bus::hypr::lua_focus(a).ok_or_else(|| format!("window address refused: {a:?}"))?;
    ctx.brought_forward(a);
    ctx.gesture_hypr(&lua)
}

fn on_window(a: &str, g: Gesture, ctx: &mut Context) -> Result<(), String> {
    ctx.gesture_hypr(&lua(a, g).ok_or_else(|| format!("window address refused: {a:?}"))?)
}

impl Piece for PieceDock {
    fn name(&self) -> NamePiece {
        NamePiece::Dock
    }

    fn start_when(&self) -> StartWhen {
        StartWhen::AtLogin
    }

    fn subscriptions(&self) -> Subscriptions {
        // The minute: a floating window dragged says nothing, its place is read again there.
        Subscriptions { minute: true, ..Subscriptions::HYPR }
    }

    fn start(&mut self, ctx: &mut Context) -> Result<(), String> {
        self.index = Index::load();
        let mut pins: Vec<String> = Vec::new();
        for e in files::load_pins() {
            let c = self.index.key(&e);
            if !pins.contains(&c) {
                pins.push(c);
            }
        }
        let recent = files::load_recent().iter().map(|r| self.index.key(r)).collect();
        self.state = State::new(pins, recent, |a| self.index.reopens(a));
        // The user's choice « Dock always shown »: read at start, then again on `REREAD_DOCK_HIDING` (never polled).
        self.mask.always = crate::switches::Switch::DockAlwaysShown.active();

        let ui = ctx.create_surface(spec(), Dock::new)?;
        let id = ui.id();
        ui.set_cases(slint::ModelRc::from(self.model.clone()));
        // Every cell BY NAME (AT-SPI, `coquille ordi`, guard 130): collected on request, nothing at rest.
        ui.global::<Targets>().on_note(coquille_foundation::targets::callback("coquille-dock", id));
        let e = ctx.sender();
        ui.on_click(move |i| e.send(Msg::Click(i.max(0) as usize)));
        let e = ctx.sender();
        ui.on_click_right(move |i, x| e.send(Msg::ClickRight(i.max(0) as usize, x)));
        let e = ctx.sender();
        ui.on_click_middle(move |i| e.send(Msg::ClickMiddle(i.max(0) as usize)));
        let e = ctx.sender();
        ui.on_hover(move |s| e.send(Msg::Hover(s)));
        let e = ctx.sender();
        ui.on_key(move |t| e.send(Msg::Key(t)));
        let (chosen, dismiss) = (ctx.sender(), ctx.sender());
        self.menu = Some(Menu::new("coquille-dock-menu", move |i| chosen.send(Msg::MenuChosen(i)), move || dismiss.send(Msg::MenuClose)));
        self.id = Some(id);
        self.ui = Some(ui);
        self.refresh(ctx);
        ctx.show(id)
    }

    /// Hyprland asked once the first image is out (`Piece::after_first_image`): open windows, then the screen.
    fn after_first_image(&mut self, ctx: &mut Context) {
        self.read_clients(ctx);
        self.reopen(ctx);
        if let Err(e) = self.crashes.start(ctx) {
            eprintln!("coquille: dock: a program that crashes will not be said: {e}");
        }
        self.find_screen(ctx);
        self.refresh(ctx);
        self.recompute(ctx);
    }

    fn event(&mut self, ev: &Event, ctx: &mut Context) {
        if self.menu.as_mut().is_some_and(|m| m.left(ev, ctx)) {
            self.close_menu(ctx);
        }
        match ev {
            Event::Hypr(h) => match h {
                EventHypr::WindowOpen { address, desktop, class, .. } => {
                    self.open_window(address, class, desktop);
                    self.put_back(address, ctx);
                    self.refresh(ctx);
                    self.recompute(ctx);
                }
                EventHypr::WindowClosed { address } => {
                    let app = self.state.app_at(&state::address(address));
                    if self.state.closed(&state::address(address), |a| self.index.reopens(a)) {
                        self.write_recent();
                    }
                    if let Some(a) = app
                        && !self.state.apps_open().contains(&a)
                        && self.crashes.gone(&a, std::time::Instant::now())
                    {
                        self.say_stopped(crashes::Cause::Crash, &a, ctx);
                    }
                    self.refresh(ctx);
                    self.recompute(ctx);
                }
                EventHypr::Other { name, data } if name == "activewindowv2" => {
                    self.state.activate(Some(state::address(data).as_str()));
                    self.refresh(ctx);
                }
                EventHypr::Other { name, data } if name == "movewindowv2" => {
                    // `movewindowv2>>ADDRESS,IDBUREAU,NOMBUREAU`.
                    let mut p = data.splitn(3, ',');
                    if let (Some(a), Some(_), Some(b)) = (p.next(), p.next(), p.next()) {
                        self.state.moved(&state::address(a), b);
                    }
                    self.refresh(ctx);
                    self.recompute(ctx);
                }
                EventHypr::Other { name, .. } if matches!(name.as_str(), "changefloatingmode" | "activespecial" | "activespecialv2") => {
                    self.recompute(ctx)
                }
                EventHypr::Desktop { .. } | EventHypr::FullScreen(_) | EventHypr::ScreenRemoved(_) => self.recompute(ctx),
                EventHypr::ScreenAdded(_) => {
                    // Surface closed by the compositor (screen removed): set it again, on the focus's screen.
                    if let Some(id) = self.id
                        && !ctx.visible(id)
                    {
                        self.screen = None;
                        self.set = None;
                        if let Err(e) = ctx.show(id) {
                            eprintln!("coquille: dock: {e}");
                        }
                        self.find_screen(ctx);
                    }
                    self.recompute(ctx);
                }
                _ => {}
            },
            Event::Open { argument } if argument == crate::bus::REREAD_DOCK_HIDING => {
                self.mask.always = crate::switches::Switch::DockAlwaysShown.active();
                eprintln!("coquille: dock: always shown {}", self.mask.always);
                self.set(ctx);
            }
            Event::Open { .. } => {
                self.mask.keyboard = true;
                self.selection = state::navigate(&self.cases, 0, Key::Start);
                self.show_selection(ctx);
            }
            Event::Internal(m) => {
                let Some(m) = m.downcast_ref::<Msg>() else { return };
                // A click on the dock closes the open menu; on the same icon, it does nothing more.
                let same = |i: &usize| matches!(self.cases.get(*i).map(|c| &c.target), Some(Target::App(a)) if *a == self.menu_app);
                let again = self.mask.menu && matches!(m, Msg::ClickRight(i, _) if same(i));
                if self.mask.menu && matches!(m, Msg::Click(_) | Msg::ClickRight(..) | Msg::ClickMiddle(_)) {
                    self.close_menu(ctx);
                }
                match m {
                    Msg::Click(i) => {
                        if self.mask.keyboard {
                            self.quit_keyboard(ctx);
                        }
                        self.act(*i, ctx);
                    }
                    Msg::ClickRight(..) if again => {}
                    Msg::ClickRight(i, x) => self.open_menu(*i, *x, ctx),
                    Msg::MenuChosen(i) => self.chosen(*i, ctx),
                    Msg::MenuClose => self.close_menu(ctx),
                    Msg::ClickMiddle(i) => {
                        if let Some(Target::App(a)) = self.cases.get(*i).map(|c| c.target.clone()) {
                            self.launch_app(&a, ctx);
                        }
                    }
                    Msg::Hover(s) => {
                        let m = self.mask.hover(*s);
                        self.arm(m, ctx);
                        self.set(ctx);
                    }
                    Msg::Timer(m) => {
                        self.mask.expire(*m);
                        self.set(ctx);
                    }
                    Msg::Key(t) => self.key_pressed(*t, ctx),
                }
            }
            ev if crashes::Crashes::is_mine(ev) => {
                for p in self.crashes.programs() {
                    let a = self.index.key(&p);
                    let open = self.state.apps_open().contains(&a);
                    if self.index.reopens(&a) && self.crashes.crashed(&a, open, std::time::Instant::now()) {
                        self.say_stopped(crashes::Cause::Crash, &a, ctx);
                    }
                }
            }
            Event::MessageDBus { bus: WhichBus::Session, message } => {
                if let Some(a) = self.crashes.clicked(message) {
                    self.launch_app(&a, ctx);
                }
                if let Some(unit) = self.crashes.memory_full(message) {
                    let app = crate::scopes::application(&unit).and_then(|c| self.index.key_where(|k| crate::scopes::clean(k) == c));
                    self.say_stopped(crashes::Cause::MemoryFull, app.as_deref().unwrap_or(&unit), ctx);
                }
            }
            Event::Minute => self.recompute(ctx),
            Event::CollectTargets => {
                if let (Some(id), Some(ui)) = (self.id, &self.ui) {
                    coquille_foundation::collect_targets!(ctx, id, ui);
                }
                if let Some(m) = &self.menu {
                    m.collect(ctx);
                }
            }
            _ => {}
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn width_follows_cells_and_spec_valid() {
        let e = State::new(vec!["a".into(), "b".into()], vec!["c".into()], |_| true);
        // a b | c | lanceur : 4 cases de 48, 2 traits de 9, 5 espacements de 4.
        assert_eq!(width(&e.cases()), EDGES + 4 * CASE + 2 * TRAIT + 5 * SPACE);
        assert_eq!(spec().validate(), Ok(()));
        assert_eq!(spec().zone, Zone::None, "smart hiding: no reserved area");
    }

    #[test]
    fn the_menu_is_above_its_icon_and_whole() {
        // Dock 400 wide in the middle of 1920: it starts at 760; icon at 100, 48 wide: middle at 884.
        assert_eq!(menu_left(1920, 400, 100), 884 - 130);
        assert_eq!(menu_left(300, 300, 0), 4, "never cut on the left");
        assert_eq!(menu_left(1000, 1000, 940), 1000 - 260 - 4, "nor on the right");
        assert_eq!(menu_left(200, 100, 0), 4, "a screen narrower than the menu");
    }

    /// EXACT leak judge of every window this piece creates (16/12/2026, src/preview_memory.rs): opened and closed
    /// again and again, each one gives back every block, to the block. Guard `every_window_judged_without_leak`.
    #[test]
    fn every_window_of_the_piece_leaks_nothing() {
        crate::preview_memory::window_without_leak("Dock", crate::Dock::new, |_| ());
    }

    /// 🛑 Every window of the piece rendered SQUARE (18/12/2026, operator: « every screen square, nothing cut »): real
    /// and pseudo-language texts (+40 %), 1x and 2x, judged by the ONE layout judge. Guard `every_window_judged_square`.
    #[test]
    fn every_window_of_the_piece_is_square() {
        crate::preview_memory::window_judged_square("Dock", crate::Dock::new, |d| {
            let case = |name: &str, windows: i32, active: bool| crate::CaseDock {
                icon: slint::Image::default(), windows, active, separator: false, launcher: false, name: name.into(),
            };
            d.set_cases(slint::ModelRc::new(slint::VecModel::from(vec![
                crate::CaseDock { launcher: true, ..case("Applications", 0, false) },
                case("Firefox", 1, true),
                case("Files", 3, false),
                case("Terminal", 0, false),
                crate::CaseDock { separator: true, ..case("", 0, false) },
                case("Discord", 2, false),
            ])));
            d.set_selection(2);
        }, {
            // The REAL size: `width` of the same cells (launcher, 4 apps, a separator, an app), never the preferred size.
            let case = |target| state::Case { target, windows: 0, active: false, pinned: true, recent: false };
            let app = || case(state::Target::App("a".into()));
            [width(&[case(state::Target::Launcher), app(), app(), app(), case(state::Target::Trait), app()]), HEIGHT]
        });
    }
}
