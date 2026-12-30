//! GESTURES ON ONE WINDOW (30/12/2026): what the mouse asks (buttons of the bar, menus, title dragged) and the Lua that
//! does it, always on the window NAMED by its address, never on « the active one » (a click could have changed it).
//! 🛑 ONE place: a piece names a `Gesture`, it never writes how Hyprland does it.

use super::{address, target, Client, Lua};
use crate::monitors::Monitor;
use crate::EventHypr;

/// Where a minimised window waits. The dock keeps its icon; asked again, it comes back where it was (`bridge/front.rs`).
/// hyprland.lua sends it there and remembers its desktop, for the programs that minimise themselves too.
pub const MINIMISED: &str = "special:coquille-reduites";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Gesture {
    Close,
    Minimize,
    Maximize,
    Restore,
    Float,
    Left,
    Right,
    NextScreen,
    Desktop(i32),
}

/// The Lua of a gesture on this window; an address that is not one ⇒ `None`, nothing sent. PURE.
pub fn lua(window: &str, g: Gesture) -> Option<Lua> {
    let w = target(window)?;
    Some(Lua(match g {
        Gesture::Close => format!("hl.dsp.window.close({{ {w} }})"),
        Gesture::Minimize => return named("reduire", window),
        Gesture::Maximize => format!("hl.dsp.window.fullscreen({{ {w}, mode = \"maximized\", action = \"set\" }})"),
        // `mode` mandatory: « unset » alone leaves the window maximised (measured on 28/11).
        Gesture::Restore => format!("hl.dsp.window.fullscreen({{ {w}, mode = \"maximized\", action = \"unset\" }})"),
        Gesture::Float => format!("hl.dsp.window.float({{ {w}, action = \"toggle\" }})"),
        Gesture::Left => format!("hl.dsp.window.move({{ {w}, direction = \"left\" }})"),
        Gesture::Right => format!("hl.dsp.window.move({{ {w}, direction = \"right\" }})"),
        Gesture::NextScreen => format!("hl.dsp.window.move({{ {w}, monitor = \"+1\" }})"),
        Gesture::Desktop(n) => format!("hl.dsp.window.move({{ {w}, workspace = {n} }})"),
    }))
}

/// A function of hyprland.lua on this window.
fn named(function: &str, window: &str) -> Option<Lua> {
    target(window).map(|w| Lua(format!("coquille_gestes.{function}({})", w.trim_start_matches("window = "))))
}

/// Exchanges the places of two tiled windows.
fn swap(window: &str, other: &str) -> Option<Lua> {
    let (w, o) = (target(window)?, target(other)?);
    Some(Lua(format!("hl.dsp.window.swap({{ {w}, {} }})", o.replacen("window", "target", 1))))
}

/// Pushes a floating window by this many pixels.
fn shift(window: &str, dx: i32, dy: i32) -> Option<Lua> {
    target(window).map(|w| Lua(format!("hl.dsp.window.move({{ {w}, x = {dx}, y = {dy}, relative = true }})")))
}

/// Name of the event Hyprland sends for each click while a menu or a panel is open (`custom>>…`), said in hyprland.lua.
pub const CLICK: &str = "coquille-clic";

/// Is it a click, wherever it fell? PURE.
pub fn clicked(ev: &EventHypr) -> bool {
    matches!(ev, EventHypr::Other { name, data } if name == "custom" && data == CLICK)
}

/// Asks for every click (or stops): only while a menu is open, so that a click elsewhere closes it.
pub fn track_clicks(on: bool) -> Lua {
    Lua(format!("coquille_gestes.suivre_clics({on}, \"menu\")"))
}

/// Special workspaces where a window waits out of sight: minimised, or put away by « show the desktop ».
const OUT_OF_SIGHT: [&str; 2] = [MINIMISED, "special:bureau-cache"];

/// This window waits out of sight. PURE.
pub fn out_of_sight(c: &Client) -> bool {
    OUT_OF_SIGHT.contains(&c.desktop.as_str())
}

/// A window asked by the user while it waits out of sight comes back to the desktop it left. PURE.
pub fn back(clients: &[Client], window: &str) -> Option<Lua> {
    let c = clients.iter().find(|c| c.address == address(window))?;
    if out_of_sight(c) { named("ramener", window) } else { None }
}

/// Opens or folds the drop-down terminal (Super+T).
pub fn drop_down_terminal() -> Lua {
    Lua("hl.dsp.workspace.toggle_special(\"terminal\")".into())
}

