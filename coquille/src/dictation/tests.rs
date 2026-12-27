use super::*;

/// Each branch of the silence timer (listening, idle, dictating): stop only a DICTATION; idle = error display
/// over (everything leaves); captions listening = only the error pill leaves; installing or stopping = nothing.
#[test]
fn silence_decides_each_case() {
    assert_eq!(on_silence(true, false, true), OnSilence::Stop);
    assert_eq!(silence_action(&State::Listening, &Use::Dictation), OnSilence::Stop, "dictation listening: stop");
    assert_eq!(silence_action(&State::Idle, &Use::Dictation), OnSilence::HideAll, "idle: hide all");
    assert_eq!(silence_action(&State::Listening, &Use::Captions), OnSilence::DropPill, "captions listening: badge only");
    assert_eq!(on_silence(false, true, false), OnSilence::HideAll);
    assert_eq!(on_silence(false, true, true), OnSilence::HideAll);
    assert_eq!(on_silence(true, false, false), OnSilence::DropPill);
    assert_eq!(on_silence(false, false, true), OnSilence::Nothing);
    assert_eq!(on_silence(false, false, false), OnSilence::Nothing);
}

/// Esc REMOVED before any wtype typing (otherwise its 1st key, evdev code 1, triggers `dictee arret`: measured on
/// 29/11), set again after if listening goes on, removed at the stop; never two typing processes at once.
#[test]
fn escape_unbound_while_typing_and_never_two_evals_in_flight() {
    use Typing::*;
    // (occupe, file_vide, pose, ecoute)
    assert_eq!(typing_next(false, false, true, true), Remove, "text to type, Esc set: remove it FIRST");
    assert_eq!(typing_next(false, false, false, true), TypeText);
    assert_eq!(typing_next(false, true, false, true), Set, "typing finished, listening in progress: set Esc again");
    assert_eq!(typing_next(false, true, true, true), Nothing);
    assert_eq!(typing_next(false, true, true, false), Remove, "stop: Esc removed");
    assert_eq!(typing_next(false, false, false, false), TypeText, "the text recognised before the stop is typed");
    assert_eq!(typing_next(false, true, false, false), Nothing);
    for f in [false, true] {
        for p in [false, true] {
            for e in [false, true] {
                assert_eq!(typing_next(true, f, p, e), Nothing, "a process runs: we wait for its end");
            }
        }
    }
}

#[test]
fn rounded_spec_valid_bottom_center() {
    let s = spec();
    assert_eq!(s.validate(), Ok(()));
    assert!(matches!(s.corners, crate::bridge::spec::Corners::Rounded(_)));
    assert_eq!(s.keyboard, crate::bridge::spec::Keyboard::None, "the pill NEVER takes the keyboard: wtype types into the active window");
    assert_eq!((s.width, s.height), (WIDTH, HEIGHT));
}

/// The badge speaks the session's language: English sources (no `install` in a crate test ⇒ English), French
/// from fr.po, never a French literal handed to `show`.
#[test]
fn badge_state_translated() {
    assert_eq!(badge_state(true), "Speak…");
    assert_eq!(badge_state(false), "Loading…");
    let fr = crate::i18n::parse(include_str!("../../translations/fr.po")).unwrap();
    assert_eq!(fr.get(badge_state(true)), Some("Parlez…"));
    assert_eq!(fr.get(badge_state(false)), Some("Chargement…"));
}

#[test]
fn pill_width_bounded() {
    assert_eq!(width_badge(0.0), WIDTH, "never narrower than listening");
    assert_eq!(width_badge(300.2), 301);
    assert_eq!(width_badge(5000.0), WIDTH_MAX, "a giant message is shortened");
    assert_eq!(width_badge(f32::NAN), WIDTH);
}

#[test]
fn displayed_level_of_a_voice() {
    assert_eq!(level_affiche(&[]), 0.0);
    assert_eq!(level_affiche(&[0.0; 100]), 0.0);
    assert_eq!(level_affiche(&[1.0; 100]), 1.0);
    let a = 10f32.powf(-30.0 / 20.0); // -30 dBFS ⇒ milieu
    assert!((level_affiche(&[a; 100]) - 0.5).abs() < 1e-3);
}

#[test]
fn choice_by_open_and_full_announcement() {
    assert_eq!(choice_request("modele:parakeet"), Some(Some(Choice::Parakeet)));
    assert_eq!(choice_request("modele:canary-de"), Some(Some(Choice::Canary("de"))));
    assert_eq!(choice_request("modele:inconnu"), Some(None), "prefix recognised, code refused (said in the journal)");
    assert_eq!(choice_request(""), None, "Super+H bascule toujours");
    assert_eq!(choice_request(STOP), None);
    let Announcement::ChoiceDictation { list, chosen } = announcement(Choice::Parakeet, None) else { panic!("mauvaise annonce") };
    assert_eq!(chosen, "parakeet");
    assert_eq!(list.len(), Choice::ALL.len(), "the Settings list comes from dictation, whole");
    assert!(list.iter().all(|(c, _)| choice_request(&format!("{CHOOSE_MODEL_DICTATION}{c}")).flatten().is_some()), "each offered line is choosable");
}

