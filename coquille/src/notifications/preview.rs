//! Visual proof of the notifications (tests ignored by default): renders a simple, urgent, group, history card
//! with the piece's REAL code (`State`, `fill_group`, `lines_history`) and the bridge's software rendering.
//! `cargo test apercu_notifications -- --ignored`; PPM images in `$APERCU` (default /mnt/r/tmp/apercu).

use std::time::{Duration, Instant};

use super::request::{Delay, Request, Icon, Urgency};
use super::state::{State, Reason};
use super::*;
use crate::bridge::preview::{render, render_adjusted};

fn folder() -> String {
    let d = crate::preview_memory::folder().unwrap_or_else(|| "/mnt/r/tmp/apercu".into()).display().to_string();
    std::fs::create_dir_all(&d).unwrap();
    d
}

fn dem(app: &str, icon: &str, title: &str, body: &str) -> Request {
    Request {
        app: app.into(),
        replaces: 0,
        icon: if icon.is_empty() { Icon::None } else { Icon::Name(icon.into()) },
        title: title.into(),
        body: body.into(),
        actions: vec![],
        urgency: Urgency::Normal,
        delay: Delay::Default,
        transient: false,
        input_desktop: None,
    }
}

fn group_en_image(e: &mut State, name: &str, t: Instant) {
    let mut icons = Icons::default();
    e.display(t);
    let wait = e.en_wait();
    let g = e.groups_visible();
    let (l, h) = render_adjusted(
        GroupNotifs::new,
        |ui| {
            fill_group(ui, &g[0], wait, &mut icons, t + Duration::from_millis(1500));
            (WIDTH, HEIGHT_TEMPORARY)
        },
        // Same path as the piece: height read AFTER painting, surface moved again if it changed.
        |ui| Some((WIDTH, height_measured(ui).unwrap_or(HEIGHT_TEMPORARY))),
        &format!("{}/{name}.ppm", folder()),
    );
    eprintln!("{name}: {l}×{h}");
}

#[test]
#[ignore]
fn preview_notifications() {
    let t = Instant::now();
    // 1. Simple card, timed (countdown bar), with two actions.
    let mut e = State::new(vec![]);
    let mut d = dem("Firefox", "firefox", "Download finished", "annual-report-2026.pdf (4.2 MB) is saved in Downloads.");
    d.delay = Delay::Minute(6000);
    d.actions = vec![("default".into(), "Open".into()), ("dossier".into(), "Open the folder".into()), ("ok".into(), "Dismiss".into())];
    e.receive(d, "14:32".into(), t);
    group_en_image(&mut e, "piece-notifs-simple", t);

    // 2. Urgent (critical): red edge, stays on screen.
    let mut e = State::new(vec![]);
    let mut d = dem("Battery", "battery-caution", "Low battery: 5 %", "Plug the computer in: it will shut down in about 8 minutes.");
    d.urgency = Urgency::Critical;
    d.delay = Delay::Never;
    e.receive(d, "21:07".into(), t);
    group_en_image(&mut e, "piece-notifs-urgente", t);

    // 3. Group (Discord ×3) unfolded + 2 pending notifications.
    let mut e = State::new(vec![]);
    for (title, body, h) in [
        ("Maomao", "Shall we meet at 8 pm for the session?", "18:02"),
        ("Lucy", "I pushed the new map, tell me what you think.", "18:05"),
        ("Capri", "Fine with me, see you tonight", "18:06"),
    ] {
        e.receive(dem("Discord", "discord", title, body), h.into(), t);
    }
    e.toggle_group("discord");
    e.receive(dem("Thunar", "org.xfce.thunar", "Copy finished", "12 files"), "18:07".into(), t);
    e.receive(dem("Steam", "steam", "Update ready", ""), "18:07".into(), t);
    e.receive(dem("Loupe", "org.gnome.Loupe", "x", ""), "18:08".into(), t);
    e.receive(dem("Foot", "foot", "y", ""), "18:08".into(), t);
    // The Discord group is the oldest: we put it first for the image by making a 4th message arrive.
    e.display(t);
    e.receive(dem("Discord", "discord", "Rem", "On my way!"), "18:09".into(), t);
    group_en_image(&mut e, "piece-notifs-groupe", t);

    // 4. History: 3 applications, one folded, missed ones (do not disturb).
    let mut e = State::new(vec![]);
    for (a, i, ti, c, h) in [
        ("Firefox", "firefox", "Download finished", "annual-report-2026.pdf", "14:32"),
        ("Discord", "discord", "Maomao", "Shall we meet at 8 pm for the session?", "18:02"),
        ("Discord", "discord", "Lucy", "I pushed the new map.", "18:05"),
        ("Thunar", "org.xfce.thunar", "Copy finished", "12 files copied to the USB stick", "18:07"),
    ] {
        let id = e.receive(dem(a, i, ti, c), h.into(), t).id;
        e.close(id, Reason::Rejected);
    }
    e.set_do_not_disturb(Some(true), None);
    e.receive(dem("Discord", "discord", "Capri", "Are you there?"), "22:41".into(), t);
    e.receive(dem("Steam", "steam", "Your friend is playing Hades III", ""), "22:50".into(), t);
    e.toggle_group_history("thunar");
    let mut icons = Icons::default();
    let lines = lines_history(&e, &mut icons);
    let (l, h) = render(
        History::new,
        |ui| {
            ui.set_total(e.history().count() as i32);
            ui.set_do_not_disturb(e.do_not_disturb());
            ui.set_fullscreen_on(false);
            ui.set_lines(ModelRc::new(VecModel::from(lines)));
            (WIDTH_HISTORY, 640)
        },
        &format!("{}/piece-notifs-historique.ppm", folder()),
    );
    eprintln!("history: {l}×{h}");
}
