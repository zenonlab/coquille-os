//! Settings > Displays > Night light (function 16): hyprsunset's file read on entering Displays, each action writes
//! the file (atomic write) then RESTARTS hyprsunset (`pkill -x hyprsunset`, then `hyprsunset` at the end of the
//! pkill: no reload documented by the wiki). PURE decisions in `nightlight.rs`.
//! 🛑 Nothing at rest: no read outside entering the section; hyprsunset is the only one running (already started).

use coquille_foundation::{failure, n_, tr};
use std::path::PathBuf;

use super::{PieceSettings, nightlight as v};
use crate::piece::Context;

#[derive(Default)]
pub struct Nightlight {
    pub state: v::Nightlight,
    /// Restart step in progress: (pid, waiting for the death?). `pkill` sends the signal and returns BEFORE the
    /// old one dies; restarted at once, the new one dies « A CTM manager is already running » (measured on
    /// 01/12: 3 tries out of 5). 🛑 Hence `pidwait -x hyprsunset` (procps-ng, like pkill): it returns at the REAL
    /// death, a kernel event, never a delay.
    stop: Option<(u32, bool)>,
}

fn file() -> Option<PathBuf> {
    crate::xdg::config().map(|c| c.join(v::FILE))
}

impl PieceSettings {
    pub(super) fn vei_enter(&mut self) {
        self.vei.state = file().and_then(|f| std::fs::read_to_string(f).ok()).map(|t| v::read(&t)).unwrap_or_default();
    }

    /// `quoi`: 0 start, 1 end, 2 warmth; `direction` -1 / +1.
    pub(super) fn vei_neighbor(&mut self, what: i32, direction: i32, ctx: &mut Context) {
        let e = &mut self.vei.state;
        // The window sends ±1; a key (keys.rs) sends the whole jump: |direction| steps, then ONE apply (one restart
        // of hyprsunset, never one per step).
        for _ in 0..direction.unsigned_abs() {
            match what {
                0 => e.start = v::offset(e.start, direction),
                1 => e.end = v::offset(e.end, direction),
                _ => e.warmth = v::warmth_neighbor(e.warmth, direction),
            }
        }
        self.vei_apply(ctx);
    }

    pub(super) fn vei_toggle(&mut self, ctx: &mut Context) {
        self.vei.state.scheduled = !self.vei.state.scheduled;
        self.vei_apply(ctx);
    }

    fn vei_apply(&mut self, ctx: &mut Context) {
        let Some(f) = file() else { return self.say(tr!("night light: configuration folder not found")) };
        let r = f.parent().map_or(Ok(()), |p| std::fs::create_dir_all(p).map_err(|e| e.to_string())).and_then(|()| crate::files::write_atomic(&f, v::write(&self.vei.state).as_bytes()));
        if let Err(e) = r {
            return self.say(failure("settings", n_!("The night light setting could not be saved."), &format!("{}: {e}", f.display())));
        }
        eprintln!("coquille: settings: night light ⇒ {:?}", self.vei.state);
        match ctx.launch(&["pkill", "-x", "hyprsunset"]) {
            Ok(pid) => self.vei.stop = Some((pid, false)),
            Err(e) => self.say(failure("settings", n_!("The night light could not change."), &e)),
        }
        self.display();
    }

    /// End of `pkill` ⇒ `pidwait`; end of `pidwait` (old one dead, or none was running) ⇒ hyprsunset restarted on
    /// the new configuration.
    pub(super) fn vei_finished(&mut self, pid: u32, ctx: &mut Context) -> bool {
        let Some((expected, dead)) = self.vei.stop else { return false };
        if expected != pid {
            return false;
        }
        self.vei.stop = None;
        let suite: &[&str] = if dead { &["hyprsunset"] } else { &["pidwait", "-x", "hyprsunset"] };
        match ctx.launch(suite) {
            Ok(p) if !dead => self.vei.stop = Some((p, true)),
            Ok(_) => {}
            Err(e) => self.say(failure("settings", n_!("The night light could not change."), &e)),
        }
        true
    }

    pub(super) fn vei_display(&self) {
        let e = &self.vei.state;
        let Some(u) = &self.ui else { return };
        u.set_vei_scheduled(e.scheduled);
        u.set_vei_start(crate::hour::hour(e.start / 60 % 24, e.start % 60).into()); // regional clock; the file keeps 24 h
        u.set_vei_end(crate::hour::hour(e.end / 60 % 24, e.end % 60).into());
        u.set_vei_warmth(format!("{} K", e.warmth).into());
    }
}
