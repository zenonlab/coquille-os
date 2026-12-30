//! CONTRACT OF THE PIECES: what each module (bar, dock, launcher, notifications, osd, settings, game mode, disks)
//! implements, and the `Context` — ONLY door to the core (surfaces, bus, programs, D-Bus, descriptors).
//!
//! 🛑 A piece NEVER touches the files of another piece nor the core's internals (`bridge`, `core`):
//! it goes through `Context` (and through `Sender::open` to talk to another piece). A need that the
//! `Context` does not offer = a method to add TO THE CORE (with its test), never a workaround.
//! 🛑 A piece NEVER blocks the loop: no `sleep`, no thread, no network wait; a one-off local
//! request (Hyprland socket, D-Bus name) is allowed, a wait of unknown length never.

use std::os::fd::OwnedFd;

use slint::ComponentHandle;

// The bricks under the names the whole coquille gives them (`crate::bus`…).
use coquille_bridge as bridge;
use coquille_bus as bus;
use coquille_files as files;
use coquille_i18n as i18n;
use coquille_pw as pw;
use coquille_settings_hypr as settings_hypr;

use crate::bus::{Address, Announcement, File, Sender, Event, Message, WhichBus, dbus::BusConnection};
use crate::bus::hypr::{Reading, Lua, argv_eval};
use crate::bridge::{
    IdSurface, Bridge, Win,
    spec::{SpecWindow, SpecSurface},
};

/// What EVERY piece imports: `use crate::piece::prelude::*;` at the top of its `mod.rs`. SINGLE SOURCE (guard 90:
/// the same import block was copied from piece to piece before 03/12/2026). A name specific to a piece stays
/// imported separately, never added here.
pub mod prelude {
    pub use crate::bus::{Event, EventHypr};
    pub use crate::{Subscriptions, Context, NamePiece, Piece, StartWhen, Which};
    pub use crate::bridge::{IdSurface, View, Win};
}

pub use coquille_ids::NamePiece;
pub use crate::bus::hypr::Which;

/// When a piece starts (`Piece::start_when`), launchd's model: RunAtLoad, after the first image, or on demand.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StartWhen {
    /// The desktop seen at login: started alone, its image first.
    AtLogin,
    /// Every other resident piece: started once the first image is presented (or past `BOUND_FIRST_IMAGE`).
    AfterFirstImage,
    /// Never at rest: started by the first request addressed to it (`core::Delivery::StartThenDeliver`).
    /// 🛑 Only for a piece measured to cost memory at rest without serving, that owns no bus name and must not answer
    /// before it is asked (backlog « PIECES STARTED ON DEMAND »).
    #[allow(dead_code)] // contract published: no piece declares it until its memory is measured (tests/banc/a-faire.txt)
    OnDemand,
}

/// Sources the core opens ONLY if at least one piece subscribes to them (zero wake-up for nothing).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Subscriptions {
    /// Hyprland events (`Event::Hypr`).
    pub hypr: bool,
    /// Changement de minute (`Event::Minute`).
    pub minute: bool,
    /// Buses from which the piece receives method calls (`Piece::call_dbus`); empty = none. The core presents it
    /// ONLY those. 🛑 Never an `if bus != …` filter copied into each piece (guard 90, 03/12/2026); a piece that
    /// writes `call_dbus` MUST declare it here (test `pieces::dbus_call_declares_its_bus`). A piece on TWO buses
    /// (Settings: agents on the system bus, settings by key on the session bus) routes by bus in `call_dbus`.
    pub calls: &'static [WhichBus],
    /// State of the default sound (`Event::Sound`), read from the ONE PipeWire connection of the core
    /// (`Context::sound_connect`, `Context::sound`). 🛑 A piece never opens its own `pw::sound::Sound`: each
    /// connection is one more PipeWire context, its `module-rt` thread and four 32 KiB buffers (heaptrack, 15/12/2026:
    /// bar + gauge = two contexts, ~100 KiB at rest for one same state).
    pub sound: bool,
}

