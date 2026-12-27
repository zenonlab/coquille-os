//! Settings > Mouse and keyboard > SHORTCUTS: change EVERY shortcut of the desktop by typing the new combination or
//! pressing a mouse button, remove it, create one that opens an application. Pure decisions in `bus::hypr::shortcuts`
//! (capture, conflict, file); here the screen's state.
//! - OFF by default (`Switch::Shortcuts`): hyprland.lua applies the table only if it is on; the toggle
//!   applies or removes ALL the choices live (no reload of Hyprland).
//! - Capture: Hyprland submap `coquille-saisie` (no shortcut fires, the keys come here), left at the
//!   end, on Escape, on a section change, when the panel closes. 🛑 Every exit from the capture MUST go through
//!   `keys_end_input` (otherwise the desktop stays without shortcuts until Ctrl+Alt+Escape).
//! - Nothing at rest: the list is read on entering the section (hyprland.lua + kept table), the applications at the
//!   first letter of a search and dropped with it.

use coquille_foundation::{failure, n_, tr, trf};
use super::date::fold;
use super::{LineFound, LineShortcut, PieceSettings, layouts};
use crate::apps::{self, App};
use crate::bus::hypr::{self, shortcuts as r};
use crate::switches::Switch;
use crate::piece::Context;

#[derive(Default)]
pub struct Shortcuts {
    /// Those of hyprland.lua, then the user's own.
    list: Vec<r::Shortcut>,
    table: r::Table,
    /// What is written on the keys of this keyboard.
    names: r::Names,
    /// Line being captured.
    input: Option<usize>,
    note: String,
    /// New shortcut: the search, and the applications it looks through.
    search: String,
    apps: Vec<App>,
}

/// Applications of the launcher whose name holds every word of the search (case and accents ignored), those whose name
/// starts with it first. Empty search ⇒ nothing.
fn found<'a>(apps: &'a [App], search: &str) -> Vec<&'a App> {
    let s = fold(search.trim());
    if s.is_empty() {
        return Vec::new();
    }
    let holds = |a: &&App| s.split_whitespace().all(|w| fold(&a.name).contains(w));
    let mut v: Vec<&App> = apps.iter().filter(|a| apps::inside_the_launcher(a) && r::keys_safe(&a.id)).filter(holds).collect();
    v.sort_by_key(|a| !fold(&a.name).starts_with(&s));
    v.into_iter().take(layouts::RESULTS).collect()
}

impl PieceSettings {
    /// Entering Mouse and keyboard: shortcuts of the installed hyprland.lua + kept table.
    pub(super) fn keys_enter(&mut self, ctx: &mut Context) {
        let lua = crate::xdg::config().map(|d| d.join("hypr").join("hyprland.lua")).and_then(|f| std::fs::read_to_string(f).ok());
        let Some(lua) = lua else {
            self.keys.note = tr!("Shortcuts unreadable: hyprland.lua not found.").into();
            return self.keys_display();
        };
        self.keys.list = r::read_lua(&lua);
        self.keys.table = ctx.shortcuts_guards();
        self.keys.names = ctx.keyboard_names();
        if r::apps(&self.keys.table).next().is_some() {
            let index = apps::load();
            // An application no longer installed keeps its line, by its id: it can be removed.
            let own = r::apps(&self.keys.table).map(|id| r::Shortcut::of_app(id, index.iter().find(|a| a.id == id).map_or(id, |a| &a.name)));
            self.keys.list.extend(own);
        }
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
        let in_force = if yes { self.keys.table.clone() } else { r::Table::new() };
        if let Err(e) = ctx.shortcuts_hypr(&self.keys.table, hypr::remapper(&in_force).as_ref()) {
            self.say(failure("settings", n_!("The custom shortcuts could not be applied."), &e));
        }
        eprintln!("coquille: settings: custom shortcuts {} ({} choice(s))", if yes { "on" } else { "off" }, self.keys.table.len());
        self.keys.note.clear();
        self.keys_display();
    }

