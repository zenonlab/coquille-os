use super::*;

/// Guard (30/11): every end of program redraws the page, once, for all the sections.
#[test]
fn program_end_redraws_the_page() {
    let source = include_str!("mod.rs");
    let arm = |s: &str| -> bool {
        let Some(i) = s.find("Event::ProcessFinished { pid, code } =>") else { return false };
        let end = s[i..].find("Event::Fd { token: TOKEN_HARDWARE }").map_or(s.len(), |f| i + f);
        s[i..end].contains("self.display();")
    };
    assert!(arm(source), "ProcessFinished no longer redraws the page");
    let sabotaged = source.replacen("                self.display();\n            }\n            Event::Fd { token: TOKEN_HARDWARE }", "            }\n            Event::Fd { token: TOKEN_HARDWARE }", 1);
    assert!(!arm(&sabotaged), "guard blind to the removal of the redraw");
}

/// 🛑 The agents (Wi-Fi password, Bluetooth pairing) answer the SYSTEM bus only (06/12/2026: the piece also
/// listens on the session bus for settings by key; a session program calling the agent path would be handed
/// the typed password). Needles assembled so this test does not count itself.
#[test]
fn agents_never_reached_from_the_session_bus() {
    let source = include_str!("mod.rs");
    let arm = concat!("WhichBus::System => self.call_", "agent(call, ctx),");
    let routed = |s: &str| s.contains(arm) && s.matches(concat!("self.call_", "agent(")).count() == 1;
    assert!(routed(source), "call_agent reachable from another bus than the system bus");
    let sabotaged = source.replacen(arm, concat!("_ => self.call_", "agent(call, ctx),"), 1);
    assert!(!routed(&sabotaged), "guard blind to an agent reached from every bus");
}

/// 🛑 A radio is switched by `switch_radio` only (06/12/2026, route 73: answered on the Set reply, the Wi-Fi key
/// read the OLD value; NetworkManager and BlueZ announce the property after). Needles assembled: not counted.
#[test]
fn radios_read_again_after_their_switch() {
    let source = concat!(include_str!("mod.rs"), include_str!("actions.rs"), include_str!("replies.rs"), include_str!("radios_piece.rs"));
    let plain = |s: &str| {
        s.lines().any(|l| l.contains(concat!("self.set_", "prop(")) && (l.contains(concat!("\"Wireless", "Enabled\"")) || l.contains(concat!("\"Pow", "ered\""))))
    };
    assert!(!plain(source), "a radio switched by set_prop: its key answers before the property changes");
    let sabotaged = source.replacen(concat!("self.switch_", "radio(ctx, Radio::Wifi, *b)"),
        concat!("self.set_", "prop(ctx, NM, NM_PATH, NM, \"Wireless", "Enabled\", Value::Boolean(*b), \"Wi-Fi\")"), 1);
    assert!(plain(&sabotaged), "guard blind to a radio switched by set_prop");
}

#[test]
fn system_error_said_translated() {
    let absent = "org.freedesktop.DBus.Error.NameHasNoOwner";
    assert_eq!(phrase_error(&Wait::BzObjects, absent), "Bluetooth unavailable: the bluetooth service is not running.");
    assert_eq!(phrase_error(&Wait::NmMain, "org.freedesktop.DBus.Error.ServiceUnknown"), "Wi-Fi unavailable: NetworkManager is not running.");
    assert_eq!(phrase_error(&Wait::NmConnections, "org.freedesktop.NetworkManager.Fail"), "Wi-Fi: the request failed.");
    for a in [Wait::BzObjects, Wait::NmDevices] {
        assert!(!phrase_error(&a, absent).contains("org."), "raw D-Bus name on screen");
    }
    // Gesture refused by the policy (seen on 29/11: « Insufficient privileges » as is on screen).
    assert_eq!(phrase_action("Wi-Fi connection", "org.freedesktop.NetworkManager.PermissionDenied"), "Wi-Fi connection: insufficient rights.");
    assert_eq!(phrase_action("Bluetooth", "org.bluez.Error.Failed"), "Bluetooth: the request failed.");
    assert_eq!(phrase_action("Pairing", "org.bluez.Error.AuthenticationFailed"), "Pairing: authentication refused.");
    assert_eq!(phrase_action("Time zone", "org.freedesktop.DBus.Error.ServiceUnknown"), "Time zone: the service is not running.");
}

