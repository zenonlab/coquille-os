//! Settings > Mouse and keyboard > SHORTCUTS (OS gap 6/21, 04/12/2026): change a shortcut by TYPING the new
//! combination. Pure decisions in `bus::hypr::shortcuts` (capture, conflict, file); here the screen's state.
//! - OFF by default (`Switch::Shortcuts`): hyprland.lua applies the table only if it is on; the toggle
//!   applies or removes ALL the choices live (no reload of Hyprland).
//! - Capture: Hyprland submap `coquille-saisie` (no shortcut fires, the keys come here), left at the
//!   end, on Escape, on a section change, when the panel closes. 🛑 Every exit from the capture MUST go through
//!   `keys_end_input` (otherwise the desktop stays without shortcuts until Ctrl+Alt+Escape).
//! - Nothing at rest: the list is read on entering the section (hyprland.lua + kept table).

use coquille_foundation::{failure, n_, tr, trf};
use super::{LineShortcut, PieceSettings};
use crate::bus::hypr::{self, shortcuts as r};
use crate::switches::Switch;
use crate::piece::Context;

#[derive(Default)]
pub struct Shortcuts {
    list: Vec<r::Shortcut>,
    families: Vec<r::Family>,
    table: r::Table,
    /// Ligne en cours de saisie.
    input: Option<usize>,
    note: String,
}

impl PieceSettings {
    /// Entering Mouse and keyboard: shortcuts of the installed hyprland.lua + kept table.
    pub(super) fn keys_enter(&mut self, ctx: &mut Context) {
        let lua = crate::xdg::config().map(|d| d.join("hypr").join("hyprland.lua")).and_then(|f| std::fs::read_to_string(f).ok());
        let Some(lua) = lua else {
            self.keys.note = tr!("Shortcuts unreadable: hyprland.lua not found.").into();
            return self.keys_display();
        };
        (self.keys.list, self.keys.families) = r::read_lua(&lua);
        self.keys.table = ctx.shortcuts_guards();
        self.keys_display();
    }

    /// « Custom shortcuts » switch: choices applied (on) or removed (off) at once, kept.
    pub(super) fn keys_toggle(&mut self, ctx: &mut Context) {
        self.keys_end_input(ctx);
        let i = Switch::Shortcuts;
        let yes = !i.active();
        if let Err(e) = i.set(yes) {
            return self.say(failure("settings", n_!("The custom shortcuts setting could not be saved."), &e));
        }
        let pairs: Vec<(&str, &str, &str)> =
            self.keys.table.iter().map(|(d, n)| if yes { (d.as_str(), d.as_str(), n.as_str()) } else { (d.as_str(), n.as_str(), d.as_str()) }).collect();
        let lua: Vec<hypr::Lua> = hypr::remapper(&pairs).into_iter().collect();
        if let Err(e) = ctx.shortcuts_hypr(&self.keys.table, &lua) {
            self.say(failure("settings", n_!("The custom shortcuts could not be applied."), &e));
        }
        eprintln!("coquille: settings: custom shortcuts {} ({} choice(s))", if yes { "on" } else { "off" }, pairs.len());
        self.keys.note.clear();
        self.keys_display();
    }

    /// « Change » on row `i`: capture opened (a second press = cancelled).
    pub(super) fn keys_modifier(&mut self, i: i32, ctx: &mut Context) {
        let Some(i) = usize::try_from(i).ok().filter(|i| *i < self.keys.list.len()) else { return };
        if !Switch::Shortcuts.active() {
            return;
        }
        if self.keys.input == Some(i) {
            return self.keys_end_input(ctx);
        }
        if let Err(e) = ctx.gesture_hypr(&hypr::input_shortcut(true)) {
            return self.say(failure("settings", n_!("The shortcut capture could not start."), &e));
        }
        self.keys.input = Some(i);
        self.keys.note = trf!("Type the new combination for “{}” (Esc: cancel).", self.keys.list[i].help);
        eprintln!("coquille: settings: capturing the shortcut « {} »", self.keys.list[i].default);
        self.keys_display();
    }

