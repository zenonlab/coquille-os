//! Our windows go BEHIND a program that comes forward, and come back: gestures only, decisions in `bus::hypr::front`.
//! 🛑 ONLY place where a window of the coquille makes room for a program: never a piece's own rule.

use coquille_bus::hypr::{self, front, lua_focus, lua_move, Client, Lua};
use coquille_bus::EventHypr;

use super::*;

/// A window of ours behind a program: its address, the workspace it comes back to, and what was there before.
pub(super) struct Behind {
    address: String,
    home: String,
    home_id: i64,
    already: Vec<String>,
}

fn gesture(l: Option<Lua>) {
    if l.and_then(|l| hypr::gesture(&l)).is_none() {
        eprintln!("coquille: a window could not be moved behind or back");
    }
}

impl Bridge {
    /// What Hyprland says about the windows of the desktop, given by the core before any piece.
    pub fn windows_changed(&mut self, ev: &EventHypr) {
        match ev {
            EventHypr::WindowOpen { address, .. } => self.give_way_to(address),
            EventHypr::WindowClosed { address } => self.come_back(address),
            _ => {}
        }
    }

    /// The program's window `address` comes forward: every window of ours that hides it goes behind.
    pub fn give_way_to(&mut self, address: &str) {
        let gives = |class: &str, s: &SurfaceBridge| matches!(&s.decl, Declaration::Window(f) if f.gives_way && f.app_id == class) && s.layer.is_some();
        // No window of ours on screen (nearly always): Hyprland is not even asked.
        if !self.surfaces.iter().any(|s| gives(s.decl.name(), s)) {
            return;
        }
        let Some(clients) = hypr::windows() else { return };
        for c in front::hiding(&clients, address) {
            if self.surfaces.position(|s| gives(&c.class, s)).is_some() {
                eprintln!("coquille: window « {} » goes behind the program that opens", c.class);
                gesture(lua_move(&c.address, front::BEHIND));
                self.behind.push(Behind {
                    address: c.address.clone(),
                    home: c.desktop.clone(),
                    home_id: c.desktop_id,
                    already: front::already_there(&clients, c, address),
                });
            }
        }
    }

    /// The window `closing` leaves: ours come back where all that opened over them is gone.
    fn come_back(&mut self, closing: &str) {
        if self.behind.is_empty() {
            return;
        }
        let Some(clients) = hypr::windows() else { return };
        self.behind.retain(|b| {
            // Closed meanwhile, or brought elsewhere by the user: no longer ours to move.
            let Some(ours) = behind(&clients, &b.address) else { return false };
            let free = front::place_free(&clients, ours, &b.home, closing, &b.already);
            if free {
                gesture(lua_move(&b.address, &b.home));
                // The keyboard with it when nobody else has it there; never by taking the user to another desktop.
                let seen = || hypr::screens(hypr::Which::Lit).is_ok_and(|s| s.iter().any(|m| m.desktop == b.home_id));
                if front::alone(&clients, ours, &b.home, closing) && seen() {
                    gesture(lua_focus(&b.address));
                }
            }
            !free
        });
    }

    /// The user asks for a window that waits out of sight (minimised, or put away by « show the desktop »): it comes back.
    pub fn back_in_sight(&mut self, address: &str) {
        let (Some(clients), Some(here)) = (hypr::windows(), hypr::common::desktop_active()) else { return };
        let back = hypr::window::back(&clients, address, here);
        if back.is_some() {
            gesture(back);
        }
    }

    /// The surface of ours under the mouse.
    pub fn pointer_on(&self) -> Option<IdSurface> {
        self.pointer_on
    }

    /// The user asks for one of our windows (dock, list, its shortcut): if it is behind, it comes back in front.
    pub fn bring_back(&mut self, asked: impl Fn(&Client) -> bool) {
        if self.behind.is_empty() {
            return;
        }
        let Some(clients) = hypr::windows() else { return };
        self.behind.retain(|b| {
            let Some(ours) = behind(&clients, &b.address) else { return false };
            if !asked(ours) {
                return true;
            }
            gesture(lua_move(&b.address, &b.home));
            gesture(lua_focus(&b.address));
            false
        });
    }
}

fn behind<'a>(clients: &'a [Client], address: &str) -> Option<&'a Client> {
    clients.iter().find(|c| c.address == address && c.desktop == front::BEHIND)
}
