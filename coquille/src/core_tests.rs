use super::*;
use crate::bus::EventHypr;

/// The AT-SPI registry sets aside an application whose `Ping` fails: empty reply, never an error.
#[test]
fn ping_answers_without_error() {
    assert_eq!(values_peer(Some("Ping"), || unreachable!()), Ok(Ok(Vec::new())));
    assert_eq!(values_peer(Some("GetMachineId"), || Ok("abc\n".into())), Ok(Ok(vec![Value::Str("abc".into())])));
    assert_eq!(values_peer(Some("Autre"), || unreachable!()), Err(()));
}

#[test]
fn deferred_dbus_reply_sends_nothing() {
    assert_eq!(issue(Some(7), false), Issue::Answer(7));
    assert_eq!(issue(Some(7), true), Issue::Answer(7), "a given reply leaves, even with the flag set");
    assert_eq!(issue::<u8>(None, true), Issue::Deferred);
    assert_eq!(issue::<u8>(None, false), Issue::Next);
}

#[test]
fn screens_changed_broadcast_to_every_piece() {
    assert!(recipient(Address::All, &Event::ScreensChanges, NamePiece::Bar, Subscriptions::default()), "without subscription too");
}

#[test]
fn closed_window_never_broadcast() {
    for ev in [Event::WindowClosed(crate::bridge::IdSurface::for_test(0)), Event::WindowLeft(crate::bridge::IdSurface::for_test(0))] {
        assert!(!recipient(Address::All, &ev, NamePiece::Settings, Subscriptions { hypr: true, minute: true, ..Default::default() }));
        assert!(recipient(Address::Piece(NamePiece::Settings), &ev, NamePiece::Settings, Subscriptions::default()));
    }
}

#[test]
fn addressing_of_bus() {
    let nothing = Subscriptions::default();
    let hypr = Subscriptions { hypr: true, minute: false, ..Default::default() };
    let ev = Event::Hypr(EventHypr::FullScreen(true));
    assert!(recipient(Address::All, &ev, NamePiece::ModeGame, hypr));
    assert!(!recipient(Address::All, &ev, NamePiece::Dock, nothing), "not subscribed: nothing received");
    assert!(!recipient(Address::All, &Event::Minute, NamePiece::Bar, hypr));
    assert!(recipient(Address::All, &Event::Minute, NamePiece::Bar, Subscriptions { hypr: false, minute: true, ..Default::default() }));
    let open = Event::Open { argument: String::new() };
    assert!(recipient(Address::Piece(NamePiece::Launcher), &open, NamePiece::Launcher, nothing));
    assert!(!recipient(Address::Piece(NamePiece::Launcher), &open, NamePiece::Dock, nothing));
    assert!(!recipient(Address::All, &open, NamePiece::Launcher, nothing), "Ouvrir never broadcast");
}

/// Memory given back when the loop sleeps long only: never per animation frame, never blocked by the clock.
#[test]
fn at_rest_without_a_near_timer() {
    use std::time::Duration;
    assert!(at_rest(None));
    assert!(at_rest(Some(Duration::from_millis(100))));
    assert!(at_rest(Some(Duration::from_secs(60))));
    assert!(!at_rest(Some(Duration::from_millis(16))));
    assert!(!at_rest(Some(Duration::from_millis(99))));
    assert!(at_rest(Some(Duration::from_millis(500))), "a blinking cursor never blocks it");
}

/// The ONE sound connection: its state reaches the readers subscribed to `sound` only, and only on a change.
#[test]
fn sound_sent_to_its_readers_on_a_change_only() {
    use crate::pw::sound::StateSound;
    let ev = Event::Sound(StateSound::default());
    assert!(recipient(Address::All, &ev, NamePiece::Osd, Subscriptions { sound: true, ..Default::default() }));
    assert!(!recipient(Address::All, &ev, NamePiece::Dock, Subscriptions { hypr: true, minute: true, ..Default::default() }), "not subscribed");
    let a = StateSound { known: true, percent: 40, mute: false, micro: false, camera: false };
    assert_eq!(sound_change(&StateSound::default(), a.clone()), Some(a.clone()), "first known state sent");
    assert_eq!(sound_change(&a, a.clone()), None, "same state never sent twice");
    let muted = StateSound { mute: true, ..a.clone() };
    assert_eq!(sound_change(&a, muted.clone()), Some(muted), "a change is sent");
    assert_eq!(sound_change(&a, StateSound::default()), Some(StateSound::default()), "lost connection = unknown, sent");
}

/// Contract between pieces: an announcement reaches ALL pieces, without subscription (the bar reads the state
/// « do not disturb » published by the notifications).
#[test]
fn announcement_broadcast_to_all_without_subscription() {
    let a = Event::Announcement(crate::bus::Announcement::DoNotDisturb(true));
    for n in NamePiece::ALL {
        assert!(recipient(Address::All, &a, n, Subscriptions::default()), "{n:?} did not receive the announcement");
    }
}