#[test]
fn login_read_from_account_database() {
    assert!(!login().is_empty(), "the user running the tests has an account");
}

#[test]
fn dictation_list_from_announcement() {
    let l = lines_dictation(&[("canary-fr", "Français".into()), ("parakeet", "25 langues".into())], "parakeet");
    assert_eq!(l.len(), 2);
    assert_eq!((l[0].code.as_str(), l[0].chosen), ("canary-fr", false));
    assert_eq!((l[1].label.as_str(), l[1].chosen), ("25 langues", true), "only one chosen, the announced one");
    assert_eq!(l[1].detail.as_str(), "", "without « — »: a single line");
    let p = lines_dictation(&[("parakeet", "25 langues européennes, détectées seules — Parakeet, 465 Mo à télécharger".into())], "parakeet");
    assert_eq!((p[0].label.as_str(), p[0].detail.as_str()), ("25 langues européennes, détectées seules", "Parakeet, 465 Mo à télécharger"));
    assert!(lines_dictation(&[("canary-fr", "Français".into())], "inconnu").iter().all(|x| !x.chosen));
}

#[test]
fn sections_go_back() {
    assert_eq!(Section::from_argument(""), Some(Section::Sound));
    for (i, s) in Section::ALL.into_iter().enumerate() {
        assert_eq!(Section::from_argument(s.text()), Some(s));
        assert_eq!(s.index(), i as i32);
    }
    assert_eq!(Section::from_argument("audio"), None);
}

#[test]
fn window_valid() {
    assert_eq!(spec().validate(), Ok(()));
}

#[test]
fn wifi_agent_without_interaction_answers_at_once() {
    // GetSecrets without ALLOW_INTERACTION: the agent must NEVER defer (NetworkManager would wait).
    let conn = wifi::settings_new(b"Maison", wifi::Security::Open, "", "zoe").unwrap();
    let mut m = Message::call(":1.1", wifi::PATH_AGENT, wifi::IFACE_AGENT, "GetSecrets").unwrap();
    m.add(&[conn, Value::Path("/c/1".into()), Value::Str("802-11-wireless-security".into()), Value::Array("s".into(), vec![]), Value::U32(0)]).unwrap();
    let args = m.arguments();
    let flags = args.get(4).and_then(integer).unwrap_or(0);
    assert!(!wifi::interaction_allowed(flags));
    assert_eq!(args.first().and_then(wifi::ssid_of_settings), Some(b"Maison".to_vec()));
}

/// RENDERING of each section as an image (visual proof), started BY HAND:
/// `cargo test rendu_des_sections -- --ignored`; images in `$APERCU` (`preview_memory::folder`, default: temporary folder).
/// 🛑 Fake demonstration data only; no image of the operator is read (wallpapers = flat colours of the theme).
/// The panel on the test platform, every window at the panel's size, shown: ONE door for the render of the
/// sections and the target test (guard 90 found the copy on 07/12/2026).
fn shown_bare() -> (PanelSettings, Vec<Rc<slint::platform::software_renderer::MinimalSoftwareWindow>>) {
    use slint::platform::software_renderer::MinimalSoftwareWindow;
    let last = Rc::new(std::cell::RefCell::new(None::<Rc<MinimalSoftwareWindow>>));
    slint::platform::set_platform(Box::new(crate::bridge::ShellPlatform { last: last.clone() })).expect("plateforme");
    let (ui, windows) = PanelSettings::new_bare(|| last.borrow_mut().take().expect("window")).expect("composant");
    let (l, h) = (spec().width, spec().height);
    for w in &windows {
        w.set_size(slint::PhysicalSize::new(l, h));
    }
    ui.show().expect("montrer");
    (ui, windows)
}

