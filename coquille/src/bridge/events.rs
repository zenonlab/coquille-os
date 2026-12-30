//! What the compositor SAYS to the bridge: closed, configured, scaled, keyboard, pointer, screens. The bridge is its own
//! Wayland state (22/12/2026: these handlers lived on the core's `App`); what concerns a piece goes to the core's queue.

use coquille_bus::{Address, Event};

use super::*;

/// Wayland objects without events (scale manager, viewporter and viewport of a surface).
pub(super) struct WithoutEvent;

impl Dispatch2<WpFractionalScaleManagerV1, Bridge> for WithoutEvent {
    fn event(&self, _: &mut Bridge, _: &WpFractionalScaleManagerV1, _: wp_fractional_scale_manager_v1::Event, _: &Connection, _: &QueueHandle<Bridge>) {}
}
impl Dispatch2<WpViewporter, Bridge> for WithoutEvent {
    fn event(&self, _: &mut Bridge, _: &WpViewporter, _: wp_viewporter::Event, _: &Connection, _: &QueueHandle<Bridge>) {}
}
impl Dispatch2<WpViewport, Bridge> for WithoutEvent {
    fn event(&self, _: &mut Bridge, _: &WpViewport, _: wp_viewport::Event, _: &Connection, _: &QueueHandle<Bridge>) {}
}

/// Preferred scale sent by the compositor for ONE surface (the one it carries).
pub(super) struct DataScale(pub(super) wl_surface::WlSurface);

impl Dispatch2<WpFractionalScaleV1, Bridge> for DataScale {
    fn event(&self, p: &mut Bridge, _: &WpFractionalScaleV1, ev: wp_fractional_scale_v1::Event, _: &Connection, _: &QueueHandle<Bridge>) {
        if let wp_fractional_scale_v1::Event::PreferredScale { scale } = ev {
            p.change_scale(&self.0, scale);
        }
    }
}

/// Keyboard data (wl_keyboard), handled here and not by SCTK (its keyboard feature pulls the xkbcommon crate).
struct DataKeyboard;

impl Dispatch2<wl_keyboard::WlKeyboard, Bridge> for DataKeyboard {
    fn event(&self, p: &mut Bridge, _: &wl_keyboard::WlKeyboard, ev: wl_keyboard::Event, _: &Connection, _: &QueueHandle<Bridge>) {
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
                        left = Some((p.surfaces[i].piece, IdSurface::new(i, p.surfaces.generation(i))));
                    }
                }
                p.stop_repetition();
                if let Some((piece, id)) = left {
                    p.file.push(Address::Piece(piece), Event::WindowLeft(id));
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

impl Bridge {
    /// The compositor closed surface `i` (a layer or a window): hidden, never the whole program, and its piece
    /// told through `WindowClosed`. ONE door for both handlers (guard 90 found the two copies on 07/12/2026).
    fn closed_by_compositor(&mut self, i: usize) {
        let piece = self.surfaces[i].piece;
        let id = IdSurface::new(i, self.surfaces.generation(i));
        self.hide(id);
        self.file.push(Address::Piece(piece), Event::WindowClosed(id));
    }
}

impl LayerShellHandler for Bridge {
    /// The compositor closed the surface (screen removed...): it is hidden, never the whole program, and the
    /// owning piece KNOWS it (`WindowClosed`). 🛑 Without this message, the bar still believed it served the removed
    /// screen and never came back when plugged again (route 22-ecrans RED on 29/11).
    fn closed(&mut self, _: &Connection, _: &QueueHandle<Self>, layer: &LayerSurface) {
        if let Some(i) = self.index(layer.wl_surface()) {
            eprintln!("coquille: surface « {} » closed by the compositor", self.surfaces[i].decl.name());
            self.closed_by_compositor(i);
        }
    }

    fn configure(&mut self, _: &Connection, _: &QueueHandle<Self>, layer: &LayerSurface, c: LayerSurfaceConfigure, _: u32) {
        self.wait_compositor.answered(std::time::Instant::now());
        if let Some(i) = self.index(layer.wl_surface()) {
            self.setup(i, c.new_size.0, c.new_size.1);
        }
    }
}

impl WindowHandler for Bridge {
    /// Close asked (Super+Q): the window is HIDDEN (buffer given back), the component kept, and the owning
    /// piece knows it (`WindowClosed`) to cancel what was waiting for the user (D-Bus agents...).
    fn request_close(&mut self, _: &Connection, _: &QueueHandle<Self>, w: &Window) {
        if let Some(i) = self.index(w.wl_surface()) {
            self.closed_by_compositor(i);
        }
    }

    fn configure(&mut self, _: &Connection, _: &QueueHandle<Self>, w: &Window, c: WindowConfigure, _: u32) {
        self.wait_compositor.answered(std::time::Instant::now());
        if let Some(i) = self.index(w.wl_surface()) {
            let (l, h) = match &self.surfaces[i].decl {
                Declaration::Window(f) => size_window(c.new_size, (f.width, f.height)),
                Declaration::SurfaceLayer(_) => return,
            };
            self.setup(i, l, h);
        }
    }
}

/// Size retained for a window: the compositor's if it is given, otherwise the declared size (protocol:
/// « no size = up to the client »). PURE function (tested).
pub(super) fn size_window(proposed: (Option<std::num::NonZeroU32>, Option<std::num::NonZeroU32>), declared: (u32, u32)) -> (u32, u32) {
    (proposed.0.map_or(declared.0, |v| v.get()), proposed.1.map_or(declared.1, |v| v.get()))
}

impl CompositorHandler for Bridge {
    /// WHOLE scale of the compositor: only for a surface without fractional scale (which is exact:
    /// Hyprland also sends 2 for a screen at 150 %, to ignore).
    fn scale_factor_changed(&mut self, _: &Connection, _: &QueueHandle<Self>, ws: &wl_surface::WlSurface, factor: i32) {
        let fractional = self.index(ws).is_some_and(|i| self.surfaces[i].scale_wl.is_some());
        if !fractional && factor > 0 {
            self.change_scale(ws, factor as u32 * 120);
        }
    }
    fn transform_changed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: wl_output::Transform) {}
    /// Image displayed during an animation: the loop wakes up and `draw_all` paints the next step.
    fn frame(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: u32) {}
    fn surface_enter(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: &wl_output::WlOutput) {}
    fn surface_leave(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: &wl_output::WlOutput) {}
}

