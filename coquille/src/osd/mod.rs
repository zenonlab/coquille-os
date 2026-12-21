//! PIECE « osd »: on-screen gauge (volume, mute, « do not disturb ») that replaces swayosd.
//!
//! Map: `ui.slint` (the gauge) · this file. Following the default sink = CORE `pw::sound` (the SAME as the bar;
//! the gauge's old FFI, `pipewire.rs` + `pod.rs`, removed on 28/11/2026: a single PipeWire FFI).
//!
//! CONTRAT : `Ouvrir` (raccourcis de Hyprland, `busctl ... Ouvrir ss osd volume:+5`) :
//! - `volume:+N` / `volume:-N` (step in %, cap 100 %) and `volume:muet` (toggle): the SHELL changes the volume
//!   (`wpctl`, `launch`), then the gauge FOLLOWS PipeWire's event (Props parameter of the default sink). A
//!   key without effect (already at 100 %) still shows the state, at the end of `wpctl` (`ProcessFinished`).
//! - `volume`: shows the state without changing it. `ne-pas-deranger:1|0`: sent by the notifications piece.
//! A change coming from elsewhere (pavucontrol, settings) also shows the gauge; the starting state, never.
//! 🛑 Disappears 1.4 s (`DURATION_MS`) after the last value: one-shot `slint::Timer`, then `ctx.hide` (pixels
//! rendered). Never polling: the core's ONE PipeWire connection sends `Event::Sound` on a change.
//! 🛑 PipeWire absent or cut: the core SAYS it on stderr, the next press reconnects (`Context::sound_connect`, no
//! restart « to see »). Never a connection of the gauge's own (test `pieces::single_copy_in_foundation`).

// Core seen under `crate::` (one crate per piece since 29/11/2026: the paths stay those of before).
// Global import: a `use crate::files;` of the piece masks it without conflict.
#[allow(unused_imports)]
use coquille_foundation::*;

#[cfg(test)]
mod preview;

// Interface = crate `coquille-osd-ui` (src/osd/ui.rs): never `slint!` here (tests/statique/11-crates-ui.sh).
pub use coquille_osd_ui::{Gauge};
// Traits that `slint!` brought into scope by itself (show, window, get::<Global>, map...): MUST stay here.
#[allow(unused_imports)]
use slint::{ComponentHandle as _, Global as _, ModelExt as _};

use crate::piece::prelude::*;
use crate::bridge::spec::{Anchor, SurfaceLayer, SpecSurface};
use crate::pw::sound::StateSound;

pub const DURATION_MS: u64 = 1_400;
pub const WIDTH: u32 = 300;
pub const HEIGHT: u32 = 52;
/// Token of the brightness program running (ddcutil, brightnessctl: `brightness::State`).
const TOKEN_BRIGHTNESS: u64 = 2;
/// Target of `wpctl`: the default sink (same target as the PipeWire follow-up).
const SINK: &str = "@DEFAULT_AUDIO_SINK@";

/// Distance to the bottom edge: ABOVE the unfolded dock (62 + 10 px), with air; never over its icons
/// (capture of 28/11). Test `gauge_above_the_dock` (pieces.rs).
pub const MARGIN_BOTTOM: i32 = 96;

pub fn spec() -> SpecSurface {
    let mut s = SpecSurface::new("coquille-osd", SurfaceLayer::Superposition, Anchor::BOTTOM, WIDTH, HEIGHT);
    s.margins = [0, 0, MARGIN_BOTTOM, 0];
    s
}

/// What an `Ouvrir` asks.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Command {
    Volume(i32),
    /// Brightness step of the focused screen (keys XF86MonBrightnessUp/Down).
    Brightness(i32),
    Mute,
    Show,
    DoNotDisturb(bool),
}

/// Argument of `Ouvrir` ⇒ command. PURE function (tested). Not bounded to ±100.
pub fn read_command(a: &str) -> Result<Command, String> {
    match a {
        "" | "volume" => Ok(Command::Show),
        "volume:muet" => Ok(Command::Mute),
        "ne-pas-deranger:1" => Ok(Command::DoNotDisturb(true)),
        "ne-pas-deranger:0" => Ok(Command::DoNotDisturb(false)),
        _ => {
            let (n, make): (&str, fn(i32) -> Command) = match (a.strip_prefix("volume:"), a.strip_prefix("luminosite:")) {
                (Some(n), _) => (n, Command::Volume),
                (_, Some(n)) => (n, Command::Brightness),
                _ => return Err(format!("osd: unknown argument « {a} » (volume[:+N|:-N|:muet], luminosite:+N|-N, ne-pas-deranger:1|0)")),
            };
            let (sign, digits) = match n.as_bytes().first() {
                Some(b'+') => (1, &n[1..]),
                Some(b'-') => (-1, &n[1..]),
                _ => return Err(format!("osd: « {a} »: sign + or - expected")),
            };
            let v: i32 = digits.parse().map_err(|_| format!("osd: '{a}': number expected"))?;
            Ok(make(sign * v.clamp(0, 100)))
        }
    }
}

