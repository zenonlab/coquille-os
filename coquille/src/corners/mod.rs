//! PIECE « coins »: HOT CORNERS (macOS « Hot Corners », Windows' « Show desktop » of the bottom-right corner).
//!
//! CONTRAT :
//! - One PIXEL (layer surface 1×1, Top layer, opaque) in each OUTER corner of each screen: a corner that touches
//!   another screen is never active (the mouse goes through it to change screen). Corners computed by `corners_a_set`
//!   (PURE, tested) from `j/monitors` (Hyprland's positions, LOGICAL size = mode ÷ scale), crossed with the Wayland
//!   outputs (where to set the surface). Computed again on `ScreensChanges` (Wayland) AND `monitoradded/removed` (Hyprland):
//!   the first to arrive may precede the other source, the second converges.
//! - The mouse ENTERING the pixel triggers the corner's gesture (`GESTURES`), ONCE: it must leave to do it again.
//! - Top layer: a full screen (game, video) goes OVER it, no corner fires in a game (expected from Hyprland, not
//!   measured in the VM as of 29/11).
//! - 🛑 ZERO polling, zero timer: the compositor sends the pointer's entry (Slint's has-hover).
//! - Gestures = doors that already exist, NEVER a 2nd implementation: launcher (`fenetres`, `applications`), notification
//!   centre (`historique`), « show the desktop » = the Lua function of Super+D exposed by hyprland.lua
//!   (`coquille_gestures.show_desktop`, `hyprctl eval`).
//! - Gesture of EACH corner chosen in Settings > Wallpaper (08/12/2026): door `crate::hot_corners` (closed list of
//!   gestures + `Nothing`, default = the 29/11 table `DEFAULTS`). Read at the start and on `Open { argument:
//!   hot_corners::REREAD }` sent by Settings after a change. 🛑 A corner set to `Nothing` gets NO surface (none created,
//!   or the existing one HIDDEN = layer destroyed): 0 cost, and `hyprctl layers` no longer lists it (route 84).

// Core seen under `crate::` (one crate per piece since 29/11/2026).
#[allow(unused_imports)]
use coquille_foundation::*;

// Interface = crate `coquille-corners-ui` (src/corners/ui.rs): never `slint!` here (tests/statique/11-crates-ui.sh).
pub use coquille_corners_ui::Corner;
#[allow(unused_imports)]
use slint::{ComponentHandle as _, Global as _, ModelExt as _};

use crate::piece::prelude::*;
use crate::bridge::spec::{Anchor, SurfaceLayer, SpecSurface, Output, Zone};

// Corner, gesture and the per-corner choice: SINGLE copy in the core (`hot_corners.rs`), shared with Settings.
pub use crate::hot_corners::{Angle, Choices, Gesture};

fn anchor(a: Angle) -> Anchor {
    let (top, left) = match a {
        Angle::TopLeft => (true, true),
        Angle::TopRight => (true, false),
        Angle::BottomLeft => (false, true),
        Angle::BottomRight => (false, false),
    };
    Anchor { top, bottom: !top, left, right: !left }
}

/// The corners that get a surface: the outer ones whose chosen gesture is not `Nothing`. PURE, tested.
pub fn corners_wanted(outer: Vec<(String, Angle)>, choices: &Choices) -> Vec<(String, Angle)> {
    outer.into_iter().filter(|(_, a)| choices.get(*a) != Gesture::Nothing).collect()
}


