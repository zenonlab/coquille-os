//! Our windows go BEHIND a program that comes forward, and come back: gestures only, decisions in `bus::hypr::front`.
//! 🛑 ONLY place where a window of the coquille makes room for a program: never a piece's own rule.

use coquille_bus::hypr::{self, front, lua_focus, lua_move, Client, Lua};
use coquille_bus::{Address, Event, EventHypr};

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

/// The answer to `where_clicked`: all that Hyprland sent before is read.
pub(super) struct WhereClicked;

impl Dispatch2<wl_callback::WlCallback, Bridge> for WhereClicked {
    fn event(&self, p: &mut Bridge, _: &wl_callback::WlCallback, _: wl_callback::Event, _: &Connection, _: &QueueHandle<Bridge>) {
        // Outside our surfaces: Hyprland leaves the keyboard to the panel when the click falls on the bare desktop.
        if p.pointer_on.is_none() {
            p.window_left(p.focus_keyboard);
        }
        p.file.push(Address::All, Event::Click(p.pointer_on));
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

    /// Asks `stays` about each of ours put behind (every window, ours, its record); nothing behind ⇒ Hyprland not asked.
    fn judge_behind(&mut self, stays: impl Fn(&[Client], &Client, &Behind) -> bool) {
        if self.behind.is_empty() {
            return;
        }
        let Some(clients) = hypr::windows() else { return };
        // Closed meanwhile, or brought elsewhere by the user: no longer ours to move.
        self.behind.retain(|b| behind(&clients, &b.address).is_some_and(|ours| stays(&clients, ours, b)));
    }

    /// The window `closing` leaves: ours come back where all that opened over them is gone.
    fn come_back(&mut self, closing: &str) {
        self.judge_behind(|clients, ours, b| {
            let free = front::place_free(clients, ours, &b.home, closing, &b.already);
            if free {
                gesture(lua_move(&b.address, &b.home));
                // The keyboard with it when nobody else has it there; never by taking the user to another desktop.
                let seen = || hypr::screens(hypr::Which::Lit).is_ok_and(|s| s.iter().any(|m| m.desktop == b.home_id));
                if front::alone(clients, ours, &b.home, closing) && seen() {
                    gesture(lua_focus(&b.address));
                }
            }
            !free
        });
    }

    /// The user asks for a window that waits out of sight (minimised, or put away by « show the desktop »): it comes back.
    pub fn back_in_sight(&mut self, address: &str) {
        let Some(clients) = hypr::windows() else { return };
        let back = hypr::window::back(&clients, address);
        if back.is_some() {
            gesture(back);
        }
    }

    /// Hyprland said a click: ONE round trip, so that the pointer it moved before that click is known (`Event::Click`).
    pub fn where_clicked(&self) {
        self.conn.display().sync(&self.qh, WhereClicked);
    }

    /// The user asks for one of our windows (dock, list, its shortcut): if it is behind, it comes back in front.
    pub fn bring_back(&mut self, asked: impl Fn(&Client) -> bool) {
        self.judge_behind(|_, ours, b| {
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
