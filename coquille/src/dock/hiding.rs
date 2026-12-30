//! SMART HIDING, PURE: the dock is unfolded on an empty workspace, folded (edge of `HEIGHT_COLLAPSED` px at the border)
//! when a window takes its place, and unfolds again when the pointer stays `REVEAL` at the border.
//!
//! 🔑 No polling: « occupied » is computed again on Hyprland's EVENTS that change the layout
//! (opening, closing, workspace, move, floating, full screen, special workspace), through a one-off request
//! `j/monitors` + `j/clients`. Both delays are one-shot `slint::Timer`s asked by the piece (allowed).
//! ⚠️ Known limit (declared): Hyprland emits NO event when a floating window is moved or resized
//! with the mouse; the « occupied » state is then reviewed at the next event of the list.

use std::time::Duration;

use crate::bus::hypr::Client;
use crate::bus::monitors::Monitor;

/// Delay at the border before unfolding again (operator's mandate, idea kept on 28/11).
pub const REVEAL: Duration = Duration::from_millis(250);
/// Grace delay after the pointer leaves: leaves time to go up from the border to the dock (10 px margin).
pub const COLLAPSE: Duration = Duration::from_millis(500);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Rect {
    pub x: i64,
    pub y: i64,
    pub l: i64,
    pub h: i64,
}

impl Rect {
    pub fn crossed(&self, o: &Rect) -> bool {
        self.x < o.x + o.l && o.x < self.x + self.l && self.y < o.y + o.h && o.y < self.y + self.h
    }
}

/// The dock's screen read in `j/monitors`: its rectangle and the workspaces shown on it (active + special open).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Screen {
    pub name: String,
    pub rect: Rect,
    pub desktops: Vec<i64>,
}

/// `j/monitors` ⇒ the named screen, or the focused screen if `nom` is `None` (or absent).
pub fn screen(monitors: &[Monitor], name: Option<&str>) -> Option<Screen> {
    let read = |m: &Monitor| {
        let mut desktops = vec![m.desktop];
        if m.special != 0 {
            desktops.push(m.special);
        }
        let (l, h) = m.logical();
        Screen { name: m.name.clone(), rect: Rect { x: m.x as i64, y: m.y as i64, l: l as i64, h: h as i64 }, desktops }
    };
    name.and_then(|n| monitors.iter().find(|m| m.name == n)).or_else(|| monitors.iter().find(|m| m.focused)).map(read)
}

/// Rectangle of the UNFOLDED dock on this screen (anchored at the bottom, centred, bottom margin), in the desktop's own pixels.
pub fn rect_dock(e: &Screen, width: u32, height: u32, margin_bottom: u32) -> Rect {
    let (l, h) = (width as i64, height as i64);
    Rect { x: e.rect.x + (e.rect.l - l) / 2, y: e.rect.y + e.rect.h - margin_bottom as i64 - h, l, h }
}

/// Does a visible window (mapped, not hidden) of a shown workspace cross the dock?
pub fn busy(clients: &[Client], desktops: &[i64], dock: &Rect) -> bool {
    clients.iter().any(|c| {
        let (l, h) = (c.size.0 as i64, c.size.1 as i64);
        !c.hidden && desktops.contains(&c.desktop_id) && l > 0 && h > 0 && dock.crossed(&Rect { x: c.position.0 as i64, y: c.position.1 as i64, l, h })
    })
}

/// Timer the piece must arm after a change.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Timer {
    None,
    Reveal,
    Collapse,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Hiding {
    /// A window takes the dock's place.
    pub busy: bool,
    /// The pointer is on the surface (unfolded or edge).
    pub hovered: bool,
    /// Unfolded on demand (pointer kept at the border) despite the occupation.
    pub reveals: bool,
    /// Keyboard navigation in progress.
    pub keyboard: bool,
    /// The menu of an icon is open: the dock stays under it.
    pub menu: bool,
    /// The user's choice « Dock always shown » (`Switch::DockAlwaysShown`, Settings > Wallpaper): hiding OFF.
    pub always: bool,
}

impl Hiding {
    pub fn expanded(&self) -> bool {
        self.always || !self.busy || self.reveals || self.keyboard || self.menu
    }

    /// New occupation. If a window arrives under a pointer resting on the unfolded dock (click that starts an
    /// application), the dock stays unfolded until the pointer leaves.
    pub fn occupy(&mut self, o: bool) {
        if o && !self.busy && self.hovered && self.expanded() {
            self.reveals = true;
        }
        if !o {
            self.reveals = false;
        }
        self.busy = o;
    }

    /// The pointer enters (`true`) or leaves (`false`): which timer to arm (the other is cancelled by the piece).
    pub fn hover(&mut self, s: bool) -> Timer {
        self.hovered = s;
        match (s, self.expanded()) {
            (true, false) => Timer::Reveal,
            (false, true) if self.reveals => Timer::Collapse,
            _ => Timer::None,
        }
    }

