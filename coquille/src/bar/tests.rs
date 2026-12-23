use super::*;

#[test]
fn specs_valid_and_opaque() {
    use crate::bridge::spec::Corners;
    assert_eq!(spec().validate(), Ok(()));
    let m = spec_menu(200, 40);
    assert_eq!(m.validate(), Ok(()));
    assert_eq!(m.corners, Corners::Opaques, "square-cornered menu: no transparency");
    assert_eq!(spec_menu(0, 0).height, 1, "never a height 0 (stretched) without top+bottom anchoring");
    assert_eq!(spec_menu(100, 0).adjustment_valid(&spec_menu(300, 80), false), Ok(()), "the menu follows its icon");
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

#[test]
fn height_of_menu() {
    // Read from the constants, never written again: they follow the grid of the theme (21/12/2026, 9 ⇒ 10).
    assert_eq!(height_menu(&[false, true, false], false), 2 * MENU_MARGIN + MENU_LINE + MENU_SEPARATOR + MENU_LINE);
    assert_eq!(height_menu(&[], true), 2 * MENU_MARGIN + MENU_LINE);
    assert_eq!((MENU_MARGIN, MENU_LINE, MENU_SEPARATOR), (6, 28, 10), "the menu's sizes of ui.slint (Theme.dim-*)");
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

use slint::Rgb8Pixel;
use slint::platform::software_renderer::{MinimalSoftwareWindow, RepaintBufferType};
use slint::platform::{Platform, WindowAdapter, WindowEvent};
use std::cell::RefCell;
use std::rc::Rc;

thread_local! {
    /// Last software window created (same principle as `bridge::ShellPlatform::last`).
    static LAST: RefCell<Option<Rc<MinimalSoftwareWindow>>> = const { RefCell::new(None) };
}

struct PlatformTrial;
impl Platform for PlatformTrial {
    fn create_window_adapter(&self) -> Result<Rc<dyn WindowAdapter>, slint::PlatformError> {
        let f = MinimalSoftwareWindow::new(RepaintBufferType::NewBuffer);
        LAST.with(|d| *d.borrow_mut() = Some(f.clone()));
        Ok(f)
    }
}

fn take() -> Rc<MinimalSoftwareWindow> {
    LAST.with(|d| d.borrow_mut().take()).expect("window created by the test platform")
}

/// Renders the window into an RGB buffer (Slint's SOFTWARE rendering, the shell's).
fn render(f: &MinimalSoftwareWindow, l: u32, h: u32) -> Vec<Rgb8Pixel> {
    f.window().set_size(slint::PhysicalSize::new(l, h));
    f.request_redraw();
    let mut t = vec![Rgb8Pixel::new(0, 0, 0); (l * h) as usize];
    f.draw_if_needed(|r| {
        r.render(&mut t, l as usize);
    });
    t
}

fn ppm(path: &std::path::Path, buffer: &[Rgb8Pixel], l: u32, h: u32) {
    let mut o = format!("P6\n{l} {h}\n255\n").into_bytes();
    for p in buffer {
        o.extend_from_slice(&[p.r, p.g, p.b]);
    }
    std::fs::write(path, o).expect("PPM write");
}

fn colors_distinct(t: &[Rgb8Pixel]) -> usize {
    let mut v: Vec<(u8, u8, u8)> = t.iter().map(|p| (p.r, p.g, p.b)).collect();
    v.sort_unstable();
    v.dedup();
    v.len()
}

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
}

#[test]
fn bar_software_rendering() {
    let _ = slint::platform::set_platform(Box::new(PlatformTrial));
    let b = Bar::new().unwrap();
    let fb = take();
    fill_realistic(&b);
    b.show().unwrap();
    let (l, h) = (1920u32, HEIGHT);
    let t = render(&fb, l, h);
    assert!(colors_distinct(&t) > 20, "plain bar: nothing is drawn");

    // Hover on the time: the date in the session's language replaces the time.
    b.window().dispatch_event(WindowEvent::PointerMoved { position: slint::LogicalPosition::new(l as f32 / 2.0, 15.0) });
    let t2 = render(&fb, l, h);
    assert_ne!(t.iter().map(|p| (p.r, p.g, p.b)).collect::<Vec<_>>(), t2.iter().map(|p| (p.r, p.g, p.b)).collect::<Vec<_>>(), "hovering the time changes nothing");

    let m = MenuTray::new().unwrap();
    let fm = take();
    let lines = vec![
        LineMenu { text: "Ouvrir Discord".into(), separator: false, active: true, checked: -1, sub_menu: false },
        LineMenu { text: "".into(), separator: true, active: true, checked: -1, sub_menu: false },
        LineMenu { text: "Mute the microphone".into(), separator: false, active: true, checked: 1, sub_menu: false },
        LineMenu { text: "Mettre en sourdine".into(), separator: false, active: false, checked: 0, sub_menu: false },
        LineMenu { text: "Amis".into(), separator: false, active: true, checked: -1, sub_menu: true },
        LineMenu { text: "".into(), separator: true, active: true, checked: -1, sub_menu: false },
        LineMenu { text: "Quitter Discord".into(), separator: false, active: true, checked: -1, sub_menu: false },
    ];
    let seps: Vec<bool> = lines.iter().map(|l| l.separator).collect();
    m.set_lines(ModelRc::new(VecModel::from(lines)));
    m.show().unwrap();
    m.set_column_checked(true);
    let mh = height_menu(&seps, false);
    let _ = render(&fm, MENU_WIDTH, mh); // size set BEFORE the hover (otherwise no element touched)
    m.window().dispatch_event(WindowEvent::PointerMoved { position: slint::LogicalPosition::new(100.0, 6.0 + 28.0 + 9.0 + 14.0) });
    let tm = render(&fm, MENU_WIDTH, mh);
    assert!(colors_distinct(&tm) > 10, "plain menu: nothing is drawn");

    if let Some(d) = crate::preview_memory::folder() {
        ppm(&d.join("piece-barre.ppm"), &t, l, h);
        ppm(&d.join("piece-barre-date.ppm"), &t2, l, h);
        ppm(&d.join("piece-barre-menu.ppm"), &tm, MENU_WIDTH, mh);
    }
}

/// EXACT leak judge of every window this piece creates (16/12/2026, src/preview_memory.rs): opened and closed
/// again and again, each one gives back every block, to the block. Guard `every_window_judged_without_leak`.
#[test]
fn every_window_of_the_piece_leaks_nothing() {
    crate::preview_memory::window_without_leak("Bar", crate::Bar::new, |_| ());
    crate::preview_memory::window_without_leak("MenuTray", crate::MenuTray::new, |_| ());
}

/// 🛑 Every window of the piece rendered SQUARE (18/12/2026, operator: « every screen square, nothing cut »): real
/// and pseudo-language texts (+40 %), 1x and 2x, judged by the ONE layout judge. Guard `every_window_judged_square`.
#[test]
fn every_window_of_the_piece_is_square() {
    crate::preview_memory::window_judged_square("Bar", crate::Bar::new, fill_realistic, [1920, HEIGHT]);
    crate::preview_memory::window_judged_square("MenuTray", crate::MenuTray::new, |m| {
        let line = |text: &str, checked: i32, sub_menu: bool| LineMenu { text: text.into(), separator: false, active: true, checked, sub_menu };
        m.set_lines(ModelRc::new(VecModel::from(vec![
            line("Show the main window of the application", -1, false),
            LineMenu { separator: true, ..Default::default() },
            line("Start with the session", 1, false),
            line("Do not disturb", 0, false),
            line("Status", -1, true),
            LineMenu { active: false, ..line("Quit", -1, false) },
        ])));
        m.set_back(true);
        m.set_column_checked(true);
    }, [MENU_WIDTH, height_menu(&[false, true, false, false, false, false], true)]);
}
