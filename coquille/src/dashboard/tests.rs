use super::*;

/// 🛑 Guard: the stop of a recording (SIGINT) exists ONLY in `ask_stop`, which turns off the bar's
/// indicator at once. A SIGINT sent elsewhere = stop blocked as long as the screen does not move (32 s measured).
#[test]
fn recording_stop_through_the_only_door() {
    let piece = [include_str!("mod.rs").split("#[cfg(test)]").next().unwrap_or_default(), include_str!("display.rs"), include_str!("reading.rs"), include_str!("services_calls.rs"), include_str!("recording.rs")].join("\n");
    let code: String = piece.lines().filter(|l| !l.trim_start().starts_with("//")).collect::<Vec<_>>().join("\n");
    assert_eq!(code.matches("SIGINT").count(), 1, "SIGINT sent outside ask_stop");
    let start = code.find("fn ask_stop").expect("door ask_stop missing");
    let end = code[start..].find("\n    }").map(|i| start + i).unwrap_or(code.len());
    let i = code.find("SIGINT").unwrap_or(0);
    assert!(start < i && i < end, "SIGINT outside ask_stop");
    assert!(code[start..end].contains("Announcement::Recording(false)"), "ask_stop MUST turn the indicator off at once");
}

/// Normal window (rounded and bordered by Hyprland), never a layer surface (square corners, without border).
#[test]
fn normal_fixed_size_window() {
    assert_eq!(spec(), SpecWindow::fixed("coquille-tableau", "Dashboard", WIDTH, HEIGHT));
    assert_eq!(spec().validate(), Ok(()));
}

#[test]
fn dashboard_hyprland_rule() {
    let lua = std::fs::read_to_string(crate::preview_memory::repo().join("hyprland.lua")).unwrap();
    let rule = lua.lines().find(|l| l.contains(&format!("class = \"^{}$\"", spec().app_id))).expect("dashboard rule absent from hyprland.lua");
    assert!(rule.contains("float = true") && rule.contains("center = true"), "{rule}");
}

/// Centred under the bar (Hyprland centres in the free area: under the 32 px bar), the window MUST end at
/// least 12 px above the unfolded dock on the smallest targeted screen (800 px high, the VM's).
#[test]
fn does_not_overlap_the_dock() {
    let screen = 800u32;
    let bar = 32u32;
    let bottom = bar + (screen - bar - HEIGHT) / 2 + HEIGHT;
    let top_of_dock = screen - crate::share::dock::MARGIN_BOTTOM - crate::share::dock::HEIGHT;
    assert!(bottom + 12 <= top_of_dock, "window down to {bottom}, dock from {top_of_dock}");
}

