//! WAYLAND BRIDGE: N wlr-layer-shell surfaces drawn by Slint in SOFTWARE RENDERING into wl_shm buffers.
//! Generalises the winning prototype of the bench (proto-slint, 28/11/2026).
//!
//! ⚠️ NEVER plug in a rendering through the graphics card (femtovg, skia-opengl, EGL, Vulkan): ZERO graphics memory, checked
//! by `bench.sh` (no /dev/dri opened). ⚠️ PARTIAL rendering mandatory (`RepaintBufferType::ReusedBuffer`, one buffer
//! per surface): Slint only repaints what changes (the time, a dot, a hovered button).
//! 🔑 A hidden surface has NEITHER Wayland surface NOR buffer: its memory is given back (launcher closed = 0 bytes of pixels).
//! 🔑 Two Wayland ROLES: layer-shell surface (`SpecSurface`: bar, dock...) or NORMAL xdg-toplevel WINDOW
//! (`SpecWindow`: Settings panel), which Hyprland rounds without transparency. Window closed by the user
//! (Super+Q) ⇒ hidden + `Event::WindowClosed` to the owning piece, never the program.

pub mod keyboard;
mod slots;
#[allow(dead_code)] // published contract (see main.rs)
pub mod spec;

use std::cell::RefCell;
use std::rc::Rc;
use std::time::Duration;

use slots::Slots;

use slint::platform::software_renderer::{MinimalSoftwareWindow, PremultipliedRgbaColor, RepaintBufferType, TargetPixel};
use slint::platform::{Platform, PointerEventButton, WindowAdapter, WindowEvent};
use slint::{ComponentHandle, LogicalPosition, PhysicalSize};
use smithay_client_toolkit::{
    compositor::{CompositorHandler, CompositorState, FrameCallbackData},
    dispatch2::Dispatch2,
    output::{OutputHandler, OutputState},
    reexports::{
        calloop::{LoopHandle, RegistrationToken, timer::{TimeoutAction, Timer}},
        client::{
            Connection, QueueHandle, WEnum,
            globals::GlobalList,
            protocol::{wl_keyboard, wl_output, wl_pointer, wl_seat, wl_shm, wl_surface},
        },
    },
    registry::{ProvidesRegistryState, RegistryState},
    registry_handlers,
    seat::{
        Capability, SeatHandler, SeatState,
        pointer::{CursorIcon, PointerEvent, PointerEventKind, PointerHandler, ThemeSpec, ThemedPointer},
    },
    shell::{
        WaylandSurface,
        xdg::{
            XdgShell,
            window::{Window, WindowConfigure, WindowDecorations, WindowHandler},
        },
        wlr_layer::{Anchor, KeyboardInteractivity, Layer, LayerShell, LayerShellHandler, LayerSurface, LayerSurfaceConfigure},
    },
    shm::{Shm, ShmHandler, slot::{Buffer, SlotPool}},
};
// Fractional scale (4K screen at 150 %): protocols already in the tree (wayland-protocols, « staging » feature
// pulled by smithay-client-toolkit): NO extra library.
use smithay_client_toolkit::reexports::protocols::wp::{
    fractional_scale::v1::client::{
        wp_fractional_scale_manager_v1::{self, WpFractionalScaleManagerV1},
        wp_fractional_scale_v1::{self, WpFractionalScaleV1},
    },
    viewporter::client::{
        wp_viewport::{self, WpViewport},
        wp_viewporter::{self, WpViewporter},
    },
};

#[cfg(any(test, feature = "essais"))]
pub mod preview;

use crate::bus::{Address, Event};
use crate::core::App;
use crate::piece::NamePiece;
use keyboard::PlanKeyboard;
use spec::{Keyboard, SurfaceLayer, FormatPixels, Output, SpecWindow, SpecSurface};

/// Pixel d'un tampon wl_shm `ARGB8888`/`XRGB8888` : mot de 32 bits petit-boutiste ⇒ octets B, G, R, A.
/// The alpha of wl_shm is PREMULTIPLIED, exactly like Slint's `PremultipliedRgbaColor`.
#[repr(C)]
#[derive(Clone, Copy)]
struct PixelBgra {
    b: u8,
    g: u8,
    r: u8,
    a: u8,
}

/// One channel of a PREMULTIPLIED colour laid over `dst` (Slint's software engine hands premultiplied colours).
/// ONE formula for the bridge's buffer and every preview of a piece (guard 90 found the copy on 07/12/2026).
pub fn over(dst: u8, src: u8, alpha: u8) -> u8 {
    (dst as u16 * (255 - alpha) as u16 / 255) as u8 + src
}

impl TargetPixel for PixelBgra {
    fn blend(&mut self, c: PremultipliedRgbaColor) {
        self.r = over(self.r, c.red, c.alpha);
        self.g = over(self.g, c.green, c.alpha);
        self.b = over(self.b, c.blue, c.alpha);
        self.a = over(self.a, c.alpha, c.alpha);
    }
    fn from_rgb(r: u8, g: u8, b: u8) -> Self {
        PixelBgra { b, g, r, a: 255 }
    }
    /// TRANSPARENT background: only the pixels the component does not paint stay at 0 (corners of a
    /// `Corners::Rounded` surface). An opaque surface is XRGB8888: the compositor ignores this alpha.
    fn background() -> Self {
        PixelBgra { b: 0, g: 0, r: 0, a: 0 }
    }
}

/// Slint platform: each created component receives a software window that OUR loop paints.
pub struct ShellPlatform {
    pub last: Rc<RefCell<Option<Rc<MinimalSoftwareWindow>>>>,
}

impl Platform for ShellPlatform {
    fn create_window_adapter(&self) -> Result<Rc<dyn WindowAdapter>, slint::PlatformError> {
        let f = MinimalSoftwareWindow::new(RepaintBufferType::ReusedBuffer);
        *self.last.borrow_mut() = Some(f.clone());
        Ok(f)
    }
}

/// Handle of a surface (returned by `Context::create_surface`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
/// (slot, generation): an identifier kept after `destroy` never designates the next surface.
pub struct IdSurface(usize, u32);

#[cfg(test)]
impl IdSurface {
    pub fn for_test(i: usize) -> Self {
        IdSurface(i, 0)
    }
}

/// Surfaces whose handle was dropped this turn: the core destroys them at the end of its turn (`destroy_dropped`).
type Dropped = Rc<RefCell<Vec<IdSurface>>>;

/// 🛑 A piece's WINDOW, the ONLY handle to a component the bridge created (16/12/2026, operator: « zero leak, impossible
/// by design »). It derefs to the component. DROPPING it (`self.ui = None`, a field replaced, the piece dropped) hides
/// the component (Slint holds a shown one) and hands its surface back to the core, which destroys it at the end of the
/// turn and asks for the memory back. So a piece can neither keep a surface after letting go of it, nor destroy it in
/// the wrong order, nor forget to destroy it: there is no other way. Not `Clone` (one owner); `clone_strong` refused
/// by `pieces::no_leak_primitive_in_production`.
pub struct Win<C: ComponentHandle> {
    id: IdSurface,
    component: C,
    dropped: Dropped,
}

impl<C: ComponentHandle> Win<C> {
    pub fn id(&self) -> IdSurface {
        self.id
    }
    /// TESTS: a component wrapped without a bridge (its drop hides it, nothing to destroy).
    #[cfg(any(test, feature = "essais"))]
    pub fn bare(component: C) -> Self {
        Win { id: IdSurface(usize::MAX, 0), component, dropped: Rc::default() }
    }
}

