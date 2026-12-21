//! PIECE « mode-jeu » (no surface): takes over the role of `mode-game.sh`, because the shell is the ONLY listener of
//! Hyprland's event socket in the whole desktop.
//! - Full screen ⇒ `hyprctl eval` cuts animations, gaps and border; exit ⇒ puts them back.
//! - Closing a window ⇒ if no Thunar window is left and tumblerd (thumbnails, ~31 MB) runs,
//!   `systemctl --user stop tumblerd.service` (never pkill: systemd keeps control of its life cycle; tumbler
//!   otherwise stays 5 min, constant SHUTDOWN_TIMEOUT_SECONDS not adjustable).
//! - ANIMATED wallpaper (awww, opt-in): PAUSED (`awww pause`) as soon as no screen shows it (each screen has a
//!   visible window on its active workspace; a full screen is one), resumed (`awww unpause`) as soon as an empty workspace shows it. Decided
//!   ONLY if awww-daemon runs and only on the events that change the occupation of the workspaces; command
//!   started on a state CHANGE only. Fixed wallpaper (swaybg): nothing to do, it never redraws.
//! 🛑 The values put back MUST stay equal to those of hyprland.lua (`general`): tests/verifier.sh compares.

// Core seen under `crate::` (one crate per piece since 29/11/2026: the paths stay those of before).
// Global import: a `use crate::files;` of the piece masks it without conflict.
#[allow(unused_imports)]
use crate::bus::hypr::Client;
use crate::bus::monitors::Monitor;
use coquille_foundation::*;

use crate::piece::prelude::*;

use crate::bus::hypr;

#[derive(Default)]
pub struct PieceModeGame {
    /// Last state sent to awww (`Some(true)` = paused); `None` = nothing sent (new daemon: it animates).
    background_en_pause: Option<bool>,
}

/// Is the wallpaper VISIBLE somewhere? A screen on whose active workspace has no visible window
/// (`j/monitors` + `j/clients`), the window `closed` (address of the event, without `0x`) being ALREADY gone: at
/// `closewindow`, Hyprland still lists it (measured in the VM, 29/11: wallpaper never resumed). A full screen covers its
/// workspace. `None` = unreadable answers (nothing decided). PURE function (tested).
pub fn background_visible(monitors: &[Monitor], clients: &[Client], closed: Option<&str>) -> Option<bool> {
    let closed = closed.map(crate::bus::hypr::address);
    let busy = |id: i64| clients.iter().any(|w| closed.as_deref() != Some(w.address.as_str()) && !w.hidden && w.desktop_id == id);
    let on: Vec<&Monitor> = monitors.iter().filter(|e| !e.off).collect();
    if on.is_empty() {
        return None;
    }
    Some(on.iter().any(|e| !busy(e.desktop)))
}

/// Events that may change the occupation of the workspaces (the others, like focus, decide nothing).
fn change_occupation(ev: &EventHypr) -> bool {
    match ev {
        EventHypr::Desktop { .. } | EventHypr::FullScreen(_) | EventHypr::WindowOpen { .. } | EventHypr::WindowClosed { .. } => true,
        EventHypr::Other { name, .. } => matches!(name.as_str(), "movewindowv2" | "focusedmon" | "activespecial" | "monitoraddedv2" | "monitorremoved"),
        _ => false,
    }
}

impl PieceModeGame {
    fn background_animated(&mut self, closed: Option<&str>, ctx: &mut Context) -> Result<(), String> {
        if !process_present("awww-daemon") {
            self.background_en_pause = None;
            return Ok(());
        }
        let (Ok(m), Some(c)) = (ctx.screens_hypr(crate::piece::Which::Lit), ctx.windows_hypr()) else { return Ok(()) };
        let Some(visible) = background_visible(&m, &c, closed) else { return Ok(()) };
        let pause = !visible;
        if self.background_en_pause.unwrap_or(false) == pause {
            return Ok(());
        }
        self.background_en_pause = Some(pause);
        eprintln!("coquille: game mode: animated wallpaper {}", if pause { "paused (hidden)" } else { "resumed" });
        ctx.launch(&["awww", if pause { "pause" } else { "unpause" }]).map(|_| ())
    }
}