/// `wpctl` command of a change (`None` = nothing to start). PURE function (tested).
pub fn argv_wpctl(c: &Command) -> Option<Vec<String>> {
    let v = |x: &[&str]| Some(x.iter().map(|s| s.to_string()).collect());
    match c {
        // `-l 1.0`: never beyond 100 % (wpctl would accept it, the speakers saturate).
        Command::Volume(d) if *d > 0 => v(&["wpctl", "set-volume", "-l", "1.0", SINK, &format!("{d}%+")]),
        Command::Volume(d) if *d < 0 => v(&["wpctl", "set-volume", SINK, &format!("{}%-", -d)]),
        Command::Mute => v(&["wpctl", "set-mute", SINK, "toggle"]),
        _ => None,
    }
}

#[derive(Default)]
pub struct PieceOsd {
    gauge: Option<(IdSurface, Win<Gauge>)>,
    /// Last known (percent, mute): the FIRST state is never shown, only a CHANGE is.
    last: Option<(u32, bool)>,
    timer: Option<slint::Timer>,
    /// pids of the `wpctl` started by the piece (their end shows the state even without a change).
    /// wpctl processes in flight (a wpctl does not survive; 16 are plenty for held keys).
    launched: crate::capped::Capped<u32, 16>,
    /// Brightness of the screens (foundation queue; probed at the first key, never at startup).
    brightness: crate::brightness::State,
    /// Screen whose brightness the gauge shows (focused screen at the last key).
    brightness_screen: Option<String>,
}

/// Timer message: hide the gauge.
struct Hide;

/// What the gauge shows after a PipeWire pass. PURE function (tested): the starting state (nothing known
/// before) is NEVER shown, an unchanged state neither; only a CHANGE (percent or mute) is.
/// What the gauge reads of the sound sent by the core: (percent, mute) once known. PURE (tested).
pub fn known(s: &StateSound) -> Option<(u32, bool)> {
    s.known.then_some((s.percent, s.mute))
}

pub fn change(before: Option<(u32, bool)>, after: Option<(u32, bool)>) -> Option<(u32, bool)> {
    match (before, after) {
        (Some(a), Some(b)) if a != b => Some(b),
        _ => None,
    }
}

impl PieceOsd {
    /// 🛑 The gauge exists ONLY while shown (10/12/2026, heaptrack on a fresh coquille: surfaces created hidden at
    /// start held memory at rest for life, route 20 red at 3,408 KiB for 3,400). Created here, destroyed by the
    /// `Hide` timer; NEVER created in `start` again (guard 40).
    fn gauge_ui(&mut self, ctx: &mut Context) -> Option<&Gauge> {
        if self.gauge.is_none() {
            match ctx.create_surface(spec(), Gauge::new) {
                Ok(g) => self.gauge = Some((g.id(), g)),
                Err(e) => eprintln!("coquille: osd: {e}"),
            }
        }
        self.gauge.as_ref().map(|(_, g)| &**g)
    }

    /// Known state of the default sink (percent, mute) on the core's ONE sound connection, `None` while unknown.
    fn sound(ctx: &Context) -> Option<(u32, bool)> {
        known(&ctx.sound())
    }

    /// Opens the core's sound connection if it is closed (start, press after a lost connection): never one of ours.
    fn connect(&mut self, ctx: &mut Context) {
        ctx.sound_connect();
    }

    fn show_volume(&mut self, ctx: &mut Context, percent: u32, mute: bool) {
        if let Some(j) = self.gauge_ui(ctx) {
            j.set_genre(0);
            j.set_percent(percent.min(999) as i32);
            j.set_mute(mute);
        }
        self.show(ctx);
    }