    /// « Change » on row `i`: capture opened (a second press = cancelled).
    pub(super) fn keys_modifier(&mut self, i: i32, ctx: &mut Context) {
        let Some(i) = usize::try_from(i).ok().filter(|i| *i < self.keys.list.len()) else { return };
        if !Switch::Shortcuts.active() {
            return;
        }
        let same = self.keys.input == Some(i);
        let default = self.keys.list[i].default.clone();
        self.keys_end_input(ctx);
        // Ending a capture may drop the line of a shortcut never given its keys: the row is found again by its default.
        let row = self.keys.list.iter().position(|x| x.default == default);
        if let Some(i) = row.filter(|_| !same) {
            self.keys_capture(i, ctx);
        }
        self.keys_display();
    }

    fn keys_capture(&mut self, i: usize, ctx: &mut Context) {
        if let Err(e) = ctx.gesture_hypr(&hypr::input_shortcut(true)) {
            return self.say(failure("settings", n_!("The shortcut capture could not start."), &e));
        }
        self.keys.input = Some(i);
        self.keys.note = trf!("Type the new combination for “{}” (Esc: cancel, Backspace: no shortcut).", self.keys.list[i].help);
        eprintln!("coquille: settings: capturing the shortcut « {} »", self.keys.list[i].default);
    }

    /// Search of the application a new shortcut opens.
    pub(super) fn keys_find(&mut self, text: &str) {
        self.keys.search = text.to_string();
        if text.is_empty() {
            self.keys.apps = Vec::new();
        } else if self.keys.apps.is_empty() {
            self.keys.apps = apps::load();
        }
        self.keys_display();
    }

    /// Application chosen: its line, and the capture of its keys at once.
    pub(super) fn keys_add(&mut self, id: &str, ctx: &mut Context) {
        let Some(new) = self.keys.apps.iter().find(|a| a.id == id).map(|a| r::Shortcut::of_app(&a.id, &a.name)) else { return };
        self.keys_find("");
        self.keys_end_input(ctx);
        let i = self.keys.list.iter().position(|x| x.default == new.default).unwrap_or_else(|| {
            self.keys.list.push(new);
            self.keys.list.len() - 1
        });
        self.keys_capture(i, ctx);
        self.keys_display();
    }

    /// Key received during the capture (Slint text, XKB code, held modifiers).
    pub(super) fn keys_key(&mut self, text: &str, code: u32, held: r::Held, ctx: &mut Context) {
        self.keys_captured(|s| r::from_input(s, text, code, held), ctx);
    }

    /// Mouse button pressed on the capture zone.
    pub(super) fn keys_mouse(&mut self, button: u32, held: r::Held, ctx: &mut Context) {
        self.keys_captured(|s| r::from_mouse(s, button, held), ctx);
    }

    fn keys_captured(&mut self, read: impl FnOnce(&r::Shortcut) -> r::Input, ctx: &mut Context) {
        let Some(i) = self.keys.input else { return };
        match read(&self.keys.list[i]) {
            r::Input::Wait => {}
            r::Input::Cancelled => {
                self.keys_end_input(ctx);
                self.keys.note.clear();
            }
            r::Input::Refusal(m) => self.keys.note = trf!("Refused: {}. Type another combination (Esc: cancel).", m),
            r::Input::Keys(k) => self.keys_set(i, k, ctx),
        }
        self.keys_display();
    }

    /// « Default » on row `i`: original keys put back (named refusal if another shortcut took them); « Remove » on one of
    /// the user's own: forgotten.
    pub(super) fn keys_default(&mut self, i: i32, ctx: &mut Context) {
        let Some(x) = usize::try_from(i).ok().and_then(|i| self.keys.list.get(i)).cloned() else { return };
        self.keys_end_input(ctx);
        if let Some(i) = self.keys.list.iter().position(|y| y.default == x.default) {
            self.keys_set(i, if x.is_own() { r::NONE.into() } else { x.default }, ctx);
        }
        self.keys_display();
    }

    /// End of capture: back to Hyprland's normal map, a new shortcut never given its keys forgotten. No effect outside
    /// a capture.
    pub(super) fn keys_end_input(&mut self, ctx: &mut Context) {
        if self.keys.input.take().is_some() {
            if let Err(e) = ctx.gesture_hypr(&hypr::input_shortcut(false)) {
                self.say(failure("settings", n_!("The shortcut capture could not end."), &e));
            }
            let table = &self.keys.table;
            self.keys.list.retain(|x| !x.is_own() || table.contains_key(&x.default));
            eprintln!("coquille: settings: shortcut capture finished");
        }
    }