/// LOGICAL rectangle of a screen (Hyprland's positions and sizes, scale applied).
#[derive(Clone, Debug, PartialEq)]
pub struct Screen {
    pub name: String,
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

fn key(e: &Screen, px: f64, py: f64) -> bool {
    px >= e.x - 0.5 && px <= e.x + e.width + 0.5 && py >= e.y - 0.5 && py <= e.y + e.height + 0.5
}

/// OUTER corners of each screen: a corner whose point touches ANOTHER screen is discarded (passage from one screen to
/// the other). PURE, tested. O(N²) on the number of screens (≤ 8 in practice: declared, bounded by the hardware).
pub fn corners_a_set(screens: &[Screen]) -> Vec<(String, Angle)> {
    let mut r = Vec::new();
    for (i, e) in screens.iter().enumerate() {
        for a in Angle::ALL {
            let (px, py) = match a {
                Angle::TopLeft => (e.x, e.y),
                Angle::TopRight => (e.x + e.width, e.y),
                Angle::BottomLeft => (e.x, e.y + e.height),
                Angle::BottomRight => (e.x + e.width, e.y + e.height),
            };
            if !screens.iter().enumerate().any(|(j, o)| j != i && key(o, px, py)) {
                r.push((e.name.clone(), a));
            }
        }
    }
    r
}

pub fn spec(a: Angle) -> SpecSurface {
    let mut s = SpecSurface::new("coquille-coin", SurfaceLayer::Top, anchor(a), 1, 1);
    // Over the bar (its reserved area): the pixel is in the screen's REAL corner.
    s.zone = Zone::IgnoreTheOthers;
    s
}

enum Message {
    Reached(usize),
}

struct OneCorner {
    id: IdSurface,
    _ui: Win<Corner>,
    place: Option<(String, Angle)>,
}

#[derive(Default)]
pub struct PieceCorners {
    corners: Vec<OneCorner>,
    /// Gesture of each corner (door `hot_corners`), read at the start and on `hot_corners::REREAD`.
    choices: Choices,
}

impl PieceCorners {
    /// Hyprland's screens (logical) present ALSO on the Wayland side. Hyprland silent ⇒ no corner (never guessed).
    fn screens(ctx: &Context) -> Vec<Screen> {
        let wayland = ctx.screens();
        let Some(m) = ctx.screens_hypr(crate::piece::Which::Lit).ok() else { return Vec::new() };
        m.into_iter()
            .filter(|m| wayland.contains(&m.name))
            .map(|m| {
                let e = m.scale_120.max(1) as f64 / 120.0;
                Screen { x: m.x as f64, y: m.y as f64, width: m.width as f64 / e, height: m.height as f64 / e, name: m.name }
            })
            .collect()
    }

    fn follow(&mut self, ctx: &mut Context) {
        let wanted = corners_wanted(corners_a_set(&Self::screens(ctx)), &self.choices);
        for c in &mut self.corners {
            if c.place.as_ref().is_some_and(|p| !wanted.contains(p)) {
                ctx.hide(c.id);
                c.place = None;
            }
        }
        for v in wanted {
            if self.corners.iter().any(|c| c.place.as_ref() == Some(&v)) {
                continue;
            }
            let i = match self.corners.iter().position(|c| c.place.is_none()) {
                Some(i) => i,
                None => match ctx.create_surface(spec(v.1), Corner::new) {
                    Ok(ui) => {
                        let id = ui.id();
                        let e = ctx.sender();
                        let n = self.corners.len();
                        ui.on_reached(move || e.send(Message::Reached(n)));
                        self.corners.push(OneCorner { id, _ui: ui, place: None });
                        n
                    }
                    Err(e) => {
                        eprintln!("coquille: corners: {e}");
                        continue;
                    }
                },
            };
            let c = &mut self.corners[i];
            let (screen, angle) = (v.0.clone(), v.1);
            if let Err(e) = ctx.adjust(c.id, |sp| {
                sp.output = Output::Named(screen.clone());
                sp.anchor = anchor(angle);
            }) {
                eprintln!("coquille: corners: {e}");
                continue;
            }
            match ctx.show(c.id) {
                Ok(()) => c.place = Some(v),
                Err(e) => eprintln!("coquille: corners: {e}"),
            }
        }
    }

    fn act(&self, g: Gesture, ctx: &mut Context) {
        match g {
            Gesture::Windows => ctx.open(NamePiece::Launcher, "fenetres"),
            Gesture::Launcher => ctx.open(NamePiece::Launcher, "applications"),
            Gesture::Notifications => ctx.open(NamePiece::Notifications, "historique"),
            Gesture::Desktop => {
                if let Err(e) = ctx.transient_hypr(&crate::bus::hypr::show_desktop()) {
                    eprintln!("coquille: corners: {e}");
                }
            }
            // Never reached: a `Nothing` corner has no surface. Kept so the match stays total.
            Gesture::Nothing => {}
        }
    }
}

impl Piece for PieceCorners {
    fn name(&self) -> NamePiece {
        NamePiece::Corners
    }

    /// Hyprland: `monitoradded` / `monitorremoved` (screen positions).
    fn subscriptions(&self) -> Subscriptions {
        Subscriptions::HYPR
    }

    fn start(&mut self, ctx: &mut Context) -> Result<(), String> {
        self.choices = crate::hot_corners::load();
        self.follow(ctx);
        Ok(())
    }

