//! SINGLE EVENT BUS, SINGLE-THREADED, WITHOUT POLLING.
//!
//! 🔑 A single loop (calloop) sleeps in `epoll` until the KERNEL wakes it: Wayland socket, Hyprland
//! socket, D-Bus descriptor (session, system), pidfd of a started program, descriptor handed by a piece
//! (PipeWire...), timer aligned on the minute (only if a piece subscribes to it), timer asked by Slint.
//! Each source pushes an `Event` into the QUEUE; the loop empties it and hands each event to the addressed
//! pieces, one after the other (single serialisation point: no concurrency, no lock).
//! ⚠️ NEVER create a thread (`std::thread`), nor an async executor, nor a `sleep` loop: everything goes through here.

pub mod dbus;
pub mod gpu;
pub mod hypr;
pub mod monitors;
pub mod names;
pub mod notifier;
pub mod values;

use std::any::Any;
use std::cell::RefCell;
use std::collections::VecDeque;
use std::rc::Rc;

pub use dbus::{Message, WhichBus, Value};
pub use hypr::EventHypr;

use coquille_ids::{IdSurface, NamePiece};

// Neighbouring bricks seen under `crate::`, as in the core.
use coquille_hardware as hardware;
use coquille_i18n as i18n;
use coquille_i18n::{tr, trf};
use coquille_json as json;
use coquille_pw as pw;
use coquille_settings_hypr as settings_hypr;
use coquille_xdg as xdg;

/// What a piece can receive.
#[derive(Debug)]
pub enum Event {
    /// Hyprland event (broadcast to the pieces subscribed to `hypr`).
    Hypr(EventHypr),
    /// Minute change (broadcast to the pieces subscribed to `minute`). One wake-up per minute, aligned.
    Minute,
    /// D-Bus signal, reply or error received (broadcast to all pieces: each filters interface and member,
    /// or `number_answered()` for the reply to ITS call). Method calls go to `Piece::call_dbus`.
    MessageDBus { bus: WhichBus, message: Message },
    /// « Open yourself »: asked by D-Bus (`fr.coquille.Coquille.Ouvrir`, Hyprland shortcut) or by another
    /// piece. Addressed to ONE piece. `argument` = sub-mode (`emojis`, `presse-papiers`...), empty = default mode.
    Open { argument: String },
    /// Descriptor handed by `Context::watch_fd` that became readable. Addressed to the piece that handed it.
    Fd { token: u64 },
    /// Program started by `Context::launch` finished (the kernel says so by pidfd). Addressed to the piece that started it.
    ProcessFinished { pid: u32, code: Option<i32> },
    /// Internal message of a piece to ITSELF (Slint callback ⇒ `Sender::send`). The type is private to the piece.
    Internal(Box<dyn Any>),
    /// Public state published by a piece (`Context::announce`), BROADCAST to all pieces (no subscription).
    Announcement(Announcement),
    /// Surface of the piece CLOSED from outside, already HIDDEN by the core: normal window closed by the user
    /// (Super+Q) or layer surface closed by the compositor (display removed). Addressed to the owning piece (cancel
    /// what was waiting for the user, free the bar of the removed display). Each piece compares the id to its own.
    WindowClosed(IdSurface),
    /// Normal window of the piece that LOSES the keyboard (click elsewhere, other window activated): the compositor says so
    /// (`wl_keyboard.leave`), never guessed. Addressed to the owning piece: a transient panel (launcher,
    /// notification centre) closes there, like the Start menu; Settings ignores it (work window).
    WindowLeft(IdSurface),
    /// The user clicked, with the surface of ours it fell on (`None` = a window, the bare desktop). 🛑 The place travels WITH
    /// the click: Hyprland says the click on one socket and the pointer on another, in no order (30/12/2026: a click on a line
    /// of the launcher closed it before starting anything).
    Click(Option<IdSurface>),
    /// List of displays changed (display plugged, removed, or its name finally known): said by WAYLAND (`wl_output`), the
    /// only authority (a Hyprland event may arrive before the display on the Wayland side). BROADCAST; the list is read
    /// through `Context::screens()`.
    ScreensChanges,
    /// The default sound changed (volume, mute, an output, a microphone or a camera in use), read on the ONE
    /// PipeWire connection of the core. Sent only on a CHANGE, to the pieces subscribed to `sound`; `known: false`
    /// = no output, or the connection was lost (remade by the next `Context::sound_connect`).
    Sound(crate::pw::sound::StateSound),
    /// Stop ASKED by systemd (SIGTERM, read by signalfd in the kernel; coquille.service `KillMode=mixed`: the
    /// signal only goes to the shell). BROADCAST: a piece that has work to FINISH (recording in progress) calls
    /// `Context::keep_output(true)`, then `false` when it is finished; the kernel exits when nothing holds any more.
    Stop,
    /// Survey of the targets (AT-SPI question, registry `targets.rs` already emptied, given DIRECTLY by the kernel): each
    /// piece whose window is VISIBLE increases `Targets.request` of its interface. BROADCAST.
    CollectTargets,
}

