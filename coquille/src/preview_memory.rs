//! PREVIEW + MEMORY MEASUREMENT of a piece, WITHOUT a compositor (ignored tests: they install a Slint platform for
//! the whole process, one per run). Test CORE since 28/11/2026 (came from `capture/preview.rs`:
//! the dashboard imported it from the capture piece). Readers: `capture::preview`, `dashboard::tests::preview_and_memory`.
//! - Rendered by Slint's SOFTWARE engine (the same as the shell), PNG written by `png_written.rs`.
//! - PSS read in `/proc/self/smaps_rollup`: before creation, during (component + images + buffer of the
//!   surface's size, which SIMULATES the bridge's wl_shm pool), and 2 s after closing (buffer returned, images emptied).
//! 🛑 The background desktop is SYNTHETIC (computed gradients): never an image of the operator.
//! ⚠️ Not to be confused with `bridge/preview.rs` (PPM image of a component, the bridge's platform, no measurement).

use crate::bridge::clip::{clip_of, visible_box, visible_items};
use crate::bus::names::SMAPS_ROLLUP;
use std::cell::{Cell, RefCell};
use std::path::PathBuf;
use std::rc::Rc;
use std::time::Duration;

use slint::platform::software_renderer::{MinimalSoftwareWindow, PremultipliedRgbaColor, RepaintBufferType};
use slint::platform::{Platform, WindowAdapter, WindowEvent};
use slint::{LogicalPosition, PhysicalSize};

thread_local! {
    static WINDOW: RefCell<Option<Rc<MinimalSoftwareWindow>>> = const { RefCell::new(None) };
    static TIME: Cell<Duration> = const { Cell::new(Duration::ZERO) };
}

struct PlatformPreview;

impl Platform for PlatformPreview {
    fn create_window_adapter(&self) -> Result<Rc<dyn WindowAdapter>, slint::PlatformError> {
        let f = MinimalSoftwareWindow::new(RepaintBufferType::NewBuffer);
        WINDOW.with(|w| *w.borrow_mut() = Some(f.clone()));
        Ok(f)
    }
    fn duration_since_start(&self) -> Duration {
        TIME.with(Cell::get)
    }
}

pub fn installer() {
    let _ = slint::platform::set_platform(Box::new(PlatformPreview));
}

pub fn window() -> Rc<MinimalSoftwareWindow> {
    WINDOW.with(|w| w.borrow_mut().take()).expect("window created by the component")
}

pub fn advance() {
    TIME.with(|t| t.set(t.get() + Duration::from_secs(1)));
    slint::platform::update_timers_and_animations();
}

/// Warms the program up BEFORE a memory measure: one component of the piece created, shown, rendered small, hidden.
/// The engine's first render pays ~13 MB once for the whole program (measured on 28/11), never the piece's. ONE
/// door for every memory bench (guard 90 found the capture and the dashboard copies on 07/12/2026).
pub fn warm<C: slint::ComponentHandle>(new: impl FnOnce() -> Result<C, slint::PlatformError>) {
    let warm = new().unwrap();
    let f = window();
    warm.show().unwrap();
    let mut t = Vec::new();
    render(&f, 64, 64, &mut t);
    warm.hide().unwrap();
}

/// Renders the window into `tampon` (size w × h, reused: it SIMULATES the surface's wl_shm buffer).
pub fn render(f: &MinimalSoftwareWindow, l: u32, h: u32, buffer: &mut Vec<PremultipliedRgbaColor>) {
    f.window().set_size(PhysicalSize::new(l, h));
    advance();
    buffer.resize((l * h) as usize, PremultipliedRgbaColor::default());
    f.request_redraw();
    f.draw_if_needed(|r| {
        r.render(buffer, l as usize);
    });
}

pub fn mouse(f: &MinimalSoftwareWindow, x: f32, y: f32) {
    f.window().dispatch_event(WindowEvent::PointerMoved { position: LogicalPosition::new(x, y) });
}

/// EXACT count of what THIS thread holds (16/12/2026, operator: « zero leak, impossible by design »). Every test
/// program of the coquille counts each block it allocates and frees, per thread (the tests run side by side, each on
/// its own thread; the coquille itself has ONE thread): (blocks, bytes) allocated minus freed. Feature `essais` only:
/// the package keeps glibc's allocator untouched (memory.rs). Const thread-local without a destructor: no allocation
/// and no registration inside the allocator itself.
struct Counting;

thread_local! {
    static HELD: Cell<(i64, i64)> = const { Cell::new((0, 0)) };
}