impl<C: ComponentHandle> std::ops::Deref for Win<C> {
    type Target = C;
    fn deref(&self) -> &C {
        &self.component
    }
}

impl<C: ComponentHandle> Drop for Win<C> {
    fn drop(&mut self) {
        let _ = self.component.hide();
        self.dropped.borrow_mut().push(self.id);
    }
}

/// What `add_view` returns: the view's index for `present_view`, and its handle.
pub type ViewMade<C> = Result<(usize, View<C>), String>;

/// Another component of the SAME surface (`Context::add_view`): dropping it hides it; the surface itself goes with its `Win`.
pub struct View<C: ComponentHandle>(C);

impl<C: ComponentHandle> View<C> {
    #[cfg(any(test, feature = "essais"))]
    pub fn bare(component: C) -> Self {
        View(component)
    }
}

impl<C: ComponentHandle> std::ops::Deref for View<C> {
    type Target = C;
    fn deref(&self) -> &C {
        &self.0
    }
}

impl<C: ComponentHandle> Drop for View<C> {
    fn drop(&mut self) {
        let _ = self.0.hide();
    }
}

/// What a piece declared: layer-shell surface or normal window.
enum Declaration {
    SurfaceLayer(SpecSurface),
    Window(SpecWindow),
}

impl Declaration {
    fn name(&self) -> &'static str {
        match self {
            Declaration::SurfaceLayer(s) => s.name,
            Declaration::Window(f) => f.app_id,
        }
    }
    /// 🛑 A normal window is ALWAYS opaque (its corners are rounded by Hyprland, never by our pixels).
    fn format(&self) -> FormatPixels {
        match self {
            Declaration::SurfaceLayer(s) => s.format(),
            Declaration::Window(_) => FormatPixels::Xrgb8888,
        }
    }
}

/// Live Wayland role of a shown surface.
enum Role {
    SurfaceLayer(LayerSurface),
    Window(Window),
}

impl Role {
    fn wl_surface(&self) -> &wl_surface::WlSurface {
        match self {
            Role::SurfaceLayer(c) => c.wl_surface(),
            Role::Window(f) => f.wl_surface(),
        }
    }
    fn commit(&self) {
        match self {
            Role::SurfaceLayer(c) => c.commit(),
            Role::Window(f) => f.commit(),
        }
    }
}

struct SurfaceBridge {
    decl: Declaration,
    /// Piece that created the surface (recipient of `Event::WindowClosed`).
    piece: NamePiece,
    /// PRESENTED window (one of `views` when there are several): the only one drawn and fed with events.
    window: Rc<MinimalSoftwareWindow>,
    /// Every view of the surface (`add_view`), empty when it has only one component.
    views: Vec<Rc<MinimalSoftwareWindow>>,
    layer: Option<Role>,
    pool: Option<SlotPool>,
    buffer: Option<Buffer>,
    /// Size of the BUFFER in screen pixels (= logical × scale).
    width: u32,
    height: u32,
    /// LOGICAL size given by the compositor (`configure`), in screen pixels at 100 %.
    logic: (u32, u32),
    /// Preferred scale of the screen, in 120ths (120 = 100 %, 180 = 150 %), protocol fractional-scale-v1.
    scale: u32,
    /// Scale objects of the shown surface (absent if the compositor does not offer them).
    scale_wl: Option<WpFractionalScaleV1>,
    view: Option<WpViewport>,
    presented: Shown,
    repaint_all: bool,
}

/// Where a surface's first image is. 🛑 `Delivered` ONLY once the commit LEFT our socket (`draw_all` flushes the
/// connection itself), never at the commit alone: a commit sits in the socket buffer until the loop flushes it before
/// sleeping, and the start's blocking work (`after_first_image`, the second wave) ran before that flush, 490 ms with
/// the image held back (measured 16/12/2026 on a VM copy, route 54: start done at +0.83 s, image at +1.57 s).
/// Never the compositor's frame callback either: a screen that is off never answers (route 54 the same day: the
/// first image never announced, the start's memory never given back).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Shown {
    /// Nothing delivered since the surface was (re)created.
    Nothing,
    /// An image committed AND flushed to the compositor.
    Delivered,
}

/// State after `draw_all`: delivered only if this surface committed AND the flush went out. Pure, tested.
fn shown_after_flush(shown: Shown, committed: bool, flushed: bool) -> Shown {
    if committed && flushed { Shown::Delivered } else { shown }
}

/// Size of the buffer for a logical size and a scale in 120ths (rounding of the fractional-scale-v1 protocol:
/// « round(logical × scale / 120) »). PURE function (tested).
fn size_buffer(logic: (u32, u32), scale: u32) -> (u32, u32) {
    let f = |v: u32| ((v as u64 * scale as u64 + 60) / 120).max(1) as u32;
    (f(logic.0), f(logic.1))
}

/// Makes the component of a hidden surface DROP what its elements still hold (images, models emptied by the
/// piece). 🛑 Slint only evaluates the bindings of its elements at rendering: an image replaced by `Image::default()`
/// stays held by the `Image` element until the next rendering, so until the next opening (measured on 28/11,
/// test `capture::tests::preview_and_memory`: 21 MB of frozen screen kept after closing, given back by this rendering).
/// A rendering at 1 × 1 pixel (size reset by the next `configure`, which repaints everything) is enough and costs nothing.
/// ⚠️ The piece MUST empty its images and models BEFORE `ctx.hide`, otherwise this rendering comes first and drops nothing.
pub fn release(f: &MinimalSoftwareWindow) {
    f.window().set_size(PhysicalSize::new(1, 1));
    f.request_redraw();
    let mut pixel = [PixelBgra::background()];
    f.draw_if_needed(|r| {
        r.render(&mut pixel, 1);
    });
}

/// Puts on the layer-shell surface what the declaration makes modifiable (anchor, size, margins, zone, keyboard).
/// Double-buffered in the protocol: counts at the next `commit`. SINGLE source for `montrer` and `adjust`.
fn apply(ls: &LayerSurface, sp: &SpecSurface) {
    let mut a = Anchor::empty();
    if sp.anchor.top {
        a |= Anchor::TOP;
    }
    if sp.anchor.bottom {
        a |= Anchor::BOTTOM;
    }
    if sp.anchor.left {
        a |= Anchor::LEFT;
    }
    if sp.anchor.right {
        a |= Anchor::RIGHT;
    }
    ls.set_anchor(a);
    ls.set_size(sp.width, sp.height);
    let [h, d, b, g] = sp.margins;
    ls.set_margin(h, d, b, g);
    ls.set_exclusive_zone(sp.zone_protocol());
    ls.set_keyboard_interactivity(match sp.keyboard {
        Keyboard::None => KeyboardInteractivity::None,
        Keyboard::Exclusive => KeyboardInteractivity::Exclusive,
        Keyboard::OnDemand => KeyboardInteractivity::OnDemand,
    });
}

/// Hyprland's share of the first image (route 54, 16/12/2026): from our FIRST bufferless commit to the compositor's
/// first `configure`. Measured: drawing 21 ms, first image 1,414 ms after the first wave, the rest waiting for this
/// answer of a Hyprland just started. 🛑 Only the first question and the first answer count (later surfaces are not the
/// start). PURE (tested `compositor_wait_is_the_first_question_to_the_first_answer`).
#[derive(Clone, Copy, Default, Debug, PartialEq)]
pub struct CompositorWait {
    asked: Option<std::time::Instant>,
    pub waited: Option<std::time::Duration>,
}