/// CONTRACT BETWEEN PIECES: public states, each with ONE owning piece (the only one to announce it) and its readers.
/// 🛑 CLOSED list: adding a state = a variant here, its owning piece named, and a test. Never a state
/// read in the bowels of another piece, never a file or a process signal between pieces.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Announcement {
    /// « Do not disturb » (true = on). OWNER: piece `notifications`, which MUST announce it at its start
    /// (initial state) then at EACH change, whatever its cause (shortcut, bar, automatic fullscreen).
    /// READER: `barre` (bell). To TOGGLE, a piece or a shortcut sends
    /// `Open { argument: TOGGLE_DO_NOT_DISTURB }` to `notifications` (never a direct write of the state).
    DoNotDisturb(bool),
    /// Screen video recording in progress (true = wf-recorder runs). OWNER: piece `tableau`, which
    /// announces it at EACH start and EACH end (stop asked, duration cap, wf-recorder dead or refused).
    /// READER: `barre` (red indicator on the right; click = `Ouvrir tableau enregistrer`, stop).
    Recording(bool),
    /// Dictation models offered (code, label) and the chosen one. OWNER: piece `dictee`, which MUST
    /// announce it at its start then at EACH change. READER: `reglages` (Sound section, « Dictation language »).
    /// To CHOOSE, a piece sends `Open { argument: CHOOSE_MODEL_DICTATION + code }` to `dictee` (never a direct
    /// write of the dictation's choice file).
    ChoiceDictation { list: Vec<(&'static str, String)>, chosen: &'static str },
    /// Applications that already notified and their rule (key, name, allowed, banners, priority). OWNER: piece
    /// `notifications` (file `notifications-applis.txt`), which MUST announce it at its start then at EACH
    /// change. READER: `reglages` (Notifications section). To CHANGE, a piece sends
    /// `Open { argument: CHANGE_RULE_NOTIFICATIONS + "<abp>:<key>" }` to `notifications` (never the file written elsewhere).
    AppsNotifications(Vec<(String, String, [bool; 3])>),
    /// The interface language changed LIVE (`Context::change_language`, called by `reglages` once locale1 says the
    /// system language changed). READERS: every piece showing a text built in Rust redoes it (`@tr` texts follow
    /// alone); today `barre` (date) and `reglages` (its open page).
    LanguageChanged,
}

/// Prefix of the `Ouvrir` argument addressed to `notifications` to set an application (`regle:110:firefox`).
pub const CHANGE_RULE_NOTIFICATIONS: &str = "regle:";

/// Prefix of the `Ouvrir` argument addressed to the piece `dictee` to choose a model (`modele:parakeet`).
pub const CHOOSE_MODEL_DICTATION: &str = "modele:";

/// `Ouvrir` arguments addressed to the piece `dictee` for the LIVE CAPTIONS (Switch::LiveCaptions, 08/12/2026):
/// `CAPTIONS_TOGGLE` = the shortcut (Super+Ctrl+L, written as is in hyprland.lua): flips the switch and applies it;
/// `CAPTIONS_REREAD` = sent by Settings AFTER it wrote the switch: read it again and apply. ⚠️ DO NOT RENAME: hyprland.lua.
pub const CAPTIONS_TOGGLE: &str = "sous-titres";
pub const CAPTIONS_REREAD: &str = "sous-titres:relire";

