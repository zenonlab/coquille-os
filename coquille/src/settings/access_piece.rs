//! Settings > Accessibility: REAL state read on entry (GSettings through `gsettings`, Hyprland through getoption), each
//! action applied at once (gsettings set, `hyprctl eval`, `hyprctl setcursor`) and kept where it lives (dconf,
//! `settings_hypr` door, the screen reader's autostart file). PURE decisions in `access.rs`.
//! 🛑 Nothing at rest: reads on entry only; a shortcut (magnifier, reader) reads the state again AT THE TIME of the action
//!    (window closed, the state kept in memory may be stale).

use coquille_foundation::{failure, n_, tr};
use std::path::PathBuf;

use super::{PieceSettings, access as a, input};
use crate::piece::Context;
use crate::output::Output;

pub const TOKEN_ACCESS: u64 = 11;
const CAP_OUTPUT: usize = 64 * 1024;

#[derive(Default)]
pub struct Accessibility {
    pub state: a::Access,
    reading: Option<Output>,
    text: String,
    rest: Vec<&'static str>,
    /// pid of the on-screen keyboard WE started (`env` execs squeekboard: same pid); its end turns the switch off.
    keyboard_pid: Option<u32>,
}

fn autostart() -> Option<PathBuf> {
    crate::xdg::config().map(|c| c.join("autostart").join(a::READER_AUTOSTART))
}

impl PieceSettings {
    /// Reading of the gsettings values in flight (a setting asked by key waits for it).
    pub(super) fn acc_busy(&self) -> bool {
        self.acc.reading.is_some()
    }

    pub(super) fn acc_enter(&mut self, ctx: &mut Context) {
        self.acc_read_fast(ctx);
        self.input = input::now(ctx);
        self.acc.rest = a::SCHEMAS.iter().rev().copied().collect();
        if self.acc.reading.is_none() {
            self.acc_next(ctx);
        }
    }

    /// What is read without a process: Hyprland's options (socket) and the reader's autostart file.
    fn acc_read_fast(&mut self, ctx: &mut Context) {
        for o in a::OPTIONS {
            if let Some(v) = ctx.option_hypr(o) {
                a::read_option(&mut self.acc.state, o, &v);
            }
        }
        self.acc.state.reader = autostart().is_some_and(|f| f.exists());
        // /proc read at the entry or the shortcut only (never at rest): a keyboard started elsewhere counts too.
        let names = crate::process::read_process(crate::process::uid());
        self.acc.state.keyboard = a::keyboard_running(names.iter().map(|r| r.1.as_str()));
        self.acc.state.captions = crate::switches::Switch::LiveCaptions.active();
    }

    pub(super) fn acc_empty(&mut self) {
        self.acc.rest.clear();
    }

    fn acc_next(&mut self, ctx: &mut Context) {
        let Some(s) = self.acc.rest.pop() else { return };
        match Output::launch(ctx, &["gsettings", "list-recursively", s], TOKEN_ACCESS, CAP_OUTPUT) {
            Ok(l) => {
                self.acc.reading = Some(l);
                self.acc.text.clear();
            }
            Err(e) => eprintln!("coquille: settings: accessibility: {e}"),
        }
    }

    pub(super) fn acc_fd(&mut self, ctx: &mut Context) {
        if let Some(s) = self.acc.reading.as_mut()
            && s.read()
            && let Some(s) = self.acc.reading.take()
        {
            self.acc.text = s.close(ctx);
            a::read_gsettings(&mut self.acc.state, &self.acc.text);
            self.acc_next(ctx);
            self.display();
        }
    }