impl CompositorWait {
    fn ask(&mut self, now: std::time::Instant) {
        if self.asked.is_none() {
            self.asked = Some(now);
        }
    }

    fn answered(&mut self, now: std::time::Instant) {
        if let (Some(a), None) = (self.asked, self.waited) {
            self.waited = Some(now.saturating_duration_since(a));
        }
    }
}

pub struct Bridge {
    pub registry: RegistryState,
    pub seats: SeatState,
    pub exited: OutputState,
    pub shm: Shm,
    compositor: CompositorState,
    layers: LayerShell,
    /// xdg-shell (normal windows). Absent ⇒ the windows are refused by a named message, the layers live.
    xdg: Option<XdgShell>,
    /// Fractional scale + viewport: absent ⇒ the compositor's whole scale (`scale_factor_changed`).
    management_scale: Option<WpFractionalScaleManagerV1>,
    cropper: Option<WpViewporter>,
    conn: Connection,
    qh: QueueHandle<App>,
    event_loop: LoopHandle<'static, App>,
    pointer: Option<ThemedPointer>,
    keyboard: Option<wl_keyboard::WlKeyboard>,
    plan: Option<PlanKeyboard>,
    focus_keyboard: Option<usize>,
    /// (evdev key, timer) of the repetition in progress.
    repetition: Option<(u32, RegistrationToken)>,
    /// (keys per second, delay before repetition in ms) sent by the compositor (`repeat_info`).
    cadence: (i32, i32),
    /// The compositor's first answer, said with the first image (route 54).
    pub wait_compositor: CompositorWait,
    surfaces: Slots<SurfaceBridge>,
    last: Rc<RefCell<Option<Rc<MinimalSoftwareWindow>>>>,
    /// Handles dropped by the pieces this turn (`Win`): destroyed by `destroy_dropped`, the core's end of turn.
    dropped: Dropped,
}

/// Slint's translator: every `@tr` text of every screen asks the ONE catalogue (src/i18n.rs), no copy, no allocation
/// (the table's `&'static str` or the English source is lent as is). Interface: src/slint_tr.rs (our `tr`).
pub struct Translator(pub &'static crate::i18n::Session);

impl ::tr::Translator for Translator {
    // 🛑 The CONTEXT is part of the key (Slint passes the component's name; the catalogue stores `context\u{4}text`):
    // dropping it left every Slint screen in English (05/12/2026). Test `translator_reads_slint_context`.
    fn translate<'a>(&'a self, string: &'a str, context: Option<&'a str>) -> std::borrow::Cow<'a, str> {
        std::borrow::Cow::Borrowed(self.0.translate_in(context, string))
    }
    fn ntranslate<'a>(&'a self, n: u64, singular: &'a str, plural: &'a str, context: Option<&'a str>) -> std::borrow::Cow<'a, str> {
        std::borrow::Cow::Borrowed(self.0.translate_plural_in(context, singular, plural, n))
    }
}

/// Gives Slint's context of this thread its translator, ONCE (the Slint context exists from the platform on; each thread
/// of the tests has its own). Called at EVERY component, the one door of every component, so no screen is ever built
/// without it. 🛑 Never `select_bundled_translation`: Slint's bundling is not used (src/slint_tr.rs).
pub fn translate_l_interface(session: &'static crate::i18n::Session) {
    match i_slint_core::SlintContext::current() {
        Some(ctx) => {
            if ctx.external_translator().is_none() {
                ctx.set_external_translator(Some(Box::new(Translator(session))));
                eprintln!("coquille: interface language: {}", if session.code().is_empty() { "en" } else { session.code() });
            }
        }
        // Fail-loud: a screen built without a context would stay in English with nothing said.
        None => eprintln!("coquille: no Slint context yet, interface left untranslated"),
    }
}

/// The session's language CHANGED live (`i18n::switch`): Slint's translator replaced; `set_external_translator` marks
/// every `@tr` dirty, so every open window repaints in the new language (i-slint-core 1.19.1 context.rs).
pub fn retranslate(session: &'static crate::i18n::Session) {
    match i_slint_core::SlintContext::current() {
        Some(ctx) => {
            ctx.set_external_translator(Some(Box::new(Translator(session))));
            eprintln!("coquille: interface language: {} (changed live)", if session.code().is_empty() { "en" } else { session.code() });
        }
        None => eprintln!("coquille: no Slint context, interface language not changed live"),
    }
}

fn choose_language() {
    translate_l_interface(crate::i18n::current());
}

impl Bridge {
    pub fn new(
        globals: &GlobalList,
        qh: &QueueHandle<App>,
        conn: Connection,
        event_loop: LoopHandle<'static, App>,
        last: Rc<RefCell<Option<Rc<MinimalSoftwareWindow>>>>,
    ) -> Result<Self, String> {
        Ok(Bridge {
            wait_compositor: CompositorWait::default(),
            registry: RegistryState::new(globals),
            seats: SeatState::new(globals, qh),
            exited: OutputState::new(globals, qh),
            shm: Shm::bind(globals, qh).map_err(|e| format!("wl_shm missing: {e}"))?,
            compositor: CompositorState::bind(globals, qh).map_err(|e| format!("wl_compositor missing: {e}"))?,
            layers: LayerShell::bind(globals, qh).map_err(|e| format!("wlr-layer-shell missing: {e}"))?,
            xdg: XdgShell::bind(globals, qh).ok(),
            management_scale: globals.bind(qh, 1..=1, WithoutEvent).ok(),
            cropper: globals.bind(qh, 1..=1, WithoutEvent).ok(),
            conn,
            qh: qh.clone(),
            event_loop,
            pointer: None,
            keyboard: None,
            plan: None,
            focus_keyboard: None,
            repetition: None,
            cadence: (25, 600),
            surfaces: Slots::default(),
            last,
            dropped: Rc::default(),
        })
    }

    pub fn create<C: ComponentHandle>(
        &mut self,
        spec: SpecSurface,
        piece: NamePiece,
        factory: impl FnOnce() -> Result<C, slint::PlatformError>,
    ) -> Result<Win<C>, String> {
        spec.validate()?;
        self.save(Declaration::SurfaceLayer(spec), piece, factory)
    }

    /// NORMAL window (xdg-toplevel), hidden at creation like a surface.
    pub fn create_window<C: ComponentHandle>(
        &mut self,
        spec: SpecWindow,
        piece: NamePiece,
        factory: impl FnOnce() -> Result<C, slint::PlatformError>,
    ) -> Result<Win<C>, String> {
        spec.validate()?;
        if self.xdg.is_none() {
            return Err(format!("window '{}': xdg-shell missing from the compositor", spec.app_id));
        }
        self.save(Declaration::Window(spec), piece, factory)
    }

    fn save<C: ComponentHandle>(
        &mut self,
        decl: Declaration,
        piece: NamePiece,
        factory: impl FnOnce() -> Result<C, slint::PlatformError>,
    ) -> Result<Win<C>, String> {
        let (component, window) = self.instantiate_component(decl.name(), factory)?;
        let (i, g) = self.surfaces.insert(SurfaceBridge {
            decl,
            piece,
            window,
            views: Vec::new(),
            layer: None,
            pool: None,
            buffer: None,
            width: 0,
            height: 0,
            logic: (0, 0),
            scale: 120,
            scale_wl: None,
            view: None,
            presented: Shown::Nothing,
            repaint_all: true,
        });
        Ok(Win { id: IdSurface(i, g), component, dropped: self.dropped.clone() })
    }

