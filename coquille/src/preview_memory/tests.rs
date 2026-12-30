use super::*;

/// A text is judged by the lines it draws (21/12/2026): each alignment places them, and a floating label at the
/// top of a field no longer overlaps the value centred below it, while two values on one line still do.
#[test]
fn a_text_takes_the_box_of_its_lines_never_its_element() {
    use i_slint_core::items::{TextHorizontalAlignment as H, TextVerticalAlignment as V};
    let field = [0.0, 0.0, 200.0, 40.0];
    assert_eq!(line_box(field, [50.0, 10.0], H::Left, V::Top), [0.0, 0.0, 50.0, 10.0]);
    assert_eq!(line_box(field, [50.0, 10.0], H::Center, V::Center), [75.0, 15.0, 125.0, 25.0]);
    assert_eq!(line_box(field, [50.0, 10.0], H::Right, V::Bottom), [150.0, 30.0, 200.0, 40.0]);
    assert_eq!(line_box(field, [500.0, 90.0], H::Center, V::Center), field, "a text wider than its box fills it");
    let as_seen = |n: &str, b: [f32; 4]| (n.to_string(), b[0], b[1], b[2] - b[0], b[3] - b[1]);
    let flat = vec![slint::Rgb8Pixel { r: 0, g: 0, b: 0 }; 200 * 100];
    let judge = |seen: &[Seen]| layout_faults(&Screen { seen: &[], visible: &[], leaves: seen, texts: &[], width: 200, height: 100, scale: 1, vertical: true, render: &flat });
    let label = as_seen("Password", line_box(field, [60.0, 12.0], H::Left, V::Top));
    let value = as_seen("secret", line_box([0.0, 6.0, 200.0, 46.0], [40.0, 17.0], H::Left, V::Center));
    assert!(judge(&[label.clone(), value]).is_empty(), "a floating label over its value is not an overlap");
    let other = as_seen("other", line_box(field, [60.0, 12.0], H::Left, V::Top));
    assert!(matches!(judge(&[label.clone(), other])[..], [Fault::Overlap(..)]), "two texts on the same line overlap");
    let backdrop = as_seen("image", [0.0, 0.0, 200.0, 100.0]);
    assert!(judge(&[backdrop, label.clone()]).is_empty(), "a text sits on the image that is the window's background");
    let picture = as_seen("image", [0.0, 0.0, 120.0, 60.0]);
    assert!(matches!(judge(&[picture, label])[..], [Fault::Overlap(..)]), "a text over a smaller image overlaps");
}

