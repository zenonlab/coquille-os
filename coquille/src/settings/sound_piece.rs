//! Settings > Sound: the PipeWire connection, opened on entry, CLOSED with the window (`close`, mod.rs).

use super::*;

impl PieceSettings {
    /// PipeWire connection (core mixer): opened when entering Sound or Privacy, CLOSED with the window.
    pub(super) fn connect_pw(&mut self, ctx: &mut Context) {
        if self.pw.is_some() {
            return;
        }
        match sound::Pw::connect() {
            Ok((pw, fd)) => match ctx.watch_fd(fd, TOKEN_PIPEWIRE) {
                Ok(()) => {
                    self.pw = Some(pw);
                    self.sound_connected = true;
                    self.pipewire();
                }
                Err(e) => self.sound_message = failure("settings", n_!("The sound service cannot be reached."), &e).into(),
            },
            Err(e) => self.sound_message = failure("settings", n_!("The sound service cannot be reached."), &e).into(),
        }
    }

    pub(super) fn pipewire(&mut self) {
        let Some(pw) = self.pw.as_mut() else { return };
        let notes = pw.iterate();
        let mut change = false;
        for n in &notes {
            change |= self.sound.apply(n);
        }
        if change {
            self.display();
        }
    }

    pub(super) fn node(&self, g: i32, id: i32) -> Option<&sound::Node> {
        self.sound.nodes.get(&(id as u32)).filter(|n| n.genre == genre_sound(g))
    }
}