impl OutputHandler for Bridge {
    fn output_state(&mut self) -> &mut OutputState {
        &mut self.exited
    }
    // Screen plugged, removed or renamed ⇒ the pieces read `screens()` again (bar on each screen).
    fn new_output(&mut self, _: &Connection, _: &QueueHandle<Self>, o: wl_output::WlOutput) {
        eprintln!("coquille: Wayland output added: {:?}", self.exited.info(&o).and_then(|i| i.name));
        self.file.push(Address::All, Event::ScreensChanges);
    }
    fn update_output(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {
        self.file.push(Address::All, Event::ScreensChanges);
    }
    fn output_destroyed(&mut self, _: &Connection, _: &QueueHandle<Self>, o: wl_output::WlOutput) {
        eprintln!("coquille: Wayland output removed: {:?}", self.exited.info(&o).and_then(|i| i.name));
        self.file.push(Address::All, Event::ScreensChanges);
    }
}

impl SeatHandler for Bridge {
    fn seat_state(&mut self) -> &mut SeatState {
        &mut self.seats
    }
    fn new_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat) {}
    fn new_capability(&mut self, _: &Connection, qh: &QueueHandle<Self>, seat: wl_seat::WlSeat, cap: Capability) {
        let p = self;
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
            self.pointer = None;
        }
        if cap == Capability::Keyboard {
            if let Some(k) = self.keyboard.take() {
                k.release();
            }
            self.stop_repetition();
        }
    }
    fn remove_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat) {}
}

impl PointerHandler for Bridge {
    fn pointer_frame(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_pointer::WlPointer, events: &[PointerEvent]) {
        let p = self;
        for ev in events {
            if matches!(ev.kind, PointerEventKind::Enter { .. }) {
                if let Some(ptr) = &p.pointer {
                    let _ = ptr.set_cursor(&p.conn, CursorIcon::Default);
                }
            }
            let Some(i) = p.index(&ev.surface) else { continue };
            match ev.kind {
                PointerEventKind::Enter { .. } => p.pointer_on = Some(IdSurface::new(i, p.surfaces.generation(i))),
                PointerEventKind::Leave { .. } => p.pointer_on = None,
                _ => {}
            }
            let position = LogicalPosition::new(ev.position.0 as f32, ev.position.1 as f32);
            let mouse_button = |b: u32| match b {
                0x110 => Some(PointerEventButton::Left),
                0x111 => Some(PointerEventButton::Right),
                0x112 => Some(PointerEventButton::Middle),
                0x113 => Some(PointerEventButton::Back),
                0x114 => Some(PointerEventButton::Forward),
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

impl ShmHandler for Bridge {
    fn shm_state(&mut self) -> &mut Shm {
        &mut self.shm
    }
}

smithay_client_toolkit::delegate_registry!(Bridge);

impl ProvidesRegistryState for Bridge {
    fn registry(&mut self) -> &mut RegistryState {
        &mut self.registry
    }
    registry_handlers![OutputState, SeatState];
}

smithay_client_toolkit::delegate_dispatch2!(Bridge);