/// The layout judge, each rule seen RED on its own fault and green on a clean screen (18/12/2026).
#[test]
fn layout_judge_sees_each_fault() {
    let bg = slint::Rgb8Pixel { r: 10, g: 10, b: 10 };
    let flat = vec![bg; 200 * 100];
    let s = |n: &str, x: f32, y: f32, w: f32, h: f32| (n.to_string(), x, y, w, h);
    let judge = |seen: &[Seen], texts: &[Written], vertical: bool, render: &[slint::Rgb8Pixel], scale: u32| {
        layout_faults(&Screen { seen, visible: seen, leaves: &[], texts, width: 200, height: 100, scale, vertical, render })
    };
    let clean = [s("field", 10.0, 10.0, 100.0, 40.0), s("eye", 120.0, 13.0, ROUND_SIDE, ROUND_SIDE), s("row", 0.0, 60.0, 200.0, 30.0), s("in row", 5.0, 62.0, 20.0, 20.0)];
    assert_eq!(judge(&clean, &[], true, &flat, 1), Vec::<Fault>::new());
    let out = [s("low", 10.0, 80.0, 20.0, 30.0)];
    assert!(matches!(judge(&out, &[], true, &flat, 1)[..], [Fault::Outside(..)]), "outside below not seen");
    assert!(judge(&out, &[], false, &flat, 1).is_empty(), "a scrolled page judged on its height");
    assert!(matches!(judge(&[s("wide", 190.0, 0.0, 20.0, 10.0)], &[], false, &flat, 1)[..], [Fault::Outside(..)]), "outside right not seen");
    let over = [s("field", 10.0, 10.0, 120.0, 40.0), s("eye", 120.0, 13.0, ROUND_SIDE, ROUND_SIDE)];
    assert!(matches!(judge(&over, &[], true, &flat, 1)[..], [Fault::Overlap(..)]), "overlap not seen");
    let mut cut = flat.clone();
    cut[13 * 200 + 140] = slint::Rgb8Pixel { r: 200, g: 200, b: 200 };
    assert_eq!(judge(&clean, &[], true, &cut, 1), vec![Fault::Cut("eye".into(), [140, 13])], "cut glyph not seen");
    let mut inside = flat.clone();
    inside[30 * 200 + 137] = slint::Rgb8Pixel { r: 200, g: 200, b: 200 };
    assert!(judge(&clean, &[], true, &inside, 1).is_empty(), "a glyph inside its box called cut");
    // At 2x the ring is read in PHYSICAL pixels: the eye at (120, 13) is at (240, 26), 68 px wide.
    let mut big = vec![bg; 400 * 200];
    assert!(judge(&clean, &[], true, &big, 2).is_empty(), "a clean 2x screen judged cut");
    big[26 * 400 + 275] = slint::Rgb8Pixel { r: 200, g: 200, b: 200 };
    assert_eq!(judge(&clean, &[], true, &big, 2), vec![Fault::Cut("eye".into(), [275, 26])], "cut glyph at 2x not seen");
    // A parent's border in a CORNER of the box (outside the round button) is not a cut glyph.
    let mut corner = vec![bg; 400 * 200];
    corner[26 * 400 + 306] = slint::Rgb8Pixel { r: 120, g: 200, b: 250 };
    assert!(judge(&clean, &[], true, &corner, 2).is_empty(), "a parent's border in the box corner called a cut glyph");
    // A text: fits, cut in width, cut in height, elided (needs nothing), empty.
    let w = |t: &str, need: [f32; 2], got: [f32; 2]| (t.to_string(), need, got);
    let fits = [w("Sign in", [60.0, 18.0], [60.5, 18.0]), w("Elided", [0.0, 0.0], [10.0, 18.0]), w("", [50.0, 18.0], [0.0, 0.0])];
    assert!(judge(&[], &fits, true, &flat, 1).is_empty(), "a text that fits called cut");
    assert_eq!(judge(&[], &[w("Restart", [80.0, 18.0], [60.0, 18.0])], true, &flat, 1), vec![Fault::TextCut("Restart".into(), [80.0, 60.0, 18.0, 18.0])], "text cut in width not seen");
    assert!(matches!(judge(&[], &[w("Two lines", [60.0, 36.0], [60.0, 18.0])], true, &flat, 1)[..], [Fault::TextCut(..)]), "text cut in height not seen");
}

/// A text whose own box is wide enough but whose panel CLIPS it is cut (18/12/2026: Settings' sidebar); the
/// same text elided declares its cut. Read on a real Slint tree, not on a given list.
#[test]
fn a_text_clipped_by_its_panel_is_cut() {
    installer();
    use slint::ComponentHandle as _;
    let ui = coquille_probe_ui::ClipProbe::new().unwrap();
    ui.set_label("Mouse and keyboard".into());
    let f = window();
    ui.show().unwrap();
    f.set_size(PhysicalSize::new(100, 40));
    let judge = |f: &MinimalSoftwareWindow| {
        let render = render_rgb(f, 100, 40);
        let written = texts(f.window());
        layout_faults(&Screen { seen: &[], visible: &[], leaves: &[], texts: &written, width: 100, height: 40, scale: 1, vertical: true, render: &render })
    };
    let cut = judge(&f);
    assert!(matches!(&cut[..], [Fault::TextCut(t, [need, got, ..])] if t == "Mouse and keyboard" && *got <= 60.5 && *need > 61.0), "{cut:?}");
    ui.set_elided(true);
    assert!(judge(&f).is_empty(), "an elided text called cut");
    ui.hide().unwrap();
}