fn note(blocks: i64, bytes: i64) {
    let _ = HELD.try_with(|h| {
        let (a, b) = h.get();
        h.set((a + blocks, b + bytes));
    });
}

// SAFETY: every call goes to the system allocator unchanged; only a thread-local counter is added.
unsafe impl std::alloc::GlobalAlloc for Counting {
    unsafe fn alloc(&self, l: std::alloc::Layout) -> *mut u8 {
        let p = unsafe { std::alloc::System.alloc(l) };
        if !p.is_null() {
            note(1, l.size() as i64);
        }
        p
    }
    unsafe fn alloc_zeroed(&self, l: std::alloc::Layout) -> *mut u8 {
        let p = unsafe { std::alloc::System.alloc_zeroed(l) };
        if !p.is_null() {
            note(1, l.size() as i64);
        }
        p
    }
    unsafe fn dealloc(&self, p: *mut u8, l: std::alloc::Layout) {
        unsafe { std::alloc::System.dealloc(p, l) };
        note(-1, -(l.size() as i64));
    }
    unsafe fn realloc(&self, p: *mut u8, l: std::alloc::Layout, size: usize) -> *mut u8 {
        let q = unsafe { std::alloc::System.realloc(p, l, size) };
        if !q.is_null() {
            note(0, size as i64 - l.size() as i64);
        }
        q
    }
}

#[global_allocator]
static COUNTING: Counting = Counting;

/// (blocks, bytes) this thread holds now: allocated minus freed since it started.
pub fn held() -> (i64, i64) {
    HELD.with(Cell::get)
}

/// Openings that fill the program's caches once (fonts, glyphs, text layout, translator) before the count.
pub const WARM: usize = 3;
/// Openings judged after the warm-up: each one MUST give back every block it took.
pub const MEASURED: usize = 5;

/// 🛑 EXACT leak judge: `cycle` = one opening and closing. After `WARM` cycles, the blocks AND bytes this thread holds
/// must come back to the same count after EVERY measured cycle, to the block: one byte kept per opening = RED (test
/// `a_leak_of_one_byte_is_seen`). Never a margin: a cache that still grows after the warm-up IS a leak (unbounded).
pub fn without_leak(name: &str, mut cycle: impl FnMut()) {
    for _ in 0..WARM {
        cycle();
    }
    let before = held();
    for k in 1..=MEASURED {
        cycle();
        let now = held();
        assert!(now == before, "LEAK in {name}: after {k} more opening(s), {} block(s) and {} byte(s) still held", now.0 - before.0, now.1 - before.1);
    }
}

/// `without_leak` for one WINDOW of a piece: created, shown, filled by `fill` (what the piece puts in it), rendered at
/// 320 × 240, hidden, emptied like the bridge's `release`, dropped. 🛑 Every component a piece creates
/// (`create_window`, `create_surface`, `add_view`) MUST be judged here under its type name (guard
/// `pieces::tests::every_window_judged_without_leak`).
pub fn window_without_leak<C: slint::ComponentHandle>(name: &str, new: impl Fn() -> Result<C, slint::PlatformError>, fill: impl Fn(&C)) {
    installer();
    without_leak(name, || {
        let ui = new().unwrap();
        let f = window();
        ui.show().unwrap();
        fill(&ui);
        let mut t = Vec::new();
        render(&f, 320, 240, &mut t);
        ui.hide().unwrap();
        render(&f, 1, 1, &mut t);
        drop(t);
        drop(ui);
        drop(f);
    });
}

/// 🛑 RENDER TEST of a component that has no targets (bar, dock, cards, gauge…), ONE door (18/12/2026, operator:
/// « every screen square »): created, shown, filled by `fill`, then judged by `judge_window` (real and pseudo texts,
/// 1x and 2x) at `size`; 0 = the component's OWN preferred size on that axis (a layer surface takes what it asks).
/// Any fault = RED with its variant. 🛑 Every component a piece creates MUST be judged here under its type name, or
/// by `judge_window` with its targets (guard `pieces::tests::every_window_judged_square`).
/// Each variant on its own thread, with its own window (a Slint context lives on one thread): the four drew one after
/// the other, up to 1.9 s for one screen of 1920 by 1080 (23/12/2026).
pub fn window_judged_square<C: slint::ComponentHandle>(name: &str, new: impl Fn() -> Result<C, slint::PlatformError> + Sync, fill: impl Fn(&C) + Sync, size: [u32; 2]) {
    let faults: Vec<_> = std::thread::scope(|s| {
        let running = VARIANTS.map(|v| s.spawn({
            let (new, fill) = (&new, &fill);
            move || variant_judged(name, new, fill, size, v)
        }));
        running.into_iter().flat_map(|r| r.join().expect("a variant judged")).collect()
    });
    assert!(faults.is_empty(), "{name} not square: {faults:#?}");
}

