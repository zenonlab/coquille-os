//! CONTRACT of a surface of the shell: what a piece DECLARES, the bridge carries out (wlr-layer-shell for
//! `SpecSurface`, xdg-toplevel for `SpecWindow`).
//! PURE functions (no Wayland access): tested without a compositor.
//!
//! 🛑 Pareto law (operator, 28/11/2026): a surface is OPAQUE. The only transparency allowed is that of the
//! CORNERS of a rounded surface, and only through an exception of the CLOSED list `ExceptionCorners` (granted by
//! the operator, one variant = one agreement). Adding a variant without its written agreement is FORBIDDEN; a panel
//! opens as a normal window, rounded by Hyprland (`decoration.rounding`), without transparency. What FLOATS above the
//! windows is declared by `SpecSurface::floating` and drawn by `Floating` (theme/components.slint): square = refused.

/// Layer of the wlr-layer-shell protocol (stacking order, from the back to the front).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SurfaceLayer {
    Background,
    Bottom,
    Top,
    Superposition,
}

/// Edges the surface is anchored to. Anchored to two opposite edges + size 0 = stretched on that axis.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Anchor {
    pub top: bool,
    pub bottom: bool,
    pub left: bool,
    pub right: bool,
}

impl Anchor {
    pub const TOP_FULL_WIDTH: Anchor = Anchor { top: true, bottom: false, left: true, right: true };
    pub const BOTTOM_FULL_WIDTH: Anchor = Anchor { top: false, bottom: true, left: true, right: true };
    pub const BOTTOM: Anchor = Anchor { top: false, bottom: true, left: false, right: false };
    pub const TOP_RIGHT: Anchor = Anchor { top: true, bottom: false, left: false, right: true };
    /// No edge: centred by the compositor (launcher, gauge).
    pub const CENTER: Anchor = Anchor { top: false, bottom: false, left: false, right: false };
    pub const ALL: Anchor = Anchor { top: true, bottom: true, left: true, right: true };
}

/// Room reserved on the screen (the protocol's « exclusive zone »).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Zone {
    /// Windows do not go under it: N pixels reserved from the anchor edge.
    Reserved(u32),
    /// Nothing reserved, but the surface respects the others' zones (value 0).
    None,
    /// Ignores the others' zones: lies over the bar (value -1: full-screen overlays).
    IgnoreTheOthers,
}

/// Keyboard (« keyboard interactivity »).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Keyboard {
    /// Never receives the keyboard (bar, dock, gauge, notifications).
    None,
    /// Takes ALL the keyboard while it is visible (launcher). Only in the Top or Overlay layer.
    Exclusive,
    /// Receives the keyboard when clicked inside (settings in a layer).
    OnDemand,
}

/// Screen where the surface is placed.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Output {
    /// The compositor chooses (active screen): the default.
    Compositor,
    /// Named screen (`DP-1`, `HDMI-A-1`...); absent ⇒ the compositor chooses, and the bridge SAYS so on stderr.
    Named(String),
}

/// CLOSED list of the surfaces allowed to have transparent corners. One variant = one agreement of the operator.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ExceptionCorners {
    /// Dock: transparent rounded corners, granted by the operator (nwg-dock `transparent`, kept on 28/11/2026).
    DockGrantedOn28_11,
    /// What floats above the windows (notification, gauge, dictation, captions, tray menu): the operator asked on
    /// 23/12/2026 for the square notification to go and gave the design of these screens to the agent.
    FloatingGrantedOn23_12,
}

/// Corners of the surface.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Corners {
    /// Fully opaque surface (XRGB8888 format: the compositor knows no pixel is transparent).
    Opaques,
    /// Rounded corners: ONLY the pixels outside the rounding stay transparent (ARGB8888 format).
    Rounded(ExceptionCorners),
}

/// Complete declaration of a surface: the piece fills it, the bridge carries it out.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SpecSurface {
    /// layer-shell namespace, visible in `hyprctl layers` and usable by `hl.layer_rule`. MUST start with `coquille-`.
    pub name: &'static str,
    pub layer: SurfaceLayer,
    pub anchor: Anchor,
    /// Width in pixels; 0 = stretched (requires left AND right).
    pub width: u32,
    /// Height in pixels; 0 = stretched (requires top AND bottom).
    pub height: u32,
    /// Marges haut, droite, bas, gauche (pixels).
    pub margins: [i32; 4],
    pub zone: Zone,
    pub keyboard: Keyboard,
    pub output: Output,
    pub corners: Corners,
}

