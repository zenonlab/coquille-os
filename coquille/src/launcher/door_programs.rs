/// Each fixed argv of the piece goes through the `programmes` door (otherwise the function would break in use, silently).
use super::*;

#[test]
fn programs_declared() {
    for (_, _, argv) in state::POWER {
        assert_eq!(crate::programs::allowed(argv[0]), Ok(()), "{argv:?}");
    }
}

/// EXACT leak judge of every window this piece creates (16/12/2026, src/preview_memory.rs): opened and closed
/// again and again, each one gives back every block, to the block. Guard `every_window_judged_without_leak`.
#[test]
fn every_window_of_the_piece_leaks_nothing() {
    crate::preview_memory::window_without_leak("Launcher", crate::Launcher::new, |_| ());
}

/// 🛑 Every window of the piece rendered SQUARE (18/12/2026, operator: « every screen square, nothing cut »): real
/// and pseudo-language texts (+40 %), 1x and 2x, judged by the ONE layout judge. Guard `every_window_judged_square`.
#[test]
fn every_window_of_the_piece_is_square() {
    let fill = |l: &crate::Launcher, genre: i32| {
        l.set_prompt("Search applications, files, emojis".into());
        l.set_request("fire".into());
        l.set_modes(slint::ModelRc::new(slint::VecModel::from(vec![slint::SharedString::from("Applications"), slint::SharedString::from("Emojis"), slint::SharedString::from("Clipboard"), slint::SharedString::from("Help"), slint::SharedString::from("Power")])));
        l.set_mode_active(0);
        let line = |title: &str, detail: &str| crate::Line { title: title.into(), detail: detail.into(), glyph: "\u{F0239}".into(), ..Default::default() };
        l.set_lines(slint::ModelRc::new(slint::VecModel::from(vec![
            line("Firefox", "Web browser"),
            crate::Line { pinned: true, ..line("Files", "Browse the file system") },
            line("fire-safety-procedure-for-the-new-office-building-2026-final.pdf", "~/Documents/Work/Health and safety/Procedures/2026"),
            line("Fireworks", "Emoji"),
            line("Firewall", "Settings › Network › Firewall"),
            line("Ask the AI: fire", "Local model"),
        ])));
        l.set_chosen(1);
        l.set_genre(genre);
        l.set_count("6 results".into());
        l.set_foot("Enter: open · Tab: next mode · Esc: close".into());
        l.set_reply(if genre == 4 { "A fire needs heat, fuel and oxygen. Remove any one of the three and it goes out: that is why a fire blanket smothers it and water cools it. Never throw water on burning oil." } else { "" }.into());
    };
    crate::preview_memory::window_judged_square("Launcher", crate::Launcher::new, |l| fill(l, 0), [720, 528]);
    // The AI's answer panel (genre 4), then the power mode (genre 2: its 4 buttons).
    // The AI mode shows at most its 2 action rows (`state.rs`: Ask, Copy the answer); the answer sits under them.
    crate::preview_memory::window_judged_square("Launcher", crate::Launcher::new, |l| {
        fill(l, 4);
        let action = |title: &str, detail: &str| crate::Line { title: title.into(), detail: detail.into(), glyph: "\u{F0239}".into(), ..Default::default() };
        l.set_lines(slint::ModelRc::new(slint::VecModel::from(vec![action("Ask the AI: fire", "Local model"), action("Copy the answer", "")])));
    }, [720, 528]);
    crate::preview_memory::window_judged_square("Launcher", crate::Launcher::new, |l| {
        fill(l, 2);
        let power = |title: &str, digit: &str| crate::Line { title: title.into(), detail: digit.into(), glyph: "\u{F0425}".into(), ..Default::default() };
        l.set_lines(slint::ModelRc::new(slint::VecModel::from(vec![power("Lock", "1"), power("Sign out", "2"), power("Restart", "3"), power("Shut down", "4")])));
    }, [720, 528]);
}
