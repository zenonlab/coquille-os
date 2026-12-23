#[test]
fn compositor_wait_is_the_first_question_to_the_first_answer() {
    let t0 = std::time::Instant::now();
    let ms = std::time::Duration::from_millis;
    let mut w = CompositorWait::default();
    w.answered(t0 + ms(3));
    assert_eq!(w.waited, None, "an answer without a question is no wait");
    w.ask(t0);
    w.ask(t0 + ms(4));
    w.answered(t0 + ms(9));
    assert_eq!(w.waited, Some(ms(9)), "from the FIRST question");
    w.answered(t0 + ms(50));
    assert_eq!(w.waited, Some(ms(9)), "the first answer only");
}

use super::events::size_window;
use super::*;
use std::num::NonZeroU32;

/// The first image counts only once its commit LEFT our socket: `draw_all` flushes the connection itself, a
/// surface that did not commit keeps its state, a failed flush delivers nothing (16/12/2026, route 54: the
/// commit sat unsent behind 490 ms of start work).
#[test]
fn first_image_counts_once_flushed_to_the_compositor() {
    assert_eq!(shown_after_flush(Shown::Nothing, true, true), Shown::Delivered, "committed and flushed");
    assert_eq!(shown_after_flush(Shown::Nothing, true, false), Shown::Nothing, "flush failed: still in our buffer");
    assert_eq!(shown_after_flush(Shown::Nothing, false, true), Shown::Nothing, "nothing committed");
    assert_eq!(shown_after_flush(Shown::Delivered, false, true), Shown::Delivered, "a later turn never goes back");
    let code = concat!(include_str!("mod.rs"), include_str!("drawing.rs"));
    let body = &code[code.find("pub fn draw_all(&mut self)").expect("draw_all")..];
    let body = &body[..body.find("\n    }\n").unwrap()];
    let (flush, marks) = (body.find("self.conn.flush()").expect("draw_all flushes"), body.find("shown_after_flush(").expect("marks"));
    assert!(flush < marks, "marked delivered only after the flush");
    assert!(!code.contains(&["s.presented", " = true"].concat()), "a commit never says delivered by itself");
}

/// A slot number never comes from counting the live surfaces (`Slots::live_mut` gives it): seen red on the walk that
/// killed the shell on 23/12/2026.
#[test]
fn a_slot_is_never_counted() {
    let counted = |code: &str| {
        code.match_indices("surfaces.iter").any(|(i, _)| {
            let walk = &code[i..];
            walk[..walk.find([';', '{']).unwrap_or(walk.len())].contains("enumerate(")
        })
    };
    assert!(counted(&["for (i, s) in self.surfaces.iter_mut()", ".enumerate() {"].concat()), "guard seen red");
    let code = concat!(include_str!("mod.rs"), include_str!("drawing.rs"), include_str!("events.rs"));
    assert!(!counted(code), "bridge: slot number counted on the live surfaces, use live_mut()");
}

/// Slint asks with the component's name as context; the catalogue keys its texts `context\u{4}text`. Seen red on
/// the translator that dropped the context (05/12/2026: every Settings label English in a French session).
#[test]
fn translator_reads_slint_context() {
    use ::tr::Translator as _;
    static FR: [crate::i18n::Compiled; 1] = [crate::i18n::Compiled {
        code: "fr",
        plural: "nplurals=2; plural=(n > 1);",
        entries: &[
            ("Panel\u{4}Sound", &["Son (panneau)"]),
            ("Panel\u{4}Turn on", &["Activer"]),
            ("Panel\u{4}{} file", &["{} fichier", "{} fichiers"]),
            ("Sound", &["Son"]),
        ],
    }];
    let (s, _) = crate::i18n::Session::choose(|k| (k == "LANG").then(|| "fr_FR.UTF-8".to_string()), &FR);
    let t = Translator(Box::leak(Box::new(s)));
    assert_eq!(t.translate("Turn on", Some("Panel")), "Activer", "entry with context only");
    assert_eq!(t.translate("Sound", Some("Panel")), "Son (panneau)", "the context's entry first");
    assert_eq!(t.translate("Sound", Some("Other")), "Son", "unknown context ⇒ entry without context");
    assert_eq!(t.translate("Sound", None), "Son");
    assert_eq!(t.translate("Turn off", Some("Panel")), "Turn off", "missing ⇒ English source");
    assert_eq!(t.ntranslate(3, "{} file", "{} files", Some("Panel")), "{} fichiers");
    assert_eq!(t.ntranslate(1, "{} file", "{} files", Some("Panel")), "{} fichier");
}

#[test]
fn window_size_from_compositor_else_declared() {
    assert_eq!(size_window((None, None), (960, 640)), (960, 640));
    assert_eq!(size_window((NonZeroU32::new(800), NonZeroU32::new(500)), (960, 640)), (800, 500));
    assert_eq!(size_window((NonZeroU32::new(800), None), (960, 640)), (800, 640));
}

#[test]
fn buffer_at_real_screen_size() {
    assert_eq!(size_buffer((1280, 30), 120), (1280, 30));
    assert_eq!(size_buffer((2560, 30), 180), (3840, 45));
    assert_eq!(size_buffer((401, 33), 150), (501, 41)); // 501.25 and 41.25 rounded
    assert_eq!(size_buffer((1, 1), 60), (1, 1)); // never 0
}

#[test]
fn window_always_opaque() {
    let f = SpecWindow::fixed("coquille-reglages", "Réglages", 10, 10);
    assert_eq!(Declaration::Window(f).format(), FormatPixels::Xrgb8888);
}