impl Subscriptions {
    /// Hyprland events only: the most common case (dock, corners, launcher, game mode), written ONCE.
    pub const HYPR: Subscriptions = Subscriptions { hypr: true, minute: false, calls: &[], sound: false };
}

/// What each piece implements. The core calls, in this order: `subscriptions`, `start`, then
/// `event` / `call_dbus` at each wake-up, on the SINGLE thread.
pub trait Piece {
    fn name(&self) -> NamePiece;

    fn subscriptions(&self) -> Subscriptions {
        Subscriptions::default()
    }

    /// Creation of the surfaces (`ctx.create_surface`), D-Bus subscriptions, initial state. An error is SAID on stderr
    /// and the piece stays inert: the other pieces go on (a piece never brings the desktop down).
    /// Default = NOTHING at start (LAZY piece: surface created at the first opening, zero memory at rest).
    /// 🛑 A piece never writes an empty `start` (guard 90: five copies before 03/12/2026).
    fn start(&mut self, _ctx: &mut Context) -> Result<(), String> {
        Ok(())
    }

    /// 🛑 WHEN the core starts this piece (16/12/2026, launchd's model: each service DECLARES it, the core never
    /// knows a piece by name). `AtLogin` = it IS the desktop seen at login (bar, dock): started alone, first image
    /// presented BEFORE any other piece (route 54 measured 1.7 s when every piece started first). Default
    /// `AfterFirstImage`. `OnDemand` = started by the first request addressed to it (`core::delivery`), never at rest:
    /// memory at rest saved, a new piece costs nothing until used. Only the registry's bar and dock say `AtLogin`
    /// (test `only_the_bar_and_the_dock_start_at_login`).
    fn start_when(&self) -> StartWhen {
        StartWhen::AfterFirstImage
    }

    /// 🛑 The rest of an `AtLogin` piece's start, called once its first image is presented (with the second wave).
    /// An `AtLogin` `start` DOES NO REQUEST to another process (Hyprland, D-Bus, PipeWire): measured 16/12 (route 54),
    /// the Hyprland that has just started answers slowly, bar 150 ms and dock 426 ms in front of the first image.
    /// It draws from what it holds (files, Wayland screens) and asks the rest HERE. Guard `at_login_start_asks_nothing`.
    fn after_first_image(&mut self, _ctx: &mut Context) {}

    /// An event addressed to this piece (or broadcast).
    fn event(&mut self, ev: &Event, ctx: &mut Context);

    /// D-Bus method call received (name acquired by the piece: `org.freedesktop.Notifications`, or agent object
    /// called on its unique name: NetworkManager Wi-Fi agent, BlueZ agent).
    /// `Some(reply)` = handled (the core sends it); `None` + `ctx.defer_reply()` = handled, reply LATER
    /// (sent by the piece); `None` alone = not for me. Nobody ⇒ the core replies
    /// `org.freedesktop.DBus.Error.UnknownMethod` (the caller never waits in the void).
    fn call_dbus(&mut self, _bus: WhichBus, _call: &Message, _ctx: &mut Context) -> Option<Message> {
        None
    }
}

/// Hyprland setting ON TRIAL (`Context::attempt_hypr`): applied, not kept. Consumed by `keep` or `annuler`.
#[must_use = "a trial MUST end with keep() or cancel() (otherwise the setting stays applied without being kept)"]
#[derive(Debug)]
pub struct TrialHypr {
    key: String,
    new: Lua,
    old: Lua,
}

impl TrialHypr {
    /// The user confirms: setting KEPT (read again at start) and applied.
    pub fn keep(self, ctx: &mut Context) -> Result<(), String> {
        ctx.set_hypr(&self.key, &self.new)
    }

    /// Delay elapsed or « Revert »: the OLD setting applied again (the kept file never changed).
    pub fn cancel(self, ctx: &mut Context) -> Result<(), String> {
        ctx.launch(&argv_eval(&self.old)).map(|_| ()).map_err(|e| format!("rollback impossible: {e}"))
    }