    /// `false` = not one of ours.
    pub(super) fn acc_finished(&mut self, pid: u32, ctx: &mut Context) -> bool {
        if self.acc.keyboard_pid == Some(pid) {
            // Ended by its switch, the shortcut, or by itself (crash, session): the switch follows the truth.
            self.acc.keyboard_pid = None;
            self.acc.state.keyboard = false;
            eprintln!("coquille: settings: accessibility: on-screen keyboard ended");
            self.display();
            return true;
        }
        if self.acc.reading.as_ref().is_none_or(|s| s.pid != pid) {
            return false;
        }
        let mut s = self.acc.reading.take().expect("checked");
        s.read();
        self.acc.text = s.close(ctx);
        a::read_gsettings(&mut self.acc.state, &self.acc.text);
        self.acc_next(ctx);
        self.display();
        true
    }

    fn acc_launch(&mut self, argv: &[String], ctx: &mut Context) {
        let v: Vec<&str> = argv.iter().map(String::as_str).collect();
        if let Err(e) = ctx.launch(&v) {
            self.say(failure("settings", n_!("This accessibility setting could not be applied."), &e));
        }
    }

    /// Hyprland setting kept then applied (single door `Context::set_hypr`).
    fn acc_set(&mut self, key: &str, lua: &crate::bus::hypr::Lua, ctx: &mut Context) {
        if let Err(e) = ctx.set_hypr(key, lua) {
            self.say(failure("settings", n_!("This accessibility setting could not be applied."), &e));
        }
    }

    /// Kept ONLY (not a `hyprctl eval` line: the pointer applies through `hyprctl setcursor`).
    fn acc_keep(&mut self, key: &str, lua: &crate::bus::hypr::Lua) {
        if let Err(e) = crate::settings_hypr::set(key, lua.text()) {
            self.say(failure("settings", n_!("This accessibility setting could not be saved."), &e));
        }
    }

    /// Cran voisin : `quoi` 0 = texte, 1 = pointeur, 2 = loupe ; `direction` = -1 | +1.
    pub(super) fn acc_neighbor(&mut self, what: i32, direction: i32, ctx: &mut Context) {
        let e = self.acc.state.clone();
        match what {
            0 => {
                let i = a::neighbor(e.text, direction, a::TEXTS.len());
                self.acc_launch(&a::gsettings(a::SCHEMAS[0], "text-scaling-factor", &format!("{:.2}", a::TEXTS[i])), ctx);
                self.acc.state.text = i;
            }
            1 => {
                let i = a::neighbor(e.pointer, direction, a::POINTERS.len());
                let n = a::POINTERS[i].to_string();
                self.acc_launch(&a::gsettings(a::SCHEMAS[0], "cursor-size", &n), ctx);
                // Pointer theme = the session's (XCURSOR_THEME passed by import-environment), never written here.
                let theme = std::env::var("XCURSOR_THEME").unwrap_or_else(|_| "default".into());
                self.acc_launch(&crate::bus::hypr::argv_pointer(&theme, &n), ctx);
                self.acc_keep(a::KEY_POINTER, &a::lua_pointer(i));
                self.acc.state.pointer = i;
            }
            2 => {
                let i = a::neighbor(e.magnifier, direction, a::MAGNIFIER.len());
                self.acc_launch(&crate::bus::hypr::argv_eval(&a::lua_magnifier(i)).map(String::from), ctx);
                self.acc.state.magnifier = i;
            }
            _ => return,
        }
        eprintln!("coquille: settings: accessibility: setting {what} ⇒ {:?}", self.acc.state);
        self.display();
    }