/// One variant of `window_judged_square`: created, shown, filled, sized, judged on this thread.
fn variant_judged<C: slint::ComponentHandle>(name: &str, new: impl Fn() -> Result<C, slint::PlatformError>, fill: impl Fn(&C), size: [u32; 2], variant: (bool, u32)) -> Vec<(String, Fault)> {
    use i_slint_core::layout::Orientation;
    installer();
    let ui = new().unwrap();
    let f = window();
    ui.show().unwrap();
    fill(&ui);
    let preferred = |o| {
        let c = i_slint_core::window::WindowInner::from_pub(ui.window()).component();
        let c = i_slint_core::item_tree::ItemTreeRc::borrow_pin(&c);
        (c.as_ref().layout_info(o).preferred_bounded().ceil() as u32).max(1)
    };
    let size_now = || [(size[0], Orientation::Horizontal), (size[1], Orientation::Vertical)].map(|(v, o)| if v == 0 { preferred(o) } else { v });
    // One painting first, at the size known so far: Slint creates the elements of `for`/`if` only when PAINTING
    // (measured 28/11, notifications' `height_measured`); before it, a preferred size counts the frame alone (a group
    // of cards judged 380×2 on 21/12/2026). The size is read again after it.
    let first = size_now();
    f.set_size(PhysicalSize::new(first[0], first[1]));
    let _ = settled(&f, first[0], first[1]);
    let [l, h] = size_now();
    let faults = judge_variants(&f, l, h, true, name, &Vec::new, &[variant]);
    ui.hide().unwrap();
    faults
}

pub use coquille_files::repo;

/// 🛑 Folder of the proof images of ALL pieces: the `APERCU` variable, ALONE (29/11: 5 different names
/// had grown, one per piece). Absent = no image written. Never another variable name.
pub fn folder() -> Option<PathBuf> {
    std::env::var_os("APERCU").filter(|d| !d.is_empty()).map(PathBuf::from)
}

/// The same folder for a preview asked by hand (ignored tests): `APERCU`, else the working disk; created.
pub fn folder_by_hand() -> String {
    let d = folder().unwrap_or_else(|| "/mnt/r/tmp/apercu".into());
    std::fs::create_dir_all(&d).map(|()| d.display().to_string()).expect("images folder")
}

/// PNG of the render (opaque surface: alpha ignored).
pub fn write(t: &[PremultipliedRgbaColor], l: u32, h: u32, name: &str) -> Option<PathBuf> {
    let d = folder()?;
    let rgb: Vec<u8> = t.iter().flat_map(|p| [p.red, p.green, p.blue]).collect();
    let c = PathBuf::from(d).join(name);
    std::fs::write(&c, crate::png_written::encoder(l, h, &rgb).unwrap()).unwrap();
    Some(c)
}

/// Process PSS in KiB (`smaps_rollup`, kernel ≥ 4.14).
pub fn pss_kib() -> u64 {
    let t = std::fs::read_to_string(SMAPS_ROLLUP).unwrap();
    t.lines().find_map(|l| l.strip_prefix("Pss:")).and_then(|v| v.trim().trim_end_matches("kB").trim().parse().ok()).unwrap()
}

/// SYNTHETIC desktop (RGB): gradient background + a few « windows » (flat colours, title bar, lines of text).
pub fn desktop(l: u32, h: u32) -> Vec<u8> {
    let (l, h) = (l as usize, h as usize);
    let mut v = vec![0u8; l * h * 3];
    let windows = [(l / 10, h / 8, l / 2, h / 2), (l / 2, h / 3, l * 9 / 20, h / 2), (l / 16, h * 2 / 3, l / 3, h / 4)];
    for y in 0..h {
        for x in 0..l {
            let t = y as f32 / h as f32;
            let s = x as f32 / l as f32;
            let mut px = [(40.0 + 50.0 * s) as u8, (36.0 + 30.0 * t) as u8, (70.0 + 60.0 * (1.0 - t)) as u8];
            for (k, &(fx, fy, fl, fh)) in windows.iter().enumerate() {
                if x >= fx && x < fx + fl && y >= fy && y < fy + fh {
                    let dy = y - fy;
                    px = if dy < 28 {
                        [30, 32, 46]
                    } else if dy % 22 < 9 && (x - fx) > 20 && (x - fx) < 20 + (fl - 40) * (3 + (dy / 22 + k) % 5) / 8 {
                        [180, 188, 222]
                    } else {
                        [24 + 4 * k as u8, 26, 38]
                    };
                }
            }
            v[(y * l + x) * 3..(y * l + x) * 3 + 3].copy_from_slice(&px);
        }
    }
    v
}