/// Preview (images looked at) + PSS before / during / after:
/// `PREVIEW=<captures folder> cargo test dashboard::tests::preview_and_memory -- --ignored --exact`
#[test]
#[ignore]
fn preview_and_memory() {
    use crate::preview_memory::*;
    installer();
    // « Warm » Slint first (fonts loaded once for the whole program, as in the shell where the
    // bar draws from the start): otherwise « before » ignores ~13 MB that do not belong to the dashboard (measured on 28/11).
    crate::preview_memory::warm(Dashboard::new);
    crate::memory::release_now();
    let before = pss_kib();
    let ui = Dashboard::new().unwrap();
    let f = window();
    ui.show().unwrap();
    let p = |id, t: &str, d: &str, v, m| Track { id, title: t.into(), detail: d.into(), volume: v, mute: m };
    ui.set_a_output(true);
    ui.set_output(p(1, "Haut-parleurs (Navi 44 HDMI)", "", 0.62, false));
    ui.set_a_input(true);
    ui.set_input(p(2, "Micro USB", "", 0.8, true));
    ui.set_apps(ModelRc::new(VecModel::from(vec![p(3, "Firefox", "YouTube", 0.9, false), p(4, "Discord", "Appel vocal", 0.55, false)])));
    ui.set_a_music(true);
    ui.set_music_title("Veridis Quo".into());
    ui.set_music_artist("Daft Punk".into());
    ui.set_music_reading(true);
    ui.set_cpu(0.17);
    ui.set_cpu_text("17 %".into());
    ui.set_ram(0.31);
    ui.set_ram_text("9.8 GB of 31.2 GB".into());
    ui.set_do_not_disturb(true);
    let r: Vec<SharedString> = ["git commit -m « coquille: dashboard »", "Image", "https://wiki.hypr.land/Configuring/Environment-variables/"].map(Into::into).to_vec();
    ui.set_recent(ModelRc::new(VecModel::from(r)));
    let mut t = Vec::new();
    render(&f, WIDTH, HEIGHT, &mut t);
    if let Some(c) = write(&t, WIDTH, HEIGHT, "piece-tableau-accueil.png") {
        eprintln!("APERCU {}", c.display());
    }
    ui.set_saved(true);
    ui.set_chrono("02:13".into());
    render(&f, WIDTH, HEIGHT, &mut t);
    write(&t, WIDTH, HEIGHT, "piece-tableau-enregistrement.png");
    // Processes: real readings of this test (WSL), ranked like the piece.
    let uid = unsafe { libc::getuid() };
    let (v, _) = system::compute(&HashMap::new(), crate::process::read_process(uid), 0);
    let lines: Vec<Proc> = system::sort(v, Sort::Memory, LINES_PROCESS)
        .into_iter()
        .enumerate()
        .map(|(i, p)| Proc { pid: p.pid as i32, name: p.name.into(), cpu: system::percent(0.01 * i as f32).into(), memory: system::size(p.memory_kib).into(), disk: system::rate(if i == 0 { 3_355_443 } else { 0 }).into(), card: (if i == 0 { "RX 9060 XT 120 Mo · RX 7900 XT 9,8 Go 42 %" } else { "" }).into(), chosen: i == 1 })
        .collect();
    ui.set_process(ModelRc::new(VecModel::from(lines.clone())));
    ui.set_section(1);
    ui.set_summary("143 programmes ouverts".into());
    ui.set_a_chosen(true);
    render(&f, WIDTH, HEIGHT, &mut t);
    write(&t, WIDTH, HEIGHT, "piece-tableau-processus.png");
    ui.set_confirmation("End « cargo » (no. 4242)? What is not saved will be lost.".into());
    render(&f, WIDTH, HEIGHT, &mut t);
    write(&t, WIDTH, HEIGHT, "piece-tableau-confirmation.png");
    // Performance: REAL devices of the test's machine (disks, network, cards if any) + 2 example
    // cards (multi-card), sawtooth curves to see the drawing.
    let (disks, _) = storage::read(&HashMap::new(), 0);
    let cards = vec![
        system::Card { address: "0000:03:00.0".into(), name: "Radeon RX 9060 XT".into(), load: Some(0.07), vram_used_kib: Some(612 << 10), vram_total_kib: Some(16 << 20) },
        system::Card { address: "0000:0b:00.0".into(), name: "Radeon RX 7900 XT/7900 XTX".into(), load: Some(0.93), vram_used_kib: Some(17 << 20), vram_total_kib: Some(20 << 20) },
    ];
    let network = perf::read_network(&std::fs::read_to_string("/proc/net/dev").unwrap_or_default());
    let e = perf::Inputs { cpu: ("AMD Ryzen 7 5800X 8-Core Processor".into(), 16, 0.23), memory: Some((32 << 20, 20 << 20)), exchange: Some((0, 0)), disks: &disks, cards: &cards, network: &network };
    let apps = perf::devices(&e);
    let mut h = perf::History::default();
    for k in 0..perf::POINTS {
        let v: Vec<perf::Device> = apps.iter().enumerate().map(|(j, a)| perf::Device { part: Some(((k * (j + 3)) % 37) as f32 / 37.0), ..a.clone() }).collect();
        h.add(&v);
    }
    let chosen = apps.iter().position(|a| a.key == "carte:0000:0b:00.0").unwrap_or(0);
    let list: Vec<DeviceUi> = apps.iter().enumerate().map(|(i, a)| DeviceUi { title: a.title.as_str().into(), summary: a.summary.as_str().into(), curve: ModelRc::new(VecModel::from(h.curve(&a.key))), chosen: i == chosen }).collect();
    ui.set_devices(ModelRc::new(VecModel::from(list.clone())));
    let a = &apps[chosen];
    ui.set_detail_title(a.title.as_str().into());
    ui.set_detail_summary(a.summary.as_str().into());
    ui.set_detail_measure(a.part.is_some());
    ui.set_detail_curve(ModelRc::new(VecModel::from(h.curve(&a.key))));
    ui.set_stats(ModelRc::new(VecModel::from(a.details.iter().map(|(n, v)| Stat { name: n.as_str().into(), value: v.as_str().into() }).collect::<Vec<_>>())));
    ui.set_section(2);
    render(&f, WIDTH, HEIGHT, &mut t);
    write(&t, WIDTH, HEIGHT, "piece-tableau-performances.png");
    let d = |n: &str, c: &str, o: &str, a: bool| StartupUi { name: n.into(), command: c.into(), origin: o.into(), active: a };
    let lines_startup = vec![
        d("Discord", "/usr/bin/discord --start-minimized", "Vous", true),
        d("Nextcloud", "nextcloud --background", "Vous", false),
        d("Steam", "/usr/bin/steam -silent", "Vous", true),
        d("Xapp Status Applet", "xapp-sn-watcher", "System", false),
    ];
    ui.set_startup(ModelRc::new(VecModel::from(lines_startup.clone())));
    ui.set_startup_summary("« Nextcloud » will no longer start at the next boot".into());
    ui.set_section(3);
    render(&f, WIDTH, HEIGHT, &mut t);
    write(&t, WIDTH, HEIGHT, "piece-tableau-demarrage.png");
    let sv = |n: &str, u: &str, e: &str, ec: bool, c: bool, d: &str, l: &str, ch: bool| ServiceUi {
        name: n.into(),
        unit: u.into(),
        state: e.into(),
        failure: ec,
        in_progress: c,
        startup: d.into(),
        place: l.into(),
        chosen: ch,
    };
    ui.set_services(ModelRc::new(VecModel::from(vec![
        sv("CUPS Scheduler", "cups.service", "Failed", true, false, "Manual", "System", false),
        sv("Network Manager", "NetworkManager.service", "Running", false, true, "Automatic", "System", true),
        sv("Bluetooth service", "bluetooth.service", "Running", false, true, "Automatic", "System", false),
        sv("Desktop shell", "coquille.service", "Running", false, true, "On demand", "Session", false),
        sv("PipeWire Multimedia Service", "pipewire.service", "Running", false, true, "On demand", "Session", false),
        sv("OpenSSH Daemon", "sshd.service", "Stopped", false, false, "Manual", "System", false),
    ])));
    ui.set_service_a_chosen(true);
    ui.set_service_in_progress(true);
    ui.set_service_toggleable(true);
    ui.set_service_auto(true);
    ui.set_services_summary("142 services, 31 running, 1 failed".into());
    ui.set_section(4);
    render(&f, WIDTH, HEIGHT, &mut t);
    write(&t, WIDTH, HEIGHT, "piece-tableau-services.png");
    // « during » = panel open after all its views (home, processes, confirmation): the real peak.
    let during = pss_kib();
    // Closing IN THE ORDER of the piece: models emptied, then `ctx.hide` = buffer given back + `bridge::release`.
    empty_models(&ui);
    drop(t);
    crate::bridge::release(&f);
    crate::memory::release_now();
    std::thread::sleep(Duration::from_secs(2));
    let after = pss_kib();
    // What stays after the 1st closing (~2.8 MB, measured on 28/11) may be a cache of the engine (glyphs already
    // drawn) or a leak: only a 2nd opening decides. A leak grows at each opening, a cache does not.
    // Following openings = the SAME views as the 1st (Processes, Performance, Startup), replayed 3 times: a
    // cache fills once then stabilises, a leak grows at EACH opening.
    let mut readings = vec![];
    for _ in 0..4 {
        let mut t = Vec::new();
        ui.set_process(ModelRc::new(VecModel::from(lines.clone())));
        ui.set_devices(ModelRc::new(VecModel::from(list.clone())));
        ui.set_startup(ModelRc::new(VecModel::from(lines_startup.clone())));
        for section in [1, 2, 3] {
            ui.set_section(section);
            render(&f, WIDTH, HEIGHT, &mut t);
        }
        ui.set_process(ModelRc::default());
        ui.set_devices(ModelRc::default());
        ui.set_startup(ModelRc::default());
        drop(t);
        crate::bridge::release(&f);
        crate::memory::release_now();
        std::thread::sleep(Duration::from_millis(700));
        readings.push(pss_kib());
    }
    let after_2 = readings[0];
    eprintln!("MEMORY task manager next openings (PSS KiB): {readings:?}");
    eprintln!("MEMORY task manager (PSS KiB): before {before}, during {during}, 2 s after {after}, after a 2nd opening {after_2}");
    // Measured on 29/11 (5 sections), during display: home +3.9 MB, processes +2.3, performance +1.1,
    // startup +0.0, services +0.7. What stays AFTER closing is NOISY from one run to another, same code: 33,122 or
    // 37,026 KiB for a « before » of ~27,500 (heap given back to the system non-deterministic), NOT ATTRIBUTED.
    // 🛑 Leak = memory that climbs at EACH opening: the last reopening does not exceed the lowest
    // of the first two (never a gap between two noisy measures, which turned red at random).
    let plus_bottom = *readings.iter().take(2).min().unwrap();
    let last = *readings.last().unwrap();
    assert!(last <= plus_bottom + 512, "memory grows at each opening: {readings:?}");
    assert!(plus_bottom < before + 10 * 1024, "what stays after use is too big: before {before}, reopenings {readings:?}");
    let _ = (after, after_2, during);
}