/// wl_shm pixel format chosen for a surface.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FormatPixels {
    Xrgb8888,
    Argb8888,
}

impl SpecSurface {
    /// Opaque surface, without keyboard, without reserved zone, on the screen chosen by the compositor.
    pub fn new(name: &'static str, layer: SurfaceLayer, anchor: Anchor, width: u32, height: u32) -> Self {
        SpecSurface {
            name,
            layer,
            anchor,
            width,
            height,
            margins: [0; 4],
            zone: Zone::None,
            keyboard: Keyboard::None,
            output: Output::Compositor,
            corners: Corners::Opaques,
        }
    }

    /// A surface that FLOATS above the windows (overlay layer, own size): rounded by construction, drawn by `Floating`
    /// (theme/components.slint) in a `background: transparent` window.
    pub fn floating(name: &'static str, anchor: Anchor, width: u32, height: u32) -> Self {
        let corners = Corners::Rounded(ExceptionCorners::FloatingGrantedOn23_12);
        SpecSurface { corners, ..SpecSurface::new(name, SurfaceLayer::Superposition, anchor, width, height) }
    }

    /// Opaque ⇒ XRGB8888 (the compositor skips blending); declared corners ⇒ ARGB8888.
    pub fn format(&self) -> FormatPixels {
        match self.corners {
            Corners::Opaques => FormatPixels::Xrgb8888,
            Corners::Rounded(_) => FormatPixels::Argb8888,
        }
    }

    /// Value of the protocol's « exclusive zone ».
    pub fn zone_protocol(&self) -> i32 {
        match self.zone {
            Zone::Reserved(n) => n.min(i32::MAX as u32) as i32,
            Zone::None => 0,
            Zone::IgnoreTheOthers => -1,
        }
    }

    /// NAMED refusal of a declaration the protocol would reject (or the compositor would kill silently).
    pub fn validate(&self) -> Result<(), String> {
        if !self.name.starts_with("coquille-") {
            return Err(format!("surface '{}': the name MUST start with 'coquille-'", self.name));
        }
        if self.width == 0 && !(self.anchor.left && self.anchor.right) {
            return Err(format!("surface '{}': width 0 (stretched) without left AND right anchors", self.name));
        }
        if self.height == 0 && !(self.anchor.top && self.anchor.bottom) {
            return Err(format!("surface '{}': height 0 (stretched) without top AND bottom anchors", self.name));
        }
        if self.layer == SurfaceLayer::Superposition && self.width > 0 && self.corners == Corners::Opaques {
            return Err(format!("surface '{}': what floats above the windows is rounded (SpecSurface::floating)", self.name));
        }
        if self.keyboard == Keyboard::Exclusive && !matches!(self.layer, SurfaceLayer::Top | SurfaceLayer::Superposition) {
            return Err(format!("surface '{}': exclusive keyboard only in the Top or Overlay layer", self.name));
        }
        if let Zone::Reserved(_) = self.zone {
            let a = self.anchor;
            let edges = [a.top, a.bottom, a.left, a.right].iter().filter(|&&b| b).count();
            // Protocol: the reserved zone only counts for a surface anchored to ONE edge, or to an edge + its two
            // neighbours (3 edges). Otherwise the compositor IGNORES it silently: we refuse rather than believe we reserve.
            if edges != 1 && edges != 3 {
                return Err(format!("surface '{}': reserved zone without a single anchor edge", self.name));
            }
        }
        Ok(())
    }

