use super::{BOUND_FIRST_IMAGE, Delivery, delivery, no_longer_waiting, second_wave_due, start_finished_now, wait_bound, waves};
use std::time::Duration;

/// A REQUEST is never lost (16/12/2026, bench 1797435031: Settings opened right after a restart never appeared,
/// 16, 19, 69, 74 RED): addressed to a piece still waiting for the second wave, it starts it, then is delivered.
/// A broadcast to a waiting piece is skipped (its `start` reads the current state). And the loop decides
/// through `delivery` only. Sabotages: a waiting piece's request skipped, a broadcast starting it.
#[test]
fn a_request_to_a_waiting_piece_starts_it() {
    assert_eq!(delivery(true, true, true), Delivery::StartThenDeliver, "request to a waiting piece");
    assert_eq!(delivery(true, true, false), Delivery::Skip, "broadcast to a waiting piece");
    assert_eq!(delivery(false, true, true), Delivery::Deliver, "request to a started piece");
    assert_eq!(delivery(false, true, false), Delivery::Deliver, "broadcast to a started piece");
    assert_eq!(delivery(true, false, true), Delivery::Skip, "not addressed");
    assert_eq!(delivery(false, false, false), Delivery::Skip, "not addressed");
    let mut waiting = vec![3, 5, 7];
    no_longer_waiting(&mut waiting, 5);
    assert_eq!(waiting, vec![3, 7], "started on demand: out of the second wave, never started twice");
    let code = concat!(include_str!("core.rs"), include_str!("core_app.rs"), include_str!("core_engine.rs"));
    assert!(code.contains("match delivery(waits, recipient(a, &ev, name, ab), matches!(a, Address::Piece(_)))"), "dispatch decides by `delivery`");
    assert!(!code.contains("waiting.contains(&i) {\n"), "no second rule beside `delivery`");
}

/// FIRST IMAGE (16/12/2026, route 54: 1.7 s): pieces seen at login alone first, the rest after their image or
/// the bound; the loop never sleeps past the bound. And the start of `start` goes through the waves: a loop
/// calling `.start(` on every piece before the first image is RED here (the class, never the instance).
/// Sabotages: `partition` inverted, `presented ||` dropped, `!any_visible` dropped, `>=` to `>`, `min` to `max`,
/// the old start loop put back.
#[test]
fn first_image_before_the_other_pieces() {
    use crate::piece::StartWhen::{AfterFirstImage as After, AtLogin as Login, OnDemand as Demand};
    assert_eq!(waves(&[After, Login, Demand, Login, After]), (vec![1, 3], vec![0, 4], vec![2]));
    assert!(second_wave_due(true, true, true, Duration::ZERO), "image presented");
    assert!(second_wave_due(true, false, false, Duration::ZERO), "nothing to show (no screen)");
    assert!(!second_wave_due(true, false, true, Duration::from_millis(100)), "image pending");
    assert!(second_wave_due(true, false, true, BOUND_FIRST_IMAGE), "bound reached");
    assert!(!second_wave_due(false, true, true, BOUND_FIRST_IMAGE), "already started: never twice");
    assert!(start_finished_now(false, true, true));
    assert!(!start_finished_now(true, true, true), "announced once");
    assert!(!start_finished_now(false, false, true), "second wave not started");
    assert!(!start_finished_now(false, true, false), "image not presented");
    assert_eq!(wait_bound(Some(Duration::from_secs(5)), Some(Duration::from_secs(1))), Some(Duration::from_secs(1)));
    assert_eq!(wait_bound(None, Some(Duration::from_secs(1))), Some(Duration::from_secs(1)));
    assert_eq!(wait_bound(Some(Duration::from_secs(1)), None), Some(Duration::from_secs(1)));
    assert_eq!(wait_bound(None, None), None);
    let code = concat!(include_str!("core.rs"), include_str!("core_app.rs"), include_str!("core_engine.rs"));
    assert_eq!(code.matches(".start(ctx)").count(), 1, "pieces start in ONE place, `start_pieces`");
    assert!(code.contains("start_pieces(&mut app, &first);"), "the first wave alone before the loop");
}