    pub fn key(&self) -> &str {
        &self.key
    }
}

/// What a piece may ask of the LOOP, implemented by the core (`src/core.rs`). The pieces only ever see `Context`: this
/// contract is what lets them live without knowing the loop (22/12/2026, last cut of the core's cycle).
/// Each method is described on the `Context` door that calls it.
pub trait Engine {
    fn file(&self) -> &File;
    fn defer_reply(&mut self);
    fn dbus(&mut self, bus: WhichBus) -> Result<&BusConnection, String>;
    fn launch(&mut self, argv: &[&str], piece: NamePiece) -> Result<u32, String>;
    fn launch_app(&mut self, argv: &[&str], id: &str, piece: NamePiece) -> Result<u32, String>;
    fn launch_input(&mut self, argv: &[&str], input: &std::path::Path, piece: NamePiece) -> Result<u32, String>;
    fn launch_reading(&mut self, argv: &[&str], piece: NamePiece) -> Result<(u32, OwnedFd), String>;
    fn launch_text(&mut self, argv: &[&str], text: &str, piece: NamePiece) -> Result<u32, String>;
    fn set_env_launched(&mut self, pairs: Vec<(String, String)>);
    fn watch_fd(&mut self, fd: OwnedFd, token: u64, piece: NamePiece) -> Result<(), String>;
    fn forget_fd(&mut self, token: u64, piece: NamePiece);
    fn keep_output(&mut self, piece: NamePiece, keep: bool);
    fn sound_connect(&mut self);
    fn sound_state(&self) -> crate::pw::sound::StateSound;
}

/// The single door of a piece to the core, valid for the time of one call.
pub struct Context<'a> {
    bridge: &'a mut Bridge,
    core: &'a mut dyn Engine,
    piece: NamePiece,
}

/// Changed shortcuts, read again by hyprland.lua at its start.
const SHORTCUTS: &str = "raccourcis.lua";

/// The words of a command, literal or computed (`&[&str]`, `&[String]`): ONE conversion, at the doors below. A piece hands
/// its command as it holds it.
fn words(argv: &[impl AsRef<str>]) -> Vec<&str> {
    argv.iter().map(AsRef::as_ref).collect()
}

impl<'a> Context<'a> {
    /// Made by the core for the time of one call.
    pub fn new(bridge: &'a mut Bridge, core: &'a mut dyn Engine, piece: NamePiece) -> Self {
        Context { bridge, core, piece }
    }

    /// Creates the Slint component (`factory` = `MonComponent::new`) and attaches to it a surface declared by `spec`.
    /// The surface is HIDDEN: `montrer` puts it on screen. Invalid spec ⇒ named refusal.
    pub fn create_surface<C: ComponentHandle>(
        &mut self,
        spec: SpecSurface,
        factory: impl FnOnce() -> Result<C, slint::PlatformError>,
    ) -> Result<Win<C>, String> {
        self.bridge.create(spec, self.piece, factory)
    }

    /// Creates the Slint component in a NORMAL WINDOW (xdg-toplevel): panel rounded by Hyprland, without
    /// transparency. Hidden at creation; `montrer`/`hide`/`visible` like a surface. Closed by the user
    /// ⇒ hidden by the core + `Event::WindowClosed`. Invalid spec or xdg-shell absent ⇒ named refusal.
    pub fn create_window<C: ComponentHandle>(
        &mut self,
        spec: SpecWindow,
        factory: impl FnOnce() -> Result<C, slint::PlatformError>,
    ) -> Result<Win<C>, String> {
        self.bridge.create_window(spec, self.piece, factory)
    }

    /// Adds a VIEW to a created surface: another component the same window can show instead (`present_view`). Used
    /// by Settings (one compiled window per page group, crates `settings-<group>-ui`). Returns the view index.
    pub fn add_view<C: ComponentHandle>(
        &mut self,
        id: IdSurface,
        factory: impl FnOnce() -> Result<C, slint::PlatformError>,
    ) -> crate::bridge::ViewMade<C> {
        self.bridge.add_view(id, factory)
    }

