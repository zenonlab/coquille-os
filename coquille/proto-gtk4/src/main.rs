//! Prototype B of the « coquille » bench: bar + dock in GTK 4 (gtk4-rs) on wlr-layer-shell surfaces
//! (gtk4-layer-shell), rendering forced onto the PROCESSOR. Content IDENTICAL to prototype A (proto-slint).
//!
//! ⚠️ REQUIRED: `GSK_RENDERER=cairo` and `GDK_DISABLE=gl,vulkan` (docs.gtk.org/gtk4/running.html),
//! set below BEFORE `gtk::init` so that the prototype does not depend on its launcher. Without them,
//! GTK renders through the card (OpenGL/Vulkan) and takes graphics memory: the bench would be wrong.
//! ⚠️ NEVER use `gtk::Application`: it takes a name on D-Bus (connection, extra wake-ups)
//! that a shell does not need; `gtk::init` + `glib::MainLoop` are enough.
//! ⚠️ NEVER add a polling loop: Hyprland socket watched by GLib, timer
//! aligned on the minute.

#[path = "../../commun/hypr.rs"]
mod hypr;

use std::cell::{Cell, RefCell};
use std::rc::Rc;

use gtk4 as gtk;
use gtk::gio::prelude::*;
use gtk::prelude::*;
use gtk::{gio, glib};
use gtk4_layer_shell::{Edge, KeyboardMode, Layer, LayerShell};

