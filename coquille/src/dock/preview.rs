//! PREVIEW of the dock WITHOUT a compositor: the real `Dock` component, fed by the real `State` and `to_slint`, rendered by
//! Slint's SOFTWARE engine into a buffer, set on a background and written as PNG by the core's SINGLE encoder
//! (`png_written.rs`, never a copy: guard `pieces::single_copy_in_foundation`). Also checks that hovering a cell does
//! report `hover(true)` through the parent TouchArea (smart hiding's hypothesis).
//!
//! Run (ignored by default: it installs a Slint platform for the whole process):
//!   APERCU=<captures folder> cargo test apercu -- --ignored
//! Images: piece-dock-{epingles,ouverte,plusieurs,survol,clavier,replie}.png (×2, nearest neighbour).

use crate::bus::names::LOUPE;
use std::cell::RefCell;
use std::collections::HashMap;
use std::rc::Rc;

use slint::platform::{WindowAdapter as _, WindowEvent};
use slint::platform::software_renderer::PremultipliedRgbaColor;
use slint::{ComponentHandle, LogicalPosition};

// Platform, CONTROLLED clock (animations taken to their end without waiting) and rendering: CORE `preview_memory`,
// never a copy here (guard 90: the 23-line copy existed before 02/12/2026).
use crate::preview_memory::{window, installer, render};

use super::apps::Index;
use super::state::{State, Window};
use super::{Dock, HEIGHT, HEIGHT_COLLAPSED, MARGIN_BOTTOM, width, to_slint};

/// Sets the dock on a dark background (gradient, numeric values: the real wallpaper is an image of the operator,
/// never opened), anchored at the bottom with its margin, then scales ×2.
fn composer(d: &[PremultipliedRgbaColor], l: u32, h: u32, margin_bottom: u32) -> (u32, u32, Vec<u8>) {
    let (cl, ch) = (l + 96, HEIGHT + MARGIN_BOTTOM + 36);
    let mut rgb = vec![0u8; (cl * ch * 3) as usize];
    for y in 0..ch {
        let t = y as f32 / ch as f32;
        let background = [(52.0 - 22.0 * t) as u8, (58.0 - 26.0 * t) as u8, (84.0 - 36.0 * t) as u8];
        for x in 0..cl {
            let i = ((y * cl + x) * 3) as usize;
            rgb[i..i + 3].copy_from_slice(&background);
        }
    }
    let (ox, oy) = ((cl - l) / 2, ch - margin_bottom - h);
    for y in 0..h {
        for x in 0..l {
            let p = d[(y * l + x) as usize];
            let i = (((oy + y) * cl + ox + x) * 3) as usize;
            let inv = 255 - p.alpha as u16;
            for (k, c) in [p.red, p.green, p.blue].into_iter().enumerate() {
                rgb[i + k] = (rgb[i + k] as u16 * inv / 255) as u8 + c;
            }
        }
    }
    let (gl, gh) = (cl * 2, ch * 2);
    let mut g = vec![0u8; (gl * gh * 3) as usize];
    for y in 0..gh {
        for x in 0..gl {
            let s = (((y / 2) * cl + x / 2) * 3) as usize;
            let i = ((y * gl + x) * 3) as usize;
            g[i..i + 3].copy_from_slice(&rgb[s..s + 3]);
        }
    }
    (gl, gh, g)
}

#[test]
#[ignore]
fn preview() {
    let folder = crate::preview_memory::folder().expect("APERCU = images folder").display().to_string();
    installer();
    let ui = Dock::new().unwrap();
    let f = window();
    ui.show().unwrap();
    let hovers = Rc::new(RefCell::new(Vec::new()));
    let s = hovers.clone();
    ui.on_hover(move |b| s.borrow_mut().push(b));

    let index = Index::load();
    let mut cache = HashMap::new();
    let win = |a: &str, app: &str| Window { address: a.into(), app: app.into(), desktop: "1".into() };
    let mut state = State::new(vec!["thunar".into(), "foot".into(), LOUPE.into()], vec![], |_| true);

    // `survol`: pointer set AFTER the cells are set (a new model recreates the cells, hover included; the real
    // dock updates its model in place).
    let mut write = |name: &str, state: &State, ui: &Dock, collapsed: bool, hover: Option<LogicalPosition>| {
        let cases = state.cases();
        ui.set_cases(slint::ModelRc::new(slint::VecModel::from(to_slint(&cases, &index, &mut cache))));
        ui.set_collapsed(collapsed);
        if let Some(p) = hover {
            f.window().dispatch_event(WindowEvent::PointerMoved { position: p });
        }
        let l = width(&cases);
        let (h, margin) = if collapsed { (HEIGHT_COLLAPSED, 0) } else { (HEIGHT, MARGIN_BOTTOM) };
        let mut d = Vec::new();
        render(&f, l, h, &mut d);
        let (gl, gh, rgb) = composer(&d, l, h, margin);
        let path = format!("{folder}/piece-dock-{name}.png");
        std::fs::write(&path, coquille_foundation::png_written::encoder(gl, gh, &rgb).unwrap()).unwrap();
        eprintln!("{path} ({l}×{h})");
    };

    write("epingles", &state, &ui, false, None);
    state.open(win("a1", "foot"));
    state.activate(Some("a1"));
    write("ouverte", &state, &ui, false, None);
    state.open(win("a2", "foot"));
    state.open(win("a3", "foot"));
    state.open(win("b1", "thunar"));
    state.open(win("c1", "mpv"));
    state.activate(Some("c1"));
    for (i, r) in ["gimp", "firefox"].iter().enumerate() {
        state.open(win(&format!("r{i}"), r));
        state.closed(&format!("r{i}"), |_| true);
    }
    write("plusieurs", &state, &ui, false, None);

    // Hover on the 2nd cell (foot): centre = 11 + 52 + 24, 7 + 24.
    write("survol", &state, &ui, false, Some(LogicalPosition::new(87.0, 31.0)));
    assert_eq!(hovers.borrow().last(), Some(&true), "the parent TouchArea MUST see the hover of a cell");
    f.window().dispatch_event(WindowEvent::PointerExited);
    assert_eq!(hovers.borrow().last(), Some(&false), "pointer leaving MUST report hover(false)");

    ui.set_selection(3);
    write("clavier", &state, &ui, false, None);
    ui.set_selection(-1);
    write("replie", &state, &ui, true, None);
}
