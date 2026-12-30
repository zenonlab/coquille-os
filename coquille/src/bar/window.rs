//! THE ACTIVE WINDOW in the bar (30/12/2026): its name, minimize, maximize, close, its menu, and its title that is
//! dragged. Tiled windows have no title bar of their own: this one is always at the same place, on the bar of the screen
//! where the window is. Read when Hyprland says that something changed, never polled.


use crate::apps::{transient, Index};
use crate::bus::hypr::window::{drag, lua, out_of_sight, Dragged, Gesture};
use crate::bus::hypr::{lua_focus, Client, Lua};
use crate::bus::monitors::Monitor;
use crate::bus::EventHypr;
use crate::capped::CappedMap;
use crate::piece::prelude::*;
use crate::piece::Which;

/// The window the buttons act on.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Shown {
    pub address: String,
    pub name: String,
    pub maximised: bool,
    pub floating: bool,
    /// Its screen (`None` = unknown: every bar shows it).
    pub screen: Option<String>,
}

/// A title being dragged: the desktop as it was read, the last point (global pixels).
struct Drag {
    /// Corner of the bar's screen: the bar gives positions from there.
    origin: (i32, i32),
    last: (i32, i32),
    clients: Vec<Client>,
    screens: Vec<Monitor>,
}

#[derive(Default)]
pub struct ActiveWindow {
    pub shown: Option<Shown>,
    /// Class ⇒ name shown (`None` = a passing window of ours, never shown).
    names: CappedMap<String, Option<String>, 64>,
    drag: Option<Drag>,
}

/// Does this event change what the bar says of the active window? PURE.
pub fn concerns(e: &EventHypr) -> bool {
    match e {
        EventHypr::Desktop { .. } | EventHypr::FullScreen(_) | EventHypr::WindowClosed { .. } => true,
        EventHypr::Other { name, .. } => matches!(name.as_str(), "activewindowv2" | "changefloatingmode" | "movewindowv2"),
        _ => false,
    }
}

/// What the bar shows of this window; out of sight or full screen ⇒ nothing. PURE.
fn shown(c: Client, name: String, screens: &[Monitor]) -> Option<Shown> {
    if out_of_sight(&c) || c.fullscreen {
        return None;
    }
    let screen = screens.iter().find(|m| m.id == c.screen).map(|m| m.name.clone());
    Some(Shown { address: c.address, name, maximised: c.maximised, floating: c.floating, screen })
}

fn screens(ctx: &Context) -> Vec<Monitor> {
    ctx.screens_hypr(Which::Lit).unwrap_or_default()
}

impl ActiveWindow {
    /// Name of the application, from its `.desktop` file; without one, its class.
    fn name(&mut self, class: &str) -> Option<String> {
        if let Some(n) = self.names.get(class) {
            return n.clone();
        }
        let index = Index::load();
        let app = index.find(class);
        let n = (!class.is_empty() && !transient(class, app.is_some())).then(|| app.map_or_else(|| class.to_string(), |a| a.name.clone()));
        self.names.insert(class.to_string(), n.clone());
        n
    }

    /// The names are translated by the `.desktop` files.
    pub fn forget_names(&mut self) {
        self.names.clear();
    }

    /// Reads the active window again; `true` if what the bar shows changes. Frozen while a title is dragged: the button
    /// held by the mouse must not go away.
    pub fn read(&mut self, ctx: &Context) -> bool {
        if self.drag.is_some() {
            return false;
        }
        let new = ctx.window_active_hypr().and_then(|c| {
            let name = self.name(&c.class)?;
            shown(c, name, &screens(ctx))
        });
        let changed = new != self.shown;
        self.shown = new;
        changed
    }

    /// Lua of a gesture on the window shown.
    pub fn gesture(&self, g: Gesture) -> Option<Lua> {
        lua(&self.shown.as_ref()?.address, g)
    }

    /// Its title is taken at this point of the bar of this screen ("" = the only one).
    pub fn grab(&mut self, ctx: &Context, screen: &str, at: (i32, i32)) {
        let screens = screens(ctx);
        let Some(m) = screens.iter().find(|m| m.name == screen).or(screens.first()) else { return };
        let origin = (m.x, m.y);
        self.drag = Some(Drag { origin, last: (origin.0 + at.0, origin.1 + at.1), clients: ctx.windows_hypr().unwrap_or_default(), screens });
    }