#[test]
#[ignore]
fn render_of_sections() {
    let (ui, windows) = shown_bare();
    let (l, h) = (spec().width, spec().height);
    let p = demo();
    p.models.plug(&ui);
    let mut p = p;
    p.ui = Some(ui);
    p.display();
    let ui = p.ui.as_ref().unwrap();
    let theme = ui.theme();
    let tints = [theme.get_blue(), theme.get_violet(), theme.get_card(), theme.get_neon(), theme.get_highlight()];
    let backgrounds: Vec<Thumbnail> = tints
        .iter()
        .enumerate()
        .map(|(i, c)| {
            let mut b = slint::SharedPixelBuffer::<slint::Rgb8Pixel>::new(240, 135);
            let c = c.to_argb_u8();
            for (k, px) in b.make_mut_slice().iter_mut().enumerate() {
                let t = (k % 240) as u16;
                let m = |v: u8| ((v as u16 * (160 + t / 3)) / 240).min(255) as u8;
                *px = slint::Rgb8Pixel { r: m(c.red), g: m(c.green), b: m(c.blue) };
            }
            Thumbnail { path: format!("/demo/{i}.png").into(), image: slint::Image::from_rgb8(b), active: i == 1 }
        })
        .collect();
    p.models.backgrounds.set_vec(backgrounds);
    ui.set_backgrounds_folder("~/Images/fonds".into());
    ui.set_pwd("bonsoir".into());
    // Dictation list as the dictation piece announces it (labels copied from `dictation::model::Choice::label`).
    p.models.dictation.set_vec(lines_dictation(
        &[
            ("canary-fr", "French — Canary, 154 MB to download".into()),
            ("canary-en", "English — Canary, 154 MB to download".into()),
            ("canary-de", "German — Canary, 154 MB to download".into()),
            ("canary-es", "Spanish — Canary, 154 MB to download".into()),
            ("parakeet", "25 European languages, detected on their own — Parakeet, 465 MB to download".into()),
        ],
        "canary-fr",
    ));
    let folder = crate::preview_memory::folder().unwrap_or_else(std::env::temp_dir);
    // Whole Sound section (the dictation card is below the fold at 640 px): tall window, image `son-complet`.
    let sections: Vec<(Section, u32, &str)> =
        Section::ALL.iter().map(|s| (*s, h, s.text())).chain([(Section::Sound, 1240, "son-complet"), (Section::Screens, 1100, "ecrans-complet")]).collect();
    for (s, h, name) in sections {
        let window = &windows[PanelSettings::view_of(s.index())];
        window.set_size(slint::PhysicalSize::new(l, h));
        ui.set_view_for_test(s.index());
        slint::platform::update_timers_and_animations();
        let mut buffer = vec![slint::Rgb8Pixel { r: 0, g: 0, b: 0 }; (l * h) as usize];
        window.request_redraw();
        window.draw_if_needed(|r| {
            // New buffer at each image: FULL rendering (the bridge's platform renders partially).
            r.set_repaint_buffer_type(slint::platform::software_renderer::RepaintBufferType::NewBuffer);
            r.render(&mut buffer, l as usize);
        });
        let mut ppm = format!("P6\n{l} {h}\n255\n").into_bytes();
        for px in &buffer {
            ppm.extend_from_slice(&[px.r, px.g, px.b]);
        }
        let f = folder.join(format!("piece-reglages-{name}.ppm"));
        std::fs::write(&f, ppm).expect("write the rendering");
        eprintln!("rendered: {}", f.display());
    }
}