const CSS: &str = "
window.barre { background: #16161e; border-bottom: 1px solid #2a2e42; }
.points { margin-left: 10px; }
.point { min-width: 8px; min-height: 8px; border-radius: 4px; margin: 0 4px; background: #3b4261; }
.point.actif { background: #7dcfff; }
.heure { font-family: Inter; font-size: 14px; color: #c0caf5; }
window.dock { background: transparent; }
.boite { background: #16161e; border: 1px solid #2a2e42; border-radius: 16px; padding: 6px 10px; }
.boite button { background: none; border: none; box-shadow: none; outline: none; border-radius: 10px;
                padding: 6px; margin: 0 2px; min-width: 0; min-height: 0; }
.boite button:hover { background: #2a2e42; }
";

/// Same icons, same fallback names as prototype A.
const ICONS: [&[&str]; 4] = [
    &["org.xfce.thunar", "system-file-manager"],
    &["utilities-terminal"],
    &["image-viewer"],
    &["preferences-system"],
];

fn hour() -> String {
    glib::DateTime::now_local()
        .and_then(|d| d.format("%H:%M"))
        .map(|s| s.to_string())
        .unwrap_or_else(|_| "--:--".into())
}

fn arm_minute(label: gtk::Label) {
    // ONE wake-up per minute, aligned on the change of minute; it re-arms itself.
    glib::timeout_add_local_once(hypr::delay_next_minute(), move || {
        label.set_text(&hour());
        arm_minute(label);
    });
}

fn show_desktop(points: &[gtk::Box], active: i32) {
    for (i, p) in points.iter().enumerate() {
        if i as i32 + 1 == active {
            p.add_css_class("actif");
        } else {
            p.remove_css_class("actif");
        }
    }
}

fn main() {
    // SAFETY: set before any thread and before gtk::init (no other thread exists yet).
    unsafe {
        std::env::set_var("GSK_RENDERER", "cairo");
        std::env::set_var("GDK_DISABLE", "gl,vulkan");
    }
    gtk::init().expect("GTK 4: no display");

    if let Some(settings) = gtk::Settings::default() {
        settings.set_gtk_icon_theme_name(Some("Papirus-Dark"));
    }
    let css = gtk::CssProvider::new();
    css.load_from_string(CSS);
    // Priority above STYLE_PROVIDER_PRIORITY_USER (800): the user's gtk.css does not change the bench.
    gtk::style_context_add_provider_for_display(&gtk::gdk::Display::default().expect("display"), &css, 900);

    // --- Bar ---
    let bar = gtk::Window::new();
    bar.add_css_class("barre");
    bar.init_layer_shell();
    bar.set_namespace(Some("coquille-barre"));
    bar.set_layer(Layer::Top);
    bar.set_anchor(Edge::Top, true);
    bar.set_anchor(Edge::Left, true);
    bar.set_anchor(Edge::Right, true);
    bar.set_keyboard_mode(KeyboardMode::None);
    bar.set_exclusive_zone(32);
    bar.set_default_size(-1, 32);
    let center = gtk::CenterBox::new();
    center.set_size_request(-1, 31); // + 1 px bottom line = 32 px
    let container_points = gtk::Box::new(gtk::Orientation::Horizontal, 0);
    container_points.add_css_class("points");
    container_points.set_valign(gtk::Align::Center);
    let points: Vec<gtk::Box> = (0..hypr::NB_DESKTOPS)
        .map(|_| {
            let p = gtk::Box::new(gtk::Orientation::Horizontal, 0);
            p.add_css_class("point");
            p.set_valign(gtk::Align::Center);
            container_points.append(&p);
            p
        })
        .collect();
    let label = gtk::Label::new(Some(&hour()));
    label.add_css_class("heure");
    center.set_start_widget(Some(&container_points));
    center.set_center_widget(Some(&label));
    bar.set_child(Some(&center));
    show_desktop(&points, hypr::desktop_active().unwrap_or_else(|| {
        eprintln!("Hyprland unreachable: active desktop unknown");
        1
    }));
    arm_minute(label);

    // --- Dock ---
    let dock = gtk::Window::new();
    dock.add_css_class("dock");
    dock.init_layer_shell();
    dock.set_namespace(Some("coquille-dock"));
    dock.set_layer(Layer::Top);
    dock.set_anchor(Edge::Bottom, true);
    dock.set_margin(Edge::Bottom, 10);
    dock.set_keyboard_mode(KeyboardMode::None);
    dock.auto_exclusive_zone_enable();
    let container = gtk::Box::new(gtk::Orientation::Horizontal, 0);
    container.add_css_class("boite");
    for names in ICONS {
        let image = gtk::Image::from_gicon(&gio::ThemedIcon::from_names(names));
        image.set_pixel_size(36);
        let button = gtk::Button::new();
        button.set_child(Some(&image));
        button.set_focusable(false);
        container.append(&button);
    }
    dock.set_child(Some(&container));

    // --- First image: BOTH windows have finished their first drawing (after-paint) ---
    let remaining = Rc::new(Cell::new(2u8));
    for f in [&bar, &dock] {
        let remaining = remaining.clone();
        f.connect_map(move |w| {
            let Some(clock) = w.frame_clock() else { return };
            let id: Rc<RefCell<Option<glib::SignalHandlerId>>> = Rc::new(RefCell::new(None));
            let id2 = id.clone();
            let remaining = remaining.clone();
            let h2 = clock.clone();
            *id.borrow_mut() = Some(clock.connect_after_paint(move |_| {
                if let Some(i) = id2.borrow_mut().take() {
                    h2.disconnect(i);
                }
                remaining.set(remaining.get() - 1);
                if remaining.get() == 0 {
                    hypr::announce_first_image();
                }
            }));
        });
    }
    bar.present();
    dock.present();

    // --- Workspaces: GLib wakes us when Hyprland writes on .socket2.sock ---
    match hypr::open_events() {
        Some(stream) => {
            let socket = gio::Socket::from_fd(stream.into()).expect("Hyprland socket for GLib");
            // ⚠️ REQUIRED: a GSocket is BLOCKING by default (`blocking` property, whatever the
            // descriptor's O_NONBLOCK); `receive` then waits for the next data instead of returning
            // WouldBlock, and the GTK loop stays frozen after the first event (seen 28/11: frozen dots).
            socket.set_blocking(false);
            let lines = RefCell::new(hypr::Lines::default());
            let source = SocketExtManual::create_source(
                &socket,
                glib::IOCondition::IN | glib::IOCondition::HUP | glib::IOCondition::ERR,
                None::<&gio::Cancellable>,
                Some("hyprland-evenements"),
                glib::Priority::DEFAULT,
                move |s, _| {
                    let mut buffer = [0u8; 4096];
                    loop {
                        match s.receive(&mut buffer[..], None::<&gio::Cancellable>) {
                            Ok(0) => {
                                eprintln!("Hyprland event socket closed");
                                return glib::ControlFlow::Break;
                            }
                            Ok(n) => lines.borrow_mut().push(&buffer[..n], |l| {
                                if let Some(b) = hypr::desktop_of_line(l) {
                                    show_desktop(&points, b);
                                }
                            }),
                            Err(e) if e.matches(gio::IOErrorEnum::WouldBlock) => return glib::ControlFlow::Continue,
                            Err(e) => {
                                eprintln!("Hyprland socket: {e}");
                                return glib::ControlFlow::Break;
                            }
                        }
                    }
                },
            );
            source.attach(None);
        }
        None => eprintln!("Hyprland event socket not found"),
    }

    glib::MainLoop::new(None, false).run();
}