/// Does a process of this name run? (reading of /proc/*/comm, once per window closing; O(processes))
fn process_present(name: &str) -> bool {
    let Ok(d) = std::fs::read_dir("/proc") else { return false };
    d.flatten()
        .filter(|e| e.file_name().to_str().is_some_and(|n| n.bytes().all(|b| b.is_ascii_digit())))
        .any(|e| std::fs::read_to_string(e.path().join("comm")).is_ok_and(|c| c.trim_end() == name))
}

/// Is a Thunar window open? PURE function (tested).
pub fn thunar_open(clients: &[Client]) -> bool {
    clients.iter().any(|c| c.class == "thunar")
}

impl Piece for PieceModeGame {
    fn name(&self) -> NamePiece {
        NamePiece::ModeGame
    }

    fn subscriptions(&self) -> Subscriptions {
        Subscriptions::HYPR
    }

    // `start` = the contract's default: nothing at startup.

    fn event(&mut self, ev: &Event, ctx: &mut Context) {
        if let Event::Hypr(h) = ev
            && change_occupation(h)
            && let Err(e) = self.background_animated(if let EventHypr::WindowClosed { address } = h { Some(address.as_str()) } else { None }, ctx)
        {
            eprintln!("coquille: game mode: animated wallpaper: {e}");
        }
        let r = match ev {
            Event::Hypr(EventHypr::FullScreen(full)) => {
                ctx.transient_hypr(&hypr::mode_game(*full))
            }
            Event::Hypr(EventHypr::WindowClosed { .. }) if process_present("tumblerd") => {
                match ctx.windows_hypr() {
                    Some(c) if !thunar_open(&c) => ctx.launch(&["systemctl", "--user", "stop", "tumblerd.service"]).map(|_| ()),
                    _ => Ok(()),
                }
            }
            _ => Ok(()),
        };
        if let Err(e) = r {
            eprintln!("coquille: game mode: {e}");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn thunar_recognized_among_clients() {
        let c = |j: &str| crate::bus::hypr::clients(j).unwrap();
        assert!(thunar_open(&c("[{\"class\": \"foot\"}, {\"class\": \"thunar\", \"title\": \"Images\"}]")));
        assert!(!thunar_open(&c("[{\"class\": \"foot\", \"title\": \"thunar\"}]")));
        assert!(!thunar_open(&[]));
    }

    #[test]
    fn wallpaper_visible_if_an_active_desktop_is_empty() {
        let mb = |j: &str| crate::bus::monitors::read_monitors(j).unwrap();
        let cl = |j: &str| crate::bus::hypr::clients(j).unwrap();
        let m = &mb(r#"[{"name":"DP-1","width":1,"height":1,"activeWorkspace":{"id":1,"name":"1"}},{"name":"DP-2","width":1,"height":1,"activeWorkspace":{"id":2,"name":"2"}}]"#);
        let w = |a: &str, ws: i64| format!(r#"{{"address":"0x{a}","mapped":true,"hidden":false,"workspace":{{"id":{ws},"name":"{ws}"}}}}"#);
        let two = format!("[{},{}]", w("a1", 1), w("b2", 2));
        let two = cl(&two);
        assert_eq!(background_visible(m, &two, None), Some(false), "every active workspace occupied: hidden");
        assert_eq!(background_visible(m, &two, Some("0xb2")), Some(true), "the closing window no longer counts");
        assert_eq!(background_visible(m, &cl(&format!("[{}]", w("a1", 1))), None), Some(true), "workspace 2 empty: visible");
        let hidden = r#"[{"address":"0xa1","workspace":{"id":1}},{"address":"0xb2","hidden":true,"workspace":{"id":2}}]"#;
        assert_eq!(background_visible(m, &cl(hidden), None), Some(true), "hidden window: covers nothing");
        let off = &mb(r#"[{"name":"DP-1","width":1,"height":1,"disabled":true,"activeWorkspace":{"id":2,"name":"2"}},{"name":"DP-2","width":1,"height":1,"activeWorkspace":{"id":1,"name":"1"}}]"#);
        assert_eq!(background_visible(off, &cl(&format!("[{}]", w("a1", 1))), None), Some(false), "screen off ignored");
        assert_eq!(background_visible(&[], &two, None), None, "no screen on: nothing to decide");
    }
}