    /// A timer expired: decision taken on the state of the MOMENT (the pointer may have moved meanwhile).
    pub fn expire(&mut self, m: Timer) {
        match m {
            Timer::Reveal if self.hovered => self.reveals = true,
            Timer::Collapse if !self.hovered => self.reveals = false,
            _ => {}
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const MONITORS: &str = r#"[{"name":"DP-1","x":0,"y":0,"width":2560,"height":1440,"focused":false,
        "activeWorkspace":{"id":1,"name":"1"},"specialWorkspace":{"id":0,"name":""}},
        {"name":"DP-2","x":2560,"y":0,"width":1920,"height":1080,"focused":true,
        "activeWorkspace":{"id":2,"name":"2"},"specialWorkspace":{"id":-98,"name":"special:terminal"}}]"#;

    #[test]
    fn screen_and_occupation() {
        let m = crate::bus::monitors::read_monitors(MONITORS).unwrap();
        let e = screen(&m, Some("DP-1")).unwrap();
        assert_eq!((e.rect.l, e.desktops.clone()), (2560, vec![1]));
        let f = screen(&m, None).unwrap();
        assert_eq!((f.name.as_str(), f.desktops.clone()), ("DP-2", vec![2, -98]));
        assert_eq!(screen(&m, Some("absent")).unwrap().name, "DP-2", "screen absent ⇒ the focused one");
        let d = rect_dock(&e, 300, 62, 10);
        assert_eq!(d, Rect { x: 1130, y: 1368, l: 300, h: 62 });
        let c = |ws: i64, at: (i64, i64), size: (i64, i64), hidden: bool| {
            format!(r#"{{"mapped":true,"hidden":{hidden},"workspace":{{"id":{ws}}},"at":[{},{}],"size":[{},{}]}}"#, at.0, at.1, size.0, size.1)
        };
        let j = |v: Vec<String>| crate::bus::hypr::clients(&format!("[{}]", v.join(","))).unwrap();
        assert!(!busy(&j(vec![]), &e.desktops, &d), "empty workspace");
        assert!(busy(&j(vec![c(1, (14, 46), (2532, 1380), false)]), &e.desktops, &d), "tiled window");
        assert!(!busy(&j(vec![c(1, (800, 300), (900, 600), false)]), &e.desktops, &d), "floating in the middle");
        assert!(!busy(&j(vec![c(3, (14, 46), (2532, 1380), false)]), &e.desktops, &d), "autre bureau");
        assert!(!busy(&j(vec![c(1, (14, 46), (2532, 1380), true)]), &e.desktops, &d), "hidden");
        assert!(!busy(&j(vec![c(1, (0, 0), (1130, 1440), false)]), &e.desktops, &d), "shared edge, no crossing");
    }

    #[test]
    fn machine_of_hiding() {
        let mut m = Hiding::default();
        assert!(m.expanded(), "empty workspace ⇒ unfolded");
        m.occupy(true);
        assert!(!m.expanded(), "window ⇒ folded");
        assert_eq!(m.hover(true), Timer::Reveal);
        m.hover(false);
        m.expire(Timer::Reveal);
        assert!(!m.expanded(), "pointer gone before 250 ms ⇒ stays folded");
        m.hover(true);
        m.expire(Timer::Reveal);
        assert!(m.expanded(), "250 ms at the border ⇒ unfolded");
        assert_eq!(m.hover(false), Timer::Collapse);
        m.hover(true);
        m.expire(Timer::Collapse);
        assert!(m.expanded(), "back on the dock during the grace");
        m.hover(false);
        m.expire(Timer::Collapse);
        assert!(!m.expanded());
        // Click that starts an application under the pointer: stays unfolded.
        let mut m = Hiding::default();
        m.hover(true);
        m.occupy(true);
        assert!(m.expanded());
        m.occupy(false);
        assert!(!m.reveals);
        m.keyboard = true;
        m.occupy(true);
        assert!(m.expanded(), "keyboard navigation ⇒ unfolded");
    }

    /// The menu holds the dock while the pointer goes up to it; closed, the dock folds as if the pointer had just left.
    #[test]
    fn an_open_menu_holds_the_dock() {
        let mut m = Hiding { busy: true, reveals: true, hovered: true, menu: true, ..Hiding::default() };
        assert_eq!(m.hover(false), Timer::Collapse);
        m.expire(Timer::Collapse);
        assert!(m.expanded());
        m.menu = false;
        assert!(!m.expanded());
    }

    /// Paid on 30/12/2026: the size of the mode was taken for the size of the desktop, the scale ignored.
    #[test]
    fn an_enlarged_screen_is_smaller_for_the_windows() {
        let m = Monitor { name: "eDP-1".into(), width: 2880, height: 1800, scale_120: 240, ..Default::default() };
        let r = |m: Monitor| screen(&[m], Some("eDP-1")).unwrap().rect;
        assert_eq!((r(m.clone()).l, r(m.clone()).h), (1440, 900));
        assert_eq!((r(Monitor { rotation: 1, ..m }).l), 900, "turned: height and width exchanged");
    }

    #[test]
    fn always_shown_never_folds() {
        let mut m = Hiding { always: true, ..Hiding::default() };
        m.occupy(true);
        assert!(m.expanded(), "a window over the dock: still unfolded when hiding is off");
        assert_eq!(m.hover(true), Timer::None, "nothing to reveal");
        assert_eq!(m.hover(false), Timer::None, "nothing to fold");
        m.always = false;
        assert!(!m.expanded(), "choice turned back off: the window folds it again at once");
    }
}