/// Goes to a desktop without any window (Super+Ctrl+D).
pub fn new_desktop() -> Lua {
    Lua("hl.dsp.focus({ workspace = \"empty\" })".into())
}

/// Closes the desktop on screen, its windows going to the previous one: the SAME function as Super+Ctrl+F4 (hyprland.lua).
pub fn close_desktop() -> Lua {
    Lua("coquille_gestes.fermer_bureau()".into())
}

/// The window is on this screen's visible desktop, tiled: it can give its place.
fn gives_its_place(c: &Client, m: &Monitor) -> bool {
    !c.floating && !c.hidden && !c.fullscreen && c.desktop_id == m.desktop
}

fn inside(p: (i32, i32), at: (i32, i32), size: (i32, i32)) -> bool {
    p.0 >= at.0 && p.0 < at.0 + size.0 && p.1 >= at.1 && p.1 < at.1 + size.1
}

/// What a drag does now.
pub enum Dragged {
    /// The window follows the mouse: the rest of the desktop is as it was.
    Follows(Lua),
    /// Windows changed places: read them again before the next step.
    Placed(Lua),
}

/// A window held by its title in the bar and dragged: the point `to` (global pixels) follows the mouse, `from` was the
/// point before. Tiled: it takes the place of the window under the mouse, at once. Floating: it follows the mouse. Another
/// screen: it goes there. Maximised: it gets its size back first. `None` = nothing to do here. PURE.
pub fn drag(clients: &[Client], screens: &[Monitor], window: &str, from: (i32, i32), to: (i32, i32)) -> Option<Dragged> {
    let held = clients.iter().find(|c| c.address == address(window))?;
    if held.maximised {
        return lua(window, Gesture::Restore).map(Dragged::Placed);
    }
    let screen = screens.iter().find(|m| inside(to, (m.x, m.y), m.logical()))?;
    if screen.id != held.screen {
        return super::lua_move(window, &screen.desktop.to_string()).map(Dragged::Placed);
    }
    if held.floating {
        let (dx, dy) = (to.0 - from.0, to.1 - from.1);
        return if (dx, dy) == (0, 0) { None } else { shift(window, dx, dy).map(Dragged::Follows) };
    }
    let under = clients.iter().find(|c| gives_its_place(c, screen) && inside(to, c.position, c.size))?;
    if under.address == held.address || !gives_its_place(held, screen) { None } else { swap(window, &under.address).map(Dragged::Placed) }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn each_gesture_names_its_window_and_refuses_what_is_no_address() {
        let t = |g| lua("0xab12", g).unwrap().text().to_string();
        for (g, wanted) in [
            (Gesture::Close, "hl.dsp.window.close({ window = \"address:0xab12\" })"),
            (Gesture::Minimize, "coquille_gestes.reduire(\"address:0xab12\")"),
            (Gesture::Maximize, "hl.dsp.window.fullscreen({ window = \"address:0xab12\", mode = \"maximized\", action = \"set\" })"),
            (Gesture::Restore, "hl.dsp.window.fullscreen({ window = \"address:0xab12\", mode = \"maximized\", action = \"unset\" })"),
            (Gesture::Float, "hl.dsp.window.float({ window = \"address:0xab12\", action = \"toggle\" })"),
            (Gesture::Left, "hl.dsp.window.move({ window = \"address:0xab12\", direction = \"left\" })"),
            (Gesture::Right, "hl.dsp.window.move({ window = \"address:0xab12\", direction = \"right\" })"),
            (Gesture::NextScreen, "hl.dsp.window.move({ window = \"address:0xab12\", monitor = \"+1\" })"),
            (Gesture::Desktop(3), "hl.dsp.window.move({ window = \"address:0xab12\", workspace = 3 })"),
        ] {
            assert_eq!(t(g), wanted);
        }
        for bad in ["", "0x", "ab\" })", "zz", "12345678901234567"] {
            assert_eq!(lua(bad, Gesture::Close).map(|l| l.text().to_string()), None, "{bad}");
        }
        assert_eq!(drop_down_terminal().text(), "hl.dsp.workspace.toggle_special(\"terminal\")");
        assert_eq!(close_desktop().text(), "coquille_gestes.fermer_bureau()");
    }

    #[test]
    fn a_window_dragged_by_its_title_goes_where_the_mouse_goes() {
        let c = |a: &str, x: i32, floating| Client { address: a.into(), desktop: "1".into(), desktop_id: 1, floating, position: (x, 40), size: (900, 900), ..Default::default() };
        let m = |id, x, desktop| Monitor { id, x, width: 1920, height: 1080, desktop, ..Default::default() };
        let screens = [m(0, 0, 1), m(1, -1920, 4)];
        let tiled = [c("a", 0, false), c("b", 950, false)];
        let go = |v: &[Client], to| drag(v, &screens, "0xa", (100, 10), to).map(|d| match d {
            Dragged::Follows(l) => format!("follows {}", l.text()),
            Dragged::Placed(l) => l.text().to_string(),
        });
        assert_eq!(go(&tiled, (100, 500)), None, "over itself");
        assert_eq!(go(&tiled, (100, 10)), None, "still on the bar");
        assert_eq!(go(&tiled, (1000, 500)).as_deref(), Some("hl.dsp.window.swap({ window = \"address:0xa\", target = \"address:0xb\" })"));
        assert_eq!(go(&tiled, (-500, 500)).as_deref(), Some("hl.dsp.window.move({ window = \"address:0xa\", workspace = \"4\", follow = false })"));
        assert_eq!(go(&tiled, (5000, 500)), None, "outside every screen");
        let free = [c("a", 0, true), c("b", 950, false)];
        assert_eq!(go(&free, (130, 60)).as_deref(), Some("follows hl.dsp.window.move({ window = \"address:0xa\", x = 30, y = 50, relative = true })"));
        assert_eq!(go(&free, (100, 10)), None);
        // What another desktop, a full screen or a floating window covers never changes place.
        for other in [Client { desktop_id: 2, ..c("b", 950, false) }, Client { fullscreen: true, ..c("b", 950, false) }, c("b", 950, true)] {
            assert_eq!(go(&[c("a", 0, false), other], (1000, 500)), None);
        }
        let large = [Client { maximised: true, ..c("a", 0, false) }];
        assert_eq!(go(&large, (1000, 500)).as_deref(), Some("hl.dsp.window.fullscreen({ window = \"address:0xa\", mode = \"maximized\", action = \"unset\" })"));
        assert!(drag(&[], &screens, "0xa", (0, 0), (10, 10)).is_none());
        // A screen at 200 %, or turned, is as large as what it shows.
        let large = [Monitor { scale_120: 240, ..m(0, 0, 1) }];
        assert!(drag(&tiled, &large, "0xa", (0, 0), (1000, 300)).is_none(), "beyond 960 px there is no screen");
        let turned = [Monitor { rotation: 1, ..m(0, 0, 1) }];
        assert!(drag(&free, &turned, "0xa", (0, 0), (500, 1500)).is_some());
        assert!(drag(&free, &turned, "0xa", (0, 0), (1500, 500)).is_none());
    }

    #[test]
    fn a_window_out_of_sight_comes_back_when_asked() {
        let c = |a: &str, desktop: &str| Client { address: a.into(), desktop: desktop.into(), ..Default::default() };
        let v = [c("a", MINIMISED), c("b", "special:bureau-cache"), c("c", "2"), c("d", "special:terminal")];
        let to = |a: &str| back(&v, a).map(|l| l.text().to_string());
        for a in ["a", "b"] {
            assert_eq!(to(a), Some(format!("coquille_gestes.ramener(\"address:0x{a}\")")));
        }
        assert_eq!((to("c"), to("d"), to("e")), (None, None, None), "in sight, the drop-down terminal, unknown");
    }

    /// What this module names exists in hyprland.lua (one name on each side).
    #[test]
    fn hyprland_lua_says_the_same_names() {
        let lua = std::fs::read_to_string(coquille_files::repo().join("hyprland.lua")).expect("hyprland.lua");
        for name in OUT_OF_SIGHT {
            assert!(lua.contains(&format!("\"{name}\"")), "{name}");
        }
        assert!(lua.contains(&format!("hl.dsp.event(\"{CLICK}\")")));
        assert_eq!((track_clicks(true).text(), track_clicks(false).text()), ("coquille_gestes.suivre_clics(true, \"menu\")", "coquille_gestes.suivre_clics(false, \"menu\")"));
        for name in ["reduire", "ramener"] {
            assert!(lua.contains(&format!("  {name} = function (w)")), "{name}");
        }
        let said = |name: &str, data: &str| clicked(&EventHypr::Other { name: name.into(), data: data.into() });
        assert_eq!((said("custom", CLICK), said("custom", "other"), said("submap", CLICK)), (true, false, false));
        for name in ["suivre_clics", "fermer_bureau"] {
            assert!(lua.contains(&format!("coquille_gestes.{name} = {name}")), "{name}");
        }
    }
}