/// 🛑 GUARD (30/11): every clickable element of EACH section fits in the window's width. A text without
/// line wrap (help of the Updates header) widened the page: buttons outside the window,
/// unfindable for the user as for AT-SPI (« nothing under the point »). Collected through the REAL `Target`.
/// Sections shared out between the processors, each lane its own panel (a Slint context lives on one thread): alone
/// on one thread this test took 5.15 s of the 5.17 of the whole crate (23/12/2026).
#[test]
fn every_target_of_each_section_fits_in_the_window() {
    let next = std::sync::atomic::AtomicUsize::new(0);
    let lanes = std::thread::available_parallelism().map_or(1, |n| n.get()).min(Section::ALL.len());
    let judged: Vec<_> = std::thread::scope(|s| {
        let running: Vec<_> = (0..lanes).map(|_| s.spawn(|| judge_sections(&next))).collect();
        running.into_iter().flat_map(|l| l.join().expect("a lane of sections")).collect()
    });
    assert_eq!(judged.len(), Section::ALL.len(), "a section left unjudged");
    // Every section judged, THEN one verdict: a fault stops nothing, the report names them all at once.
    let all: Vec<_> = judged.into_iter().filter(|(_, faults)| !faults.is_empty()).collect();
    assert!(all.is_empty(), "sections not square: {all:#?}");
}

/// Judges the sections `next` still hands out, on this thread's own panel.
fn judge_sections(next: &std::sync::atomic::AtomicUsize) -> Vec<(&'static str, Vec<(String, crate::preview_memory::Fault)>)> {
    let (ui, windows) = shown_bare();
    let (l, h) = (spec().width, spec().height);
    let reading = Rc::new(std::cell::RefCell::new(Vec::<crate::preview_memory::Seen>::new()));
    let r = reading.clone();
    ui.on_targets_note(move |name, _genre, _active, x, y, width, height| r.borrow_mut().push((name.to_string(), x, y, width, height)));
    let mut p = demo();
    p.models.plug(&ui);
    p.ui = Some(ui);
    p.display();
    let ui = p.ui.as_ref().unwrap();
    // The status line filled with a message longer than the sidebar (23/12: centred on one line, cut on the left).
    ui.set_status(tr!("Ethernet unavailable: NetworkManager is not running.").into());
    // The shortcuts as a user leaves them: one being captured, one changed, one of their own with a long name.
    let line = |title: &str, keys: &str, change, own| LineShortcut { title: title.into(), keys: keys.into(), change, own };
    p.models.keys_list.set_vec(vec![
        line("Send the window to desktop 1 to 10", "Super + Shift + 1 to 0", false, false),
        line("Capture the active window", "Super + Ctrl + Alt + Shift + Print Screen", true, false),
        line("Open Firefox Web Browser Developer Edition Nightly", "Super + forward button", true, true),
    ]);
    p.models.keys_results.set_vec(vec![LineFound { code: "firefox.desktop".into(), name: "Firefox Web Browser Developer Edition Nightly".into(), current: true }]);
    ui.set_keys_active(true);
    ui.set_keys_input(0);
    ui.set_keys_note("Type the new combination for “Send the window to desktop 1 to 10” (Esc: cancel, Backspace: no shortcut).".into());
    ui.set_keys_search("fire".into());
    let mut judged = Vec::new();
    while let Some(&s) = Section::ALL.get(next.fetch_add(1, std::sync::atomic::Ordering::Relaxed)) {
        let window = &windows[PanelSettings::view_of(s.index())];
        ui.set_view_for_test(s.index());
        // `judge_window` renders FIRST (the elements of an `if` are born at layout), THEN `collect` asks the
        // targets, THEN the loop (Slint's `changed` run there): in another order, no Cible answers.
        let collect = || {
            reading.borrow_mut().clear();
            ui.request_targets();
            slint::platform::update_timers_and_animations();
            let seen = reading.borrow().clone();
            assert!(!seen.is_empty() || matches!(s, Section::Background | Section::Cards | Section::Peripherals), "section {}: no target collected", s.text());
            seen
        };
        // The ONE render test of every window (preview_memory::judge_window, 18/12/2026): real and pseudo
        // texts, 1x and 2x; inside the width (a page scrolls, its height is free), no overlap, no cut glyph or text.
        let faults = crate::preview_memory::judge_window(window, l, h, false, &["reglages-", s.text()].concat(), &collect);
        judged.push((s.text(), faults));
    }
    judged
}

