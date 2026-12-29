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
//! - A GAME is open (`game_open`: a window of Proton's Windows games, of gamescope, or of a program Steam or Lutris
//!   started as a game) ⇒ `coquille-jeu.target` started; last one closed ⇒ stopped. The programs that share the graphics card (a local AI)
//!   subscribe to it by systemd: NO program is named here. Decided on a window opening or closing, sent on a CHANGE only.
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
    /// Last state of the game target (`Some(true)` = started); `None` = unknown (a coquille started again does not know
    /// what the one before left: the first decision is always sent).
    game: Option<bool>,
}

/// systemd user unit started while a game is open.
const TARGET_GAME: &str = "coquille-jeu.target";

/// Is a game's window open, the window `closed` being ALREADY gone (Hyprland still lists it at `closewindow`)? Windows
/// games of Steam = class `steam_app_<number>` (Proton's); native ones carry no mark on the window: `started_as_game` asks
/// their process. Steam's own windows are never a game. PURE.
pub fn game_open(clients: &[Client], closed: Option<&str>, started_as_game: impl Fn(u32) -> bool) -> bool {
    let closed = closed.map(crate::bus::hypr::address);
    clients
        .iter()
        .filter(|c| closed.as_deref() != Some(c.address.as_str()) && c.class != "steam")
        .any(|c| c.class.starts_with("steam_app_") || c.class == "gamescope" || started_as_game(c.pid))
}

/// Does this environment (`/proc/<pid>/environ`) come from a game being started? `SteamAppId=<id>` (Steam, and umu, which
/// runs Proton for the other stores; 0 = none) or `LUTRIS_GAME_UUID=<id>` (any game of Lutris, native ones too). PURE.
pub fn game_environment(environ: &[u8]) -> bool {
    let mark = |v: &[u8], name: &[u8]| v.strip_prefix(name).is_some_and(|n| n.iter().any(|b| *b != b'0'));
    environ.split(|b| *b == 0).any(|v| mark(v, b"SteamAppId=") || mark(v, b"LUTRIS_GAME_UUID="))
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
    fn game(&mut self, closed: Option<&str>, ctx: &mut Context) -> Result<(), String> {
        let Some(c) = ctx.windows_hypr() else { return Ok(()) };
        let open = game_open(&c, closed, |pid| std::fs::read(format!("/proc/{pid}/environ")).is_ok_and(|e| game_environment(&e)));
        if self.game == Some(open) {
            return Ok(());
        }
        ctx.launch(&["systemctl", "--user", if open { "start" } else { "stop" }, TARGET_GAME])?;
        eprintln!("coquille: game mode: {}", if open { "a game is open" } else { "no game open" });
        self.game = Some(open);
        Ok(())
    }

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
        let game = match ev {
            Event::Hypr(EventHypr::WindowOpen { .. }) => self.game(None, ctx),
            Event::Hypr(EventHypr::WindowClosed { address }) => self.game(Some(address), ctx),
            _ => Ok(()),
        };
        if let Err(e) = game {
            eprintln!("coquille: game mode: {TARGET_GAME}: {e}");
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
    fn a_game_is_known_by_its_window_or_its_process() {
        let c = |j: &str| crate::bus::hypr::clients(j).unwrap();
        let no = |_: u32| false;
        let proton = c(r#"[{"address":"0xa1","class":"foot"},{"address":"0xb2","class":"steam_app_1091500"}]"#);
        assert!(game_open(&proton, None, no));
        assert!(!game_open(&proton, Some("0xb2"), no), "the closing window no longer counts");
        assert!(game_open(&proton, Some("0xa1"), no));
        assert!(game_open(&c(r#"[{"address":"0x1","class":"gamescope"}]"#), None, no));
        let native = c(r#"[{"address":"0x1","class":"dota2","pid":77}]"#);
        assert!(game_open(&native, None, |p| p == 77) && !game_open(&native, None, no));
        assert!(!game_open(&c(r#"[{"address":"0x1","class":"steam","pid":77}]"#), None, |_| true), "Steam itself is not a game");
        assert!(!game_open(&[], None, |_| true));
        assert!(game_environment(b"HOME=/h\0SteamAppId=570\0") && game_environment(b"SteamAppId=100"));
        assert!(!game_environment(b"SteamAppId=0\0X=1") && !game_environment(b"SteamAppId=\0") && !game_environment(b"XSteamAppId=5"));
        assert!(game_environment(b"SteamAppId=default\0X=1"), "umu's name for a game it does not know");
        assert!(game_environment(b"A=1\0LUTRIS_GAME_UUID=5f3c-11\0") && !game_environment(b"LUTRIS_GAME_UUID=\0LUTRIS_SKIP_INIT=1\0"));
        assert!(include_str!("../../PKGBUILD").contains(&format!("systemd/user/{TARGET_GAME}")), "the target is shipped");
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