    /// Toggle: 0 = reduce animations, 1 = high contrast, 2 = screen reader.
    pub(super) fn acc_toggle(&mut self, i: i32, ctx: &mut Context) {
        match i {
            0 => {
                let without = !self.acc.state.without_animations;
                self.acc_set(a::KEY_ANIMATIONS, &a::lua_animations(without), ctx);
                self.acc_launch(&a::gsettings(a::SCHEMAS[0], "enable-animations", if without { "false" } else { "true" }), ctx);
                self.acc.state.without_animations = without;
            }
            1 => {
                let c = !self.acc.state.contrast;
                self.acc_launch(&a::gsettings(a::SCHEMAS[1], "high-contrast", if c { "true" } else { "false" }), ctx);
                self.acc.state.contrast = c;
            }
            2 => self.acc_reader(!self.acc.state.reader, ctx),
            a::TOGGLE_KEYBOARD => self.acc_keyboard(!self.acc.state.keyboard, ctx),
            a::TOGGLE_CAPTIONS => self.acc_captions(ctx),
            a::TOGGLE_STICKY => {
                let now = input::now(ctx);
                self.set_input(input::Input { sticky: !now.sticky, ..now }, ctx);
            }
            _ => return,
        }
        eprintln!("coquille: settings: accessibility: toggle {i} ⇒ {:?}", self.acc.state);
        self.display();
    }

    /// Screen reader (Orca): on ⇒ started + restarted at each session (autostart file) + announced to applications
    /// (`screen-reader-enabled`); off ⇒ quit, file removed.
    fn acc_reader(&mut self, on: bool, ctx: &mut Context) {
        let Some(f) = autostart() else { return self.say(tr!("accessibility: configuration folder not found")) };
        let done = if on {
            f.parent().map_or(Ok(()), std::fs::create_dir_all).and_then(|()| crate::files::write_atomic(&f, a::READER_DESKTOP.as_bytes()).map_err(std::io::Error::other))
        } else {
            std::fs::remove_file(&f).or_else(|e| if e.kind() == std::io::ErrorKind::NotFound { Ok(()) } else { Err(e) })
        };
        if let Err(e) = done {
            return self.say(failure("settings", n_!("The screen reader setting could not be saved."), &format!("{}: {e}", f.display())));
        }
        self.acc_launch(&a::gsettings(a::SCHEMAS[2], "screen-reader-enabled", if on { "true" } else { "false" }), ctx);
        // 🛑 orca 51.2 has NO option to quit (`orca --help` read in the VM on 01/12: `--quit` « not valid »);
        // SIGTERM closes it cleanly (MEASURED). The reader stayed on before (route 49 red).
        self.acc_launch(&a::command_reader(on), ctx);
        self.acc.state.reader = on;
    }

    /// The on-screen keyboard follows the PC's layout (`layouts::sources`): written when it opens and when Settings
    /// changes the layout; squeekboard listens to the key, an open one changes at once.
    pub(super) fn acc_keyboard_layout(&mut self, layout: &str, variant: &str, ctx: &mut Context) {
        if let Some(v) = super::layouts::sources(layout, variant) {
            self.acc_launch(&a::gsettings("org.gnome.desktop.input-sources", "sources", &v), ctx);
        }
    }

    /// On-screen keyboard (gap 19/21): on ⇒ squeekboard started SHOWN (`access::command_keyboard`), its pid kept;
    /// off ⇒ ended by pkill (its end, `acc_finished`, confirms). Nothing kept across a reboot (Windows neither).
    fn acc_keyboard(&mut self, on: bool, ctx: &mut Context) {
        if on {
            let text = |o| ctx.option_hypr(o).and_then(|v| v.text().map(str::to_string)).unwrap_or_default();
            let (layout, variant) = (text(crate::bus::hypr::OptionHypr::Layout), text(crate::bus::hypr::OptionHypr::Variant));
            self.acc_keyboard_layout(&layout, &variant, ctx);
        }
        let argv = a::command_keyboard(on);
        let v: Vec<&str> = argv.iter().map(String::as_str).collect();
        match ctx.launch(&v) {
            Ok(pid) => {
                if on {
                    self.acc.keyboard_pid = Some(pid);
                }
                self.acc.state.keyboard = on;
                eprintln!("coquille: settings: accessibility: on-screen keyboard {}", if on { "opened" } else { "closed" });
            }
            Err(e) => self.say(failure("settings", n_!("The on-screen keyboard could not be opened or closed."), &e)),
        }
    }