fn share_active(p: &mut PieceSettings) {
    p.pc.conn = Some(share_connection::Share { path: "/s/9".into(), name: "Maison".into(), uuid: "u-9".into() });
    p.pn.actives.insert("/a/1".into(), ("u-9".into(), network_private::ACTIVE));
}

#[test]
fn nm_forget_clears_all_its_state() {
    let mut p = demo();
    share_active(&mut p);
    p.pn.vpns.insert("/s/3".into(), network_private::Vpn { path: "/s/3".into(), name: "Bureau".into(), uuid: "u-3".into(), always: false, username_required: false });
    p.nm_forget();
    assert!(p.nm_device.is_none() && p.nm_active.is_none() && p.points.is_empty() && p.known.is_empty());
    assert!(p.pc.conn.is_none() && p.pn.vpns.is_empty() && p.pn.actives.is_empty(), "dead paths kept after NetworkManager left");
}

#[test]
fn hotspot_not_listed_among_networks() {
    let mut p = demo();
    let (points, active) = p.pc_points_seen();
    assert_eq!((points.len(), active), (4, Some("/ap/1")), "sharing off: list intact");
    share_active(&mut p);
    let (points, active) = p.pc_points_seen();
    assert!(!points.contains_key("/ap/1") && points.len() == 3 && active.is_none(), "sharing on: the emitted network listed « Connected »");
}

