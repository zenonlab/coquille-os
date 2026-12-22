//! Settings: the switches whose state lives in a core door (`switches`, `dnd_schedule`): scheduled do not disturb, system
//! sounds, dock always shown. The screen shows what is READ back from the disk, never what was asked.

use super::*;

impl PieceSettings {
    /// Scheduled do not disturb: switch and hours read again on the disk (core doors `switches`, `dnd_schedule`).
    pub(super) fn dnd_reread(&mut self) {
        self.dnd = (crate::switches::Switch::DndSchedule.active(), crate::dnd_schedule::load());
    }

    /// Switch or hour changed (`which`: None = switch; 0 start, 1 end with `direction` -1/+1): written through the
    /// core doors, then the notifications piece (owner of do-not-disturb) is told to look at the schedule NOW (never
    /// at the next minute only). The screen shows what is READ back from the disk.
    pub(super) fn dnd_change(&mut self, which: Option<i32>, direction: i32, ctx: &mut Context) {
        self.dnd_reread();
        let r = match which {
            None => crate::switches::Switch::DndSchedule.set(!self.dnd.0),
            Some(w) => {
                let mut h = self.dnd.1;
                // The window sends ±1; a key (keys.rs) the whole jump: |direction| steps, ONE write.
                for _ in 0..direction.unsigned_abs() {
                    if w == 0 {
                        h.start = crate::dnd_schedule::offset(h.start, direction);
                    } else {
                        h.end = crate::dnd_schedule::offset(h.end, direction);
                    }
                }
                crate::dnd_schedule::save(&h)
            }
        };
        if let Err(e) = r {
            return self.say(failure("settings", n_!("The do not disturb schedule could not be saved."), &e));
        }
        self.dnd_reread();
        eprintln!("coquille: settings: do not disturb schedule {} {}-{}", keys::text_on_off(self.dnd.0), crate::hour::hhmm(self.dnd.1.start), crate::hour::hhmm(self.dnd.1.end));
        ctx.open(NamePiece::Notifications, crate::bus::CHECK_DND_SCHEDULE);
        self.dnd_display();
    }

    pub(super) fn dnd_display(&self) {
        let Some(u) = &self.ui else { return };
        let (on, h) = self.dnd;
        u.set_dnd_scheduled(on);
        u.set_dnd_start(crate::hour::hour(h.start / 60, h.start % 60).into());
        u.set_dnd_end(crate::hour::hour(h.end / 60, h.end % 60).into());
    }

    /// « System sounds » switch: read again from disk, inverted, written through the core door; the screen shows
    /// what is WRITTEN (write failure ⇒ the switch does not move and the error is said).
    pub(super) fn sounds_toggle(&mut self) {
        let s = crate::switches::Switch::Sounds;
        let wanted = !s.active();
        if let Err(e) = s.set(wanted) {
            return self.say(failure("settings", n_!("The system sounds setting could not be saved."), &e));
        }
        eprintln!("coquille: settings: system sounds {}", if wanted { "on" } else { "off" });
        if let Some(u) = &self.ui {
            u.set_sounds_active(s.active());
        }
    }

    /// 🛑 The dock owns its hiding: Settings writes the switch (ONE door, `switches.rs`) then ASKS the dock to read
    /// it again (`REREAD_DOCK_HIDING`); never a state of the dock changed from here.
    pub(super) fn dock_always_toggle(&mut self, ctx: &mut Context) {
        let s = crate::switches::Switch::DockAlwaysShown;
        let wanted = !s.active();
        if let Err(e) = s.set(wanted) {
            return self.say(failure("settings", n_!("The dock setting could not be saved."), &e));
        }
        eprintln!("coquille: settings: dock always shown {}", if wanted { "on" } else { "off" });
        ctx.open(NamePiece::Dock, crate::bus::REREAD_DOCK_HIDING);
        if let Some(u) = &self.ui {
            u.set_dock_always(s.active());
        }
    }
}