    /// The mouse is now at this point (from the same bar).
    pub fn drag_to(&mut self, ctx: &mut Context, at: (i32, i32)) {
        let (Some(d), Some(w)) = (&mut self.drag, &self.shown) else { return };
        let to = (d.origin.0 + at.0, d.origin.1 + at.1);
        let step = drag(&d.clients, &d.screens, &w.address, d.last, to);
        d.last = to;
        let (lua, placed) = match &step {
            Some(Dragged::Follows(l)) => (l, false),
            Some(Dragged::Placed(l)) => (l, true),
            None => return,
        };
        if let Err(e) = ctx.gesture_hypr(lua) {
            eprintln!("coquille: bar: window dragged: {e}");
        }
        if placed {
            d.clients = ctx.windows_hypr().unwrap_or_default();
            d.screens = screens(ctx);
        }
    }

    /// Dropped: the window dragged has the keyboard again.
    pub fn drop(&mut self) -> Option<Lua> {
        self.drag.take()?;
        lua_focus(&self.shown.as_ref()?.address)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_the_bar_shows_of_a_window() {
        let screens = [Monitor { id: 1, name: "DP-1".into(), ..Default::default() }];
        let c = || Client { address: "a".into(), screen: 1, desktop: "2".into(), ..Default::default() };
        let of = |c: Client| shown(c, "Files".into(), &screens);
        let s = of(Client { maximised: true, ..c() }).unwrap();
        assert_eq!((s.name.as_str(), s.maximised, s.floating, s.screen.as_deref()), ("Files", true, false, Some("DP-1")));
        assert_eq!(of(Client { screen: 7, floating: true, ..c() }).map(|s| (s.screen, s.floating)), Some((None, true)));
        assert_eq!(of(Client { fullscreen: true, ..c() }), None, "it covers the bar");
        for hidden in ["special:coquille-reduites", "special:bureau-cache"] {
            assert_eq!(of(Client { desktop: hidden.into(), ..c() }), None, "{hidden}: no button for a window out of sight");
        }
        assert!(of(Client { desktop: "special:terminal".into(), ..c() }).is_some(), "the drop-down terminal is in sight");
    }

    #[test]
    fn only_what_changes_the_window_is_read_again() {
        let other = |n: &str| EventHypr::Other { name: n.into(), data: "a".into() };
        for e in [other("activewindowv2"), other("changefloatingmode"), other("movewindowv2"), EventHypr::FullScreen(true), EventHypr::WindowClosed { address: "a".into() }] {
            assert!(concerns(&e), "{e:?}");
        }
        assert!(!concerns(&other("custom")) && !concerns(&other("windowtitlev2")));
    }

    #[test]
    fn a_name_is_the_class_without_a_desktop_file_and_a_passing_window_has_none() {
        let mut w = ActiveWindow::default();
        assert_eq!(w.name("essai-sans-bureau"), Some("essai-sans-bureau".into()));
        assert_eq!((w.name("coquille-lanceur"), w.name("")), (None, None));
        w.names.insert("essai-sans-bureau".into(), Some("Kept".into()));
        assert_eq!(w.name("essai-sans-bureau"), Some("Kept".into()), "read once");
        w.forget_names();
        assert_eq!(w.name("essai-sans-bureau"), Some("essai-sans-bureau".into()));
    }

    #[test]
    fn a_gesture_names_the_window_shown() {
        let mut w = ActiveWindow::default();
        assert!(w.gesture(Gesture::Close).is_none() && w.drop().is_none());
        w.shown = Some(Shown { address: "a1".into(), ..Default::default() });
        assert_eq!(w.gesture(Gesture::Close).map(|l| l.text().to_string()).as_deref(), Some("hl.dsp.window.close({ window = \"address:0xa1\" })"));
        assert!(w.drop().is_none(), "nothing was dragged");
        w.drag = Some(Drag { origin: (0, 0), last: (0, 0), clients: vec![], screens: vec![] });
        assert_eq!(w.drop().map(|l| l.text().to_string()).as_deref(), Some("hl.dsp.focus({ window = \"address:0xa1\" })"));
        assert!(w.drag.is_none());
    }
}