/// Demonstration state (rendering): goes through the REAL models and the real view.
fn demo() -> PieceSettings {
    let mut p = PieceSettings::default();
    let props = |v: &[(&str, &str)]| v.iter().map(|(a, b)| (a.to_string(), b.to_string())).collect::<BTreeMap<_, _>>();
    let notes = [
        sound::Note::Global { id: 1, interface: "PipeWire:Interface:Node".into(), props: props(&[("media.class", "Audio/Sink"), ("node.name", "hp"), ("node.description", "Speakers")]) },
        sound::Note::Global { id: 2, interface: "PipeWire:Interface:Node".into(), props: props(&[("media.class", "Audio/Sink"), ("node.name", "casque"), ("node.description", "Headphones WH-1000XM5"), ("device.api", "bluez5")]) },
        sound::Note::Global { id: 3, interface: "PipeWire:Interface:Node".into(), props: props(&[("media.class", "Audio/Source"), ("node.name", "micro"), ("node.description", "USB microphone")]) },
        sound::Note::Global { id: 4, interface: "PipeWire:Interface:Node".into(), props: props(&[("media.class", "Stream/Output/Audio"), ("application.name", "Firefox"), ("media.name", "Music")]) },
        sound::Note::Global { id: 5, interface: "PipeWire:Interface:Node".into(), props: props(&[("media.class", "Stream/Output/Audio"), ("application.name", "Discord"), ("media.name", "Voice call")]) },
        sound::Note::Param { id: 1, pod: spa::props(Some(&[0.3, 0.3]), Some(false)) },
        sound::Note::Param { id: 2, pod: spa::props(Some(&[0.4, 0.4]), Some(false)) },
        sound::Note::Param { id: 3, pod: spa::props(Some(&[0.6]), Some(true)) },
        sound::Note::Param { id: 4, pod: spa::props(Some(&[0.8, 0.8]), Some(false)) },
        sound::Note::Param { id: 5, pod: spa::props(Some(&[0.2, 0.2]), Some(false)) },
        sound::Note::Meta { key: "default.audio.sink".into(), value: Some(sound::value_default("casque")) },
        sound::Note::Meta { key: "default.audio.source".into(), value: Some(sound::value_default("micro")) },
    ];
    for n in &notes {
        p.sound.apply(n);
    }
    p.sound_message.clear();
    p.sound_connected = true;
    // LONG name on purpose: the line of 3 switches must fit in the window (targets test).
    p.models.notif_apps.set_vec(vec![
        LineNotif { key: "org.mozilla.firefox".into(), name: "Firefox Web Browser Developer Edition Nightly".into(), allowed: true, banners: true, priority: false },
        LineNotif { key: "discord".into(), name: "Discord".into(), allowed: false, banners: true, priority: false },
    ]);
    p.bt_adapter = Some(bluetooth::Adapter { path: "/org/bluez/hci0".into(), on: true, search: false });
    for (c, name, icon, paired, connected) in [
        ("/d/1", "Casque WH-1000XM5", "audio-headset", true, true),
        ("/d/2", "Clavier K380", "input-keyboard", true, false),
        ("/d/3", "Souris MX", "input-mouse", false, false),
    ] {
        p.bt_devices.insert(c.into(), bluetooth::Device { name: name.into(), icon: icon.into(), paired, connected, ..Default::default() });
    }
    p.bt_question = Some((bluetooth::Question::Confirm { device: "/d/3".into(), code: 482913 }, Message::signal("/t", "fr.coquille.Test", "T").unwrap()));
    p.nm_device = Some("/dev/wlan0".into());
    p.nm_on = true;
    for (c, ssid, force, rsn) in [("/ap/1", "Home", 82u8, 0x188u32), ("/ap/2", "Livebox-7A2C", 64, 0x188), ("/ap/3", "Corner café", 41, 0), ("/ap/4", "Neighbour 5G", 23, 0x488)] {
        p.points.insert(c.into(), wifi::PointAccess { ssid: ssid.as_bytes().to_vec(), force, flags: (rsn != 0) as u32, wpa: 0, rsn });
    }
    p.nm_active = Some("/ap/1".into());
    p.nm_state = wifi::STATE_ACTIVE;
    p.known.insert(b"Livebox-7A2C".to_vec(), "/s/2".into());
    p.target_pwd = Some(TargetPwd::Network { path: "/ap/4".into(), ssid: b"Voisin 5G".to_vec(), security: wifi::Security::Sae });
    let e = screens::read_screens(
        r#"[{"name":"DP-1","description":"32-inch screen 2560 × 1440","width":2560,"height":1440,"refreshRate":143.91,"x":0,"y":0,"scale":1.0,"availableModes":["2560x1440@143.91Hz","2560x1440@59.95Hz"]},
                {"name":"HDMI-A-1","description":"24-inch screen","width":1920,"height":1080,"refreshRate":60.0,"x":2560,"y":0,"scale":1.0,"availableModes":["1920x1080@60.00Hz","1280x720@60.00Hz"]}]"#,
    )
    .unwrap();
    p.screens = e.into_iter().map(view::ScreenChosen::from).collect();
    p.screens[1].scale = 1;
    p.games = games_piece::Games::demo();
    p.cards = [("0000:03:00.0", "Graphics card with a long commercial name 16 GB"), ("0000:0c:00.0", "Other card")]
        .map(|(a, n)| crate::bus::gpu::Card { address: a.into(), name: n.into() })
        .to_vec();
    p
}