    /// Key received during the capture (Slint text + held modifiers). False = not capturing (the key goes on its way).
    pub(super) fn keys_key(&mut self, text: &str, ctrl: bool, alt: bool, shift: bool, meta: bool, ctx: &mut Context) -> bool {
        let Some(i) = self.keys.input else { return false };
        match r::from_input(text, ctrl, alt, shift, meta) {
            r::Input::Wait => {}
            r::Input::Cancelled => {
                self.keys_end_input(ctx);
                self.keys.note.clear();
            }
            r::Input::Refusal(m) => self.keys.note = trf!("Refused: {}. Type another combination (Esc: cancel).", m),
            r::Input::Keys(k) => self.keys_set(i, k, ctx),
        }
        self.keys_display();
        true
    }

    /// « Default » on row `i`: original keys put back (named refusal if another shortcut took them).
    pub(super) fn keys_default(&mut self, i: i32, ctx: &mut Context) {
        self.keys_end_input(ctx);
        let Some(d) = usize::try_from(i).ok().and_then(|i| self.keys.list.get(i)).map(|x| x.default.clone()) else { return };
        if let Some(i) = self.keys.list.iter().position(|x| x.default == d) {
            self.keys_set(i, d, ctx);
        }
        self.keys_display();
    }

    /// End of capture: back to Hyprland's normal map. No effect outside a capture.
    pub(super) fn keys_end_input(&mut self, ctx: &mut Context) {
        if self.keys.input.take().is_some() {
            if let Err(e) = ctx.gesture_hypr(&hypr::input_shortcut(false)) {
                self.say(failure("settings", n_!("The shortcut capture could not end."), &e));
            }
            eprintln!("coquille: settings: shortcut capture finished");
        }
    }

    /// `k` becomes the key of row `i`: conflict ⇒ refusal that NAMES the action (capture kept), otherwise kept + applied.
    fn keys_set(&mut self, i: usize, k: String, ctx: &mut Context) {
        let x = self.keys.list[i].clone();
        if let Some(a) = r::conflict(&self.keys.list, &self.keys.families, &self.keys.table, &x.default, &k) {
            self.keys.note = trf!("{} is already taken by “{}”. Choose another combination.", r::readable(&k), a);
            eprintln!("coquille: settings: shortcut {k} refused, already taken by « {a} »");
            return;
        }
        let old = r::effectives(&x, &self.keys.table).to_string();
        let mut t = self.keys.table.clone();
        if k == x.default {
            t.remove(&x.default);
        } else {
            t.insert(x.default.clone(), k.clone());
        }
        let lua: Vec<hypr::Lua> = hypr::remapper(&[(&x.default, &old, &k)]).into_iter().collect();
        match ctx.shortcuts_hypr(&t, &lua) {
            Ok(()) => {
                self.keys.table = t;
                self.keys.note = trf!("“{}”: {}.", x.help, r::readable(&k));
                eprintln!("coquille: settings: shortcut « {} »: {old} ⇒ {k}", x.default);
            }
            Err(e) => self.keys.note = failure("settings", n_!("The shortcut could not be applied."), &e).into(),
        }
        self.keys_end_input(ctx);
    }

    pub(super) fn keys_display(&self) {
        let Some(ui) = &self.ui else { return };
        let active = Switch::Shortcuts.active();
        ui.set_keys_active(active);
        ui.set_keys_input(self.keys.input.map(|i| i as i32).unwrap_or(-1));
        ui.set_keys_note(self.keys.note.as_str().into());
        let lines: Vec<LineShortcut> = if active {
            self.keys
                .list
                .iter()
                .map(|x| LineShortcut {
                    title: x.help.as_str().into(),
                    keys: r::readable(r::effectives(x, &self.keys.table)).into(),
                    change: self.keys.table.contains_key(&x.default),
                })
                .collect()
        } else {
            Vec::new()
        };
        super::replace(&self.models.keys_list, lines);
    }
}