/// A target is judged by what its clipping ancestors leave VISIBLE: cut to its panel, an empty box when the panel
/// hides it entirely, kept whole when no element has its box (21/12/2026: « Sound » scrolled above Settings' side list
/// was seen over the « Settings » title).
#[test]
fn a_target_is_cut_to_what_its_panel_shows() {
    installer();
    use slint::ComponentHandle as _;
    let ui = coquille_probe_ui::ClipProbe::new().unwrap();
    let f = window();
    ui.show().unwrap();
    f.set_size(PhysicalSize::new(100, 40));
    let _ = render_rgb(&f, 100, 40);
    let boxes = visible_items(f.window());
    let of = |w: f32| boxes.iter().find(|(_, o, _, _)| (o[2] - o[0] - w).abs() < 0.5).map(|(_, o, _, _)| *o).unwrap();
    let [tl, tt, tr, tb] = of(200.0);
    let [hl, ht, hr, hb] = of(10.0);
    let seen = vec![("wide".to_string(), tl, tt, tr - tl, tb - tt), ("hidden".to_string(), hl, ht, hr - hl, hb - ht), ("free".to_string(), 70.0, 5.0, 20.0, 10.0)];
    let got = clipped_targets(f.window(), &seen);
    assert_eq!(got, vec![("wide".to_string(), tl, tt, 60.0, tb - tt), ("hidden".to_string(), 80.0, ht, 0.0, 0.0), ("free".to_string(), 70.0, 5.0, 20.0, 10.0)]);
    // Judged: the hidden target beside a drawn leaf that bites it overlaps nothing; its whole box would. Shifted
    // by 5 px: a target may FRAME a leaf it holds whole (a field holds its value), never one it only bites.
    let leaf = vec![("leaf".to_string(), hl + 5.0, ht, hr - hl, hb - ht)];
    let judge = |visible: &[Seen]| layout_faults(&Screen { seen: &seen[1..2], visible, leaves: &leaf, texts: &[], width: 100, height: 40, scale: 1, vertical: true, render: &[] });
    assert!(judge(&got[1..2]).is_empty(), "a hidden target judged over what the screen shows");
    assert!(matches!(&judge(&seen[1..2])[..], [Fault::Overlap(..)]), "the whole box is an overlap");
    // Two targets: one whole beside an entry scrolled out = nothing; both cut = their whole boxes, still an overlap.
    let pair = vec![seen[1].clone(), leaf[0].clone()];
    let two = |visible: &[Seen]| layout_faults(&Screen { seen: &pair, visible, leaves: &[], texts: &[], width: 100, height: 40, scale: 1, vertical: false, render: &[] });
    let overlaps = |f: Vec<Fault>| f.iter().filter(|x| matches!(x, Fault::Overlap(..))).count();
    let gone = |s: &Seen| (s.0.clone(), s.1, s.2, 0.0, 0.0);
    assert_eq!(overlaps(two(&[got[1].clone(), pair[1].clone()])), 0, "a status line judged over a hidden entry");
    assert_eq!(overlaps(two(&[pair[0].clone(), gone(&pair[1])])), 0, "the same in the other order");
    assert_eq!(overlaps(two(&[got[1].clone(), gone(&pair[1])])), 1, "two rows below the fold still overlap");
    assert_eq!(overlaps(two(&pair)), 1, "two whole targets still overlap");
    ui.hide().unwrap();
}