/// `Ouvrir` argument addressed to the `dock`: read the switch `DockAlwaysShown` again (sent by Settings after the
/// toggle). Any OTHER argument keeps its meaning (keyboard navigation of the dock).
pub const REREAD_DOCK_HIDING: &str = "masquage";

/// `Ouvrir` argument addressed to the piece `notifications`: THE « do not disturb » toggle (bar, Super+N through
/// `busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Ouvrir ss notifications ne-pas-deranger`).
/// 🛑 ONE single toggle: the piece `notifications` filters on THIS constant (test `one_only_toggle`), hyprland.lua
/// writes the same word (verifier.sh). NEVER write a second one.
pub const TOGGLE_DO_NOT_DISTURB: &str = "ne-pas-deranger";

/// `Ouvrir` argument addressed to the piece `notifications`: look at the do-not-disturb SCHEDULE now (sent by Settings
/// after writing its switch or its hours through `dnd_schedule.rs`); the minute of the core does it otherwise.
pub const CHECK_DND_SCHEDULE: &str = "ne-pas-deranger-horaire";

/// Recipient of an event.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Address {
    /// All the pieces subscribed to the kind of event.
    All,
    Piece(NamePiece),
}

/// Queue of the events to distribute (shared by the loop's sources and the Slint callbacks, same thread).
#[derive(Clone, Default)]
pub struct File(Rc<RefCell<VecDeque<(Address, Event)>>>);

/// Cap of events distributed in ONE pass: beyond, a piece sends itself events in a loop (defect
/// to fix); the rest waits for the next pass instead of freezing the desktop.
pub const CAP_BY_PASS: usize = 10_000;

impl File {
    pub fn push(&self, a: Address, e: Event) {
        self.0.borrow_mut().push_back((a, e));
    }
    pub fn take(&self) -> Option<(Address, Event)> {
        self.0.borrow_mut().pop_front()
    }
    pub fn length(&self) -> usize {
        self.0.borrow().len()
    }
}

/// Given to a piece for its Slint callbacks (click, key): they do not have the `Context`, they POST a message
/// the piece will receive at once (`Event::Internal`), with the `Context`, in the same pass of the loop.
#[derive(Clone)]
pub struct Sender {
    file: File,
    piece: NamePiece,
}

impl Sender {
    /// Handed by the core (`Context::sender`): the queue, and the piece that speaks.
    pub fn new(file: File, piece: NamePiece) -> Self {
        Sender { file, piece }
    }
    /// Message to oneself (private type of the piece, read again by `downcast_ref`).
    pub fn send<T: Any>(&self, m: T) {
        self.file.push(Address::Piece(self.piece), Event::Internal(Box::new(m)));
    }
    /// Interface callback that sends itself `m` (button without argument): `ui.on_validate(ctx.sender().callback(Msg::Validate))`.
    /// ONE copy (guard 90: `let e = ctx.sender(); ui.on_x(move || e.send(Msg::X))` copied before 03/12/2026).
    pub fn callback<T: Any + Clone>(self, m: T) -> impl Fn() + 'static {
        move || self.send(m.clone())
    }
    /// Asks ANOTHER piece to open itself (public contract of all pieces).
    pub fn open(&self, target: NamePiece, argument: &str) {
        self.file.push(Address::Piece(target), Event::Open { argument: argument.to_string() });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fifo_queue_and_sender_addresses_its_piece() {
        let f = File::default();
        let e = Sender { file: f.clone(), piece: NamePiece::Dock };
        e.send(3usize);
        e.open(NamePiece::Launcher, "emojis");
        assert_eq!(f.length(), 2);
        match f.take() {
            Some((Address::Piece(NamePiece::Dock), Event::Internal(b))) => assert_eq!(b.downcast_ref::<usize>(), Some(&3)),
            other => panic!("{other:?}"),
        }
        match f.take() {
            Some((Address::Piece(NamePiece::Launcher), Event::Open { argument })) => assert_eq!(argument, "emojis"),
            other => panic!("{other:?}"),
        }
        assert!(f.take().is_none());
    }
}