    fn event(&mut self, ev: &Event, ctx: &mut Context) {
        match ev {
            Event::ScreensChanges | Event::Hypr(EventHypr::ScreenAdded(_) | EventHypr::ScreenRemoved(_)) => self.follow(ctx),
            // Settings changed a corner's gesture: read the door again, then add or hide the surfaces.
            Event::Open { argument } if argument == crate::hot_corners::REREAD => {
                self.choices = crate::hot_corners::load();
                eprintln!("coquille: corners: choice read again ({})", crate::hot_corners::text(&self.choices).lines().skip(1).collect::<Vec<_>>().join(", "));
                self.follow(ctx);
            }
            // Corner closed by the compositor (screen removed): free, set again at the next screen change.
            Event::WindowClosed(id) => {
                if let Some(c) = self.corners.iter_mut().find(|c| c.id == *id) {
                    c.place = None;
                }
            }
            Event::Internal(b) => {
                let Some(Message::Reached(i)) = b.downcast_ref::<Message>() else { return };
                if let Some((screen, a)) = self.corners.get(*i).and_then(|c| c.place.clone()) {
                    eprintln!("coquille: corners: corner {a:?} of « {screen} » reached");
                    self.act(self.choices.get(a), ctx);
                }
            }
            _ => {}
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn e(name: &str, x: f64, y: f64, l: f64, h: f64) -> Screen {
        Screen { name: name.into(), x, y, width: l, height: h }
    }

    /// Two screens side by side (the 2nd at 150 %: 2560 px of mode = 1706.7 logical, lower): the corners that
    /// touch are discarded, the others kept; a lone screen has its 4 corners.
    #[test]
    fn only_outer_corners() {
        assert_eq!(corners_a_set(&[e("A", 0.0, 0.0, 1920.0, 1080.0)]).len(), 4);
        let v = corners_a_set(&[e("A", 0.0, 0.0, 1920.0, 1080.0), e("B", 1920.0, 0.0, 2560.0 / 1.5, 1440.0 / 1.5)]);
        assert!(!v.contains(&("A".into(), Angle::TopRight)), "shared corner at the top");
        assert!(!v.contains(&("B".into(), Angle::TopLeft)));
        assert!(v.contains(&("A".into(), Angle::BottomRight)), "B is less tall: A's bottom-right corner touches nothing");
        assert!(v.contains(&("A".into(), Angle::TopLeft)) && v.contains(&("B".into(), Angle::BottomRight)));
    }

    #[test]
    fn one_pixel_in_the_real_corner() {
        for a in Angle::ALL {
            let s = spec(a);
            assert_eq!(s.validate(), Ok(()), "{a:?}");
            assert_eq!((s.width, s.height, s.zone), (1, 1, Zone::IgnoreTheOthers));
        }
        assert_eq!(Choices::default().get(Angle::BottomRight), Gesture::Desktop);
        assert_eq!(Choices::default().get(Angle::TopLeft), Gesture::Windows);
    }

    /// A corner set to « Nothing » gets no surface; the other corners stay (default choice = every outer corner).
    #[test]
    fn nothing_corner_has_no_surface() {
        let outer = corners_a_set(&[e("A", 0.0, 0.0, 1920.0, 1080.0)]);
        assert_eq!(corners_wanted(outer.clone(), &Choices::default()).len(), 4);
        let mut c = Choices::default();
        c.set(Angle::TopLeft, Gesture::Nothing);
        let w = corners_wanted(outer, &c);
        assert_eq!(w.len(), 3);
        assert!(!w.contains(&("A".into(), Angle::TopLeft)), "a Nothing corner must not get a surface");
    }

    /// The called Lua exists in hyprland.lua (table `coquille_gestures`), otherwise the bottom-right corner would do nothing.
    #[test]
    fn desktop_through_the_super_d_function() {
        let lua = std::fs::read_to_string(crate::preview_memory::repo().join("hyprland.lua")).unwrap();
        let exposed = lua.split_once("\ncoquille_gestes = {\n").and_then(|(_, t)| t.split_once("\n}")).map(|(t, _)| t);
        assert!(exposed.is_some_and(|t| t.lines().any(|l| l.trim() == "montrer_bureau = montrer_bureau,")), "hyprland.lua DOIT exposer montrer_bureau");
    }

    /// EXACT leak judge of every window this piece creates (16/12/2026, src/preview_memory.rs): opened and closed
    /// again and again, each one gives back every block, to the block. Guard `every_window_judged_without_leak`.
    #[test]
    fn every_window_of_the_piece_leaks_nothing() {
        crate::preview_memory::window_without_leak("Corner", crate::Corner::new, |_| ());
    }

    /// 🛑 Every window of the piece rendered SQUARE (18/12/2026, operator: « every screen square, nothing cut »): real
    /// and pseudo-language texts (+40 %), 1x and 2x, judged by the ONE layout judge. Guard `every_window_judged_square`.
    #[test]
    fn every_window_of_the_piece_is_square() {
        crate::preview_memory::window_judged_square("Corner", crate::Corner::new, |_| (), [1, 1]);
    }
}