/// A clickable element seen on a rendered screen: (name, x, y, width, height), as `Targets.note` gives it.
pub type Seen = (String, f32, f32, f32, f32);

/// Side of `ButtonRound` (theme/components.slint, `width: 34px; height: 34px;`): its glyph is judged whole.
/// 🛑 Bound to the component by `round_side_is_the_component_s` (a resized button would escape the judge).
pub const ROUND_SIDE: f32 = 34.0;

/// One layout fault, TYPED (a test prints it with `{:#?}`; no sentence is built: nothing here reaches a screen).
#[derive(Debug, Clone, PartialEq)]
pub enum Fault {
    /// Element outside the window: its name and box (x, y, width, height).
    Outside(String, [f32; 4]),
    /// Two elements over each other, neither holding the other: names and overlap (width, height).
    Overlap(String, String, [f32; 2]),
    /// Round button whose glyph crosses its box: name and the first edge pixel that is not the background.
    Cut(String, [usize; 2]),
    /// A text CUT by its box (no wrap room, no declared elision): the text, the size it needs, the box it got.
    TextCut(String, [f32; 4]),
}

/// A text of a rendered screen: (text, size it NEEDS [width, height], box it GOT [width, height]). `texts` reads it.
/// An elided text (`overflow: elide`) declares its cut: it needs no width.
pub type Written = (String, [f32; 2], [f32; 2]);

/// One rendered screen, as the layout judge reads it.
pub struct Screen<'a> {
    pub seen: &'a [Seen],
    /// The same targets, same order, cut to what their clipping ancestors leave VISIBLE (`clipped_targets`; hidden
    /// entirely = empty box). A target is judged against a drawn leaf by THIS box: « Sound », scrolled under the
    /// « Settings » title of the side list, overlaps nothing on screen (21/12/2026); two targets keep their whole boxes
    /// (a page scrolls: its rows below the window still never overlap each other).
    pub visible: &'a [Seen],
    /// What is DRAWN (the lines of each text, each image: `content`): two of them never share a pixel, even when one
    /// holds the other, where a target (`seen`) may hold what it frames (a field holds its value).
    pub leaves: &'a [Seen],
    pub texts: &'a [Written],
    /// Logical size of the window.
    pub width: u32,
    pub height: u32,
    /// Physical pixels per logical pixel of `render` (1 or 2).
    pub scale: u32,
    /// false = a scrolled page: its height is free.
    pub vertical: bool,
    pub render: &'a [slint::Rgb8Pixel],
}

/// Every visible `Text` of the window's item tree with the size it needs (Slint's own text layout, the one that sizes
/// it) and the box it got. The width it got is what an ancestor that CLIPS (a panel, a list, a sidebar) leaves of it
/// (18/12/2026: the Settings sidebar cut « Mouse and keyboard » in a longer language, its own box wide enough); a
/// text fully outside its clip is hidden, not cut. Only across: a page scrolls up and down.
/// 🛑 Reads i-slint-core INTERNALS of the pinned 1.19.1 (`ItemRc`, `SimpleText`, `ComplexText`, `clips_children`):
/// to re-read at every Slint upgrade, like `Bridge::instantiate`. A text input scrolls: never judged.
pub fn texts(window: &slint::Window) -> Vec<Written> {
    use i_slint_core::item_tree::ItemRc;
    use i_slint_core::items::{ComplexText, Item, SimpleText, TextOverflow, TextWrap};
    use i_slint_core::layout::Orientation;
    let Some(tree) = i_slint_core::window::WindowInner::from_pub(window).try_component() else { return Vec::new() };
    let mut out = Vec::new();
    // Each item with the horizontal span [left, right] (window coordinates) its clipping ancestors leave visible.
    let mut stack = vec![(ItemRc::new(tree, 0), f32::MIN, f32::MAX)];
    while let Some((item, left, right)) = stack.pop() {
        if !item.is_visible() {
            continue;
        }
        let g = item.geometry();
        let x = item.map_to_window(g.origin).x;
        let (cl, cr) = if item.borrow().as_ref().clips_children() { (left.max(x), right.min(x + g.width())) } else { (left, right) };
        let mut child = item.first_child();
        while let Some(c) = child {
            child = c.next_sibling();
            stack.push((c, cl, cr));
        }
        let Some(wa) = item.window_adapter() else { continue };
        let seen = right.min(x + g.width()) - left.max(x);
        if seen <= 0.0 {
            continue;
        }
        let got = [seen.min(g.width()), g.height()];
        if let Some(t) = item.downcast::<SimpleText>() {
            let t = t.as_pin_ref();
            let text = SimpleText::FIELD_OFFSETS.text().apply_pin(t).get();
            let w = t.layout_info(Orientation::Horizontal, -1.0, &wa, &item).preferred;
            let h = t.layout_info(Orientation::Vertical, got[0], &wa, &item).preferred;
            out.push((text.to_string(), [w, h], got));
        } else if let Some(t) = item.downcast::<ComplexText>() {
            let t = t.as_pin_ref();
            let text = ComplexText::FIELD_OFFSETS.text().apply_pin(t).get();
            let elided = ComplexText::FIELD_OFFSETS.overflow().apply_pin(t).get() == TextOverflow::Elide;
            let wraps = ComplexText::FIELD_OFFSETS.wrap().apply_pin(t).get() != TextWrap::NoWrap;
            let info = t.layout_info(Orientation::Horizontal, -1.0, &wa, &item);
            // A wrapping text needs its longest word; a single line its whole width; an elided one nothing.
            let w = if elided { 0.0 } else if wraps { info.min } else { info.preferred };
            let h = if elided { 0.0 } else { t.layout_info(Orientation::Vertical, got[0], &wa, &item).preferred };
            out.push((text.to_string(), [w, h], got));
        }
    }
    out
}

