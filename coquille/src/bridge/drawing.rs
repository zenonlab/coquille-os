//! What the loop asks of a surface: click, write, scroll, set up, draw, keys.
use super::*;

impl Bridge {
    /// ACTIVATES the point (x, y) of a VISIBLE surface by events injected into ITS Slint window (AT-SPI
    /// `DoAction`): the user's mouse does not move. 🛑 Never ydotool nor the Wayland pointer here.
    /// True ONLY if an element TOOK the press and released it (`WindowEventDispatchResult::Accepted`, Slint):
    /// never « done » on a click that fell into the void (the client retries). The hover is given back afterwards
    /// (`PointerExited`): the real pointer takes it back at its next move.
    pub fn activate(&self, id: IdSurface, x: f32, y: f32) -> bool {
        let Some(s) = self.surfaces.get(id.slot(), id.generation()).filter(|s| s.layer.is_some()) else { return false };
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
        let Some(s) = self.surfaces.get(id.slot(), id.generation()).filter(|s| s.layer.is_some()) else { return false };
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
        let s = self.surfaces.get(id.slot(), id.generation()).filter(|s| s.layer.is_some())?;
        let w = s.window.window();
        Some(w.size().to_logical(w.scale_factor()).height)
    }

    /// Area of a visible surface ([left, top, right, bottom]) where the element whose box is `own` can be SEEN: what the
    /// list or page that clips it shows of the window. Outside it, a click at the element's centre lands on another one.
    pub fn view_of(&self, id: IdSurface, own: [f32; 4]) -> Option<[f32; 4]> {
        let s = self.surfaces.get(id.slot(), id.generation()).filter(|s| s.layer.is_some())?;
        let w = s.window.window();
        let size = w.size().to_logical(w.scale_factor());
        Some(clip::view(clip::clip_of(&clip::visible_items(w), own), size.width, size.height))
    }

    /// Wheel at the point (x, y) of the surface, `dy` logical pixels (like the user). True = an element took it.
    pub fn scroll(&self, id: IdSurface, x: f32, y: f32, dy: f32) -> bool {
        let Some(s) = self.surfaces.get(id.slot(), id.generation()).filter(|s| s.layer.is_some()) else { return false };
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
        self.surfaces.get(id.slot(), id.generation()).is_some_and(|s| s.layer.is_some())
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

    pub(super) fn index(&self, ws: &wl_surface::WlSurface) -> Option<usize> {
        self.surfaces.position(|s| s.layer.as_ref().is_some_and(|c| c.wl_surface() == ws))
    }

    /// LOGICAL size received from the compositor (or scale changed) ⇒ buffer at the REAL size of the screen.
    /// 🛑 The buffer is `size_buffer(logical, scale)` pixels and the viewport (`wp_viewport`) puts it onto the logical
    /// size: at 150 %, the text is drawn by Slint at 150 %, SHARP (without it, Hyprland enlarges an image at 100 %:
    /// blurry). Without viewport, only a WHOLE scale is possible (`set_buffer_scale`). Scale 100 %: nothing
    /// changes, not one byte more.
    pub(super) fn setup(&mut self, i: usize, width: u32, height: u32) {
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
        for (i, s) in self.surfaces.live_mut() {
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
    pub(super) fn change_scale(&mut self, ws: &wl_surface::WlSurface, scale: u32) {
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

    pub(super) fn stop_repetition(&mut self) {
        if let Some((_, token)) = self.repetition.take() {
            self.timers.stop(token);
        }
    }

    pub(super) fn key(&mut self, evdev: u32, pressed: bool) {
        let (Some(plan), Some(i)) = (self.plan.as_ref(), self.focus_keyboard) else { return };
        let (sym, text) = plan.key(evdev);
        keyboard::note_key(evdev);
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
                let tick: Tick = Box::new(move |bridge| {
                    let i = bridge.focus_keyboard?;
                    // Another key released meanwhile must not lend its place to this one.
                    keyboard::note_key(evdev);
                    bridge.surfaces[i].window.window().dispatch_event(WindowEvent::KeyPressRepeated { text: t.clone().into() });
                    Some(interval)
                });
                let token = self.timers.start(Duration::from_millis(delay.max(0) as u64), tick);
                if let Some(j) = token {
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
