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

pub mod clip;
mod drawing;

mod events;
mod front;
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
        calloop::RegistrationToken,
        client::{
            Connection, QueueHandle, WEnum,
            globals::GlobalList,
            protocol::{wl_callback, wl_keyboard, wl_output, wl_pointer, wl_seat, wl_shm, wl_surface},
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

use coquille_bus::File;
use coquille_i18n as i18n;
use coquille_ids::NamePiece;
use coquille_memory as memory;
use events::{DataScale, WithoutEvent};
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

pub use coquille_ids::IdSurface;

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
        Win { id: IdSurface::new(usize::MAX, 0), component, dropped: Rc::default() }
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

/// One tick of a timer the bridge asked for: the delay before the next one, `None` = over.
pub type Tick = Box<dyn FnMut(&mut Bridge) -> Option<Duration>>;

/// The ONLY thing the bridge asks of the loop, given by the core: so the bridge never knows who runs it (22/12/2026,
/// the core's cycle cut; before, the bridge named the core's `App`).
pub trait LoopTimers {
    fn start(&self, delay: Duration, tick: Tick) -> Option<RegistrationToken>;
    fn stop(&self, token: RegistrationToken);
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
    /// Our windows waiting behind a program (`front.rs`).
    behind: Vec<front::Behind>,
    conn: Connection,
    qh: QueueHandle<Bridge>,
    timers: Box<dyn LoopTimers>,
    /// The core's queue: what the compositor says of a surface is told to the piece that owns it.
    file: File,
    pointer: Option<ThemedPointer>,
    keyboard: Option<wl_keyboard::WlKeyboard>,
    plan: Option<PlanKeyboard>,
    focus_keyboard: Option<usize>,
    /// The surface of ours under the mouse, if any.
    pointer_on: Option<IdSurface>,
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
        qh: &QueueHandle<Bridge>,
        conn: Connection,
        timers: Box<dyn LoopTimers>,
        file: File,
        last: Rc<RefCell<Option<Rc<MinimalSoftwareWindow>>>>,
    ) -> Result<Self, String> {
        Ok(Bridge {
            behind: Vec::new(),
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
            timers,
            file,
            pointer: None,
            keyboard: None,
            plan: None,
            focus_keyboard: None,
            pointer_on: None,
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
        Ok(Win { id: IdSurface::new(i, g), component, dropped: self.dropped.clone() })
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
        let name = self.surfaces.get(id.slot(), id.generation()).ok_or("surface inconnue")?.decl.name().to_string();
        let (component, window) = self.instantiate_component(&name, factory)?;
        let s = self.surfaces.get_mut(id.slot(), id.generation()).ok_or("surface inconnue")?;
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
        let focused = self.focus_keyboard == Some(id.slot());
        let Some(s) = self.surfaces.get_mut(id.slot(), id.generation()) else { return };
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
        let s = self.surfaces.get(id.slot(), id.generation()).ok_or("surface inconnue")?;
        if s.layer.is_some() {
            let class = s.decl.name();
            self.bring_back(|c| c.class == class);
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
        let s = &mut self.surfaces[id.slot()];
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
        let s = &mut self.surfaces[id.slot()];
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
        let s = self.surfaces.get_mut(id.slot(), id.generation()).ok_or("surface inconnue")?;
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
        if let Some(s) = self.surfaces.get_mut(id.slot(), id.generation()) {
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
            if self.focus_keyboard == Some(id.slot()) {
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
        if let Some(s) = self.surfaces.remove(id.slot(), id.generation()) {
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
}

/// Creates the scale objects of a new surface (manager and viewporter absent ⇒ nothing).
fn dress(
    management: Option<&WpFractionalScaleManagerV1>,
    cropper: Option<&WpViewporter>,
    surface: &wl_surface::WlSurface,
    qh: &QueueHandle<Bridge>,
) -> (Option<WpFractionalScaleV1>, Option<WpViewport>) {
    // 🛑 Fractional ONLY with the viewporter: a 1.5 scale without `wp_viewport` cannot be presented.
    let Some(r) = cropper else { return (None, None) };
    (management.map(|g| g.get_fractional_scale(surface, qh, DataScale(surface.clone()))), Some(r.get_viewport(surface, qh, WithoutEvent)))
}

#[cfg(test)]
mod tests;