    /// Builds a component and takes the software window `ShellPlatform` gave it (single copy for surfaces and views).
    fn instantiate_component<C: ComponentHandle>(
        &self,
        name: &str,
        factory: impl FnOnce() -> Result<C, slint::PlatformError>,
    ) -> Result<(C, Rc<MinimalSoftwareWindow>), String> {
        choose_language();
        let component = factory().map_err(|e| format!("component of « {name} »: {e}"))?;
        let window = self
            .last
            .borrow_mut()
            .take()
            .ok_or_else(|| format!("'{name}': no Slint window created by the factory"))?;
        component.show().map_err(|e| format!("« {name} »: {e}"))?;
        Ok((component, window))
    }

    /// Adds a VIEW to a surface: another Slint component that the SAME Wayland surface can present instead of the
    /// first one (Settings: one compiled window per page group, so a page edit recompiles one small crate; Slint
    /// 1.19.1 cannot embed a compiled component into another). Returns its index for `present_view` (0 = the
    /// component of the creation). Unknown surface ⇒ named refusal.
    pub fn add_view<C: ComponentHandle>(
        &mut self,
        id: IdSurface,
        factory: impl FnOnce() -> Result<C, slint::PlatformError>,
    ) -> ViewMade<C> {
        let name = self.surfaces.get(id.0, id.1).ok_or("surface inconnue")?.decl.name().to_string();
        let (component, window) = self.instantiate_component(&name, factory)?;
        let s = self.surfaces.get_mut(id.0, id.1).ok_or("surface inconnue")?;
        if s.views.is_empty() {
            s.views.push(s.window.clone());
        }
        // A view not presented holds nothing drawn (same contract as a hidden surface).
        release(&window);
        s.views.push(window);
        Ok((s.views.len() - 1, View(component)))
    }

    /// PRESENTS view `k` in the surface: it receives size, scale, keyboard focus and every event; the view
    /// left drops what it drew (`release`). Already presented or unknown ⇒ nothing.
    pub fn present_view(&mut self, id: IdSurface, k: usize) {
        let focused = self.focus_keyboard == Some(id.0);
        let Some(s) = self.surfaces.get_mut(id.0, id.1) else { return };
        let Some(new) = s.views.get(k).cloned() else { return };
        if Rc::ptr_eq(&new, &s.window) {
            return;
        }
        let old = std::mem::replace(&mut s.window, new);
        if s.layer.is_some() {
            let w = s.window.window();
            w.dispatch_event(WindowEvent::ScaleFactorChanged { scale_factor: old.window().scale_factor() });
            w.set_size(PhysicalSize::new(s.width.max(1), s.height.max(1)));
            s.window.request_redraw();
            s.repaint_all = true;
        }
        if focused {
            old.window().dispatch_event(WindowEvent::WindowActiveChanged(false));
            s.window.window().dispatch_event(WindowEvent::WindowActiveChanged(true));
        }
        release(&old);
    }

    pub fn show(&mut self, id: IdSurface) -> Result<(), String> {
        let s = self.surfaces.get(id.0, id.1).ok_or("surface inconnue")?;
        if s.layer.is_some() {
            return Ok(());
        }
        let sp = match &s.decl {
            Declaration::SurfaceLayer(sp) => sp,
            Declaration::Window(f) => {
                let f = f.clone();
                return self.show_window(id, f);
            }
        };
        let output = match &sp.output {
            Output::Compositor => None,
            Output::Named(n) => {
                let o = self.exited.outputs().find(|o| self.exited.info(o).and_then(|i| i.name).as_deref() == Some(n.as_str()));
                if o.is_none() {
                    eprintln!("coquille: screen « {n} » missing, the compositor chooses");
                }
                o
            }
        };
        let s = &mut self.surfaces[id.0];
        let Declaration::SurfaceLayer(sp) = &s.decl else { return Ok(()) };
        let layer = match sp.layer {
            SurfaceLayer::Background => Layer::Background,
            SurfaceLayer::Bottom => Layer::Bottom,
            SurfaceLayer::Top => Layer::Top,
            SurfaceLayer::Superposition => Layer::Overlay,
        };
        let surface = self.compositor.create_surface(&self.qh);
        (s.scale_wl, s.view) = dress(self.management_scale.as_ref(), self.cropper.as_ref(), &surface, &self.qh);
        let ls = self.layers.create_layer_surface(&self.qh, surface, layer, Some(sp.name), output.as_ref());
        apply(&ls, sp);
        // First commit WITHOUT buffer: the compositor answers with `configure` (size), then we paint.
        self.wait_compositor.ask(std::time::Instant::now());
        ls.commit();
        s.layer = Some(Role::SurfaceLayer(ls));
        s.presented = Shown::Nothing;
        Ok(())
    }

    fn show_window(&mut self, id: IdSurface, f: SpecWindow) -> Result<(), String> {
        let xdg = self.xdg.as_ref().ok_or_else(|| format!("window '{}': xdg-shell missing", f.app_id))?;
        let surface = self.compositor.create_surface(&self.qh);
        let habits = dress(self.management_scale.as_ref(), self.cropper.as_ref(), &surface, &self.qh);
        // No negotiated decoration: Hyprland draws border and rounding of ANY window (zero cost).
        let w = xdg.create_window(surface, WindowDecorations::None, &self.qh);
        w.set_title(f.title);
        w.set_app_id(f.app_id);
        // FIXED size (min = max): Hyprland makes a window that cannot change size floating.
        // `size_by_rule`: no bound, the `size` rule of hyprland.lua decides (configure ⇒ `size_window`).
        if !f.size_by_rule {
            w.set_min_size(Some((f.width, f.height)));
            w.set_max_size(Some((f.width, f.height)));
        }
        // First commit WITHOUT buffer: the compositor answers with `configure`, then we paint.
        self.wait_compositor.ask(std::time::Instant::now());
        w.commit();
        let s = &mut self.surfaces[id.0];
        (s.scale_wl, s.view) = habits;
        s.layer = Some(Role::Window(w));
        s.presented = Shown::Nothing;
        Ok(())
    }

    /// SINGLE DOOR (`Context::adjust`): `f` modifies a copy, `SpecSurface::adjustment_valid` decides (name,
    /// layer, corners never; screen only when hidden). Identical ⇒ nothing (no commit). Visible ⇒ `apply` + commit:
    /// the compositor sends `configure` back and `setup` creates the buffer at the new size (repainted whole).
    /// Hidden ⇒ will count at the next `montrer`.
    pub fn adjust(&mut self, id: IdSurface, f: impl FnOnce(&mut SpecSurface)) -> Result<(), String> {
        let s = self.surfaces.get_mut(id.0, id.1).ok_or("surface inconnue")?;
        let visible = s.layer.is_some();
        let Declaration::SurfaceLayer(sp) = &mut s.decl else {
            return Err(format!("'{}' is a normal window: its size is the compositor's", s.decl.name()));
        };
        let mut n = sp.clone();
        f(&mut n);
        sp.adjustment_valid(&n, visible)?;
        if n == *sp {
            return Ok(());
        }
        *sp = n;
        if let Some(Role::SurfaceLayer(ls)) = &s.layer {
            apply(ls, sp);
            ls.commit();
        }
        Ok(())
    }

    pub fn hide(&mut self, id: IdSurface) {
        if let Some(s) = self.surfaces.get_mut(id.0, id.1) {
            // Scale objects destroyed BEFORE the surface (protocol: otherwise fatal error of the compositor).
            if let Some(e) = s.scale_wl.take() {
                e.destroy();
            }
            if let Some(v) = s.view.take() {
                v.destroy();
            }
            s.layer = None;
            s.buffer = None;
            s.pool = None;
            s.width = 0;
            s.height = 0;
            s.logic = (0, 0);
            release(&s.window);
            if self.focus_keyboard == Some(id.0) {
                self.focus_keyboard = None;
                s.window.window().dispatch_event(WindowEvent::WindowActiveChanged(false));
            }
        }
        self.stop_repetition();
    }