    /// Shows view `k` of the surface (0 = the component of the creation); the other views draw nothing.
    pub fn present_view(&mut self, id: IdSurface, k: usize) {
        self.bridge.present_view(id, k)
    }

    /// In `Piece::call_dbus`: « I reply LATER » (the user must choose first: Wi-Fi password,
    /// Bluetooth pairing). The piece returns `None`, the core sends NOTHING (not even UnknownMethod); it keeps a copy
    /// of the call and will send `call.reply()` / `call.error(...)` through `ctx.dbus(bus)?.send(...)`.
    /// 🛑 A deferred reply MUST end up leaving (reply or error), otherwise the caller waits until its timeout.
    pub fn defer_reply(&mut self) {
        self.core.defer_reply();
    }

    /// Puts the surface on screen (creates the layer-shell surface). No effect if already visible.
    pub fn show(&mut self, id: IdSurface) -> Result<(), String> {
        self.bridge.show(id)
    }

    /// Removes the surface from the screen AND frees its buffer (memory given back). The Slint component is kept.
    pub fn hide(&mut self, id: IdSurface) {
        self.bridge.hide(id)
    }

    /// 🛑 SINGLE DOOR for changing the geometry of a created surface (dock that grows or folds into a strip, menu
    /// of the bar that follows its icon, notification cards whose height follows the text). `f` modifies a COPY;
    /// `SpecSurface::adjustment_valid` decides (named refusals: name, layer, corners never; screen only for a hidden
    /// surface; then `validate()`). Refusal ⇒ nothing changes. Visible ⇒ applied at commit; hidden ⇒ at the next
    /// `montrer`. ⚠️ NEVER reopen a second door (`place`, `respecifier`: merged here on 28/11):
    /// N doors = N validations that diverge silently.
    pub fn adjust(&mut self, id: IdSurface, f: impl FnOnce(&mut SpecSurface)) -> Result<(), String> {
        self.bridge.adjust(id, f)
    }

    /// The piece's window, if it exists, is on the screen.
    pub fn shown<C>(&self, window: &Option<(IdSurface, C)>) -> bool {
        window.as_ref().is_some_and(|(id, _)| self.visible(*id))
    }

    pub fn visible(&self, id: IdSurface) -> bool {
        self.bridge.visible(id)
    }

    /// The SYSTEM language became `lang` (LANG read back from locale1 after Settings changed it): the shell follows LIVE,
    /// without restart (Windows and macOS ask to sign out). Session chosen again (`i18n::switch`), Slint's `@tr`
    /// retranslated, then `Announcement::LanguageChanged` so each piece redoes the texts it built in Rust. Same
    /// language ⇒ nothing. Applications keep theirs until the next sign-in (their environment is set at start).
    pub fn change_language(&self, lang: &str) {
        if let Some(s) = crate::i18n::switch(lang) {
            crate::bridge::retranslate(s);
            self.announce(Announcement::LanguageChanged);
        }
    }

    /// Publishes a state to ALL pieces (`Event::Announcement`): contract between pieces, see `bus::Announcement`.
    pub fn announce(&self, a: Announcement) {
        self.core.file().push(Address::All, Event::Announcement(a));
    }

    /// Names of the known screens (`DP-1`...), for `Output::Named`.
    pub fn screens(&self) -> Vec<String> {
        self.bridge.screens()
    }

    /// For the Slint callbacks: `sender.send(MonMessage)` ⇒ `Event::Internal` to this piece.
    pub fn sender(&self) -> Sender {
        Sender::new(self.core.file().clone(), self.piece)
    }

    /// Asks another piece to open (`Event::Open`).
    pub fn open(&self, target: NamePiece, argument: &str) {
        self.core.file().push(Address::Piece(target), Event::Open { argument: argument.to_string() });
    }