/// The targets of a window cut to what their clipping ancestors leave VISIBLE, same order; a target clipped away entirely
/// (an entry scrolled out of its list) gets an empty box at its place. A `Target` notes its absolute box whatever clips it: the
/// judge saw « Sound », scrolled above Settings' side list, over the « Settings » title it hides under (21/12/2026).
/// A target is found by its element (`bridge::clip`, the walk the click by name reads too).
pub fn clipped_targets(window: &slint::Window, seen: &[Seen]) -> Vec<Seen> {
    let items = visible_items(window);
    seen.iter()
        .map(|(name, x, y, w, h)| {
            let own = [*x, *y, x + w, y + h];
            let [l, t, r, b] = visible_box(clip_of(&items, own), own);
            if r - l > 0.0 && b - t > 0.0 { (name.clone(), l, t, r - l, b - t) } else { (name.clone(), l, t, 0.0, 0.0) }
        })
        .collect()
}

/// Every visible CONTENT element of the window (each text, image and text field), named by its text (an image by
/// `image`), with the box its clipping ancestors leave visible, in window coordinates; an element clipped away entirely
/// (a row scrolled out of its list) is not on screen and is left out. The layout judge reads them beside the targets,
/// so an overlap is seen in EVERY window, never only where a test names its elements (21/12/2026: only Home, Password
/// and Settings named any, two texts over each other passed everywhere else).
/// 🛑 Reads i-slint-core INTERNALS of the pinned 1.19.1, like `texts`: to re-read at every Slint upgrade.
pub fn content(window: &slint::Window) -> Vec<Seen> {
    use i_slint_core::items::{ClippedImage, ComplexText, ImageItem, Item, SimpleText, TextHorizontalAlignment, TextInput, TextVerticalAlignment};
    use i_slint_core::layout::Orientation;
    let mut out = Vec::new();
    for (item, own, clip, _) in visible_items(window).into_iter().filter(|i| i.3) {
        let g = item.geometry();
        // A text is judged by the LINES it draws, never by its element's box: a floating label at the top of a field
        // and the value below it share the field's box, not a pixel (21/12/2026, FieldPwd seen as an overlap).
        let Some(wa) = item.window_adapter() else { continue };
        let lines = |text: String, h: TextHorizontalAlignment, v: TextVerticalAlignment, need: [f32; 2]| {
            (text, line_box(own, need, h, v))
        };
        let (name, drawn) = if let Some(t) = item.downcast::<SimpleText>() {
            let t = t.as_pin_ref();
            let need = [t.layout_info(Orientation::Horizontal, -1.0, &wa, &item).preferred, t.layout_info(Orientation::Vertical, g.width(), &wa, &item).preferred];
            lines(SimpleText::FIELD_OFFSETS.text().apply_pin(t).get().to_string(), SimpleText::FIELD_OFFSETS.horizontal_alignment().apply_pin(t).get(), SimpleText::FIELD_OFFSETS.vertical_alignment().apply_pin(t).get(), need)
        } else if let Some(t) = item.downcast::<ComplexText>() {
            let t = t.as_pin_ref();
            let need = [t.layout_info(Orientation::Horizontal, -1.0, &wa, &item).preferred, t.layout_info(Orientation::Vertical, g.width(), &wa, &item).preferred];
            lines(ComplexText::FIELD_OFFSETS.text().apply_pin(t).get().to_string(), ComplexText::FIELD_OFFSETS.horizontal_alignment().apply_pin(t).get(), ComplexText::FIELD_OFFSETS.vertical_alignment().apply_pin(t).get(), need)
        } else if let Some(t) = item.downcast::<TextInput>() {
            let t = t.as_pin_ref();
            let need = [t.layout_info(Orientation::Horizontal, -1.0, &wa, &item).preferred, t.layout_info(Orientation::Vertical, g.width(), &wa, &item).preferred];
            lines(TextInput::FIELD_OFFSETS.text().apply_pin(t).get().to_string(), TextInput::FIELD_OFFSETS.horizontal_alignment().apply_pin(t).get(), TextInput::FIELD_OFFSETS.vertical_alignment().apply_pin(t).get(), need)
        } else if item.downcast::<ImageItem>().is_some() || item.downcast::<ClippedImage>().is_some() {
            ("image".to_string(), own)
        } else {
            continue;
        };
        let [l, t, r, b] = visible_box(clip, drawn);
        if r - l > 0.5 && b - t > 0.5 && !name.trim().is_empty() {
            out.push((name, l, t, r - l, b - t));
        }
    }
    out
}