    /// 🛑 The core's END OF TURN (before drawing): destroys every surface whose `Win` a piece dropped this turn. The ONE
    /// way a surface dies: a piece only lets go of its handle (16/12/2026).
    pub fn destroy_dropped(&mut self) {
        let ids: Vec<IdSurface> = self.dropped.borrow_mut().drain(..).collect();
        for id in ids {
            self.destroy(id);
        }
    }

    /// DESTROYS the surface: hidden (buffers given back), Slint window removed from display then dropped, slot
    /// freed for the next creation. Reached ONLY from `destroy_dropped`: the piece has already dropped its `Win` (the
    /// component, hidden by that drop). 🛑 `hide()` MANDATORY: Slint keeps a strong reference to a shown component
    /// (`show`), without it nothing would be given back. Stale identifier ⇒ nothing.
    fn destroy(&mut self, id: IdSurface) {
        self.hide(id);
        if let Some(s) = self.surfaces.remove(id.0, id.1) {
            let mut all = s.views.clone();
            if all.is_empty() {
                all.push(s.window.clone());
            }
            for w in &all {
                if let Err(e) = w.window().hide() {
                    eprintln!("coquille: « {} »: {e}", s.decl.name());
                }
            }
        }
        // 🛑 MANDATORY: without a give-back, the freed pages STAY in the process (measured on 29/11: rest 3,364 KiB,
        // 4,028 after one closing, 6,368 after the second). The piece has ALREADY dropped its component (contract).
        // This only ASKS: the core loop gives back when it goes to sleep, after the frees Slint still does in this turn
        // (src/memory.rs, 15/12/2026).
        crate::memory::release_memory();
    }

    /// ACTIVATES the point (x, y) of a VISIBLE surface by events injected into ITS Slint window (AT-SPI
    /// `DoAction`): the user's mouse does not move. 🛑 Never ydotool nor the Wayland pointer here.
    /// True ONLY if an element TOOK the press and released it (`WindowEventDispatchResult::Accepted`, Slint):
    /// never « done » on a click that fell into the void (the client retries). The hover is given back afterwards
    /// (`PointerExited`): the real pointer takes it back at its next move.
    pub fn activate(&self, id: IdSurface, x: f32, y: f32) -> bool {
        let Some(s) = self.surfaces.get(id.0, id.1).filter(|s| s.layer.is_some()) else { return false };
        let w = s.window.window();
        let position = LogicalPosition::new(x, y);
        let taken = |e| matches!(w.dispatch_event_with_result(e), Ok(slint::platform::WindowEventDispatchResult::Accepted));
        let _ = taken(WindowEvent::PointerMoved { position });
        let press = taken(WindowEvent::PointerPressed { position, button: PointerEventButton::Left });
        let released = taken(WindowEvent::PointerReleased { position, button: PointerEventButton::Left });
        let _ = taken(WindowEvent::PointerExited);
        press && released
    }

    /// REPLACES the text of the field that has the surface's focus (the click of `activer` gave it to it): Ctrl+A then the
    /// text, as events injected INTO the window (AT-SPI `SetTextContents`). 🛑 Never through wtype nor a virtual
    /// keyboard: it would be the USER's keyboard (a single seat), their letters would go into THEIR window.
    /// True = the text was taken (or the field emptied if `texte` is empty).
    pub fn write(&self, id: IdSurface, text: &str) -> bool {
        use slint::platform::Key;
        let Some(s) = self.surfaces.get(id.0, id.1).filter(|s| s.layer.is_some()) else { return false };
        let w = s.window.window();
        let taken = |e| matches!(w.dispatch_event_with_result(e), Ok(slint::platform::WindowEventDispatchResult::Accepted));
        let key = |t: slint::SharedString| {
            let p = taken(WindowEvent::KeyPressed { text: t.clone() });
            let _ = taken(WindowEvent::KeyReleased { text: t });
            p
        };
        let ctrl: slint::SharedString = Key::Control.into();
        let _ = taken(WindowEvent::KeyPressed { text: ctrl.clone() });
        let _ = key("a".into());
        let _ = taken(WindowEvent::KeyReleased { text: ctrl });
        if text.is_empty() { key(Key::Backspace.into()) } else { key(text.into()) }
    }

    /// Instantiates the rows of the lists (`for`, `if`) of each visible surface, EXACTLY as Slint does before
    /// looking for the element under a click (`WindowInner::process_mouse_input` ⇒ `ensure_tree_instantiated`, i-slint-core
    /// 1.19.1 window.rs, read on 04/12). 🛑 MANDATORY before any collection of the targets: without it, a list filled just
    /// before (Storage: « Free up space » rows) is not instantiated yet, the collection sees the OLD
    /// layout, then the click instantiates the rows and lands on one of them (04/12: « Automatic cleanup » asked,
    /// « Clean: Trash » executed). Internal API of the PINNED version (=1.19.1, Cargo.toml): to read again at each
    /// Slint upgrade.
    pub fn instantiate(&self) {
        for s in self.surfaces.iter().filter(|s| s.layer.is_some()) {
            i_slint_core::window::WindowInner::from_pub(s.window.window()).ensure_tree_instantiated();
        }
    }

    /// LOGICAL height of a visible surface (element outside the visible area ⇒ scroll before the click).
    pub fn height(&self, id: IdSurface) -> Option<f32> {
        let s = self.surfaces.get(id.0, id.1).filter(|s| s.layer.is_some())?;
        let w = s.window.window();
        Some(w.size().to_logical(w.scale_factor()).height)
    }

    /// Wheel at the point (x, y) of the surface, `dy` logical pixels (like the user). True = an element took it.
    pub fn scroll(&self, id: IdSurface, x: f32, y: f32, dy: f32) -> bool {
        let Some(s) = self.surfaces.get(id.0, id.1).filter(|s| s.layer.is_some()) else { return false };
        let w = s.window.window();
        let position = LogicalPosition::new(x, y);
        let _ = w.dispatch_event_with_result(WindowEvent::PointerMoved { position });
        // 🛑 INSTANT scrolling, for the time of this event only. Slint 1.19 animates the wheel without phase (physical
        // simulation, i-slint-core items/flickable.rs, « smooth scrolling »): the collection that followed read the page IN
        // MOTION and the click landed beside (route 56: « Apply » collected at y 802, seen at 353; 02/12). Slint's
        // « reduced motion » path goes straight to the goal (`ScrollBehavior::Instant`). The USER's wheel keeps
        // its animation: the preference is reset at once. DO NOT remove: every click by name out of view depends on it.
        use i_slint_core::MotionPreference as M;
        let before = i_slint_core::with_existing_context(|c| {
            let a = c.motion_preference();
            c.set_motion_preference(M::Reduced);
            a
        })
        .ok();
        let taken = matches!(
            w.dispatch_event_with_result(WindowEvent::PointerScrolled { position, delta_x: 0.0, delta_y: dy }),
            Ok(slint::platform::WindowEventDispatchResult::Accepted)
        );
        if let Some(a) = before {
            let _ = i_slint_core::with_existing_context(|c| c.set_motion_preference(a));
        }
        let _ = w.dispatch_event_with_result(WindowEvent::PointerExited);
        taken
    }

