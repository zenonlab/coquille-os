//! BRICK « menu »: the ONE floating menu of the desktop (30/12/2026): tray icons, a window, the desktops, the tools, a
//! dock icon. One look, one way to close it (a choice, Escape, a click elsewhere), one placement: on the screen where
//! the click was, next to what was clicked. The caller keeps what each line MEANS (`chosen(index)`).
//! 🛑 A piece that offers choices calls this brick, never a menu of its own.
//! A click elsewhere is seen by Hyprland alone (nothing of ours is under it): `track_clicks` asks it to say every click
//! while a menu is open, and only then; nothing at rest. Closing because the mouse LEFT the menu was refused: a hand that
//! overshoots lost it (30/12/2026, same complaint as the panels).

#[allow(unused_imports)]
use coquille_foundation::*;

pub use coquille_menu_ui::{LineMenu, MenuWindow, Targets};
#[allow(unused_imports)]
use slint::{ComponentHandle as _, Global as _, ModelExt as _};
use slint::{ModelRc, VecModel};
use std::rc::Rc;

use crate::bridge::spec::{Anchor, Keyboard, Output, SpecSurface, Zone};
use crate::bus::hypr::window::{track_clicks, CLICK};
use crate::piece::prelude::*;

/// Geometry shared with ui.slint: SAME values on both sides.
pub const WIDTH: u32 = 260;
pub const LINE: u32 = 28;
pub const SEPARATOR: u32 = 10;
pub const MARGIN: u32 = 6;
/// Space between the menu and what opened it.
const GAP: i32 = 4;
/// Cap of shown lines (hostile or giant menu): beyond, cut (the surface stays bounded).
pub const LINES_MAX: usize = 30;

/// Where the menu goes on its screen, from the element clicked.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Place {
    /// Under the bar, its left edge at this distance from the screen's left edge.
    UnderFromLeft(i32),
    /// Under the bar, its right edge at this distance from the screen's right edge.
    UnderFromRight(i32),
    /// Above the dock: distance from the left edge, then from the bottom edge.
    Above(i32, i32),
}

/// Declaration of the menu. PURE.
pub fn spec(name: &'static str, place: Place, height: u32, output: Output) -> SpecSurface {
    let left = Anchor { top: true, bottom: false, left: true, right: false };
    let (anchor, margins) = match place {
        Place::UnderFromLeft(x) => (left, [GAP, 0, 0, x.max(0)]),
        Place::UnderFromRight(x) => (Anchor::TOP_RIGHT, [GAP, x.max(0), 0, 0]),
        Place::Above(x, y) => (Anchor { top: false, bottom: true, ..left }, [0, 0, y.max(0), x.max(0)]),
    };
    let mut s = SpecSurface::floating(name, anchor, WIDTH, height.max(1));
    s.zone = Zone::None;
    s.keyboard = Keyboard::Exclusive;
    s.margins = margins;
    s.output = output;
    s
}

/// Height of the menu for these lines (separator or not). PURE.
pub fn height(separators: &[bool], back: bool) -> u32 {
    2 * MARGIN + back as u32 * LINE + separators.iter().map(|s| if *s { SEPARATOR } else { LINE }).sum::<u32>()
}

/// A line that does something.
pub fn item(text: impl Into<slint::SharedString>) -> LineMenu {
    LineMenu { text: text.into(), separator: false, active: true, checked: -1, sub_menu: false }
}

/// A line with its box, ticked or not.
pub fn ticked(text: impl Into<slint::SharedString>, on: bool) -> LineMenu {
    LineMenu { checked: on as i32, ..item(text) }
}

pub fn separator() -> LineMenu {
    LineMenu { separator: true, active: false, ..item("") }
}

/// Is this event a click outside the menu and outside what opened it (whose own click closes it)? PURE.
fn elsewhere(ev: &Event, pointer: Option<IdSurface>, menu: IdSurface, opener: Option<IdSurface>) -> bool {
    matches!(ev, Event::Hypr(EventHypr::Other { name, data }) if name == "custom" && data == CLICK)
        && (pointer.is_none() || (pointer != Some(menu) && pointer != opener))
}

/// The menu of a piece. Its window exists only while it is open.
pub struct Menu {
    name: &'static str,
    ui: Option<Win<MenuWindow>>,
    opener: Option<IdSurface>,
    chosen: Rc<dyn Fn(i32)>,
    dismiss: Rc<dyn Fn()>,
}

impl Menu {
    /// `chosen(i)`: line `i`, or -1 for « Back »; `dismiss`: Escape.
    pub fn new(name: &'static str, chosen: impl Fn(i32) + 'static, dismiss: impl Fn() + 'static) -> Menu {
        Menu { name, ui: None, opener: None, chosen: Rc::new(chosen), dismiss: Rc::new(dismiss) }
    }

    pub fn is_open(&self) -> bool {
        self.ui.is_some()
    }

    /// Shows these lines at this place; no line and no « Back » ⇒ closed. `opener`: the surface whose clicks close the
    /// menu by themselves (the button that opened it closes it again).
    pub fn show(&mut self, ctx: &mut Context, opener: Option<IdSurface>, (place, output): (Place, Output), mut lines: Vec<LineMenu>, back: bool) {
        lines.truncate(LINES_MAX);
        self.hide(ctx);
        if lines.is_empty() && !back {
            return;
        }
        let separators: Vec<bool> = lines.iter().map(|l| l.separator).collect();
        let made = ctx.create_surface(spec(self.name, place, height(&separators, back), output), MenuWindow::new).and_then(|ui| {
            ui.set_back(back);
            ui.set_column_checked(lines.iter().any(|l| l.checked >= 0));
            ui.set_lines(ModelRc::new(VecModel::from(lines)));
            let (chosen, dismiss) = (self.chosen.clone(), self.dismiss.clone());
            ui.on_chosen(move |i| chosen(i));
            ui.on_dismiss(move || dismiss());
            ui.global::<Targets>().on_note(coquille_foundation::targets::callback(self.name, ui.id()));
            ctx.show(ui.id())?;
            ui.invoke_take_keyboard();
            Ok(ui)
        });
        match made {
            Ok(ui) => {
                self.ui = Some(ui);
                self.opener = opener;
                self.track(ctx, true);
            }
            Err(e) => eprintln!("coquille: menu: {e}"),
        }
    }

    pub fn hide(&mut self, ctx: &mut Context) {
        if self.ui.take().is_some() {
            self.track(ctx, false);
        }
    }

    fn track(&self, ctx: &mut Context, on: bool) {
        if let Err(e) = ctx.gesture_hypr(&track_clicks(on)) {
            eprintln!("coquille: menu: clicks elsewhere: {e}");
        }
    }

    /// The user went elsewhere, or the compositor closed the menu: closed. `true` if it was open and is not any more.
    pub fn left(&mut self, ev: &Event, ctx: &mut Context) -> bool {
        let Some(id) = self.ui.as_ref().map(|u| u.id()) else { return false };
        let gone = matches!(ev, Event::WindowClosed(c) if *c == id) || elsewhere(ev, ctx.pointer_on(), id, self.opener);
        if gone {
            self.hide(ctx);
        }
        gone
    }

    pub fn collect(&self, ctx: &mut Context) {
        if let Some(ui) = &self.ui {
            coquille_foundation::collect_targets!(ctx, ui.id(), ui);
        }
    }
}

#[cfg(test)]
mod tests;
