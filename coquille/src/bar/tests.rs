use super::*;

#[test]
fn bar_opaque() {
    assert_eq!(spec().validate(), Ok(()));
}

#[test]
fn one_bar_per_screen_and_hidden_bars_reused() {
    let e = |v: &[&str]| v.iter().map(|s| s.to_string()).collect::<Vec<_>>();
    let p = |v: &[Option<&str>]| v.iter().map(|o| o.map(String::from)).collect::<Vec<_>>();
    // No named screen: one bar set by the compositor.
    assert_eq!(bring_near(&[], &[]), (vec![], e(&[""])));
    // The screens arrive: the « compositor » bar is freed, one bar per screen.
    assert_eq!(bring_near(&e(&["DP-1", "HDMI-A-1"]), &p(&[Some("")])), (vec![0], e(&["DP-1", "HDMI-A-1"])));
    // Screen removed: its bar alone is freed; nothing to set.
    assert_eq!(bring_near(&e(&["DP-1"]), &p(&[Some("DP-1"), Some("HDMI-A-1")])), (vec![1], vec![]));
    // Plugged again: the screen is missing, a free bar exists (the reuse happens in suivre_ecrans).
    assert_eq!(bring_near(&e(&["DP-1", "HDMI-A-1"]), &p(&[Some("DP-1"), None])), (vec![], e(&["HDMI-A-1"])));
    assert_eq!(output(""), Output::Compositor);
}

/// Paid on 30/12: a screen turned off then on again gave its bar's place to the other one, and the place of « Network » read
/// in one bar was clicked in the other.
#[test]
fn the_first_of_a_name_is_always_on_the_same_screen() {
    assert_eq!(named_in_order(&[Some("Virtual-2"), None, Some("Virtual-1")]), [2, 0]);
    assert_eq!(named_in_order(&[Some("Virtual-1"), Some("Virtual-2")]), [0, 1]);
    assert!(named_in_order(&[None]).is_empty());
}

#[test]
fn wheel_by_notches_and_touchpad_accumulated() {
    assert_eq!(step_wheel(0.0, 15.0), (0.0, 1));
    assert_eq!(step_wheel(0.0, -30.0), (0.0, -2));
    let (r, p) = step_wheel(0.0, 4.0);
    assert_eq!(p, 0);
    let (r, p) = step_wheel(r, 4.0);
    assert_eq!(p, 0);
    let (_, p) = step_wheel(r, 8.0);
    assert_eq!(p, 1, "4 + 4 + 8 = 16: one step");
}

#[test]
fn wired_glyphs_are_the_constants() {
    // Wiring guard: the bar writes no hard-coded glyph, everything comes from icons.rs.
    assert_eq!(sound::StateSound { known: true, percent: 80, mute: false, micro: false, camera: false }.icon(), icons::VOLUME_TOP);
}

// ------------------------------------------------------------ software rendering (visual proof)

use crate::preview_memory::{colors, installer, render_rgb, window, write_ppm};
use slint::platform::WindowEvent;

/// Renders the bar (realistic state) and the tray menu in SOFTWARE rendering; writes PPMs if
/// `APERCU` is set (converted to PNG by `magick`: visual proof). Always: the image is not
/// plain (text and glyphs really drawn).
/// The bar in a REALISTIC state (every icon of the right side, music, tray, recording): ONE copy for the render
/// tests (software rendering below, square judge `every_window_of_the_piece_is_square`).
fn fill_realistic(b: &Bar) {
    b.set_active(2);
    b.set_logo(icons::LOGO.into());
    b.set_hour("14:32".into());
    b.set_date(hour::date_long(5, 28, 11, 2026).into());
    b.set_music_visible(true);
    b.set_music_icon(icons::READING.into());
    b.set_music_title(mpris::truncate("Nujabes — Aruarian Dance", mpris::LENGTH_TITLE).into());
    let icons_tray: Vec<IconTray> = ["discord-tray", "steam_tray_mono"]
        .iter()
        .filter_map(|n| icons::find(&[n.to_string()], None).and_then(|p| icons::load(&p)))
        .map(|image| IconTray { image, name: "".into() })
        .collect();
    b.set_tray(ModelRc::new(VecModel::from(icons_tray)));
    b.set_npd_icon(icons::BELL.into());
    let e = sound::StateSound { known: true, percent: 45, mute: false, micro: true, camera: false };
    b.set_volume_known(true);
    b.set_volume_icon(e.icon().into());
    b.set_volume_text(e.text().into());
    b.set_micro(true);
    b.set_micro_icon(icons::MICRO.into());
    b.set_recording(true);
    b.set_recording_icon(icons::RECORDING.into());
    b.set_camera_icon(icons::CAMERA.into());
    b.set_bt_visible(true);
    b.set_bt_icon(icons::BLUETOOTH_CONNECTED.into());
    b.set_bt_text("1".into());
    b.set_bt_on(true);
    b.set_network_icon(icons::WIFI.into());
    b.set_network_text("62\u{202F}%".into());
    b.set_network_on(true);
    b.set_power_icon(icons::POWER.into());
    b.set_tools_icon(icons::TOOLS.into());
    b.set_window_visible(true);
    b.set_window_name("A long name of application".into());
    b.set_minimize_icon(icons::MINIMIZE.into());
    b.set_maximize_icon(icons::MAXIMIZE.into());
    b.set_restore_icon(icons::RESTORE.into());
    b.set_close_icon(icons::CLOSE.into());
}

#[test]
fn bar_software_rendering() {
    installer();
    let b = Bar::new().unwrap();
    let fb = window();
    fill_realistic(&b);
    b.show().unwrap();
    let (l, h) = (1920u32, HEIGHT);
    fb.set_size(slint::PhysicalSize::new(l, h));
    let t = render_rgb(&fb, l, h);
    assert!(colors(&t) > 20, "plain bar: nothing is drawn");

    // Hover on the time: the date in the session's language replaces the time.
    b.window().dispatch_event(WindowEvent::PointerMoved { position: slint::LogicalPosition::new(l as f32 / 2.0, 15.0) });
    let t2 = render_rgb(&fb, l, h);
    assert_ne!(t.iter().map(|p| (p.r, p.g, p.b)).collect::<Vec<_>>(), t2.iter().map(|p| (p.r, p.g, p.b)).collect::<Vec<_>>(), "hovering the time changes nothing");

    write_ppm(&t, l, h, "piece-barre.ppm");
    write_ppm(&t2, l, h, "piece-barre-date.ppm");
}

/// EXACT leak judge of every window this piece creates (16/12/2026, src/preview_memory.rs): opened and closed
/// again and again, each one gives back every block, to the block. Guard `every_window_judged_without_leak`.
#[test]
fn every_window_of_the_piece_leaks_nothing() {
    crate::preview_memory::window_without_leak("Bar", crate::Bar::new, |_| ());
}

/// 🛑 Every window of the piece rendered SQUARE (18/12/2026, operator: « every screen square, nothing cut »): real
/// and pseudo-language texts (+40 %), 1x and 2x, judged by the ONE layout judge. Guard `every_window_judged_square`.
#[test]
fn every_window_of_the_piece_is_square() {
    crate::preview_memory::window_judged_square("Bar", crate::Bar::new, fill_realistic, [1920, HEIGHT]);
}
