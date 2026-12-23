use super::*;
use crate::bridge::spec::{Keyboard, Corners};
use std::rc::Rc;

/// Only the last visible card carries the waiting count, the others none.
#[test]
fn waiting_count_on_the_last_card_only() {
    assert_eq!(waiting_shown(2, 2, 5), 5, "last card shows the queue");
    assert_eq!(waiting_shown(0, 2, 5), 0, "first card shows nothing");
    assert_eq!(waiting_shown(1, 2, 5), 0, "middle card shows nothing");
    assert_eq!(waiting_shown(0, 0, 3), 3, "a single card is the last one");
}

/// Seen on 23/12: a card covered the list and the buttons of the open centre.
#[test]
fn cards_stand_beside_the_open_center() {
    assert_eq!(cards_right(false), MARGIN_RIGHT);
    let rules = std::fs::read_to_string(crate::preview_memory::repo().join("hyprland.lua")).unwrap();
    assert!(rules.contains("monitor_w - 410"), "the centre's place is hyprland.lua's");
    assert_eq!(cards_right(true), 410 + MARGIN_RIGHT, "one margin left of the centre");
}

/// « Do not disturb » contract: announced at start (even « off »), then only on changes.
#[test]
fn announced_at_start_then_on_changes() {
    assert_eq!(announcement_due(None, false), Some(Announcement::DoNotDisturb(false)), "start: initial state announced");
    assert_eq!(announcement_due(Some(false), false), None);
    assert_eq!(announcement_due(Some(false), true), Some(Announcement::DoNotDisturb(true)));
    assert_eq!(announcement_due(Some(true), false), Some(Announcement::DoNotDisturb(false)));
}

/// ONE toggle: the word of the shortcut (hyprland.lua) and of the bar is the bus's constant.
#[test]
fn one_only_toggle() {
    assert_eq!(TOGGLE_DO_NOT_DISTURB, "ne-pas-deranger");
}

#[test]
fn surfaces_rounded_and_valid() {
    for i in 0..state::MAX_GROUPS_VISIBLE {
        let s = spec_group(i);
        assert!(matches!(s.corners, Corners::Rounded(_)));
        assert_eq!(s.validate(), Ok(()));
        assert_eq!(s.keyboard, Keyboard::None);
    }
    // Centre: normal window (rounded by Hyprland), height given by the rule of hyprland.lua.
    let h = spec_history();
    assert_eq!((h.app_id, h.size_by_rule, h.validate()), ("coquille-historique", true, Ok(())));
    let lua = std::fs::read_to_string(crate::preview_memory::repo().join("hyprland.lua")).unwrap();
    let rule = lua.lines().find(|l| l.contains("class = \"^coquille-historique$\"")).expect("centre rule absent from hyprland.lua");
    assert!(rule.contains("float = true") && rule.contains("size =") && rule.contains("move ="), "{rule}");
}

#[test]
fn initials() {
    assert_eq!(initial("discord"), "D");
    assert_eq!(initial("  élan"), "É");
    assert_eq!(initial(""), "•");
}

#[test]
fn rgb_pixels_with_stride_to_rgba() {
    let p = Pixels { width: 2, height: 2, step: 8, alpha: false, bytes: Rc::new(vec![1, 2, 3, 4, 5, 6, 0, 0, 7, 8, 9, 10, 11, 12]) };
    let img = image_pixels(&p);
    let b = img.to_rgba8().unwrap();
    let v: Vec<(u8, u8, u8, u8)> = b.as_slice().iter().map(|x| (x.r, x.g, x.b, x.a)).collect();
    assert_eq!(v, vec![(1, 2, 3, 255), (4, 5, 6, 255), (7, 8, 9, 255), (10, 11, 12, 255)]);
}

/// EXACT leak judge of every window this piece creates (16/12/2026, src/preview_memory.rs): opened and closed
/// again and again, each one gives back every block, to the block. Guard `every_window_judged_without_leak`.
#[test]
fn every_window_of_the_piece_leaks_nothing() {
    crate::preview_memory::window_without_leak("GroupNotifs", crate::GroupNotifs::new, |_| ());
    crate::preview_memory::window_without_leak("History", crate::History::new, |_| ());
}

/// 🛑 Every window of the piece rendered SQUARE (18/12/2026, operator: « every screen square, nothing cut »): real
/// and pseudo-language texts (+40 %), 1x and 2x, judged by the ONE layout judge. Guard `every_window_judged_square`.
#[test]
fn every_window_of_the_piece_is_square() {
    crate::preview_memory::window_judged_square("GroupNotifs", crate::GroupNotifs::new, |g| {
        let card = |id, title: &str, body: &str| crate::Card { id, title: title.into(), body: body.into(), hour: "14:32".into(), initial: "D".into(), ..Default::default() };
        g.set_app("Discord".into());
        g.set_key("discord".into());
        g.set_number(3);
        g.set_open(true);
        g.set_masks(1);
        g.set_cards(slint::ModelRc::new(slint::VecModel::from(vec![
            crate::Card {
                actions: slint::ModelRc::new(slint::VecModel::from(vec![slint::SharedString::from("Reply"), slint::SharedString::from("Mark as read")])),
                click_default: true,
                ..card(1, "Alice in #general", "Are we still on for the release review tomorrow at ten? I moved the slides to the shared folder.")
            },
            crate::Card { timed: true, rest: 0.5, remaining_ms: 3000, ..card(2, "Bob", "ok") },
            crate::Card { urgent: true, ..card(3, "Server alert from the monitoring bot with a very long title", "Disk almost full on /var: 97 %") },
        ])));
    }, [0, 0]);
    crate::preview_memory::window_judged_square("History", crate::History::new, |h| {
        let head = |key: &str, app: &str, number, collapsed| crate::Line { genre: 0, key: key.into(), app: app.into(), number, collapsed, ..Default::default() };
        let card = |title: &str, body: &str| crate::Line { genre: 1, title: title.into(), body: body.into(), hour: "14:32".into(), initial: "D".into(), ..Default::default() };
        h.set_lines(slint::ModelRc::new(slint::VecModel::from(vec![
            head("discord", "Discord", 2, false),
            card("Alice in #general", "Are we still on for the release review tomorrow at ten? I moved the slides to the shared folder."),
            crate::Line { missed: true, ..card("Bob", "ok") },
            head("updates", "System updates and maintenance of the computer", 1, true),
        ])));
        h.set_do_not_disturb(true);
        h.set_total(3);
    }, [400, 1028]);
}
