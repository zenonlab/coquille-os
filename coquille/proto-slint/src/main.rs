//! Prototype A of the « coquille » bench: bar + dock drawn by Slint in SOFTWARE RENDERING,
//! handed to the compositor by our own Wayland bridge (smithay-client-toolkit, wlr-layer-shell
//! surfaces, wl_shm buffers). Content IDENTICAL to prototype B (proto-gtk4).
//!
//! ⚠️ NEVER plug a card renderer here (femtovg, skia-opengl, EGL, Vulkan): the goal
//! of the bench is ZERO graphics memory; `bench.sh` checks that no /dev/dri nor libEGL/vulkan
//! is open. ⚠️ NEVER add a polling loop: every wake-up comes from the kernel
//! (Wayland socket, Hyprland socket, timer aligned on the minute).

#[path = "../../commun/hypr.rs"]
mod hypr;

use std::cell::RefCell;
use std::path::PathBuf;
use std::rc::Rc;

use slint::platform::software_renderer::{
    MinimalSoftwareWindow, PremultipliedRgbaColor, RepaintBufferType, TargetPixel,
};
use slint::platform::{Platform, PointerEventButton, WindowAdapter, WindowEvent};
use slint::{ComponentHandle, LogicalPosition, PhysicalSize};
use smithay_client_toolkit::{
    compositor::{CompositorHandler, CompositorState},
    output::{OutputHandler, OutputState},
    delegate_registry,
    reexports::{
        calloop::{
            EventLoop, Interest, Mode, PostAction,
            generic::Generic,
            timer::{TimeoutAction, Timer},
        },
        calloop_wayland_source::WaylandSource,
        client::{
            Connection, QueueHandle,
            globals::registry_queue_init,
            protocol::{wl_output, wl_seat, wl_shm, wl_surface},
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
        wlr_layer::{
            Anchor, KeyboardInteractivity, Layer, LayerShell, LayerShellHandler, LayerSurface,
            LayerSurfaceConfigure,
        },
    },
    shm::{
        Shm, ShmHandler,
        slot::{Buffer, SlotPool},
    },
};

slint::slint! {
    #[edition = "1.19"]
    // Colour #16161e written rgb(22, 22, 30): in a Rust macro, « 16161e » reads as a number with an exponent.
    // Top bar: 32 px including the 1 px bottom line; 5 workspace dots on the left; time in the centre.
    export component Bar inherits Window {
        in property <int> active: 1;
        in property <string> hour: "--:--";
        background: rgb(22, 22, 30);
        for i in 5 : Rectangle {
            x: 14px + i * 16px;
            y: (root.height - 1px - 8px) / 2;
            width: 8px;
            height: 8px;
            border-radius: 4px;
            background: (i + 1) == root.active ? #7dcfff : #3b4261;
        }
        Text {
            x: 0px;
            y: 0px;
            width: root.width;
            height: root.height - 1px;
            text: root.hour;
            font-family: "Inter";
            font-size: 14px;
            color: #c0caf5;
            horizontal-alignment: center;
            vertical-alignment: center;
        }
        Rectangle { x: 0px; y: root.height - 1px; width: root.width; height: 1px; background: #2a2e42; }
    }

    // Dock: rounded opaque box 16 px, 1 px border; ONLY the corners outside the rounding are transparent.
    // Geometry = that of the GTK prototype's CSS: padding 6px 10px, buttons 36 + 2×6 px, margin 0 2px.
    export component Dock inherits Window {
        in property <[image]> icons;
        background: transparent;
        Rectangle {
            background: rgb(22, 22, 30);
            border-radius: 16px;
            border-width: 1px;
            border-color: #2a2e42;
            for icon[i] in root.icons : Rectangle {
                x: 1px + 10px + 2px + i * 52px;
                y: 1px + 6px;
                width: 48px;
                height: 48px;
                border-radius: 10px;
                background: zone.has-hover ? #2a2e42 : transparent;
                zone := TouchArea { }
                Image { x: 6px; y: 6px; width: 36px; height: 36px; source: icon; }
            }
        }
    }
}

/// Dock size in pixels (4 buttons): 2×1 (border) + 2×10 (padding) + 4×(48 + 2×2).
const DOCK_L: u32 = 2 + 20 + 4 * 52;
/// 2×1 (bordure) + 2×6 (padding) + 48.
const DOCK_H: u32 = 2 + 12 + 48;
const BAR_H: u32 = 32;
// The Slint markup writes `for i in 5`: it MUST follow the number of workspaces of the shared source.
const _: () = assert!(hypr::NB_DESKTOPS == 5, "update `for i in 5` of the Slint bar");
/// Dock icons: each entry = names tried in order (freedesktop icon specification).
const ICONS: [&[&str]; 4] = [
    &["org.xfce.thunar", "system-file-manager"],
    &["utilities-terminal"],
    &["image-viewer"],
    &["preferences-system"],
];

/// Pixel d'un tampon wl_shm `ARGB8888`/`XRGB8888` : mot de 32 bits petit-boutiste ⇒ octets B, G, R, A.
/// wl_shm's alpha is PREMULTIPLIED, exactly like Slint's `PremultipliedRgbaColor`.
#[repr(C)]
#[derive(Clone, Copy)]
struct PixelBgra {
    b: u8,
    g: u8,
    r: u8,
    a: u8,
}

impl TargetPixel for PixelBgra {
    fn blend(&mut self, c: PremultipliedRgbaColor) {
        let inv = (255 - c.alpha) as u16;
        self.r = (self.r as u16 * inv / 255) as u8 + c.red;
        self.g = (self.g as u16 * inv / 255) as u8 + c.green;
        self.b = (self.b as u16 * inv / 255) as u8 + c.blue;
        self.a = (self.a as u16 * inv / 255) as u8 + c.alpha;
    }
    fn from_rgb(r: u8, g: u8, b: u8) -> Self {
        PixelBgra { b, g, r, a: 255 }
    }
    /// TRANSPARENT background: only the dock's corners stay at 0 (the bar is fully painted).
    fn background() -> Self {
        PixelBgra { b: 0, g: 0, r: 0, a: 0 }
    }
}

/// Minimal Slint platform: each component gets a software window that OUR loop paints.
struct ShellPlatform {
    last: Rc<RefCell<Option<Rc<MinimalSoftwareWindow>>>>,
}

impl Platform for ShellPlatform {
    fn create_window_adapter(&self) -> Result<Rc<dyn WindowAdapter>, slint::PlatformError> {
        // ReusedBuffer = PARTIAL rendering: we keep ONE wl_shm buffer per surface and Slint only
        // repaints what changed (the time, a dot, a hovered button).
        let f = MinimalSoftwareWindow::new(RepaintBufferType::ReusedBuffer);
        *self.last.borrow_mut() = Some(f.clone());
        Ok(f)
    }
}

/// A layer-shell surface + its Slint window + its single wl_shm buffer.
struct Surface {
    layer: LayerSurface,
    window: Rc<MinimalSoftwareWindow>,
    pool: SlotPool,
    buffer: Option<Buffer>,
    format: wl_shm::Format,
    width: u32,
    height: u32,
    first_reset: bool,
}

impl Surface {
    fn setup(&mut self, width: u32, height: u32) {
        if width == 0 || height == 0 {
            return;
        }
        if self.buffer.is_none() || width != self.width || height != self.height {
            self.width = width;
            self.height = height;
            let stride = width as i32 * 4;
            let (buffer, _) = self
                .pool
                .create_buffer(width as i32, height as i32, stride, self.format)
                .expect("tampon wl_shm");
            self.buffer = Some(buffer);
            self.window.window().set_size(PhysicalSize::new(width, height));
            self.window.request_redraw();
        }
    }

    /// Paints IF Slint has something to repaint AND the compositor has given the buffer back.
    /// Buffer still held ⇒ nothing is touched: the release (wl_buffer.release) is a
    /// Wayland event, which wakes the loop and calls this function again.
    /// Returns true if an image was handed over (commit).
    fn draw(&mut self) -> bool {
        let Some(buffer) = self.buffer.as_ref() else { return false };
        let Some(bytes) = buffer.canvas(&mut self.pool) else { return false };
        // SAFETY: PixelBgra is repr(C), 4 bytes, alignment 1; the length is a multiple of 4.
        let pixels: &mut [PixelBgra] = unsafe {
            std::slice::from_raw_parts_mut(bytes.as_mut_ptr().cast(), bytes.len() / 4)
        };
        let width = self.width as usize;
        let mut zone = None;
        self.window.draw_if_needed(|r| zone = Some(r.render(pixels, width)));
        let Some(zone) = zone else { return false };
        let o = zone.bounding_box_origin();
        let t = zone.bounding_box_size();
        let s = self.layer.wl_surface();
        if t.width > 0 && t.height > 0 {
            s.damage_buffer(o.x, o.y, t.width as i32, t.height as i32);
        }
        buffer.attach_to(s).expect("attach the buffer");
        self.layer.commit();
        self.first_reset = true;
        true
    }
}

struct App {
    registry: RegistryState,
    seats: SeatState,
    exited: OutputState,
    shm: Shm,
    compositor: CompositorState,
    conn: Connection,
    pointer: Option<ThemedPointer>,
    bar: Surface,
    dock: Surface,
    bar_ui: Bar,
    _dock_ui: Dock,
    lines: hypr::Lines,
    announced: bool,
}

impl App {
    fn draw(&mut self) {
        slint::platform::update_timers_and_animations();
        self.bar.draw();
        self.dock.draw();
        if !self.announced && self.bar.first_reset && self.dock.first_reset {
            self.announced = true;
            hypr::announce_first_image();
        }
    }

    fn surface(&mut self, s: &wl_surface::WlSurface) -> Option<&mut Surface> {
        if self.bar.layer.wl_surface() == s {
            Some(&mut self.bar)
        } else if self.dock.layer.wl_surface() == s {
            Some(&mut self.dock)
        } else {
            None
        }
    }
}

fn new_surface(
    last: &Rc<RefCell<Option<Rc<MinimalSoftwareWindow>>>>,
    shm: &Shm,
    layer: LayerSurface,
    format: wl_shm::Format,
    bytes: usize,
) -> Surface {
    Surface {
        layer,
        window: last.borrow_mut().take().expect("Slint window created by the platform"),
        pool: SlotPool::new(bytes, shm).expect("wl_shm pool"),
        buffer: None,
        format,
        width: 0,
        height: 0,
        first_reset: false,
    }
}

/// Minimal freedesktop lookup: Papirus-Dark then its parents (Papirus, hicolor),
/// sizes 48 then 64 then scalable, XDG folders. The GTK prototype hands the same lookup to GtkIconTheme.
fn path_icon(names: &[&str]) -> Option<PathBuf> {
    let mut bases: Vec<PathBuf> = Vec::new();
    if let Some(h) = std::env::var_os("HOME") {
        bases.push(PathBuf::from(&h).join(".local/share/icons"));
        bases.push(PathBuf::from(&h).join(".icons"));
    }
    let dirs = std::env::var("XDG_DATA_DIRS").unwrap_or_else(|_| "/usr/local/share:/usr/share".into());
    bases.extend(dirs.split(':').filter(|d| !d.is_empty()).map(|d| PathBuf::from(d).join("icons")));
    for name in names {
        for theme in ["Papirus-Dark", "Papirus", "hicolor"] {
            for size in ["48x48", "64x64", "scalable"] {
                for base in &bases {
                    let p = base.join(theme).join(size).join("apps").join(format!("{name}.svg"));
                    if p.is_file() {
                        return Some(p);
                    }
                }
            }
        }
    }
    None
}

fn main() {
    let last = Rc::new(RefCell::new(None));
    slint::platform::set_platform(Box::new(ShellPlatform { last: last.clone() }))
        .expect("plateforme Slint");

    let conn = Connection::connect_to_env().expect("no Wayland compositor (WAYLAND_DISPLAY)");
    let (globals, file) = registry_queue_init::<App>(&conn).expect("registre Wayland");
    let qh: QueueHandle<App> = file.handle();
    let mut event_loop: EventLoop<App> = EventLoop::try_new().expect("boucle calloop");

    let compositor = CompositorState::bind(&globals, &qh).expect("wl_compositor absent");
    let layers = LayerShell::bind(&globals, &qh).expect("wlr-layer-shell absent");
    let shm = Shm::bind(&globals, &qh).expect("wl_shm absent");

    // Bar: full width (width 0 = the screen's, given by the configure), reserved zone.
    let bar_ui = Bar::new().expect("composant Barre");
    bar_ui.show().expect("show the bar");
    let layer = layers.create_layer_surface(&qh, compositor.create_surface(&qh), Layer::Top, Some("coquille-barre"), None);
    layer.set_anchor(Anchor::TOP | Anchor::LEFT | Anchor::RIGHT);
    layer.set_size(0, BAR_H);
    layer.set_exclusive_zone(BAR_H as i32);
    layer.set_keyboard_interactivity(KeyboardInteractivity::None);
    layer.commit();
    // Opaque bar: XRGB8888 tells the compositor that no pixel is transparent.
    let bar = new_surface(&last, &shm, layer, wl_shm::Format::Xrgb8888, 2560 * BAR_H as usize * 4);

    // Dock: centred at the bottom, 10 px margin, reserved zone; ARGB8888 for the transparent corners ONLY.
    let dock_ui = Dock::new().expect("composant Dock");
    let icons: Vec<slint::Image> = ICONS
        .iter()
        .map(|names| match path_icon(names) {
            // `load_from_svg_data` (feature `svg`) and not `load_from_path`: the latter requires
            // `image-decoders`, so the whole `image` library, for icons that are all SVG.
            Some(p) => std::fs::read(&p).ok().and_then(|o| slint::Image::load_from_svg_data(&o).ok()).unwrap_or_else(|| {
                eprintln!("icon unreadable: {}", p.display());
                slint::Image::default()
            }),
            None => {
                eprintln!("icon not found: {names:?}");
                slint::Image::default()
            }
        })
        .collect();
    dock_ui.set_icons(slint::ModelRc::new(slint::VecModel::from(icons)));
    dock_ui.show().expect("show the dock");
    let layer = layers.create_layer_surface(&qh, compositor.create_surface(&qh), Layer::Top, Some("coquille-dock"), None);
    layer.set_anchor(Anchor::BOTTOM);
    layer.set_size(DOCK_L, DOCK_H);
    layer.set_margin(0, 0, 10, 0);
    layer.set_exclusive_zone(DOCK_H as i32);
    layer.set_keyboard_interactivity(KeyboardInteractivity::None);
    layer.commit();
    let dock = new_surface(&last, &shm, layer, wl_shm::Format::Argb8888, (DOCK_L * DOCK_H * 4) as usize);

    bar_ui.set_hour(chrono::Local::now().format("%H:%M").to_string().into());
    match hypr::desktop_active() {
        Some(n) => bar_ui.set_active(n),
        None => eprintln!("Hyprland unreachable: active desktop unknown"),
    }

    let mut app = App {
        registry: RegistryState::new(&globals),
        seats: SeatState::new(&globals, &qh),
        exited: OutputState::new(&globals, &qh),
        shm,
        compositor,
        conn: conn.clone(),
        pointer: None,
        bar,
        dock,
        bar_ui,
        _dock_ui: dock_ui,
        lines: hypr::Lines::default(),
        announced: false,
    };

    let h = event_loop.handle();
    WaylandSource::new(conn, file).insert(h.clone()).expect("source Wayland");

    // Time: ONE wake-up per minute, aligned on the change of minute.
    h.insert_source(Timer::from_duration(hypr::delay_next_minute()), |_, _, app: &mut App| {
        app.bar_ui.set_hour(chrono::Local::now().format("%H:%M").to_string().into());
        TimeoutAction::ToDuration(hypr::delay_next_minute())
    })
    .expect("minuterie");

    // Workspaces: the kernel wakes us when Hyprland writes on .socket2.sock.
    match hypr::open_events() {
        Some(stream) => {
            h.insert_source(Generic::new(stream, Interest::READ, Mode::Level), |_, stream, app: &mut App| {
                use std::io::Read;
                let mut buffer = [0u8; 4096];
                let mut s: &std::os::unix::net::UnixStream = stream;
                loop {
                    match s.read(&mut buffer) {
                        Ok(0) => {
                            eprintln!("Hyprland event socket closed");
                            return Ok(PostAction::Remove);
                        }
                        Ok(n) => {
                            let ui = &app.bar_ui;
                            app.lines.push(&buffer[..n], |l| {
                                if let Some(b) = hypr::desktop_of_line(l) {
                                    ui.set_active(b);
                                }
                            });
                        }
                        Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => return Ok(PostAction::Continue),
                        Err(e) => return Err(e),
                    }
                }
            })
            .expect("source Hyprland");
        }
        None => eprintln!("Hyprland event socket not found"),
    }

    // ⚠️ `None` = wait WITHOUT a delay: no polling, the loop sleeps until the next event.
    loop {
        event_loop.dispatch(None, &mut app).expect("event loop");
        app.draw();
    }
}

impl LayerShellHandler for App {
    fn closed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &LayerSurface) {
        std::process::exit(0);
    }

    fn configure(&mut self, _: &Connection, _: &QueueHandle<Self>, layer: &LayerSurface, c: LayerSurfaceConfigure, _: u32) {
        let (l, h) = c.new_size;
        if let Some(s) = self.surface(layer.wl_surface()) {
            let l = if l == 0 { s.width.max(1) } else { l };
            s.setup(l, h);
        }
    }
}

impl CompositorHandler for App {
    fn scale_factor_changed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: i32) {}
    fn transform_changed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: wl_output::Transform) {}
    fn frame(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: u32) {}
    fn surface_enter(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: &wl_output::WlOutput) {}
    fn surface_leave(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: &wl_output::WlOutput) {}
}

