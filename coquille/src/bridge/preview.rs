//! PREVIEW (tests only): renders a piece's Slint component into a PPM image, WITHOUT a compositor, with the SAME
//! software renderer as the bridge. Serves a piece's visual proof (`cargo test apercu -- --ignored`), image
//! then converted to PNG by `magick`.
//! ⚠️ The Slint platform is set ONCE per thread (the bridge's, `ShellPlatform`): never set another one.

use std::cell::RefCell;
use std::io::Write;
use std::rc::Rc;

use slint::platform::WindowAdapter;
use slint::platform::software_renderer::MinimalSoftwareWindow;
use slint::{ComponentHandle, PhysicalSize, Rgb8Pixel};

use super::ShellPlatform;

type Last = Rc<RefCell<Option<Rc<MinimalSoftwareWindow>>>>;

thread_local! {
    static LAST: RefCell<Option<Last>> = const { RefCell::new(None) };
}

fn last() -> Last {
    LAST.with(|d| {
        d.borrow_mut()
            .get_or_insert_with(|| {
                let last: Last = Rc::new(RefCell::new(None));
                slint::platform::set_platform(Box::new(ShellPlatform { last: last.clone() })).expect("Slint platform (one per thread)");
                last
            })
            .clone()
    })
}

/// Creates the component, prepares it (`prepare` sets the properties and returns the wanted size), paints it and writes
/// `path` (binary PPM). Returns the painted size.
pub fn render<C: ComponentHandle>(factory: impl FnOnce() -> Result<C, slint::PlatformError>, prepare: impl FnOnce(&C) -> (u32, u32), path: &str) -> (u32, u32) {
    render_adjusted(factory, prepare, |_| None, path)
}

/// Like `rendre`, then `adjust` (read AFTER a first paint) may ask for another size: a second
/// paint at that size (same path as the bridge: the surface is placed again when the wanted height changes).
pub fn render_adjusted<C: ComponentHandle>(
    factory: impl FnOnce() -> Result<C, slint::PlatformError>,
    prepare: impl FnOnce(&C) -> (u32, u32),
    adjust: impl Fn(&C) -> Option<(u32, u32)>,
    path: &str,
) -> (u32, u32) {
    let d = last();
    let c = factory().expect("composant");
    let window = d.borrow_mut().take().expect("Slint window");
    c.show().expect("show");
    let (mut l, mut h) = prepare(&c);
    let mut pixels;
    loop {
        window.window().set_size(PhysicalSize::new(l, h));
        slint::platform::update_timers_and_animations();
        window.request_redraw();
        pixels = vec![Rgb8Pixel { r: 0, g: 0, b: 0 }; (l * h) as usize];
        let painted = window.draw_if_needed(|r| {
            r.render(&mut pixels, l as usize);
        });
        assert!(painted, "nothing painted");
        match adjust(&c) {
            Some(t) if t != (l, h) => (l, h) = t,
            _ => break,
        }
    }
    let mut f = std::fs::File::create(path).expect("preview file");
    write!(f, "P6\n{l} {h}\n255\n").unwrap();
    let bytes: Vec<u8> = pixels.iter().flat_map(|p| [p.r, p.g, p.b]).collect();
    f.write_all(&bytes).unwrap();
    (l, h)
}