    fn show(&mut self, ctx: &mut Context) {
        let Some((id, _)) = &self.gauge else { return };
        if let Err(e) = ctx.show(*id) {
            eprintln!("coquille: osd: {e}");
            return;
        }
        // ONE one-shot timer, restarted at each value: the gauge leaves 1.4 s after the LAST one.
        let sender = ctx.sender();
        let t = slint::Timer::default();
        t.start(slint::TimerMode::SingleShot, std::time::Duration::from_millis(DURATION_MS), move || sender.send(Hide));
        self.timer = Some(t);
    }

    fn show_brightness(&mut self, ctx: &mut Context, percent: u32) {
        if let Some(j) = self.gauge_ui(ctx) {
            j.set_genre(2);
            j.set_percent(percent.min(100) as i32);
            j.set_mute(false);
        }
        self.show(ctx);
    }

    fn command(&mut self, c: Command, ctx: &mut Context) {
        match c {
            Command::Brightness(d) => {
                // The focused screen, as Windows does for the keys of a laptop or a monitor with DDC/CI.
                let screen = ctx.screens_hypr(crate::piece::Which::Lit).ok().and_then(|v| crate::bus::monitors::monitor_active(&v).map(|m| m.name.clone()));
                let Some(screen) = screen else { return eprintln!("coquille: osd: no focused screen for the brightness") };
                if let Some(p) = self.brightness.step(ctx, TOKEN_BRIGHTNESS, &screen, d) {
                    self.show_brightness(ctx, p);
                }
                self.brightness_screen = Some(screen);
            }
            Command::DoNotDisturb(active) => {
                if let Some(j) = self.gauge_ui(ctx) {
                    j.set_genre(1);
                    j.set_active(active);
                }
                self.show(ctx);
            }
            Command::Show => {
                self.connect(ctx);
                match Self::sound(ctx) {
                    Some((p, m)) => self.show_volume(ctx, p, m),
                    None => eprintln!("coquille: osd: volume unknown (PipeWire has said nothing yet)"),
                }
            }
            c => {
                self.connect(ctx);
                if let Some(argv) = argv_wpctl(&c) {
                    let refs: Vec<&str> = argv.iter().map(String::as_str).collect();
                    match ctx.launch(&refs) {
                        Ok(pid) => {
                            self.launched.push_back(pid);
                        }
                        Err(e) => eprintln!("coquille: osd: {e}"),
                    }
                }
            }
        }
    }
}

impl Piece for PieceOsd {
    fn name(&self) -> NamePiece {
        NamePiece::Osd
    }

    /// Reader of the core's ONE sound connection (shared with the bar).
    fn subscriptions(&self) -> Subscriptions {
        Subscriptions { sound: true, ..Default::default() }
    }

    fn start(&mut self, ctx: &mut Context) -> Result<(), String> {
        // Connection from startup: the starting state is known before the first press (never shown). The bar may
        // have opened it already: what the core knows now is the starting state.
        self.connect(ctx);
        self.last = Self::sound(ctx);
        Ok(())
    }