    #[allow(dead_code)] // contract published through Contexte::visible
    pub fn visible(&self, id: IdSurface) -> bool {
        self.surfaces.get(id.0, id.1).is_some_and(|s| s.layer.is_some())
    }

    #[allow(dead_code)] // contract published through Contexte::ecrans
    pub fn screens(&self) -> Vec<String> {
        self.exited.outputs().filter_map(|o| self.exited.info(&o).and_then(|i| i.name)).collect()
    }

    /// True when all VISIBLE surfaces have delivered at least one image (bench marker).
    pub fn all_presented(&self) -> bool {
        let mut visible_items = self.surfaces.iter().filter(|s| s.layer.is_some()).peekable();
        visible_items.peek().is_some() && visible_items.all(|s| s.presented == Shown::Delivered)
    }

    /// At least one layer surface exists (the first start wave shows something: `core::second_wave_due`).
    pub fn any_visible(&self) -> bool {
        self.surfaces.iter().any(|s| s.layer.is_some())
    }

    fn index(&self, ws: &wl_surface::WlSurface) -> Option<usize> {
        self.surfaces.position(|s| s.layer.as_ref().is_some_and(|c| c.wl_surface() == ws))
    }

    /// LOGICAL size received from the compositor (or scale changed) ⇒ buffer at the REAL size of the screen.
    /// 🛑 The buffer is `size_buffer(logical, scale)` pixels and the viewport (`wp_viewport`) puts it onto the logical
    /// size: at 150 %, the text is drawn by Slint at 150 %, SHARP (without it, Hyprland enlarges an image at 100 %:
    /// blurry). Without viewport, only a WHOLE scale is possible (`set_buffer_scale`). Scale 100 %: nothing
    /// changes, not one byte more.
    fn setup(&mut self, i: usize, width: u32, height: u32) {
        let shm = &self.shm;
        let s = &mut self.surfaces[i];
        let width = if width == 0 { s.logic.0.max(1) } else { width };
        if width == 0 || height == 0 {
            return;
        }
        let whole = s.scale % 120 == 0;
        let scale = if s.view.is_some() || whole { s.scale } else { 120 };
        let (lt, ht) = size_buffer((width, height), scale);
        if s.buffer.is_some() && (width, height) == s.logic && (lt, ht) == (s.width, s.height) {
            return;
        }
        let layer = s.layer.as_ref().map(|c| c.wl_surface().clone());
        if let (Some(v), Some(_)) = (&s.view, &layer) {
            v.set_destination(width as i32, height as i32);
        } else if let Some(ws) = &layer {
            ws.set_buffer_scale((scale / 120) as i32);
        }
        s.logic = (width, height);
        s.window.window().dispatch_event(WindowEvent::ScaleFactorChanged { scale_factor: scale as f32 / 120.0 });
        let (width, height) = (lt, ht);
        let bytes = width as usize * height as usize * 4;
        let pool = match s.pool.as_mut() {
            Some(p) => p,
            None => match SlotPool::new(bytes, shm) {
                Ok(p) => s.pool.insert(p),
                Err(e) => {
                    eprintln!("coquille: wl_shm pool of « {} » refused: {e}", s.decl.name());
                    return;
                }
            },
        };
        let format = match s.decl.format() {
            FormatPixels::Xrgb8888 => wl_shm::Format::Xrgb8888,
            FormatPixels::Argb8888 => wl_shm::Format::Argb8888,
        };
        match pool.create_buffer(width as i32, height as i32, width as i32 * 4, format) {
            Ok((t, _)) => {
                s.buffer = Some(t);
                s.width = width;
                s.height = height;
                s.repaint_all = true;
                s.window.window().set_size(PhysicalSize::new(width, height));
                s.window.request_redraw();
            }
            Err(e) => eprintln!("coquille: buffer of « {} » refused: {e}", s.decl.name()),
        }
    }

    /// Paints each visible surface IF Slint has something to repaint AND if the compositor gave back its buffer
    /// (buffer still held ⇒ we wait for `wl_buffer.release`, a Wayland event that wakes the loop).
    pub fn draw_all(&mut self) {
        let mut committed: Vec<usize> = Vec::new();
        for (i, s) in self.surfaces.iter_mut().enumerate() {
            let (Some(layer), Some(buffer), Some(pool)) = (s.layer.as_ref(), s.buffer.as_ref(), s.pool.as_mut()) else { continue };
            let Some(bytes) = buffer.canvas(pool) else { continue };
            // SAFETY: PixelBgra is repr(C) of 4 bytes with alignment 1; the length is a multiple of 4.
            let pixels: &mut [PixelBgra] = unsafe { std::slice::from_raw_parts_mut(bytes.as_mut_ptr().cast(), bytes.len() / 4) };
            let width = s.width as usize;
            let all = s.repaint_all;
            let mut zone = None;
            s.window.draw_if_needed(|r| {
                if all {
                    // New (empty) buffer: changing the kind twice empties the partial rendering cache ⇒ full image.
                    r.set_repaint_buffer_type(RepaintBufferType::NewBuffer);
                    r.set_repaint_buffer_type(RepaintBufferType::ReusedBuffer);
                }
                zone = Some(r.render(pixels, width));
            });
            let Some(zone) = zone else { continue };
            s.repaint_all = false;
            let ws = layer.wl_surface();
            let o = zone.bounding_box_origin();
            let t = zone.bounding_box_size();
            if t.width > 0 && t.height > 0 {
                ws.damage_buffer(o.x, o.y, t.width as i32, t.height as i32);
            }
            // Slint animation in progress: we ask the compositor to wake us at the next displayed image
            // (the screen's pace, never a timer of ours). Asked BEFORE the commit, otherwise it counts for nothing.
            if s.window.has_active_animations() {
                ws.frame(&self.qh, FrameCallbackData(ws.clone()));
            }
            if let Err(e) = buffer.attach_to(ws) {
                eprintln!("coquille: attaching the buffer of « {} »: {e}", s.decl.name());
                continue;
            }
            layer.commit();
            committed.push(i);
        }
        if committed.is_empty() {
            return;
        }
        // 🛑 Flushed HERE, not only before the loop sleeps: the start's blocking work runs right after the first
        // image and would hold it in our socket buffer (route 54, 16/12/2026). A full socket (`WouldBlock`) or a
        // broken one delivers nothing: the loop's own flush retries, the surface stays « not delivered ».
        let flushed = match self.conn.flush() {
            Ok(()) => true,
            Err(e) => {
                eprintln!("coquille: sending the images to the compositor: {e}");
                false
            }
        };
        for i in committed {
            let s = &mut self.surfaces[i];
            s.presented = shown_after_flush(s.presented, true, flushed);
        }
    }

    /// Preferred scale of the surface `ws` (in 120ths): buffer redone at the new size if it changes.
    fn change_scale(&mut self, ws: &wl_surface::WlSurface, scale: u32) {
        let Some(i) = self.index(ws) else { return };
        let s = &mut self.surfaces[i];
        if s.scale == scale || scale == 0 {
            return;
        }
        s.scale = scale;
        let (l, h) = s.logic;
        if l > 0 && h > 0 {
            self.setup(i, l, h);
        }
        // Observability: one line per scale CHANGE (proof read by tests/vm/22-ecrans.sh).
        let s = &self.surfaces[i];
        eprintln!("coquille: « {} » at scale {scale}/120, buffer {}x{}", s.decl.name(), s.width, s.height);
    }

    fn stop_repetition(&mut self) {
        if let Some((_, token)) = self.repetition.take() {
            self.event_loop.remove(token);
        }
    }