    /// Section left or panel closed: capture ended, list, search and applications dropped (read again on entry).
    pub(super) fn keys_leave(&mut self, ctx: &mut Context) {
        self.keys_end_input(ctx);
        self.keys = Shortcuts::default();
        self.keys_display();
    }

    /// `k` becomes the key of row `i`: conflict ⇒ refusal that NAMES the action (capture kept), otherwise kept + applied.
    fn keys_set(&mut self, i: usize, k: String, ctx: &mut Context) {
        let x = self.keys.list[i].clone();
        if let Some(a) = r::conflict(&self.keys.list, &self.keys.table, &self.keys.names, &x.default, &k) {
            self.keys.note = trf!("{} is already taken by “{}”. Choose another combination.", r::readable(&k, &self.keys.names), a);
            eprintln!("coquille: settings: shortcut {k} refused, already taken by « {a} »");
            return;
        }
        let old = r::effectives(&x, &self.keys.table).to_string();
        let mut t = self.keys.table.clone();
        // The original keys, or one of the user's own without keys: nothing to keep.
        if k == x.default || (x.is_own() && k == r::NONE) {
            t.remove(&x.default);
        } else {
            t.insert(x.default.clone(), k.clone());
        }
        match ctx.shortcuts_hypr(&t, hypr::remapper(&t).as_ref()) {
            Ok(()) => {
                self.keys.table = t;
                self.keys.note = trf!("“{}”: {}.", x.help, r::readable(&k, &self.keys.names));
                eprintln!("coquille: settings: shortcut « {} »: {old} ⇒ {k}", x.default);
            }
            Err(e) => self.keys.note = failure("settings", n_!("The shortcut could not be applied."), &e).into(),
        }
        self.keys_end_input(ctx);
        let table = &self.keys.table;
        self.keys.list.retain(|x| !x.is_own() || table.contains_key(&x.default));
    }

    pub(super) fn keys_display(&self) {
        let Some(ui) = &self.ui else { return };
        let k = &self.keys;
        let active = Switch::Shortcuts.active();
        ui.set_keys_active(active);
        ui.set_keys_input(k.input.map(|i| i as i32).unwrap_or(-1));
        ui.set_keys_note(k.note.as_str().into());
        ui.set_keys_search(k.search.as_str().into());
        let line = |x: &r::Shortcut| LineShortcut {
            title: x.help.as_str().into(),
            keys: r::readable(r::effectives(x, &k.table), &k.names).into(),
            change: k.table.contains_key(&x.default),
            own: x.is_own(),
        };
        let lines = if active { k.list.iter().map(line).collect() } else { Vec::new() };
        super::replace(&self.models.keys_list, lines);
        let taken = |a: &App| k.table.contains_key(&r::Shortcut::of_app(&a.id, "").default);
        let results = found(&k.apps, &k.search).into_iter().map(|a| LineFound { code: a.id.as_str().into(), name: a.name.as_str().into(), current: taken(a) });
        super::replace(&self.models.keys_results, results.collect());
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_application_is_found_by_the_start_of_its_name_first() {
        let app = |id: &str, name: &str, visible: bool| App { id: id.into(), name: name.into(), visible, ..Default::default() };
        let all = [app("a.desktop", "Mon Éditeur", true), app("b.desktop", "éditeur vidéo", true), app("c.desktop", "Éditeur caché", false), app("d'e.desktop", "Éditeur", true)];
        let ids = |s: &str| found(&all, s).into_iter().map(|a| a.id.as_str()).collect::<Vec<_>>();
        assert_eq!(ids("editeur"), ["b.desktop", "a.desktop"], "hidden, and an id Hyprland's Lua could not hold: left out");
        assert_eq!(ids("video edit"), ["b.desktop"]);
        assert_eq!((ids(" "), ids("zzz")), (vec![], vec![]));
    }
}