/// The box a text's lines take inside its element box `own` ([left, top, right, bottom]): the size it needs (`need`,
/// at most the box) placed by its alignments. A text wider than its box fills it (its cut is `texts`' business).
pub fn line_box(own: [f32; 4], need: [f32; 2], h: i_slint_core::items::TextHorizontalAlignment, v: i_slint_core::items::TextVerticalAlignment) -> [f32; 4] {
    use i_slint_core::items::{TextHorizontalAlignment as H, TextVerticalAlignment as V};
    let (w, ht) = (own[2] - own[0], own[3] - own[1]);
    let (nw, nh) = (need[0].min(w), need[1].min(ht));
    let x = match h {
        H::Center => own[0] + (w - nw) / 2.0,
        H::Right => own[2] - nw,
        _ => own[0],
    };
    let y = match v {
        V::Center => own[1] + (ht - nh) / 2.0,
        V::Bottom => own[3] - nh,
        _ => own[1],
    };
    [x, y, x + nw, y + nh]
}

/// The render of the SETTLED window: every running animation ends first, the user sees the window at rest, never the
/// frame where a value is still sliding (21/12/2026: the field's value judged mid-slide, 4 px over its caption). The
/// window tracks its animations while it renders (`Window::has_active_animations`, public Slint API; the global driver
/// flag is hidden from a render): the clock moves by frames (16 ms) only while one runs, so no longer timer of the
/// piece fires; a window still animating after `SETTLE_FRAMES` (an endless animation) is judged as it is.
pub fn settled(window: &MinimalSoftwareWindow, l: u32, h: u32) -> Vec<slint::Rgb8Pixel> {
    let mut render = render_rgb(window, l, h);
    for _ in 0..SETTLE_FRAMES {
        if !window.window().has_active_animations() {
            break;
        }
        TIME.with(|t| t.set(t.get() + Duration::from_millis(16)));
        slint::platform::update_timers_and_animations();
        render = render_rgb(window, l, h);
    }
    render
}

/// One second of frames: far above the theme's animations (`duration animation`, tokens.txt).
const SETTLE_FRAMES: usize = 60;

/// This thread's Slint translator: the pseudo-language (`on`) or the session's language. Tests run side by side, each
/// on its thread with its own Slint context: the process's language never moves.
pub fn pseudo(on: bool) {
    let session = if on { crate::i18n::pseudo_session() } else { crate::i18n::current() };
    let ctx = i_slint_core::SlintContext::current().expect("a Slint platform on this thread");
    ctx.set_external_translator(Some(Box::new(crate::bridge::Translator(session))));
}

