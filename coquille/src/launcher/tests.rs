use super::*;

#[test]
fn modes_go_back() {
    assert_eq!(Mode::from_argument(""), Some(Mode::Applications));
    for m in Mode::ALL {
        assert_eq!(Mode::from_argument(m.text()), Some(m));
    }
    assert_eq!(Mode::from_argument("drun"), None);
}

#[test]
fn normal_fixed_size_window() {
    // Normal window (rounded by Hyprland), fixed size = the one ui.slint draws.
    let s = spec();
    assert_eq!(s, SpecWindow::fixed("coquille-lanceur", "Launcher", 720, 528));
    assert_eq!(s.validate(), Ok(()));
}

/// The centred floating rule of hyprland.lua aims EXACTLY at the window's class (otherwise: launcher
/// tiled, fullscreen). Red if one changes without the other.
#[test]
fn launcher_hyprland_rule() {
    let lua = std::fs::read_to_string(crate::preview_memory::repo().join("hyprland.lua")).unwrap();
    let rule = lua.lines().find(|l| l.contains(&format!("class = \"^{}$\"", spec().app_id))).expect("launcher rule absent from hyprland.lua");
    assert!(rule.contains("float = true") && rule.contains("center = true"), "{rule}");
}

/// The typing of an emoji waits until the active window is NO LONGER the launcher (red if it left on
/// the `activewindow` of the launcher itself: emoji lost).
#[test]
fn typing_only_once_the_keyboard_left_the_launcher() {
    assert!(!typing_ready("coquille-lanceur"));
    assert!(typing_ready("foot"));
    assert!(typing_ready(""), "no active window: the keyboard did leave the launcher");
}

#[test]
fn keys_and_thousands() {
    assert_eq!(key_from(LauncherKey::Enter), Key::Input);
    assert_eq!(key_from(LauncherKey::PageUp), Key::PageTop);
    assert_eq!(thousands(1923), "1\u{A0}923");
    assert_eq!(thousands(100), "100");
}

/// VISUAL PREVIEW (not a logic test): renders each mode in SOFTWARE rendering into PPMs.
/// `APERCU=<folder> cargo test apercu -- --ignored`; then `magick x.ppm x.png`.
#[test]
#[ignore]
fn preview() {
    use slint::platform::software_renderer::{MinimalSoftwareWindow, PremultipliedRgbaColor, RepaintBufferType, TargetPixel};
    #[derive(Clone, Copy)]
    struct Rgb8Pixel {
        r: u8,
        g: u8,
        b: u8,
    }
    impl Rgb8Pixel {
        fn new(r: u8, g: u8, b: u8) -> Self {
            Rgb8Pixel { r, g, b }
        }
    }
    impl TargetPixel for Rgb8Pixel {
        fn blend(&mut self, c: PremultipliedRgbaColor) {
            use crate::bridge::over;
            self.r = over(self.r, c.red, c.alpha);
            self.g = over(self.g, c.green, c.alpha);
            self.b = over(self.b, c.blue, c.alpha);
        }
        fn from_rgb(r: u8, g: u8, b: u8) -> Self {
            Rgb8Pixel { r, g, b }
        }
    }
    struct P(Rc<MinimalSoftwareWindow>);
    impl slint::platform::Platform for P {
        fn create_window_adapter(&self) -> Result<Rc<dyn slint::platform::WindowAdapter>, slint::PlatformError> {
            Ok(self.0.clone())
        }
    }
    let folder = crate::preview_memory::folder().expect("APERCU = folder of the images");
    let f = MinimalSoftwareWindow::new(RepaintBufferType::NewBuffer);
    slint::platform::set_platform(Box::new(P(f.clone()))).unwrap();
    let ui = Launcher::new().unwrap();
    ui.set_modes(names_modes());
    f.set_size(slint::PhysicalSize::new(WIDTH, HEIGHT));
    let root = crate::preview_memory::repo();
    let mut icons = HashMap::new();
    let mut render = |name: &str, e: &State, d: &Data| {
        ui.set_request(e.request.clone().into());
        push_view(&ui, e, d, &mut icons);
        f.request_redraw();
        let mut px = vec![Rgb8Pixel::new(0, 0, 0); (WIDTH * HEIGHT) as usize];
        f.draw_if_needed(|r| {
            r.render(&mut px, WIDTH as usize);
        });
        let mut o = format!("P6\n{WIDTH} {HEIGHT}\n255\n").into_bytes();
        for p in &px {
            o.extend_from_slice(&[p.r, p.g, p.b]);
        }
        std::fs::write(folder.join(format!("piece-lanceur-{name}.ppm")), o).unwrap();
    };
    // Applications: FIXED set (the desktop's packages), Papirus icons if present on the rendering machine.
    let mut d = Data::default();
    let l = apps::languages("en_US");
    let all = |_: &str| true;
    let frame = apps::Frame { languages: &l, desktops: &[], exists: &all };
    for (n, g, i) in [
        ("Thunar File Manager", "File Manager", "org.xfce.thunar"),
        ("Foot", "Terminal", "foot"),
        ("Loupe", "Image Viewer", "org.gnome.Loupe"),
        ("Papers", "Document Viewer", "org.gnome.Papers"),
        ("mpv", "Multimedia Player", "mpv"),
        ("PulseAudio Volume Control", "Sound Settings", "multimedia-volume-control"),
        ("Archive Manager", "Archives", "org.gnome.FileRoller"),
        ("Blueman", "Bluetooth", "blueman"),
        ("Network Connections", "Network", "preferences-system-network"),
    ] {
        let t = format!("[Desktop Entry]\nType=Application\nName={n}\nGenericName={g}\nExec=x\nIcon={i}\n");
        d.apps.push(apps::parse(n, &t, &frame).unwrap());
    }
    let mut e = State::new(Mode::Applications);
    e.filter(&d);
    render("applications", &e, &d);
    // Emojis: « fusée ».
    let d = Data { emojis: sources::parse_emojis(&std::fs::read_to_string(root.join("emojis-fr.txt")).unwrap()), ..Default::default() };
    let mut e = State::new(Mode::Emojis);
    e.type_text("fusée", &d);
    render("emojis", &e, &d);
    // Clipboard: one pinned + fictitious history.
    let mut d = Data { clips_loaded: true, ..Default::default() };
    d.clips = sources::parse_cliphist("12\tgit commit -F message.txt\n11\thttps://wiki.archlinux.org/title/Hyprland\n10\tMeeting Thursday 2 pm, room B\n9\t[[ binary data 48 KiB png 640x480 ]]\n".as_bytes(), 100);
    d.pins.toggle("address@example.org").unwrap();
    let mut e = State::new(Mode::ClipBoard);
    e.filter(&d);
    e.key(Key::Bottom);
    render("presse-papiers", &e, &d);
    // Help: taken from the repository's hyprland.lua.
    let d = Data { help: sources::parse_help(&std::fs::read_to_string(root.join("hyprland.lua")).unwrap()), ..Default::default() };
    let mut e = State::new(Mode::Help);
    e.filter(&d);
    render("aide", &e, &d);
    // Power: countdown on « Shut down ».
    let d = Data::default();
    let mut e = State::new(Mode::Power);
    e.filter(&d);
    e.key(Key::Digit(4));
    render("alimentation", &e, &d);
    // « / » prefix: list of the modes.
    let mut e = State::new(Mode::Applications);
    e.type_text("/", &d);
    render("modes", &e, &d);
}
