//! Screen video recording: its start, its only stop and its end.
use super::*;

impl PieceDashboard {
    pub(super) fn toggle_recording(&mut self, ctx: &mut Context) {
        if self.rec.is_some() {
            self.ask_stop(ctx);
            return;
        }
        let r = (|| -> Result<(u32, PathBuf), String> {
            let v = ctx.screens_hypr(crate::piece::Which::Lit).map_err(|e| e.to_string())?;
            let screen = monitors::monitor_active(&v).ok_or("no display")?.name.clone();
            let d = recordings_folder()?;
            let cap = files::Cap { prefix: trc!("folder", "Recording"), ..files::VIDEOS };
            let gone = files::evict(&d, &cap, 0);
            if !gone.is_empty() {
                eprintln!("coquille: task manager: video ceiling reached, {} removed", gone.len());
            }
            let path = files::path_new(&d, &cap, &chrono::Local::now());
            let aq = std::env::var("AQ_DRM_DEVICES").ok();
            let render = sources::node_render(aq.as_deref(), sources::card_of, sources::node_of_card);
            let argv = sources::argv_recording(&screen, &path.display().to_string(), render.as_deref());
            let argv: Vec<&str> = argv.iter().map(String::as_str).collect();
            Ok((ctx.launch(&argv)?, path))
        })();
        match r {
            Ok((pid, path)) => {
                let env = ctx.sender();
                let cap = slint::Timer::default();
                cap.start(slint::TimerMode::SingleShot, CAP_VIDEO, move || env.send(Msg::CapVideo));
                self.rec = Some(Recording { pid, start: Instant::now(), path, stop_request: false, _cap: cap });
                ctx.announce(Announcement::Recording(true));
            }
            Err(e) => self.notifier(ctx, tr!("Recording failed"), failure("task manager", n_!("The recorder could not start."), &e)),
        }
    }

    /// ONLY stop door of a recording (button, shortcut, duration cap).
    /// SIGINT: wf-recorder closes the file properly (MP4 index written), then quits ⇒ ProcessusTermine.
    /// 🛑 MANDATORY: announce `Recording(false)` AT ONCE, not only at the end. wf-recorder 0.6 only reads
    /// its stop at the NEXT changed image on screen (`--help`, option -D): still screen = never stopped (measured
    /// on 29/11 in the VM: 32 s then killed, unfinished file). The bar indicator turning off changes the screen, so
    /// delivers that image. ⚠️ DO NOT switch to `-D` (an image encoded continuously: processor busy during the whole recording).
    pub(super) fn ask_stop(&mut self, ctx: &mut Context) {
        let Some(e) = self.rec.as_mut() else { return };
        e.stop_request = true;
        kill(e.pid, libc::SIGINT);
        ctx.announce(Announcement::Recording(false));
    }

    pub(super) fn notifier(&self, ctx: &mut Context, title: &str, body: &str) {
        eprintln!("coquille: task manager: {title}: {body}");
        if let Ok(c) = ctx.dbus(WhichBus::Session) {
            let _ = notifier::notifier(c, title, body, None, &[]);
        }
    }

    pub(super) fn end_recording(&mut self, code: Option<i32>, ctx: &mut Context) {
        let Some(e) = self.rec.take() else { return };
        ctx.keep_output(false);
        ctx.announce(Announcement::Recording(false));
        let name = e.path.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default();
        if e.path.exists() && (e.stop_request || code == Some(0)) {
            self.notifier(ctx, tr!("Recording finished"), &trf!("{}\nIn Videos › Recordings.", name));
        } else {
            self.notifier(ctx, tr!("Recording interrupted"), &trf!("wf-recorder stopped (code {}).", format!("{code:?}")));
        }
        if self.visible(ctx) {
            self.display();
        }
    }
}