/// Live captions: the bar keeps the NEWEST words within its bound, whole words first.
#[test]
fn caption_text_keeps_the_newest_whole_words() {
    assert_eq!(caption_text("", "Pensez à l'itinéraire", 140), "Pensez à l'itinéraire");
    assert_eq!(caption_text("un deux", "trois", 140), "un deux trois");
    assert_eq!(caption_text("un deux", "trois", 11), "deux trois", "the oldest word leaves first");
    assert_eq!(caption_text("un", "  trois  quatre ", 140), "un trois quatre", "spaces normalised");
    assert_eq!(caption_text("", "anticonstitutionnellement", 6), "lement", "one longer word keeps its end");
    assert_eq!(caption_text("", "", 10), "");
    assert_eq!(caption_text("é à", "ô", 5), "é à ô", "counted in characters, not bytes");
    let long = "mot ".repeat(200);
    assert!(caption_text(&long, "fin", CAPTION_MAX).chars().count() <= CAPTION_MAX);
    assert!(caption_text(&long, "fin", CAPTION_MAX).ends_with("fin"));
}

/// Switch gestures: a dictation is never cut by the captions switch; captions come back after a session unless
/// they failed (no restart loop); Super+H pressed meanwhile always wins.
#[test]
fn captions_switch_and_sessions() {
    assert_eq!(captions_step(true, true, false), CaptionsStep::Start);
    assert_eq!(captions_step(true, false, false), CaptionsStep::Nothing, "dictation running: captions after it");
    assert_eq!(captions_step(true, false, true), CaptionsStep::Nothing, "already captioning");
    assert_eq!(captions_step(false, false, true), CaptionsStep::Stop);
    assert_eq!(captions_step(false, false, false), CaptionsStep::Nothing, "a dictation is never stopped by the switch");
    assert_eq!(captions_step(false, true, false), CaptionsStep::Nothing);
    assert_eq!(after_session(true, true), Some(Use::Dictation));
    assert_eq!(after_session(false, true), Some(Use::Captions));
    assert_eq!(after_session(false, false), None);
    assert_ne!(phrase_unreachable(Use::Captions, false), phrase_unreachable(Use::Dictation, false), "captions name the sound output");
    assert_ne!(captions_waiting(true), captions_waiting(false));
}

#[test]
fn captions_spec_rounded_valid_without_keyboard() {
    let s = captions_spec();
    assert_eq!(s.validate(), Ok(()));
    assert!(matches!(s.corners, crate::bridge::spec::Corners::Rounded(_)));
    assert_eq!(s.keyboard, crate::bridge::spec::Keyboard::None, "the user keeps typing in their window");
    assert_eq!((s.width, s.height), (CAPTION_WIDTH, CAPTION_HEIGHT));
    assert_eq!(s.name, CAPTIONS_NAME);
}

/// hyprland.lua writes the shortcut's argument as is: the constant and the file move together; no other argument of
/// the piece is taken for it.
#[test]
fn captions_arguments_known_to_hyprland_and_distinct() {
    let lua = std::fs::read_to_string(crate::preview_memory::repo().join("hyprland.lua")).expect("hyprland.lua");
    assert!(lua.contains(&format!("coquille(\"dictee\", \"{CAPTIONS_TOGGLE}\")")), "Super+Ctrl+L no longer sends {CAPTIONS_TOGGLE}");
    for a in [CAPTIONS_TOGGLE, CAPTIONS_REREAD] {
        assert_ne!(a, STOP);
        assert_eq!(choice_request(a), None);
    }
    assert_ne!(CAPTIONS_TOGGLE, CAPTIONS_REREAD);
}

#[test]
fn escape_binds_and_unbinds_the_same_key() {
    assert!(lua_escape().text().starts_with("hl.bind(\"Escape\"") && lua_escape().text().contains(&format!("Ouvrir ss dictee {STOP}")));
    assert_eq!(lua_without_escape().text(), "hl.unbind(\"Escape\")", "same case as the bind (hl.unbind is case-sensitive)");
}

/// EXACT leak judge of every window this piece creates (16/12/2026, src/preview_memory.rs): opened and closed
/// again and again, each one gives back every block, to the block. Guard `every_window_judged_without_leak`.
#[test]
fn every_window_of_the_piece_leaks_nothing() {
    crate::preview_memory::window_without_leak("Badge", crate::Badge::new, |_| ());
    crate::preview_memory::window_without_leak("Captions", crate::Captions::new, |_| ());
}

/// 🛑 Every window of the piece rendered SQUARE (18/12/2026, operator: « every screen square, nothing cut »): real
/// and pseudo-language texts (+40 %), 1x and 2x, judged by the ONE layout judge. Guard `every_window_judged_square`.
#[test]
fn every_window_of_the_piece_is_square() {
    crate::preview_memory::window_judged_square("Badge", crate::Badge::new, |b| {
        b.set_micro("\u{F036C}".into()); // the microphone GLYPH (Material Design), never a name
        b.set_level(0.6);
        b.set_listening(true);
        b.set_state("Listening… speak now".into());
    }, [0, 0]);
    crate::preview_memory::window_judged_square("Captions", crate::Captions::new, |c| {
        c.set_text("This is what you just said, written live while you speak, in the language of the session.".into());
        c.set_listening(true);
    }, [0, 0]);
}