    /// Starts a detached program (its own process group, outputs to /dev/null). Its end arrives as
    /// `Event::ProcessFinished` (pidfd: the kernel says it, no zombie, no polling). Returns the pid.
    /// 🛑 FIXED program only: `argv[0]` MUST be in `programs::PROGRAMS` (named refusal otherwise; verifier.sh
    /// requires its package). User's application: `launch_app`.
    pub fn launch(&mut self, argv: &[impl AsRef<str>]) -> Result<u32, String> {
        self.core.launch(&words(argv), self.piece)
    }

    /// 🛑 SINGLE DOOR of a Hyprland SETTING (operator, 01/12/2026: « all settings survive the restart,
    /// universal »): KEEPS the Lua line (`settings_hypr::set`, read again at start by hyprland.lua) THEN applies it
    /// (`hyprctl eval`). Impossible to apply without keeping: any other `hyprctl eval` is refused by the guard
    /// `tests/statique/62-reglages-persistants.sh`, except the TRANSIENT GESTURES of its closed list (game mode, dictation…).
    /// Error = a sentence (setting not kept, or not applied).
    pub fn set_hypr(&mut self, key: &str, lua: &Lua) -> Result<(), String> {
        crate::settings_hypr::set(key, lua.text()).map_err(|e| format!("setting not kept: {e}"))?;
        self.launch(&argv_eval(lua)).map(|_| ()).map_err(|e| format!("setting kept, not applied: {e}"))
    }

    /// Setting Hyprland reads ONLY AT ITS START (08/12/2026: the desktop's card, `AQ_DRM_DEVICES`, read by aquamarine
    /// before it opens the cards): KEEPS the Lua line (same file and door as `set_hypr`), applies NOTHING (an `eval`
    /// would change no card of the running session). The page MUST say « at the next session ».
    /// ⚠️ NEVER for a setting Hyprland applies live: it would wait for a restart for nothing (use `set_hypr`).
    pub fn keep_hypr(&self, key: &str, lua: &Lua) -> Result<(), String> {
        crate::settings_hypr::set(key, lua.text()).map_err(|e| format!("setting not kept: {e}"))
    }

    /// CHANGED SHORTCUTS (Settings > Keyboard, gap 6/21): KEEPS the WHOLE table in
    /// `~/.config/coquille/raccourcis.lua` (read again by hyprland.lua at start if the switch is on) THEN applies
    /// `lua` (maker `remapper`). Same order as `set_hypr`: a PC turned off between the two restarts on the choice.
    pub fn shortcuts_hypr(&mut self, t: &crate::bus::hypr::shortcuts::Table, lua: Option<&Lua>) -> Result<(), String> {
        crate::files::save_own(SHORTCUTS, &crate::bus::hypr::shortcuts::write(t)).map_err(|e| format!("shortcuts not kept: {e}"))?;
        if let Some(l) = lua {
            self.launch(&argv_eval(l)).map_err(|e| format!("shortcut kept, not applied: {e}"))?;
        }
        Ok(())
    }

    /// Kept shortcut table (empty if absent or unreadable: original shortcuts).
    pub fn shortcuts_guards(&self) -> crate::bus::hypr::shortcuts::Table {
        crate::files::own(SHORTCUTS)
            .map(|t| crate::bus::hypr::shortcuts::read(&t))
            .unwrap_or_default()
    }

    /// TRIAL of a Hyprland setting (Windows: « Keep these display settings? », 01/12/2026): applies
    /// `neuf` WITHOUT keeping it. 🛑 The trial MUST end with `keep` (kept + applied, door `set_hypr`) or `annuler`
    /// (`old` applied again; the kept file never changed). A PC turned off during the trial therefore restarts on
    /// the OLD setting: never a black screen kept.
    pub fn attempt_hypr(&mut self, key: &str, new: Lua, old: Lua) -> Result<TrialHypr, String> {
        self.launch(&argv_eval(&new)).map_err(|e| format!("trial not applied: {e}"))?;
        Ok(TrialHypr { key: key.to_string(), new, old })
    }