/// 🛑 THE render test of a window, ONE door for every piece (operator 18/12/2026: « nothing cut, anywhere, like the
/// pros »): the window rendered FOUR times, real texts and pseudo-language (40 % longer, Microsoft/Google), at 1x and
/// 2x, each judged by `layout_faults` (texts read by `texts`). `collect` asks the window's targets AFTER its render
/// (the elements of an `if` are born at layout) and returns them. `APERCU=<folder>` ⇒ `<name>-<variant>.ppm`.
/// Returns every fault with its variant; the window is left in English at 1x.
pub fn judge_window(window: &MinimalSoftwareWindow, l: u32, h: u32, vertical: bool, name: &str, collect: &dyn Fn() -> Vec<Seen>) -> Vec<(String, Fault)> {
    judge_variants(window, l, h, vertical, name, collect, &VARIANTS)
}

/// The four renders of `judge_window`: (pseudo-language, scale).
const VARIANTS: [(bool, u32); 4] = [(false, 1), (true, 1), (false, 2), (true, 2)];

/// `judge_window` on the `variants` named.
fn judge_variants(window: &MinimalSoftwareWindow, l: u32, h: u32, vertical: bool, name: &str, collect: &dyn Fn() -> Vec<Seen>, variants: &[(bool, u32)]) -> Vec<(String, Fault)> {
    let mut faults = Vec::new();
    for &(long, scale) in variants {
        pseudo(long);
        window.dispatch_event(WindowEvent::ScaleFactorChanged { scale_factor: scale as f32 });
        window.set_size(PhysicalSize::new(l * scale, h * scale));
        slint::platform::update_timers_and_animations();
        let render = settled(window, l * scale, h * scale);
        let variant = [if long { "pseudo" } else { "real" }, if scale == 2 { "2x" } else { "1x" }].join("-");
        write_ppm(&render, l * scale, h * scale, &[name, "-", &variant, ".ppm"].concat());
        let seen = collect();
        let (visible, leaves) = (clipped_targets(window.window(), &seen), content(window.window()));
        let written = texts(window.window());
        let screen = Screen { seen: &seen, visible: &visible, leaves: &leaves, texts: &written, width: l, height: h, scale, vertical, render: &render };
        let found = layout_faults(&screen);
        // A red names what it saw: every drawn box of the variant (printed by the test harness on failure only).
        if !found.is_empty() {
            eprintln!("{name} {variant}: drawn [name, x, y, width, height] = {leaves:?}");
        }
        faults.extend(found.into_iter().map(|f| (variant.clone(), f)));
    }
    pseudo(false);
    window.dispatch_event(WindowEvent::ScaleFactorChanged { scale_factor: 1.0 });
    window.set_size(PhysicalSize::new(l, h));
    slint::platform::update_timers_and_animations();
    faults
}

/// Software render of a test window, full buffer (same renderer as the bridge). ONE copy for every piece's test.
pub fn render_rgb(window: &MinimalSoftwareWindow, l: u32, h: u32) -> Vec<slint::Rgb8Pixel> {
    window.request_redraw();
    let mut t = vec![slint::Rgb8Pixel { r: 0, g: 0, b: 0 }; (l * h) as usize];
    window.draw_if_needed(|r| {
        r.set_repaint_buffer_type(RepaintBufferType::NewBuffer);
        r.render(&mut t, l as usize);
    });
    t
}

/// PPM of a render in the `APERCU` folder (absent = nothing written). ONE copy for every piece's test. A name drawn again
/// in the same run (one window judged in several states) is numbered: `2-<name>`, never written over (23/12/2026: 4
/// of the dashboard's 5 sections were judged and never seen).
pub fn write_ppm(t: &[slint::Rgb8Pixel], l: u32, h: u32, name: &str) {
    static DRAWN: std::sync::Mutex<std::collections::BTreeMap<String, u32>> = std::sync::Mutex::new(std::collections::BTreeMap::new());
    let Some(d) = folder() else { return };
    let n = *DRAWN.lock().expect("drawn names").entry(name.into()).and_modify(|n| *n += 1).or_insert(1);
    let mut ppm = format!("P6\n{l} {h}\n255\n").into_bytes();
    t.iter().for_each(|p| ppm.extend_from_slice(&[p.r, p.g, p.b]));
    std::fs::write(d.join(if n > 1 { format!("{n}-{name}") } else { name.into() }), ppm).expect("APERCU image");
}