    /// Live captions (gap 20/21): Settings writes the switch (ONE door, `switches.rs`) then ASKS the dictation piece,
    /// which owns the engine, to read it again (`bus::CAPTIONS_REREAD`); never a state of dictation changed from here.
    fn acc_captions(&mut self, ctx: &mut Context) {
        let s = crate::switches::Switch::LiveCaptions;
        let wanted = !s.active();
        if let Err(e) = s.set(wanted) {
            return self.say(failure("settings", n_!("The live captions setting could not be saved."), &e));
        }
        self.acc.state.captions = wanted;
        eprintln!("coquille: settings: accessibility: live captions {}", if wanted { "on" } else { "off" });
        ctx.open(crate::piece::NamePiece::Dictation, crate::bus::CAPTIONS_REREAD);
    }

    /// Colour filter `i` of `access::FILTERS` (gap 18/21): its shader written (0 = none, no file), then the screen
    /// shader option KEPT and applied by the single door `set_hypr`. Out of the list ⇒ nothing.
    pub(super) fn acc_filter(&mut self, i: i32, ctx: &mut Context) {
        let Some(i) = usize::try_from(i).ok().filter(|i| *i < a::FILTERS.len()) else { return };
        let path = match a::shader(i) {
            None => String::new(),
            Some(text) => {
                let Some(f) = crate::xdg::config().map(|c| c.join("coquille").join(a::shader_file(a::FILTERS[i].0))) else {
                    return self.say(failure("settings", n_!("The colour filter could not be saved."), &"neither XDG_CONFIG_HOME nor HOME"));
                };
                if let Err(e) = crate::files::write_atomic(&f, text.as_bytes()) {
                    return self.say(failure("settings", n_!("The colour filter could not be saved."), &e));
                }
                f.to_string_lossy().into_owned()
            }
        };
        let Some(lua) = a::lua_filter(&path) else {
            return self.say(failure("settings", n_!("The colour filter could not be saved."), &format!("path refused by the Lua dialect: {path}")));
        };
        self.acc_set(a::KEY_FILTER, &lua, ctx);
        self.acc.state.filter = i;
        eprintln!("coquille: settings: accessibility: colour filter {}", a::FILTERS[i].0);
        self.display();
    }

    /// Shortcut (Super+= / Super+- / Super+Ctrl+Enter): state read FIRST, window open or not.
    pub(super) fn acc_gesture(&mut self, g: a::Gesture, ctx: &mut Context) {
        self.acc_read_fast(ctx);
        match g {
            a::Gesture::MagnifierPlus => self.acc_neighbor(2, 1, ctx),
            a::Gesture::MagnifierLess => self.acc_neighbor(2, -1, ctx),
            a::Gesture::Reader => self.acc_toggle(2, ctx),
            a::Gesture::Keyboard => self.acc_toggle(a::TOGGLE_KEYBOARD, ctx),
        }
    }

    pub(super) fn acc_display(&self) {
        let e = &self.acc.state;
        let Some(u) = &self.ui else { return };
        u.set_acc_text(a::text_percent(a::TEXTS[e.text.min(a::TEXTS.len() - 1)]).into());
        u.set_acc_pointer(format!("{} px", a::POINTERS[e.pointer.min(a::POINTERS.len() - 1)]).into());
        u.set_acc_magnifier(a::text_magnifier(e.magnifier).into());
        u.set_acc_without_animations(e.without_animations);
        u.set_acc_contrast(e.contrast);
        u.set_acc_reader(e.reader);
        u.set_acc_keyboard(e.keyboard);
        u.set_acc_captions(e.captions);
        u.set_acc_sticky(self.input.sticky);
        let f = e.filter.min(a::FILTERS.len() - 1);
        u.set_acc_filter(crate::i18n::translate(a::FILTERS[f].1).into());
        u.set_acc_filter_index(f as i32);
    }
}