    fn event(&mut self, ev: &Event, ctx: &mut Context) {
        match ev {
            Event::Open { argument } => match read_command(argument) {
                Ok(c) => self.command(c, ctx),
                Err(e) => eprintln!("coquille: {e}"),
            },
            Event::Sound(s) => {
                let now = known(s);
                if let Some((p, m)) = change(self.last, now) {
                    self.show_volume(ctx, p, m);
                }
                // Unknown (connection lost, no output): the next known state is a STARTING state, never shown.
                self.last = now;
            }
            Event::Fd { token: TOKEN_BRIGHTNESS } => self.brightness.readable(ctx),
            Event::ProcessFinished { pid, code } if self.brightness.finished(ctx, TOKEN_BRIGHTNESS, *pid, *code) => {
                // First key of the session: the value appears once the screen was read and stepped.
                let shown = self.brightness_screen.as_deref().and_then(|n| self.brightness.percent_of(n));
                if let Some(p) = shown.filter(|_| self.brightness.ready()) {
                    self.show_brightness(ctx, p);
                }
            }
            Event::ProcessFinished { pid, .. } => {
                if let Some(i) = self.launched.iter().position(|p| p == pid) {
                    self.launched.remove(i);
                    if let Some((p, m)) = Self::sound(ctx) {
                        self.show_volume(ctx, p, m);
                    }
                }
            }
            Event::Internal(m) if m.is::<Hide>() => {
                self.timer = None;
                // Nothing at rest: dropping the `Win` destroys the window at the end of the turn (src/bridge/mod.rs).
                self.gauge = None;
            }
            _ => {}
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::bridge::spec::{Keyboard, Corners};

    #[test]
    fn commands_d_open() {
        assert_eq!(read_command("volume:+5"), Ok(Command::Volume(5)));
        assert_eq!(read_command("volume:-10"), Ok(Command::Volume(-10)));
        assert_eq!(read_command("volume:+500"), Ok(Command::Volume(100)));
        assert_eq!(read_command("volume:muet"), Ok(Command::Mute));
        assert_eq!(read_command("volume"), Ok(Command::Show));
        assert_eq!(read_command(""), Ok(Command::Show));
        assert_eq!(read_command("ne-pas-deranger:1"), Ok(Command::DoNotDisturb(true)));
        assert!(read_command("volume:5").unwrap_err().contains("sign + or -"));
        assert!(read_command("volume:+x").unwrap_err().contains("number"));
        assert_eq!(read_command("luminosite:+5"), Ok(Command::Brightness(5)));
        assert_eq!(read_command("luminosite:-200"), Ok(Command::Brightness(-100)));
        assert!(read_command("luminosite:5").unwrap_err().contains("sign"));
        assert!(read_command("lumiere:+5").unwrap_err().contains("unknown argument"));
    }

    #[test]
    fn wpctl_capped_at_100_and_targets_default_sink() {
        assert_eq!(argv_wpctl(&Command::Volume(5)).unwrap(), ["wpctl", "set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", "5%+"]);
        assert_eq!(argv_wpctl(&Command::Volume(-5)).unwrap(), ["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", "5%-"]);
        assert_eq!(argv_wpctl(&Command::Mute).unwrap(), ["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]);
        assert_eq!(argv_wpctl(&Command::Volume(0)), None);
        assert_eq!(argv_wpctl(&Command::Show), None);
    }

    #[test]
    fn only_a_change_shows_the_gauge() {
        assert_eq!(change(None, Some((40, false))), None, "starting state: never shown");
        assert_eq!(change(Some((40, false)), Some((40, false))), None, "unchanged");
        assert_eq!(change(Some((40, false)), Some((45, false))), Some((45, false)));
        assert_eq!(change(Some((40, false)), Some((40, true))), Some((40, true)), "mute alone");
        assert_eq!(change(Some((40, false)), None), None);
    }

    #[test]
    fn gauge_reads_only_a_known_sound() {
        assert_eq!(known(&StateSound::default()), None, "unknown or disconnected: nothing to show");
        let s = StateSound { known: true, percent: 45, mute: true, micro: true, camera: false };
        assert_eq!(known(&s), Some((45, true)));
    }

    #[test]
    fn opaque_surface_without_keyboard() {
        let s = spec();
        assert_eq!((s.corners, s.keyboard, s.validate()), (Corners::Opaques, Keyboard::None, Ok(())));
        assert_eq!(DURATION_MS, 1_400);
    }
}

/// Each fixed argv of the piece goes through the `programmes` door (otherwise the feature would break in use, silently).
#[cfg(test)]
mod door_programs {
    use super::*;

    #[test]
    fn programs_declared() {
        for c in [argv_wpctl(&Command::Mute).unwrap()] {
            assert_eq!(crate::programs::allowed(&c[0]), Ok(()));
        }
    }

    /// EXACT leak judge of every window this piece creates (16/12/2026, src/preview_memory.rs): opened and closed
    /// again and again, each one gives back every block, to the block. Guard `every_window_judged_without_leak`.
    #[test]
    fn every_window_of_the_piece_leaks_nothing() {
        crate::preview_memory::window_without_leak("Gauge", crate::Gauge::new, |_| ());
    }

    /// 🛑 Every window of the piece rendered SQUARE (18/12/2026, operator: « every screen square, nothing cut »): real
    /// and pseudo-language texts (+40 %), 1x and 2x, judged by the ONE layout judge. Guard `every_window_judged_square`.
    #[test]
    fn every_window_of_the_piece_is_square() {
        crate::preview_memory::window_judged_square("Gauge", crate::Gauge::new, |g| {
            g.set_genre(2);
            g.set_percent(100);
            g.set_active(true);
        }, [0, 0]);
        crate::preview_memory::window_judged_square("Gauge", crate::Gauge::new, |g| {
            g.set_genre(1);
            g.set_percent(45);
            g.set_active(true);
        }, [0, 0]);
    }
}
