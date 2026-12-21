//! Settings > Accounts > Fingerprint (OS gap 14/21, PURE, tested): state of the reader read from fprintd's D-Bus API
//! (`net.reactivated.Fprint`, system bus, D-Bus activated: no process at rest), enrolment by `fprintd-enroll`.
//! Sources read on 07/12/2026: fprintd(1) of Arch (`fprintd-enroll [-f finger] [username]`, the ten finger names,
//! current user when none is given); fprintd's D-Bus interfaces `Manager.GetDefaultDevice() -> o` (error
//! `NoSuchDevice` when no reader), `Device.ListEnrolledFingers(s) -> as` (error `NoEnrolledPrints`).
//! 🛑 The state shown is ALWAYS read back from fprintd after an enrolment, never deduced from the exit code (the
//!    exit code of fprintd-enroll is not documented: it only chooses the sentence).
//! 🛑 No reader (VM, desktop PC) is SAID in a sentence, the button is not offered: never a raw D-Bus error on screen.
//! Known, not done: removing a fingerprint, login and polkit by fingerprint (pam_fprintd in /etc/pam.d), live
//! progress of the touches (fprintd-enroll's output is read at its end only).

use coquille_foundation::{tr, trf};

pub const FPRINT: &str = "net.reactivated.Fprint";
pub const PATH_MANAGER: &str = "/net/reactivated/Fprint/Manager";
pub const IFACE_MANAGER: &str = "net.reactivated.Fprint.Manager";
pub const IFACE_DEVICE: &str = "net.reactivated.Fprint.Device";

/// fprintd's finger names (fprintd(1)), in the order a new finger is offered (index fingers first, like Windows).
pub const FINGERS: [&str; 10] = [
    "right-index-finger",
    "left-index-finger",
    "right-thumb",
    "left-thumb",
    "right-middle-finger",
    "left-middle-finger",
    "right-ring-finger",
    "left-ring-finger",
    "right-little-finger",
    "left-little-finger",
];

#[derive(Clone, Debug, Default, PartialEq)]
pub enum State {
    /// Not read yet (or an unexpected error: said as « could not be read »).
    #[default]
    Unknown,
    /// fprintd not installed or not answering on the system bus.
    ServiceAbsent,
    /// fprintd answers, no reader plugged in.
    NoReader,
    /// A reader, with the fingers already enrolled for this account.
    Reader(Vec<String>),
    /// Reading failed for another reason (rights, reader busy).
    Failed,
}

/// fprintd's D-Bus error name ⇒ state (PURE). `NoEnrolledPrints` is not a failure: a reader with no finger yet.
pub fn state_of_error(name: &str) -> State {
    if name.ends_with(".NoSuchDevice") {
        State::NoReader
    } else if name.ends_with(".NoEnrolledPrints") {
        State::Reader(Vec::new())
    } else if name.ends_with(".ServiceUnknown") || name.ends_with(".NameHasNoOwner") {
        State::ServiceAbsent
    } else {
        State::Failed
    }
}

/// Name of a finger on screen; an unknown name (newer fprintd) is shown as fprintd writes it.
pub fn finger_name(f: &str) -> String {
    match f {
        "right-index-finger" => tr!("right index finger").into(),
        "left-index-finger" => tr!("left index finger").into(),
        "right-thumb" => tr!("right thumb").into(),
        "left-thumb" => tr!("left thumb").into(),
        "right-middle-finger" => tr!("right middle finger").into(),
        "left-middle-finger" => tr!("left middle finger").into(),
        "right-ring-finger" => tr!("right ring finger").into(),
        "left-ring-finger" => tr!("left ring finger").into(),
        "right-little-finger" => tr!("right little finger").into(),
        "left-little-finger" => tr!("left little finger").into(),
        other => other.to_string(),
    }
}

/// The next finger to enrol: the first of `FINGERS` not enrolled yet; `None` = all ten enrolled.
pub fn next_finger(enrolled: &[String]) -> Option<&'static str> {
    FINGERS.iter().copied().find(|f| !enrolled.iter().any(|e| e == f))
}

/// `fprintd-enroll -f <finger>` for the session's user (no user given: fprintd takes the caller).
pub fn argv_enroll(finger: &str) -> Vec<String> {
    ["fprintd-enroll", "-f", finger].map(String::from).to_vec()
}

/// The button is offered only with a reader and a finger left to enrol.
pub fn can_enroll(s: &State) -> bool {
    matches!(s, State::Reader(f) if next_finger(f).is_some())
}

/// Line under « Fingerprint ».
pub fn text(s: &State) -> String {
    match s {
        State::Unknown => tr!("Reading the fingerprint reader…").into(),
        State::ServiceAbsent => tr!("The fingerprint service (fprintd) is not installed.").into(),
        State::NoReader => tr!("No fingerprint reader on this computer.").into(),
        State::Failed => tr!("The fingerprint reader could not be read.").into(),
        State::Reader(f) if f.is_empty() => tr!("No fingerprint saved yet.").into(),
        State::Reader(f) => trf!("Saved: {}", f.iter().map(|x| finger_name(x)).collect::<Vec<_>>().join(", ")).into(),
    }
}

/// Sentence once fprintd-enroll ends (the list is read again from fprintd in any case).
pub fn phrase_enroll(code: Option<i32>) -> &'static str {
    match code {
        Some(0) => tr!("Fingerprint saved."),
        _ => tr!("The fingerprint was not saved. Try again and touch the reader several times."),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn errors_said_and_no_reader_offers_no_button() {
        assert_eq!(state_of_error("net.reactivated.Fprint.Error.NoSuchDevice"), State::NoReader);
        assert_eq!(state_of_error("net.reactivated.Fprint.Error.NoEnrolledPrints"), State::Reader(Vec::new()));
        assert_eq!(state_of_error("org.freedesktop.DBus.Error.ServiceUnknown"), State::ServiceAbsent);
        assert_eq!(state_of_error("net.reactivated.Fprint.Error.PermissionDenied"), State::Failed);
        assert!(!can_enroll(&State::NoReader) && !can_enroll(&State::ServiceAbsent) && !can_enroll(&State::Unknown) && !can_enroll(&State::Failed));
        assert!(can_enroll(&State::Reader(Vec::new())));
        assert_eq!(text(&State::NoReader), "No fingerprint reader on this computer.");
        assert_eq!(text(&State::Reader(vec!["right-thumb".into(), "x-finger".into()])), "Saved: right thumb, x-finger");
    }

    #[test]
    fn next_finger_in_order_and_none_once_all_ten() {
        assert_eq!(next_finger(&[]), Some("right-index-finger"));
        assert_eq!(next_finger(&["right-index-finger".into()]), Some("left-index-finger"));
        let all: Vec<String> = FINGERS.map(String::from).to_vec();
        assert_eq!(next_finger(&all), None);
        assert!(!can_enroll(&State::Reader(all)));
        assert_eq!(argv_enroll("left-thumb"), ["fprintd-enroll", "-f", "left-thumb"]);
        assert_eq!((phrase_enroll(Some(0)), phrase_enroll(Some(1)) == phrase_enroll(None)), ("Fingerprint saved.", true));
    }
}
