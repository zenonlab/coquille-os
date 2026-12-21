//! PREVIEW + MEMORY MEASUREMENT scenario of the capture piece (ignored test). Tools: core `preview_memory`.

use std::time::Duration;

use slint::ComponentHandle;

use crate::preview_memory::*;

/// Scenario of the capture piece.
pub fn capture() {
    use super::Capture;
    use super::image::{Rect, dim_inside};
    use slint::{Rgb8Pixel, SharedPixelBuffer};

    /// Sets the fake desktop (dimmed + clear) on the interface, like the piece; returns the clear image (the memory test
    /// drops it itself). ONE copy (guard 90).
    fn set_desktop(ui: &Capture, l: u32, h: u32) -> SharedPixelBuffer<Rgb8Pixel> {
        let rgb = desktop(l, h);
        let mut dark = SharedPixelBuffer::<Rgb8Pixel>::new(l, h);
        dim_inside(&rgb, dark.make_mut_bytes());
        let mut light = SharedPixelBuffer::<Rgb8Pixel>::new(l, h);
        light.make_mut_bytes().copy_from_slice(&rgb);
        drop(rgb);
        ui.set_dark(slint::Image::from_rgb8(dark));
        ui.set_light(slint::Image::from_rgb8(light.clone()));
        light
    }

    installer();
    // ---- Memory, at the size of the 32" screen (2560 × 1440).
    // Slint « warm » first (fonts loaded, like in the shell where the bar draws from startup): without
    // it, « before » would miss ~13 MB paid once for the whole program (measured on 28/11), not by the capture.
    crate::preview_memory::warm(Capture::new);
    crate::memory::release_now();
    let (l, h) = (2560u32, 1440u32);
    let before = pss_kib();
    let during;
    {
        let ui = Capture::new().unwrap();
        let f = window();
        ui.show().unwrap();
        let light = set_desktop(&ui, l, h);
        ui.set_sx(800);
        ui.set_sy(400);
        ui.set_sl(900);
        ui.set_sh(500);
        ui.set_a_salt(true);
        let mut buffer = Vec::new();
        render(&f, l, h, &mut buffer);
        during = pss_kib();
        // Close IN THE piece's ORDER: images emptied (`empty`), frozen image dropped (end of session), then
        // `ctx.hide` = wl_shm buffer returned + `bridge::release`; finally `release_memory`.
        ui.set_dark(slint::Image::default());
        ui.set_light(slint::Image::default());
        ui.set_a_salt(false);
        drop(light);
        drop(buffer);
        crate::bridge::release(&f);
        crate::memory::release_now();
        std::thread::sleep(Duration::from_secs(2));
        let after = pss_kib();
        eprintln!("MEMORY capture (PSS KiB): before {before}, during {during}, 2 s after closing {after} (component kept)");
        assert!(after < before + (during - before) / 10, "memory not given back: before {before}, during {during}, after {after}");
        ui.hide().unwrap();
    }

    // ---- Previews (1280 × 720): drawn area, then hovered window.
    let (l, h) = (1280u32, 720u32);
    let ui = Capture::new().unwrap();
    let f = window();
    ui.show().unwrap();
    set_desktop(&ui, l, h);
    let mut t = Vec::new();
    for (name, mode, r) in [
        ("piece-capture-ecran-fige.png", 0, None),
        ("piece-capture-zone.png", 0, Some(Rect { x: 380, y: 230, l: 520, h: 300 })),
        ("piece-capture-fenetre.png", 1, Some(Rect { x: 640, y: 240, l: 576, h: 360 })),
    ] {
        ui.set_mode(mode);
        ui.set_a_salt(r.is_some());
        if let Some(r) = r {
            ui.set_sx(r.x);
            ui.set_sy(r.y);
            ui.set_sl(r.l);
            ui.set_sh(r.h);
        }
        mouse(&f, 10.0, 700.0);
        render(&f, l, h, &mut t);
        if let Some(c) = write(&t, l, h, name) {
            eprintln!("APERCU {}", c.display());
        }
    }
}
