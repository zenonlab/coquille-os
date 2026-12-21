//! Settings > Wallpaper > Fonts (OS gap 13/21): families read on ENTRY (3 short processes, one after the other:
//! `gsettings get`, `fc-list`, `fc-list :spacing=mono`), a choice applied at once and kept where its reader lives
//! (dconf for GTK, `~/.config/foot/foot.ini` for the terminal). PURE decisions in `fonts.rs`.
//! 🛑 Nothing at rest: nothing watched, the lists are dropped with the window. A setting asked by key waits for the
//!    readings (`font_busy`, counted in `keys_piece::busy`).

use coquille_foundation::{failure, n_, tr};
use std::path::PathBuf;

use super::{PieceSettings, fonts as f};
use crate::output::Output;
use crate::piece::Context;

pub const TOKEN_FONTS: u64 = 14;
/// fc-list prints one line per font FILE: thousands of files stay far under this cap.
const CAP_OUTPUT: usize = 1024 * 1024;

#[derive(Clone, Copy, Debug, PartialEq)]
enum Reading {
    Interface,
    All,
    Mono,
}

#[derive(Default)]
pub struct Fonts {
    /// Every family (interface choices) and the monospaced ones (terminal choices), sorted.
    pub all: Vec<String>,
    pub mono: Vec<String>,
    /// The families IN PLACE (read from dconf and foot.ini), empty = not read yet.
    pub interface: String,
    pub terminal: String,
    reading: Option<(Reading, Output)>,
    rest: Vec<Reading>,
    pub message: String,
}

/// foot's configuration file (foot.ini(5): `$XDG_CONFIG_HOME/foot/foot.ini`).
fn foot_ini() -> Option<PathBuf> {
    crate::xdg::config().map(|c| c.join(f::FOOT_INI))
}

impl PieceSettings {
    /// A reading in flight (a setting asked by key waits for it).
    pub(super) fn font_busy(&self) -> bool {
        self.fonts.reading.is_some()
    }

    pub(super) fn font_enter(&mut self, ctx: &mut Context) {
        self.fonts.message.clear();
        self.fonts.terminal = foot_ini().and_then(|p| std::fs::read_to_string(p).ok()).and_then(|t| f::foot_font(&t)).unwrap_or_else(|| f::DEFAULT_TERMINAL.into());
        // Popped from the end: the interface font first (one line), then the lists.
        self.fonts.rest = vec![Reading::Mono, Reading::All, Reading::Interface];
        if self.fonts.reading.is_none() {
            self.font_next(ctx);
        }
    }

    pub(super) fn font_empty(&mut self) {
        self.fonts.rest.clear();
        self.fonts.all = Vec::new();
        self.fonts.mono = Vec::new();
    }

    fn font_next(&mut self, ctx: &mut Context) {
        let Some(r) = self.fonts.rest.pop() else { return };
        let argv = match r {
            Reading::Interface => f::argv_interface_read(),
            Reading::All => f::argv_families(false),
            Reading::Mono => f::argv_families(true),
        };
        let a: Vec<&str> = argv.iter().map(String::as_str).collect();
        match Output::launch(ctx, &a, TOKEN_FONTS, CAP_OUTPUT) {
            Ok(o) => self.fonts.reading = Some((r, o)),
            Err(e) => {
                self.fonts.rest.clear();
                self.fonts.message = failure("settings", n_!("The installed fonts could not be read."), &e).into();
            }
        }
    }

    fn font_read(&mut self, r: Reading, text: &str) {
        match r {
            Reading::Interface => self.fonts.interface = f::read_interface(text).unwrap_or_else(|| f::DEFAULT_INTERFACE.into()),
            Reading::All => self.fonts.all = f::families(text),
            Reading::Mono => self.fonts.mono = f::families(text),
        }
    }

    pub(super) fn font_fd(&mut self, ctx: &mut Context) {
        if let Some((_, o)) = self.fonts.reading.as_mut()
            && o.read()
            && let Some((r, o)) = self.fonts.reading.take()
        {
            let text = o.close(ctx);
            self.font_read(r, &text);
            self.font_next(ctx);
            self.display();
        }
    }

    /// `false` = not one of ours.
    pub(super) fn font_finished(&mut self, pid: u32, ctx: &mut Context) -> bool {
        if self.fonts.reading.as_ref().is_none_or(|(_, o)| o.pid != pid) {
            return false;
        }
        let (r, mut o) = self.fonts.reading.take().expect("checked");
        o.read();
        let text = o.close(ctx);
        self.font_read(r, &text);
        self.font_next(ctx);
        self.display();
        true
    }

    /// ‹ / › on a line: `which` 0 = interface, 1 = terminal; `direction` = steps (−1 / +1, or a key's whole jump).
    pub(super) fn font_neighbor(&mut self, which: i32, direction: i32, ctx: &mut Context) {
        let Some(w) = f::Which::from_index(which) else { return };
        let (list, chosen) = match w {
            f::Which::Interface => (&self.fonts.all, &self.fonts.interface),
            f::Which::Terminal => (&self.fonts.mono, &self.fonts.terminal),
        };
        let Some(i) = f::neighbor(list, chosen, direction) else {
            self.fonts.message = tr!("The installed fonts are not read yet.").into();
            return self.display();
        };
        let family = list[i].clone();
        if family == *chosen {
            return;
        }
        let done = match w {
            f::Which::Interface => {
                let a = f::argv_interface_set(&family);
                let v: Vec<&str> = a.iter().map(String::as_str).collect();
                ctx.launch(&v).map(|_| ())
            }
            f::Which::Terminal => match foot_ini() {
                None => Err("neither XDG_CONFIG_HOME nor HOME: foot.ini not found".to_string()),
                Some(p) => {
                    // Absent file = foot's defaults: the new file holds only the font line.
                    let before = std::fs::read_to_string(&p).unwrap_or_default();
                    crate::files::write_atomic(&p, f::foot_with_font(&before, &family).as_bytes())
                }
            },
        };
        match done {
            Ok(()) => {
                eprintln!("coquille: settings: font {w:?} ⇒ {family}");
                self.fonts.message.clear();
                match w {
                    f::Which::Interface => self.fonts.interface = family,
                    f::Which::Terminal => self.fonts.terminal = family,
                }
            }
            Err(e) => self.fonts.message = failure("settings", n_!("This font could not be applied."), &e).into(),
        }
        self.display();
    }

    pub(super) fn font_display(&self) {
        let Some(u) = &self.ui else { return };
        let shown = |s: &str| -> slint::SharedString { if s.is_empty() { tr!("Reading…").into() } else { s.into() } };
        u.set_fonts_interface(shown(&self.fonts.interface));
        u.set_fonts_terminal(shown(&self.fonts.terminal));
        u.set_fonts_message(self.fonts.message.as_str().into());
    }
}