// Required by SCTK for every surface (SurfaceData): nothing to do, the compositor chooses the screen.
impl OutputHandler for App {
    fn output_state(&mut self) -> &mut OutputState {
        &mut self.exited
    }
    fn new_output(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {}
    fn update_output(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {}
    fn output_destroyed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {}
}

impl SeatHandler for App {
    fn seat_state(&mut self) -> &mut SeatState {
        &mut self.seats
    }
    fn new_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat) {}
    fn new_capability(&mut self, _: &Connection, qh: &QueueHandle<Self>, seat: wl_seat::WlSeat, cap: Capability) {
        if cap == Capability::Pointer && self.pointer.is_none() {
            let surface = self.compositor.create_surface(qh);
            self.pointer = self
                .seats
                .get_pointer_with_theme::<_, ()>(qh, &seat, self.shm.wl_shm(), surface, ThemeSpec::System)
                .ok();
        }
    }
    fn remove_capability(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat, cap: Capability) {
        if cap == Capability::Pointer {
            self.pointer = None;
        }
    }
    fn remove_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat) {}
}

impl PointerHandler for App {
    fn pointer_frame(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &smithay_client_toolkit::reexports::client::protocol::wl_pointer::WlPointer, events: &[PointerEvent]) {
        for ev in events {
            if matches!(ev.kind, PointerEventKind::Enter { .. }) {
                if let Some(p) = &self.pointer {
                    let _ = p.set_cursor(&self.conn, CursorIcon::Default);
                }
            }
            let Some(s) = self.surface(&ev.surface) else { continue };
            let position = LogicalPosition::new(ev.position.0 as f32, ev.position.1 as f32);
            let event = match ev.kind {
                PointerEventKind::Enter { .. } | PointerEventKind::Motion { .. } => WindowEvent::PointerMoved { position },
                PointerEventKind::Leave { .. } => WindowEvent::PointerExited,
                PointerEventKind::Press { button: 0x110, .. } => WindowEvent::PointerPressed { position, button: PointerEventButton::Left },
                PointerEventKind::Release { button: 0x110, .. } => WindowEvent::PointerReleased { position, button: PointerEventButton::Left },
                _ => continue,
            };
            let _ = s.window.window().dispatch_event_with_result(event);
        }
    }
}

impl ShmHandler for App {
    fn shm_state(&mut self) -> &mut Shm {
        &mut self.shm
    }
}

delegate_registry!(App);

impl ProvidesRegistryState for App {
    fn registry(&mut self) -> &mut RegistryState {
        &mut self.registry
    }
    registry_handlers![OutputState, SeatState];
}

smithay_client_toolkit::delegate_dispatch2!(App);