    /// 🛑 ONLY judge of a geometry change of an ALREADY created surface (`Context::adjust`, single door):
    /// size, margins, anchoring, zone and keyboard may change (the protocol applies them at the next commit).
    /// NAMED refusals: the NAME, the LAYER and the CORNERS NEVER change (fixed at the creation of the layer-shell
    /// surface; the corners fix the buffer format: otherwise a piece would grant itself transparent corners after
    /// the fact, outside the test `only_the_dock_has_transparent_corners`); the SCREEN only changes on a HIDDEN surface (`visible`
    /// false: the layer-shell surface is recreated at the next `montrer`). Then `validate()` on the new declaration.
    /// ⚠️ Merge on 28/11 of `adjustment_valid` (dock), `change_allowed` (bar) and `placee` (notifications):
    /// NE JAMAIS rouvrir un second juge.
    pub fn adjustment_valid(&self, new: &SpecSurface, visible: bool) -> Result<(), String> {
        if new.name != self.name || new.layer != self.layer || new.corners != self.corners {
            return Err(format!("surface '{}': name, layer and corners do not change after creation", self.name));
        }
        if visible && new.output != self.output {
            return Err(format!("surface '{}' visible: hide it before changing display", self.name));
        }
        new.validate()
    }
}

/// Declaration of a NORMAL WINDOW (xdg-toplevel): panel rounded by Hyprland (`decoration.rounding`), WITHOUT
/// transparency (trap measured on 28/11: a layer surface rounded in drawing leaves black in the corners).
/// 🛑 Always OPAQUE (XRGB8888). FIXED size (min = max) by default: Hyprland makes it floating; the placement
/// (centre) is set by `hl.window_rule` on `app_id` (class in `hyprctl clients`).
/// `size_by_rule`: size given by Hyprland (rule `size` of hyprland.lua, e.g. screen height for the
/// notification centre); `box-width`/`height` = fallback if the compositor proposes none. ⚠️ Such a window
/// MUST have `float = true` in its rule (without min = max, Hyprland no longer makes it floating by itself).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SpecWindow {
    /// Class of the window (xdg `app_id`). MUST start with `coquille-` (rules of hyprland.lua).
    pub app_id: &'static str,
    /// Shown title (Alt+Tab, `hyprctl clients`).
    pub title: &'static str,
    pub width: u32,
    pub height: u32,
    pub size_by_rule: bool,
    /// Goes behind a program that opens and that it would hide (`bridge/front.rs`): the rule. `false` = the user
    /// must answer it first (password, sign in).
    pub gives_way: bool,
}

impl SpecWindow {
    /// Window of FIXED size (common case: Settings, launcher).
    pub fn fixed(app_id: &'static str, title: &'static str, width: u32, height: u32) -> SpecWindow {
        SpecWindow { app_id, title, width, height, size_by_rule: false, gives_way: true }
    }

