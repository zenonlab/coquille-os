//! Settings > Games: gestures of the piece, decisions in `games.rs`.
//! 🛑 The installation goes through the SAME task slot as Settings > Applications (`software_piece::Task`): two pacman at
//! once are impossible by construction, and it CONTINUES with the window closed (its end is then notified).

use super::*;
use crate::bus::notifier;

/// Read on entering the page, dropped at closing.
#[derive(Default)]
pub(super) struct Games {
    installed: bool,
    message: String,
}

#[cfg(test)]
impl Games {
    /// The fullest page there is (render tests): programs installed, a long message.
    pub(super) fn demo() -> Games {
        Games { installed: true, message: games::message(Some(0), "driver none") }
    }
}

impl PieceSettings {
    pub(super) fn games_enter(&mut self) {
        self.gpu = crate::bus::gpu::load();
        self.cards = crate::bus::gpu::cards();
        self.games_reread();
        // Window closed then opened again during the installation: it is still said.
        if self.software.games_running() {
            self.games.message = tr!("Installing Steam and Lutris… This takes a few minutes.").into();
        }
    }

    fn games_reread(&mut self) {
        self.games.installed = games::complete(|p| crate::pacman::installed(|n| n == p).next().is_some());
    }

    pub(super) fn games_empty(&mut self) {
        self.games = Games::default();
    }

    pub(super) fn games_install(&mut self, ctx: &mut Context) {
        self.games.message = self.software_games(ctx);
        self.display();
    }

    /// The script ended (called by `software_conclude`, window open or closed).
    pub(super) fn games_concluded(&mut self, code: Option<i32>, output: &str, ctx: &mut Context) {
        eprintln!("coquille: settings: games: installation ended (code {code:?})");
        let message = games::message(code, output);
        if code == Some(0) {
            // Read again from the disk: the choices may have changed since the click.
            let mut choices = crate::bus::gpu::load();
            if games::first_choice(&mut choices, crate::bus::gpu::strongest()) {
                self.games_save(choices);
            }
        }
        if self.ui.is_none() {
            if let Ok(c) = ctx.dbus(WhichBus::Session) {
                let _ = notifier::notifier(c, tr!("Games"), &message, None, &[]);
            }
            return;
        }
        self.games.message = message;
        self.games_reread();
    }

    pub(super) fn games_card(&mut self, direction: i32) {
        let mut choices = self.gpu.clone();
        games::next(&mut choices, &self.cards, direction);
        self.games_save(choices);
        self.display();
    }

    fn games_save(&mut self, choices: crate::bus::gpu::Settings) {
        match crate::bus::gpu::save(&choices) {
            Ok(()) => {
                eprintln!("coquille: settings: games: card = {}", games::current(&choices).as_deref().unwrap_or("automatic"));
                self.gpu = choices;
            }
            Err(e) => self.say(failure("settings", n_!("The graphics card choice could not be saved."), &e)),
        }
    }

    pub(super) fn games_open(&mut self, button: i32, ctx: &mut Context) {
        let Some((program, id)) = games::opened(button) else { return };
        match ctx.launch_app(&[program], id) {
            Ok(_) => {
                self.games.message = games::starting(program);
                self.display();
            }
            Err(e) => self.say(failure("settings", n_!("This program cannot be started."), &e)),
        }
    }

    pub(super) fn games_display(&self, busy: bool) {
        let Some(ui) = &self.ui else { return };
        ui.set_games_busy(busy);
        ui.set_games_installed(self.games.installed);
        ui.set_games_message(self.games.message.as_str().into());
        ui.set_games_card(cards::desktop_label(&games::current(&self.gpu), &self.cards).into());
        ui.set_games_note(games::note(&self.cards).into());
    }
}