/// `window_judged_square` with a 0 size judges at the component's OWN preferred size (18/12/2026: the door was
/// only called from the pieces' crates, its `size == 0` choice blind to the mutation of its own crate).
#[test]
fn a_zero_size_is_the_component_preferred_size() {
    let fill = |ui: &coquille_probe_ui::ClipProbe| {
        ui.set_label("Mouse and keyboard".into());
        ui.set_elided(true);
    };
    window_judged_square("ClipProbe", coquille_probe_ui::ClipProbe::new, fill, [0, 0]);
    window_judged_square("ClipProbe", coquille_probe_ui::ClipProbe::new, fill, [100, 40]);
    let cut = |ui: &coquille_probe_ui::ClipProbe| ui.set_label("Mouse and keyboard".into());
    assert!(std::panic::catch_unwind(|| window_judged_square("ClipProbe", coquille_probe_ui::ClipProbe::new, cut, [100, 40])).is_err(), "a cut text judged square");
}

/// The pseudo-language session of the render tests: every text of the template, long and bracketed, the process's
/// language untouched (18/12/2026).
#[test]
fn the_render_tests_have_the_pseudo_language() {
    let p = crate::i18n::pseudo_session();
    assert_eq!(p.code(), crate::i18n::PSEUDO);
    let shown = p.translate_in(Some("Home"), "Sign in");
    assert!(shown.starts_with('[') && shown.ends_with(']') && shown.chars().count() > "Sign in".len(), "{shown}");
    assert_eq!(crate::i18n::current_code(), "", "the process's language moved");
}

/// 🛑 The icon font gives each glyph ITS width (18/12/2026, operator: « the little eye is cut »): in « Nerd Font »
/// and « Nerd Font Mono » an icon gets ONE letter's advance and Slint clips the rest (the eye drawn by half, seen
/// on the render). « Nerd Font Propo » = same letters, icons at their own width. Same package, no cost.
#[test]
fn the_icon_font_gives_each_glyph_its_width() {
    let t = std::fs::read_to_string(repo().join("coquille/theme/tokens.txt")).expect("tokens.txt");
    let mono = t.lines().find(|l| l.split_whitespace().take(2).eq(["font", "mono"])).expect("font mono token");
    assert!(mono.trim_end().ends_with("Nerd Font Propo"), "icons clipped to one letter's width: {mono}");
}

/// 🛑 `ROUND_SIDE` IS ButtonRound's side: resized in the component, the cut-glyph rule would judge nothing.
#[test]
fn round_side_is_the_component_s() {
    let c = std::fs::read_to_string(repo().join("coquille/theme/components.slint")).expect("components.slint");
    let round = c.split("export component ButtonRound").nth(1).expect("ButtonRound").split("\n}").next().unwrap();
    let side = ROUND_SIDE as u32;
    assert!(round.contains(&format!("<length> side: Theme.dim-{side};")) && round.contains(" width: root.side;") && round.contains(" height: root.side;"), "ButtonRound is no longer {side}×{side}");
}

/// The judge itself, seen RED on a leak of ONE byte per opening and green on a cycle that gives everything back
/// (16/12/2026). Its count is per thread: a block freed by the cycle on this thread cancels its allocation exactly.
#[test]
fn a_leak_of_one_byte_is_seen() {
    without_leak("clean", || drop(std::hint::black_box(vec![0u8; 4096])));
    let leak = std::panic::catch_unwind(|| without_leak("sabotage", || {
        std::mem::forget(std::hint::black_box(Box::new(0u8)));
    }));
    let message = leak.expect_err("a byte kept per opening MUST be red");
    let text = message.downcast_ref::<String>().cloned().unwrap_or_default();
    assert!(text.contains("LEAK in sabotage: after 1 more opening(s), 1 block(s) and 1 byte(s)"), "{text}");
    // A cache that grows ONCE (warm-up) then stops is not a leak.
    let mut cache: Vec<u8> = Vec::new();
    without_leak("cache filled once", || {
        if cache.is_empty() {
            cache.extend_from_slice(&[1; 64]);
        }
    });
}