/// Messages read by AT-SPI and the VM routes (07/12/2026): fonts, fingerprint, accounts (automatic login), status
/// line (colour filter), clipboard wipe, permissions, printers, VPN, proxy, free space, backup, journal search and
/// sound are `InfoText`, never a bare `Text` (invisible to `coquille ordi liste`).
#[test]
fn settings_messages_are_info_texts() {
    let ui = |p: &str| std::fs::read_to_string(crate::preview_memory::repo().join("coquille").join("src").join("settings").join(p)).expect(p);
    // The component that SHOWS `marker`: the last `Name {` opened before it (Slint: `Name {` then its properties).
    let owner = |text: &str, marker: &str| -> String {
        let before = text.split(marker).next().unwrap_or_default();
        assert!(before.len() < text.len(), "`{marker}` missing");
        let open = before.rfind('{').expect("a component before the marker");
        before[..open].trim_end().rsplit(|c: char| c.is_whitespace() || c == ':').next().unwrap_or_default().to_string()
    };
    for (file, marker) in [
        ("display/ui.slint", "root.fonts-message;"),
        ("people/ui.slint", "root.acct-fp-message;"),
        ("people/ui.slint", "root.acct-fp-text;"),
        ("people/ui.slint", "root.acct-message;"),
        ("people/ui.slint", "@tr(\"Anyone who turns on the computer"),
        ("people/ui.slint", "root.conf-wipe-message;"),
        ("people/ui.slint", "root.conf-message;"),
        ("people/ui.slint", "root.imp-message;"),
        ("vpn/ui.slint", "root.pn-message;"),
        ("vpn/ui.slint", "root.px-message;"),
        ("storage/ui.slint", "root.esp-message;"),
        ("storage/ui.slint", "root.save-message;"),
        ("system/ui.slint", "root.log-message;"),
        ("audio/ui.slint", "root.sound-message;"),
        ("common.slint", "text: root.status;"),
    ] {
        assert_eq!(owner(&ui(file), marker), "InfoText", "{file}: `{marker}` shown by a bare component");
    }
    // CLASS guard (07/12/2026): EVERY `<x>-message` property of EVERY group is shown by `InfoText`, so a message
    // added tomorrow in a bare `Text` (or `Empty`, a `Text`) is red without anyone extending the list above.
    let dir = crate::preview_memory::repo().join("coquille").join("src").join("settings");
    let mut seen = 0;
    for entry in std::fs::read_dir(&dir).expect("settings dir") {
        let group = entry.expect("entry").path().join("ui.slint");
        let Ok(text) = std::fs::read_to_string(&group) else { continue };
        for line in text.lines() {
            let Some(name) = line.trim().strip_prefix("in property <string> ").and_then(|r| r.strip_suffix(';')) else { continue };
            if !name.ends_with("-message") {
                continue;
            }
            seen += 1;
            assert_eq!(owner(&text, format!("root.{name};").as_str()), "InfoText", "{}: `{name}` shown by a bare component", group.display());
        }
    }
    // 12 on 07/12/2026 (audio 1, display 1, people 5, storage 2, system 1, vpn 2): a sweep that sees none proves nothing.
    assert!(seen >= 12, "only {seen} `-message` properties seen: the sweep no longer reads the groups");
}

/// EXACT leak judge of every window this piece creates (16/12/2026, src/preview_memory.rs): opened and closed
/// again and again, each one gives back every block, to the block. Guard `every_window_judged_without_leak`.
#[test]
fn every_window_of_the_piece_leaks_nothing() {
    crate::preview_memory::window_without_leak("NumberScreen", crate::NumberScreen::new, |_| ());
    // Rendered square too (18/12/2026, guard `every_window_judged_square`): the number shown on each screen.
    crate::preview_memory::window_judged_square("NumberScreen", crate::NumberScreen::new, |n| n.set_number("2".into()), [0, 0]);

    // The Settings window = every group window at once (one compiled window per group, `add_view`).
    crate::preview_memory::installer();
    crate::preview_memory::without_leak("PanelSettings", || {
        let (ui, windows) = PanelSettings::new_bare(crate::preview_memory::window).unwrap();
        ui.show().unwrap();
        let mut t = Vec::new();
        for f in &windows {
            crate::preview_memory::render(f, 320, 240, &mut t);
        }
        ui.hide().unwrap();
        for f in &windows {
            crate::preview_memory::render(f, 1, 1, &mut t);
        }
    });
}