/// 🛑 LAYOUT JUDGE of a rendered screen, ONE copy for every window (18/12/2026, operator: « nothing cut, nothing
/// that is not square, everywhere »). Returns every fault, empty = clean:
/// - an element outside the window (`vertical` = false for a scrolled page: its rows live below the fold);
/// - two elements that OVERLAP without one holding the other (a button over a field, an eye over the text);
/// - a round button whose glyph is CUT (its outer ring is not one flat colour: the glyph crosses its box);
/// - a text that needs more room than its box (no wrap room, no declared elision): cut on screen.
/// Pure on what it is given: the render is the caller's (same software renderer as the bridge).
pub fn layout_faults(s: &Screen) -> Vec<Fault> {
    let (l, h, vertical, k) = (s.width, s.height, s.vertical, s.scale as usize);
    // (element, its visible part, drawn) : a drawn leaf never holds another drawn leaf.
    let seen: Vec<(&Seen, &Seen, bool)> = s.seen.iter().zip(s.visible).map(|(e, v)| (e, v, false)).chain(s.leaves.iter().map(|e| (e, e, true))).collect();
    let (lf, hf) = (l as f32 + 0.5, h as f32 + 0.5);
    let mut faults = Vec::new();
    for ((name, x, y, w, ht), _, _) in &seen {
        if *x < -0.5 || x + w > lf || (vertical && (*y < -0.5 || y + ht > hf)) {
            faults.push(Fault::Outside(name.clone(), [*x, *y, *w, *ht]));
        }
    }
    let holds = |a: &Seen, b: &Seen| a.1 <= b.1 + 0.5 && a.2 <= b.2 + 0.5 && a.1 + a.3 + 0.5 >= b.1 + b.3 && a.2 + a.4 + 0.5 >= b.2 + b.4;
    for (i, &(a, va, drawn_a)) in seen.iter().enumerate() {
        for &(b, vb, drawn_b) in &seen[i + 1..] {
            // A target against a drawn leaf: only what the screen shows of it. Two targets: the same as soon as ONE is shown
            // whole (23/12/2026: Settings' status line against an entry scrolled under the edge of the list above it).
            // Nothing is lost: an overlap lies inside the whole one, so inside their common panel, so it is visible. Both
            // cut (rows of a scrolled page): their whole boxes, an overlap below the fold is still seen.
            let (a, b) = if drawn_a != drawn_b || a == va || b == vb { (va, vb) } else { (a, b) };
            let over_x = (a.1 + a.3).min(b.1 + b.3) - a.1.max(b.1);
            let over_y = (a.2 + a.4).min(b.2 + b.4) - a.2.max(b.2);
            let nested = !(drawn_a && drawn_b) && (holds(a, b) || holds(b, a));
            // An image that covers the whole window IS its background (the frozen screen of the capture): all the
            // rest sits on it. Any smaller image stays judged (a badge on an avatar is an overlap until declared).
            let backdrop = |e: &Seen, drawn: bool| drawn && e.0 == "image" && e.1 <= 0.5 && e.2 <= 0.5 && e.1 + e.3 + 0.5 >= lf - 0.5 && e.2 + e.4 + 0.5 >= hf - 0.5;
            if over_x > 1.0 && over_y > 1.0 && !nested && !backdrop(a, drawn_a) && !backdrop(b, drawn_b) {
                faults.push(Fault::Overlap(a.0.clone(), b.0.clone(), [over_x, over_y]));
            }
        }
    }
    for (name, x, y, w, ht) in s.seen {
        if (w - ROUND_SIDE).abs() > 0.5 || (ht - ROUND_SIDE).abs() > 0.5 || *x < 0.0 || *y < 0.0 || x + w > l as f32 || y + ht > h as f32 {
            continue;
        }
        // The ring in PHYSICAL pixels of the render (scale k).
        let (x0, y0, side) = ((x * k as f32).round() as usize, (y * k as f32).round() as usize, ROUND_SIDE as usize * k);
        let at = |cx: usize, cy: usize| s.render.get(cy * l as usize * k + cx).copied();
        let first = at(x0 + side / 2, y0);
        // Middle half of each side: the corners lie OUTSIDE the round button, where a parent's rounded border may
        // pass (2x: the password field's corner arc in the eye's box corner, glyph whole, seen on the render).
        let ring = (side / 4..side - side / 4).flat_map(|k| [(x0 + k, y0), (x0 + k, y0 + side - 1), (x0, y0 + k), (x0 + side - 1, y0 + k)]);
        if let Some((cx, cy)) = ring.into_iter().find(|&(cx, cy)| at(cx, cy) != first) {
            faults.push(Fault::Cut(name.clone(), [cx, cy]));
        }
    }
    // A text needs more than its box (layout rounding: 1 px of play).
    for (text, need, got) in s.texts {
        if !text.is_empty() && (need[0] > got[0] + 1.0 || need[1] > got[1] + 1.0) {
            faults.push(Fault::TextCut(text.clone(), [need[0], got[0], need[1], got[1]]));
        }
    }
    faults
}

#[cfg(test)]
mod tests {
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
}