    fn key(&mut self, evdev: u32, pressed: bool) {
        let (Some(plan), Some(i)) = (self.plan.as_ref(), self.focus_keyboard) else { return };
        let (sym, text) = plan.key(evdev);
        let se_repeated = plan.se_repeated(evdev);
        let Some(text) = keyboard::text_slint(sym, &text) else { return };
        let window = self.surfaces[i].window.clone();
        if pressed {
            window.window().dispatch_event(WindowEvent::KeyPressed { text: text.clone().into() });
            self.stop_repetition();
            let (by_second, delay) = self.cadence;
            if by_second > 0 && se_repeated {
                // ⚠️ LEGITIMATE timer: key repetition is the client's job (wl_keyboard protocol,
                // `repeat_info`); it only exists while a key is HELD, and stops at release.
                let interval = Duration::from_millis((1000 / by_second.max(1)) as u64);
                let t = text.clone();
                let token = self.event_loop.insert_source(Timer::from_duration(Duration::from_millis(delay.max(0) as u64)), move |_, _, app: &mut App| {
                    match app.bridge.focus_keyboard {
                        Some(i) => {
                            app.bridge.surfaces[i].window.window().dispatch_event(WindowEvent::KeyPressRepeated { text: t.clone().into() });
                            TimeoutAction::ToDuration(interval)
                        }
                        None => TimeoutAction::Drop,
                    }
                });
                if let Ok(j) = token {
                    self.repetition = Some((evdev, j));
                }
            }
        } else {
            window.window().dispatch_event(WindowEvent::KeyReleased { text: text.into() });
            if self.repetition.as_ref().is_some_and(|(k, _)| *k == evdev) {
                self.stop_repetition();
            }
        }
    }
}

/// Creates the scale objects of a new surface (manager and viewporter absent ⇒ nothing).
fn dress(
    management: Option<&WpFractionalScaleManagerV1>,
    cropper: Option<&WpViewporter>,
    surface: &wl_surface::WlSurface,
    qh: &QueueHandle<App>,
) -> (Option<WpFractionalScaleV1>, Option<WpViewport>) {
    // 🛑 Fractional ONLY with the viewporter: a 1.5 scale without `wp_viewport` cannot be presented.
    let Some(r) = cropper else { return (None, None) };
    (management.map(|g| g.get_fractional_scale(surface, qh, DataScale(surface.clone()))), Some(r.get_viewport(surface, qh, WithoutEvent)))
}

/// Wayland objects without events (scale manager, viewporter and viewport of a surface).
pub struct WithoutEvent;

impl Dispatch2<WpFractionalScaleManagerV1, App> for WithoutEvent {
    fn event(&self, _: &mut App, _: &WpFractionalScaleManagerV1, _: wp_fractional_scale_manager_v1::Event, _: &Connection, _: &QueueHandle<App>) {}
}
impl Dispatch2<WpViewporter, App> for WithoutEvent {
    fn event(&self, _: &mut App, _: &WpViewporter, _: wp_viewporter::Event, _: &Connection, _: &QueueHandle<App>) {}
}
impl Dispatch2<WpViewport, App> for WithoutEvent {
    fn event(&self, _: &mut App, _: &WpViewport, _: wp_viewport::Event, _: &Connection, _: &QueueHandle<App>) {}
}

/// Preferred scale sent by the compositor for ONE surface (the one it carries).
pub struct DataScale(wl_surface::WlSurface);

impl Dispatch2<WpFractionalScaleV1, App> for DataScale {
    fn event(&self, app: &mut App, _: &WpFractionalScaleV1, ev: wp_fractional_scale_v1::Event, _: &Connection, _: &QueueHandle<App>) {
        if let wp_fractional_scale_v1::Event::PreferredScale { scale } = ev {
            app.bridge.change_scale(&self.0, scale);
        }
    }
}

/// Keyboard data (wl_keyboard), handled here and not by SCTK (its keyboard feature pulls the xkbcommon crate).
pub struct DataKeyboard;

impl Dispatch2<wl_keyboard::WlKeyboard, App> for DataKeyboard {
    fn event(&self, app: &mut App, _: &wl_keyboard::WlKeyboard, ev: wl_keyboard::Event, _: &Connection, _: &QueueHandle<App>) {
        let p = &mut app.bridge;
        match ev {
            wl_keyboard::Event::Keymap { format: WEnum::Value(wl_keyboard::KeymapFormat::XkbV1), fd, size } => match PlanKeyboard::from_fd(fd, size) {
                Ok(plan) => p.plan = Some(plan),
                Err(e) => eprintln!("coquille: {e}"),
            },
            wl_keyboard::Event::Enter { surface, .. } => {
                p.focus_keyboard = p.index(&surface);
                if let Some(i) = p.focus_keyboard {
                    p.surfaces[i].window.window().dispatch_event(WindowEvent::WindowActiveChanged(true));
                }
            }
            wl_keyboard::Event::Leave { .. } => {
                let mut left = None;
                if let Some(i) = p.focus_keyboard.take() {
                    p.surfaces[i].window.window().dispatch_event(WindowEvent::WindowActiveChanged(false));
                    // NORMAL window still shown that loses the keyboard ⇒ its piece knows it (transient panel closed).
                    // ⚠️ A surface hidden by the piece itself has already emptied `focus_keyboard` (`hide`): nothing is
                    // sent for it (no loop close ⇒ left ⇒ close).
                    if matches!(p.surfaces[i].decl, Declaration::Window(_)) && p.surfaces[i].layer.is_some() {
                        left = Some((p.surfaces[i].piece, IdSurface(i, p.surfaces.generation(i))));
                    }
                }
                p.stop_repetition();
                if let Some((piece, id)) = left {
                    app.core.file.push(Address::Piece(piece), Event::WindowLeft(id));
                }
            }
            wl_keyboard::Event::Key { key, state, .. } => {
                p.key(key, state == WEnum::Value(wl_keyboard::KeyState::Pressed));
            }
            wl_keyboard::Event::Modifiers { mods_depressed, mods_latched, mods_locked, group, .. } => {
                if let Some(plan) = p.plan.as_mut() {
                    plan.modifiers(mods_depressed, mods_latched, mods_locked, group);
                }
            }
            wl_keyboard::Event::RepeatInfo { rate, delay } => p.cadence = (rate, delay),
            _ => {}
        }
    }
}

impl App {
    /// The compositor closed surface `i` (a layer or a window): hidden, never the whole program, and its piece
    /// told through `WindowClosed`. ONE door for both handlers (guard 90 found the two copies on 07/12/2026).
    fn closed_by_compositor(&mut self, i: usize) {
        let piece = self.bridge.surfaces[i].piece;
        let id = IdSurface(i, self.bridge.surfaces.generation(i));
        self.bridge.hide(id);
        self.core.file.push(Address::Piece(piece), Event::WindowClosed(id));
    }
}

impl LayerShellHandler for App {
    /// The compositor closed the surface (screen removed...): it is hidden, never the whole program, and the
    /// owning piece KNOWS it (`WindowClosed`). 🛑 Without this message, the bar still believed it served the removed
    /// screen and never came back when plugged again (route 22-ecrans RED on 29/11).
    fn closed(&mut self, _: &Connection, _: &QueueHandle<Self>, layer: &LayerSurface) {
        if let Some(i) = self.bridge.index(layer.wl_surface()) {
            eprintln!("coquille: surface « {} » closed by the compositor", self.bridge.surfaces[i].decl.name());
            self.closed_by_compositor(i);
        }
    }

