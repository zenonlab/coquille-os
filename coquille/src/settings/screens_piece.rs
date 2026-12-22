//! Settings > Displays: the numbers shown on each screen, and the trial that comes back by itself. PURE decisions in `screens.rs`.

use super::*;

/// Display trial in progress: only one at a time (Apply greyed during the trial).
pub(super) struct TrialScreen {
    pub(super) name: String,
    pub(super) trial: crate::piece::TrialHypr,
    /// Keeps the one-second timer alive; stopped when falling with the trial.
    pub(super) _timer: slint::Timer,
    pub(super) rest: u32,
    pub(super) before: screens::Screen,
    pub(super) sent: screens::Screen,
}

/// REAL screens (off ones included) + « fullscreen only » read again in the kept line.
pub(super) fn screens_real(ctx: &mut Context) -> Result<Vec<screens::Screen>, String> {
    let mut v = screens::from_monitors(&ctx.screens_hypr(crate::piece::Which::WithOff).map_err(|e| format!("{e} (displays)"))?);
    let guards = crate::settings_hypr::path().and_then(|c| std::fs::read_to_string(c).ok()).map(|t| crate::settings_hypr::read(&t)).unwrap_or_default();
    screens::fix_by_guard(&mut v, &guards);
    Ok(v)
}

impl PieceSettings {
    /// « Identify » (Windows 11): a big number for 3 s in the top-left corner of each desktop screen, the same as
    /// the preview. Surfaces created here and DESTROYED at the end (nothing at rest); a 2nd press restarts the 3 s.
    pub(super) fn identifier(&mut self, ctx: &mut Context) {
        self.end_identifier();
        let mut v = Vec::new();
        for (i, c) in self.screens.iter().enumerate().filter(|(_, c)| c.screen.advance.copy_of.is_none() && !c.screen.advance.off) {
            let mut spec = crate::bridge::spec::SpecSurface::new("coquille-numero", crate::bridge::spec::SurfaceLayer::Top, crate::bridge::spec::Anchor { top: true, bottom: false, left: true, right: false }, 180, 180);
            spec.margins = [48, 0, 0, 48];
            spec.zone = crate::bridge::spec::Zone::IgnoreTheOthers;
            spec.output = crate::bridge::spec::Output::Named(c.screen.name.clone());
            match ctx.create_surface(spec, NumberScreen::new) {
                Ok(ui) => {
                    let id = ui.id();
                    ui.set_number((i + 1).to_string().into());
                    if let Err(e) = ctx.show(id) {
                        eprintln!("coquille: settings: identify {}: {e}", c.screen.name);
                    }
                    v.push((id, ui));
                }
                Err(e) => eprintln!("coquille: settings: identify {}: {e}", c.screen.name),
            }
        }
        let timer = slint::Timer::default();
        let sender = ctx.sender();
        timer.start(slint::TimerMode::SingleShot, std::time::Duration::from_secs(3), move || sender.send(Action::ScreenIdentifierEnd));
        eprintln!("coquille: settings: identify {} screen(s)", v.len());
        self.numbers = Some((v, timer));
    }

    pub(super) fn end_identifier(&mut self) {
        // Nothing at rest: dropping the `Win` destroys the window at the end of the turn (src/bridge/mod.rs).
        self.numbers = None;
    }

    /// 🛑 Every display change is a TRIAL (black screen possible: 10 bits refused, mode out of range): applied
    /// without being kept, automatic return after `TRIAL_SCREEN_S` without « Keep » (Windows does 15 s).
    pub(super) fn try_screen(&mut self, name: &str, ctx: &mut Context) {
        let Some(c) = self.screens.iter().find(|c| c.screen.name == name).cloned() else { return };
        if self.trial_screen.is_some() {
            return;
        }
        let real: Vec<screens::Screen> = self.screens.iter().map(|c| c.screen.clone()).collect();
        if let Err(refusal) = screens::rest_one_desktop(name, &c.advance, &real) {
            self.say(&refusal);
            return;
        }
        let e = &c.screen;
        let current = format!("{}x{}@{}Hz", e.width, e.height, e.frequency);
        let mode = e.modes.get(c.mode).cloned().unwrap_or_else(|| current.clone());
        // 🛑 Never over another display (« Extend » after « Mirror » kept the mirrored 0x0): `position_free`.
        let (l, h) = screens::split_mode(&mode).map_or((e.width, e.height), |(l, h, _)| (l, h));
        let (l, h) = screens::size_logic(l, h, screens::SCALES[c.scale], c.advance.rotation);
        let wanted = screens::Rect { x: c.position.0, y: c.position.1, l, h };
        let position = screens::position_free(&e.name, wanted, &c.advance, &real);
        let new = screens::lua_screen(&e.name, &mode, position.0, position.1, screens::SCALES[c.scale], &c.advance);
        let old = screens::lua_screen(&e.name, &current, e.x, e.y, e.scale, &e.advance);
        let (new, old) = match (new, old) {
            (Ok(n), Ok(a)) => (n, a),
            (Err(m), _) | (_, Err(m)) => return self.say(failure("settings", n_!("The display setting could not be applied."), &m)),
        };
        match ctx.attempt_hypr(&format!("ecran:{}", e.name), new, old) {
            Ok(trial) => {
                let mut sent = e.clone();
                sent.scale = screens::SCALES[c.scale];
                sent.advance = c.advance.clone();
                (sent.x, sent.y) = position;
                if let Some((l, h, f)) = screens::split_mode(&mode) {
                    (sent.width, sent.height, sent.frequency) = (l, h, f);
                }
                let timer = slint::Timer::default();
                let sender = ctx.sender();
                timer.start(slint::TimerMode::Repeated, std::time::Duration::from_secs(1), move || sender.send(Action::ScreenSecond));
                eprintln!("coquille: settings: screen {} on trial", e.name);
                self.trial_screen = Some(TrialScreen { name: e.name.clone(), trial, _timer: timer, rest: TRIAL_SCREEN_S, before: e.clone(), sent });
            }
            Err(m) => self.say(failure("settings", n_!("The display setting could not be applied."), &m)),
        }
        self.display();
    }

    /// One second of the trial gone: the last one brings the screen back.
    pub(super) fn second_trial_screen(&mut self, ctx: &mut Context) {
        let finished = self.trial_screen.as_mut().is_some_and(|e| {
            e.rest = e.rest.saturating_sub(1);
            e.rest == 0
        });
        if finished {
            self.finish_trial_screen(false, ctx);
        } else {
            self.display();
        }
    }

    /// End of a display trial: `keep` = kept (read again at start), otherwise the old setting comes back. The timer
    /// dies with the trial. The page starts again from what is REALLY in place (sent kept, or the previous one).
    pub(super) fn finish_trial_screen(&mut self, keep: bool, ctx: &mut Context) {
        let Some(e) = self.trial_screen.take() else { return };
        let r = if keep { e.trial.keep(ctx) } else { e.trial.cancel(ctx) };
        if let Err(m) = r {
            self.say(failure("settings", n_!("The display setting could not be applied."), &m));
        }
        if let Some(c) = self.screens.iter_mut().find(|c| c.screen.name == e.name) {
            *c = view::ScreenChosen::from(if keep { e.sent } else { e.before });
        }
        eprintln!("coquille: settings: screen {} {}", e.name, if keep { "kept" } else { "restored" });
        self.display();
    }
}