    /// Like `launch`, for a USER application (`Exec` of a `.desktop`: dock, launcher). ⚠️ NEVER for a
    /// fixed program of the shell (it would escape the check of its package).
    pub fn launch_app(&mut self, argv: &[impl AsRef<str>], id: &str) -> Result<u32, String> {
        self.core.launch_app(&words(argv), id, self.piece)
    }

    /// Like `launch`, but the program's standard INPUT is the file `entree` (e.g. `wl-copy --type image/png`
    /// receives the saved capture). Unreadable file ⇒ named refusal, nothing is started.
    pub fn launch_input(&mut self, argv: &[impl AsRef<str>], input: &std::path::Path) -> Result<u32, String> {
        self.core.launch_input(&words(argv), input, self.piece)
    }

    /// Like `launch`, but the standard INPUT is `texte`, passed through a file in MEMORY (never disk nor argument).
    pub fn launch_text(&mut self, argv: &[impl AsRef<str>], text: &str) -> Result<u32, String> {
        self.core.launch_text(&words(argv), text, self.piece)
    }

    /// Environment variables given to EVERY program started afterwards by the shell, all pieces together
    /// (proxy). 🛑 A single writer: Settings > Private network; replaces the previous list.
    pub fn set_env_launched(&mut self, pairs: Vec<(String, String)>) {
        self.core.set_env_launched(pairs);
    }

    /// Like `launch`, but the program's STANDARD OUTPUT is returned: NON-BLOCKING descriptor (pipe). The piece
    /// hands it to `watch_fd` (a `try_clone`: it keeps the original to read), reads at each `Event::Fd`
    /// until `WouldBlock`, and stops at 0 bytes (end) through `forget_fd`. End of the program: `ProcessFinished`.
    /// ⚠️ The piece MUST bound what it keeps (a program can write endlessly): see lanceur/sources.rs.
    pub fn launch_reading(&mut self, argv: &[impl AsRef<str>]) -> Result<(u32, OwnedFd), String> {
        self.core.launch_reading(&words(argv), self.piece)
    }

    // ONE-OFF readings of Hyprland, TYPED (02/12/2026): the piece never sees the JSON (guard 77). NEVER in a
    // loop: the changes arrive through `Event::Hypr`.
    /// Screens: the lit ones, or every one with the off ones (`Which`). 🛑 Never a `bool` here again (16/12/2026): a
    /// `screens_hypr(false)` neither reads nor mutates (the dock's flipped literal was BLIND to every test).
    pub fn screens_hypr(&self, which: Which) -> Result<Vec<crate::bus::monitors::Monitor>, crate::bus::hypr::ErrorHypr> {
        crate::bus::hypr::screens(which)
    }
    /// Shown windows, from the most recent to the oldest; Hyprland absent ⇒ `None`.
    pub fn windows_hypr(&self) -> Option<Vec<crate::bus::hypr::Client>> {
        crate::bus::hypr::windows()
    }
    pub fn window_active_hypr(&self) -> Option<crate::bus::hypr::Client> {
        crate::bus::hypr::window_active()
    }
    pub fn desktops_hypr(&self) -> Option<Vec<crate::bus::hypr::Desktop>> {
        crate::bus::hypr::desktops()
    }

    /// Hyprland option, TYPED (closed list `OptionHypr`): the piece sees neither the name nor the JSON.
    pub fn option_hypr(&self, o: crate::bus::hypr::OptionHypr) -> Option<crate::bus::hypr::ValueHypr> {
        crate::bus::hypr::read(Reading::Option(o)).as_deref().and_then(crate::bus::hypr::value_option)
    }

    /// What is written on the keys of the keyboard in use (first layout of the session): names of the shortcuts.
    pub fn keyboard_names(&self) -> crate::bus::hypr::shortcuts::Names {
        use crate::bus::hypr::OptionHypr;
        let first = |o| self.option_hypr(o).and_then(|v| v.text().and_then(|t| t.split(',').next()).map(str::to_string)).unwrap_or_default();
        crate::bridge::keyboard::names(&first(OptionHypr::Layout), &first(OptionHypr::Variant))
    }