    fn configure(&mut self, _: &Connection, _: &QueueHandle<Self>, layer: &LayerSurface, c: LayerSurfaceConfigure, _: u32) {
        self.bridge.wait_compositor.answered(std::time::Instant::now());
        if let Some(i) = self.bridge.index(layer.wl_surface()) {
            self.bridge.setup(i, c.new_size.0, c.new_size.1);
        }
    }
}

impl WindowHandler for App {
    /// Close asked (Super+Q): the window is HIDDEN (buffer given back), the component kept, and the owning
    /// piece knows it (`WindowClosed`) to cancel what was waiting for the user (D-Bus agents...).
    fn request_close(&mut self, _: &Connection, _: &QueueHandle<Self>, w: &Window) {
        if let Some(i) = self.bridge.index(w.wl_surface()) {
            self.closed_by_compositor(i);
        }
    }

    fn configure(&mut self, _: &Connection, _: &QueueHandle<Self>, w: &Window, c: WindowConfigure, _: u32) {
        self.bridge.wait_compositor.answered(std::time::Instant::now());
        if let Some(i) = self.bridge.index(w.wl_surface()) {
            let (l, h) = match &self.bridge.surfaces[i].decl {
                Declaration::Window(f) => size_window(c.new_size, (f.width, f.height)),
                Declaration::SurfaceLayer(_) => return,
            };
            self.bridge.setup(i, l, h);
        }
    }
}

/// Size retained for a window: the compositor's if it is given, otherwise the declared size (protocol:
/// « no size = up to the client »). PURE function (tested).
fn size_window(proposed: (Option<std::num::NonZeroU32>, Option<std::num::NonZeroU32>), declared: (u32, u32)) -> (u32, u32) {
    (proposed.0.map_or(declared.0, |v| v.get()), proposed.1.map_or(declared.1, |v| v.get()))
}

impl CompositorHandler for App {
    /// WHOLE scale of the compositor: only for a surface without fractional scale (which is exact:
    /// Hyprland also sends 2 for a screen at 150 %, to ignore).
    fn scale_factor_changed(&mut self, _: &Connection, _: &QueueHandle<Self>, ws: &wl_surface::WlSurface, factor: i32) {
        let fractional = self.bridge.index(ws).is_some_and(|i| self.bridge.surfaces[i].scale_wl.is_some());
        if !fractional && factor > 0 {
            self.bridge.change_scale(ws, factor as u32 * 120);
        }
    }
    fn transform_changed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: wl_output::Transform) {}
    /// Image displayed during an animation: the loop wakes up and `draw_all` paints the next step.
    fn frame(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: u32) {}
    fn surface_enter(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: &wl_output::WlOutput) {}
    fn surface_leave(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: &wl_output::WlOutput) {}
}

impl OutputHandler for App {
    fn output_state(&mut self) -> &mut OutputState {
        &mut self.bridge.exited
    }
    // Screen plugged, removed or renamed ⇒ the pieces read `screens()` again (bar on each screen).
    fn new_output(&mut self, _: &Connection, _: &QueueHandle<Self>, o: wl_output::WlOutput) {
        eprintln!("coquille: Wayland output added: {:?}", self.bridge.exited.info(&o).and_then(|i| i.name));
        self.core.file.push(Address::All, Event::ScreensChanges);
    }
    fn update_output(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {
        self.core.file.push(Address::All, Event::ScreensChanges);
    }
    fn output_destroyed(&mut self, _: &Connection, _: &QueueHandle<Self>, o: wl_output::WlOutput) {
        eprintln!("coquille: Wayland output removed: {:?}", self.bridge.exited.info(&o).and_then(|i| i.name));
        self.core.file.push(Address::All, Event::ScreensChanges);
    }
}

impl SeatHandler for App {
    fn seat_state(&mut self) -> &mut SeatState {
        &mut self.bridge.seats
    }
    fn new_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat) {}
    fn new_capability(&mut self, _: &Connection, qh: &QueueHandle<Self>, seat: wl_seat::WlSeat, cap: Capability) {
        let p = &mut self.bridge;
        if cap == Capability::Pointer && p.pointer.is_none() {
            let surface = p.compositor.create_surface(qh);
            p.pointer = p.seats.get_pointer_with_theme::<_, ()>(qh, &seat, p.shm.wl_shm(), surface, ThemeSpec::System).ok();
        }
        if cap == Capability::Keyboard && p.keyboard.is_none() {
            p.keyboard = Some(seat.get_keyboard(qh, DataKeyboard));
        }
    }
    fn remove_capability(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat, cap: Capability) {
        if cap == Capability::Pointer {
            self.bridge.pointer = None;
        }
        if cap == Capability::Keyboard {
            if let Some(k) = self.bridge.keyboard.take() {
                k.release();
            }
            self.bridge.stop_repetition();
        }
    }
    fn remove_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat) {}
}

impl PointerHandler for App {
    fn pointer_frame(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_pointer::WlPointer, events: &[PointerEvent]) {
        let p = &mut self.bridge;
        for ev in events {
            if matches!(ev.kind, PointerEventKind::Enter { .. }) {
                if let Some(ptr) = &p.pointer {
                    let _ = ptr.set_cursor(&p.conn, CursorIcon::Default);
                }
            }
            let Some(i) = p.index(&ev.surface) else { continue };
            let position = LogicalPosition::new(ev.position.0 as f32, ev.position.1 as f32);
            let mouse_button = |b: u32| match b {
                0x110 => Some(PointerEventButton::Left),
                0x111 => Some(PointerEventButton::Right),
                0x112 => Some(PointerEventButton::Middle),
                _ => None,
            };
            let event = match ev.kind {
                PointerEventKind::Enter { .. } | PointerEventKind::Motion { .. } => WindowEvent::PointerMoved { position },
                PointerEventKind::Leave { .. } => WindowEvent::PointerExited,
                PointerEventKind::Press { button, .. } => match mouse_button(button) {
                    Some(button) => WindowEvent::PointerPressed { position, button },
                    None => continue,
                },
                PointerEventKind::Release { button, .. } => match mouse_button(button) {
                    Some(button) => WindowEvent::PointerReleased { position, button },
                    None => continue,
                },
                // Wheel: Wayland counts positive downwards, Slint positive = content going down.
                PointerEventKind::Axis { horizontal, vertical, .. } => WindowEvent::PointerScrolled {
                    position,
                    delta_x: -horizontal.absolute as f32,
                    delta_y: -vertical.absolute as f32,
                },
            };
            let _ = p.surfaces[i].window.window().dispatch_event_with_result(event);
        }
    }
}

impl ShmHandler for App {
    fn shm_state(&mut self) -> &mut Shm {
        &mut self.bridge.shm
    }
}

smithay_client_toolkit::delegate_registry!(App);

impl ProvidesRegistryState for App {
    fn registry(&mut self) -> &mut RegistryState {
        &mut self.bridge.registry
    }
    registry_handlers![OutputState, SeatState];
}

smithay_client_toolkit::delegate_dispatch2!(App);

#[cfg(test)]
mod tests {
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
        let code = include_str!("mod.rs");
        let body = &code[code.find("pub fn draw_all(&mut self)").expect("draw_all")..];
        let body = &body[..body.find("\n    }\n").unwrap()];
        let (flush, marks) = (body.find("self.conn.flush()").expect("draw_all flushes"), body.find("shown_after_flush(").expect("marks"));
        assert!(flush < marks, "marked delivered only after the flush");
        assert!(!code.contains(&["s.presented", " = true"].concat()), "a commit never says delivered by itself");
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
}