    /// NAMED refusal of an invalid declaration.
    pub fn validate(&self) -> Result<(), String> {
        if !self.app_id.starts_with("coquille-") {
            return Err(format!("window '{}': the class MUST start with 'coquille-'", self.app_id));
        }
        if self.title.trim().is_empty() {
            return Err(format!("window '{}': empty title", self.app_id));
        }
        if self.width == 0 || self.height == 0 {
            return Err(format!("window '{}': zero size (a shell window has a fixed size)", self.app_id));
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn window_refusal_named() {
        let f = SpecWindow::fixed("coquille-reglages", "Réglages", 960, 640);
        assert_eq!(f.validate(), Ok(()));
        assert!(SpecWindow { app_id: "reglages", ..f.clone() }.validate().unwrap_err().contains("coquille-"));
        assert!(SpecWindow { title: " ", ..f.clone() }.validate().unwrap_err().contains("title"));
        assert!(SpecWindow { width: 0, ..f.clone() }.validate().unwrap_err().contains("zero size"));
        assert!(SpecWindow { height: 0, ..f }.validate().unwrap_err().contains("zero size"));
    }

    fn bar() -> SpecSurface {
        let mut s = SpecSurface::new("coquille-barre", SurfaceLayer::Top, Anchor::TOP_FULL_WIDTH, 0, 32);
        s.zone = Zone::Reserved(32);
        s
    }

    #[test]
    fn opaque_by_default_and_xrgb() {
        let s = bar();
        assert_eq!(s.corners, Corners::Opaques);
        assert_eq!(s.format(), FormatPixels::Xrgb8888);
        assert_eq!(s.validate(), Ok(()));
        assert_eq!(s.zone_protocol(), 32);
    }

    #[test]
    fn declared_corners_alone_in_argb() {
        let mut s = SpecSurface::new("coquille-dock", SurfaceLayer::Top, Anchor::BOTTOM, 230, 62);
        s.corners = Corners::Rounded(ExceptionCorners::DockGrantedOn28_11);
        assert_eq!(s.format(), FormatPixels::Argb8888);
    }

    #[test]
    fn a_floating_surface_is_never_square() {
        let mut s = SpecSurface::floating("coquille-x", Anchor::TOP_RIGHT, 380, 90);
        assert_eq!((s.validate(), s.format()), (Ok(()), FormatPixels::Argb8888));
        s.corners = Corners::Opaques;
        assert!(s.validate().unwrap_err().contains("rounded"));
        let full = SpecSurface::new("coquille-x", SurfaceLayer::Superposition, Anchor::ALL, 0, 0);
        assert_eq!(full.validate(), Ok(()), "a whole screen (capture) has no corner to round");
    }

    #[test]
    fn refusal_named() {
        let mut s = bar();
        s.name = "barre";
        assert!(s.validate().unwrap_err().contains("coquille-"));
        let s = SpecSurface::new("coquille-x", SurfaceLayer::Top, Anchor::BOTTOM, 0, 10);
        assert!(s.validate().unwrap_err().contains("width 0"));
        let s = SpecSurface::new("coquille-x", SurfaceLayer::Top, Anchor::BOTTOM, 10, 0);
        assert!(s.validate().unwrap_err().contains("height 0"));
        let mut s = SpecSurface::new("coquille-x", SurfaceLayer::Bottom, Anchor::CENTER, 10, 10);
        s.keyboard = Keyboard::Exclusive;
        assert!(s.validate().unwrap_err().contains("exclusive keyboard"));
    }

    #[test]
    fn adjustments_allowed_and_refused() {
        let s = bar();
        let mut n = s.clone();
        n.height = 4;
        n.margins = [0, 0, 0, 0];
        n.keyboard = Keyboard::OnDemand;
        n.anchor = Anchor::ALL;
        n.zone = Zone::None;
        assert_eq!(s.adjustment_valid(&n, true), Ok(()), "dock: size, anchor, zone, keyboard change while visible");
        for change in [
            (|n: &mut SpecSurface| n.name = "coquille-autre") as fn(&mut SpecSurface),
            |n| n.layer = SurfaceLayer::Superposition,
            |n| n.corners = Corners::Rounded(ExceptionCorners::DockGrantedOn28_11),
        ] {
            let mut n = s.clone();
            change(&mut n);
            for visible in [true, false] {
                assert!(s.adjustment_valid(&n, visible).unwrap_err().contains("do not change"));
            }
        }
        let mut n = s.clone();
        n.width = 0;
        n.anchor = Anchor::BOTTOM;
        assert!(s.adjustment_valid(&n, false).unwrap_err().contains("width 0"), "the new declaration is validated");
    }

    #[test]
    fn screen_changes_only_while_surface_hidden() {
        let s = SpecSurface::floating("coquille-barre-menu", Anchor::TOP_RIGHT, 240, 100);
        let mut n = s.clone();
        n.height = 300;
        n.margins = [0, 120, 0, 0];
        n.output = Output::Named("DP-1".into());
        assert_eq!(s.adjustment_valid(&n, false), Ok(()), "bar menu: geometry + screen, hidden");
        assert!(s.adjustment_valid(&n, true).unwrap_err().contains("hide it"));
    }

    #[test]
    fn stacked_cards_size_and_visible_margins() {
        let s = SpecSurface::floating("coquille-x", Anchor::TOP_RIGHT, 380, 90);
        let mut p = s.clone();
        (p.height, p.margins) = (200, [120, 10, 0, 0]);
        assert_eq!(s.adjustment_valid(&p, true), Ok(()));
        p.height = 0;
        assert!(s.adjustment_valid(&p, true).unwrap_err().contains("height 0"));
    }

    #[test]
    fn zones_of_protocol() {
        let mut s = SpecSurface::new("coquille-x", SurfaceLayer::Superposition, Anchor::ALL, 0, 0);
        s.zone = Zone::IgnoreTheOthers;
        assert_eq!(s.zone_protocol(), -1);
        s.zone = Zone::None;
        assert_eq!(s.zone_protocol(), 0);
    }
}