    /// TRANSIENT Hyprland GESTURE (`dispatch`: workspace, focus, move, logout): nothing kept.
    /// Through the socket (no process started; measured by the bar since 28/11).
    pub fn gesture_hypr(&mut self, l: &Lua) -> Result<(), String> {
        crate::bus::hypr::gesture(l).ok_or_else(|| "Hyprland unreachable".to_string())
    }

    /// A window already open is asked by the user (dock, windows list): ours comes back if it was behind, a program's is
    /// hidden by nothing of ours. A window that OPENS needs no call: the core does it for every one of them.
    pub fn brought_forward(&mut self, address: &str) {
        self.bridge.back_in_sight(address);
        self.bridge.bring_back(|c| c.address == address);
        self.bridge.give_way_to(address);
    }

    /// TRANSIENT SETTING wanted unkept (`eval`: game mode, dictation, corner). 🛑 Only for the pieces of the closed
    /// list `TRANSIENTS` of tests/statique/62-reglages-persistants.sh; any other setting goes through `set_hypr`.
    pub fn transient_hypr(&mut self, l: &Lua) -> Result<(), String> {
        self.launch(&argv_eval(l)).map(|_| ())
    }

    /// D-Bus connection (opened at the first call and plugged into the loop). The signals arrive as
    /// `Event::MessageDBus` after `add_rule`; the method calls as `Piece::call_dbus`.
    pub fn dbus(&mut self, bus: WhichBus) -> Result<&BusConnection, String> {
        self.core.dbus(bus)
    }

    /// Opens the core's ONE sound connection if it is closed (start of a reader, gesture after a lost connection).
    /// Changes then arrive as `Event::Sound` to the pieces subscribed to `sound`.
    pub fn sound_connect(&mut self) {
        self.core.sound_connect()
    }

    /// Last state of the default sound (`known: false` while unknown or disconnected).
    pub fn sound(&self) -> crate::pw::sound::StateSound {
        self.core.sound_state()
    }

    /// Entry point of the libraries with their own loop (PipeWire: `pw_loop_get_fd`): the descriptor is watched
    /// by the single loop, `Event::Fd { token }` arrives when it is readable.
    /// ⚠️ LEVEL-triggered watching: the piece MUST consume everything at each wake-up (e.g. `pw_loop_iterate(0)`), otherwise the
    /// loop spins.
    pub fn watch_fd(&mut self, fd: OwnedFd, token: u64) -> Result<(), String> {
        self.core.watch_fd(fd, token, self.piece)
    }

    pub fn forget_fd(&mut self, token: u64) {
        self.core.forget_fd(token, self.piece)
    }

    /// Holds (or releases) the program's exit after `Event::Stop`: a job to finish cleanly (video
    /// file to close). The core exits when no piece holds any more, or at the latest after `BOUND_STOP`.
    pub fn keep_output(&mut self, keep: bool) {
        self.core.keep_output(self.piece, keep)
    }

    /// Ends the PROGRAM (exit code `code`). 🛑 Reserved to the login screen (`NamePiece::Home`,
    /// single-piece program that greetd waits for): a DESKTOP piece never brings the desktop down (named refusal).
    pub fn quit(&mut self, code: i32) -> Result<std::convert::Infallible, String> {
        if self.piece != NamePiece::Home {
            return Err(format!("piece {} cannot stop the shell", self.piece.text()));
        }
        std::process::exit(code)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unique_names_and_round_trip() {
        let mut seen = std::collections::HashSet::new();
        for n in NamePiece::ALL {
            assert!(seen.insert(n.text()), "duplicate name: {}", n.text());
            assert_eq!(NamePiece::from_text(n.text()), Some(n));
        }
        assert_eq!(NamePiece::from_text("waybar"), None);
    }
}
