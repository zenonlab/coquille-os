//! Settings > Wallpaper: slideshow, light mode, thumbnails made one per turn of the loop, the image chosen. PURE decisions in `background.rs`.
//! 🛑 Nothing at rest: the list and its timer leave with the window (`close`, mod.rs).

use super::*;

/// Video thumbnail being read: aimed line, output of the program (door `output.rs`, all or nothing).
pub(super) struct ReadingThumbnail {
    pub(super) line: usize,
    pub(super) output: crate::output::Output,
}

impl PieceSettings {
    /// Slideshow (gap 11/21): complementary file of the timer (read again at each use, nothing in memory).
    pub(super) fn background_slide_conf() -> Option<PathBuf> {
        crate::xdg::config().map(|c| c.join(background::INTERVAL_CONF))
    }

    pub(super) fn background_slide_interval() -> u32 {
        Self::background_slide_conf().and_then(|c| std::fs::read_to_string(c).ok()).map_or(background::INTERVAL_DEFAULT, |t| background::read_interval(&t))
    }

    pub(super) fn background_slide_display(&self) {
        let Some(ui) = &self.ui else { return };
        ui.set_background_slide(crate::switches::Switch::Slideshow.active());
        ui.set_background_slide_interval(background::label_interval(Self::background_slide_interval()).into());
    }

    /// Choice written (door `switches`) THEN timer enabled or stopped. 🛑 Never the timer without the choice:
    /// `coquille diaporama` reads the switch again. The interval is written BEFORE the activation (timer read again by systemd).
    pub(super) fn background_slide_toggle(&mut self, ctx: &mut Context) {
        let i = crate::switches::Switch::Slideshow;
        let yes = !i.active();
        if let Err(e) = i.set(yes) {
            return self.say(failure("settings", n_!("The slideshow could not change."), &e));
        }
        if yes && let Err(e) = self.background_slide_write(Self::background_slide_interval()) {
            return self.say(failure("settings", n_!("The slideshow could not change."), &e));
        }
        self.background_slide_apply(yes, ctx);
    }

    pub(super) fn background_slide_neighbor(&mut self, direction: i32, ctx: &mut Context) {
        // The window sends ±1; a key (keys.rs) the whole jump: |direction| steps, ONE write and one timer restart.
        let m = (0..direction.unsigned_abs()).fold(Self::background_slide_interval(), |m, _| background::neighbor_interval(m, direction));
        if let Err(e) = self.background_slide_write(m) {
            return self.say(failure("settings", n_!("The slideshow could not change."), &e));
        }
        // Off: the choice is kept, nothing is started (taken at the next activation).
        if crate::switches::Switch::Slideshow.active() {
            self.background_slide_apply(true, ctx);
        } else {
            self.background_slide_display();
        }
    }

    pub(super) fn background_slide_write(&self, min: u32) -> Result<(), String> {
        let c = Self::background_slide_conf().ok_or_else(|| "neither XDG_CONFIG_HOME nor HOME: interval not saved".to_string())?;
        crate::files::write_atomic(&c, background::text_interval(min).as_bytes())
    }

    pub(super) fn background_slide_apply(&mut self, active: bool, ctx: &mut Context) {
        match ctx.launch(&background::command_timer(active)) {
            Ok(pid) => eprintln!(
                "coquille: settings: slideshow {} every {} (pid {pid})",
                if active { "on" } else { "off" },
                background::label_interval(Self::background_slide_interval())
            ),
            Err(e) => self.say(failure("settings", n_!("The slideshow could not be scheduled."), &e)),
        }
        self.background_slide_display();
    }

    /// Light mode (12/21): choice written (door `switches`) THEN applied everywhere, live: scheme of the process
    /// (all the shell's windows repaint through Slint binding, the box follows `Theme.light`), gsettings,
    /// GTK 3 and qt6ct files. 🛑 Never applied without the choice: `core::start` and `coquille apparence` read it again.
    pub(super) fn background_mode_light(&mut self, ctx: &mut Context) {
        let i = crate::switches::Switch::ModeLight;
        let light = !i.active();
        if let Err(e) = i.set(light) {
            return self.say(failure("settings", n_!("Light mode could not change."), &e));
        }
        crate::appearance::apply_process(light);
        for c in crate::appearance::commands_gsettings(light) {
            if let Err(e) = ctx.launch(&c) {
                self.say(failure("settings", n_!("Light mode could not change."), &format!("{}: {e}", c[3])));
            }
        }
        if let Err(e) = crate::appearance::write_files(light) {
            self.say(failure("settings", n_!("Light mode could not change."), &e));
        }
        eprintln!("coquille: settings: {} mode", if light { "light" } else { "dark" });
    }

    pub(super) fn load_backgrounds(&mut self, ctx: &mut Context) {
        self.background_slide_display();
        let h = home();
        let folder = background::folder(&h);
        self.backgrounds_folder = background::folder_shown(&folder, &h);
        self.backgrounds = background::choices(&folder, &h);
        let current = background::background_current(&home().join(background::BACKGROUND_KEPT));
        let v: Vec<Thumbnail> = self
            .backgrounds
            .iter()
            .map(|p| Thumbnail { path: p.to_string_lossy().as_ref().into(), image: slint::Image::default(), active: current.as_deref() == Some(p.as_path()) })
            .collect();
        self.models.backgrounds.set_vec(v);
        self.schedule_thumbnail(ctx);
    }

    /// One thumbnail per pass of the loop (timer at 0, asked by the piece): the panel stays alive.
    pub(super) fn schedule_thumbnail(&mut self, ctx: &mut Context) {
        let t = slint::Timer::default();
        let sender = ctx.sender();
        t.start(slint::TimerMode::SingleShot, std::time::Duration::ZERO, move || sender.send(Action::BackgroundNext));
        self.backgrounds_timer = Some(t);
    }

    pub(super) fn thumbnail_next(&mut self, ctx: &mut Context) {
        let m = &self.models.backgrounds;
        let Some(i) = (0..m.row_count()).find(|&i| m.row_data(i).is_some_and(|f| f.image.size().width == 0 && !f.path.is_empty())) else {
            self.backgrounds_timer = None;
            return;
        };
        let mut f = m.row_data(i).expect("ligne existante");
        if background::is_video(std::path::Path::new(f.path.as_str())) {
            return self.launch_thumbnail_video(i, f.path.to_string(), ctx);
        }
        match background::thumbnail(std::path::Path::new(f.path.as_str())) {
            Some(img) => f.image = img,
            None => f.path = "".into(), // unreadable: no longer offered
        }
        m.set_row_data(i, f);
        self.schedule_thumbnail(ctx);
    }

    /// 1st image of a video: ffmpegthumbnailer writes a PNG on its output, read without blocking (`Event::Fd`).
    pub(super) fn launch_thumbnail_video(&mut self, line: usize, path: String, ctx: &mut Context) {
        self.backgrounds_timer = None;
        // All or nothing: a PNG cut at the cap would be a false image.
        match crate::output::Output::launch_with(ctx, &background::command_thumbnail_video(&path), TOKEN_THUMBNAIL_VIDEO, background::CAP_THUMBNAIL_VIDEO, crate::output::Cap::Refuse) {
            Ok(output) => self.backgrounds_video = Some(ReadingThumbnail { line, output }),
            Err(e) => {
                eprintln!("coquille: settings: thumbnail of {path}: {e}");
                self.thumbnail_video_finished(line, None, ctx);
            }
        }
    }

    /// ffmpegthumbnailer's output readable: consume everything (level-triggered watching), finish at the end of the stream.
    pub(super) fn thumbnail_video_readable(&mut self, ctx: &mut Context) {
        if !self.backgrounds_video.as_mut().is_some_and(|l| l.output.read()) {
            return;
        }
        let Some(l) = self.backgrounds_video.take() else { return };
        let bytes = l.output.close_bytes(ctx);
        let p = self.models.backgrounds.row_data(l.line).map(|f| PathBuf::from(f.path.as_str())).unwrap_or_default();
        let image = (!bytes.is_empty()).then(|| background::thumbnail_bytes(bytes, "image/png", &p)).flatten();
        self.thumbnail_video_finished(l.line, image, ctx);
    }

    /// Puts the thumbnail (or removes the unreadable video from the list), then goes to the next one.
    pub(super) fn thumbnail_video_finished(&mut self, line: usize, image: Option<slint::Image>, ctx: &mut Context) {
        let m = &self.models.backgrounds;
        if let Some(mut f) = m.row_data(line) {
            match image {
                Some(img) => f.image = img,
                None => {
                    eprintln!("coquille: settings: video without a thumbnail: {}", f.path);
                    f.path = "".into();
                }
            }
            m.set_row_data(line, f);
        }
        self.schedule_thumbnail(ctx);
    }

    pub(super) fn choose_background(&mut self, path: &str, ctx: &mut Context) {
        // 🛑 Only a LISTED image can be applied (the path comes from the interface, never from outside).
        let Some(p) = self.backgrounds.iter().find(|p| p.to_string_lossy() == path).cloned() else { return };
        let text_path = p.to_string_lossy().into_owned();
        let h = home();
        // Still or animated: fond.sh decides (SINGLE SOURCE with the start), the shell waits for nothing.
        if let Err(e) = ctx.launch(&["sh", &h.join(background::SCRIPT).to_string_lossy(), &text_path]) {
            return self.say(failure("settings", n_!("The wallpaper could not change."), &e));
        }
        let guard = background::folder(&h).join(background::NAME_ORIGIN);
        if let Err(e) = background::keep(&p, &h.join(background::BACKGROUND_KEPT), &guard) {
            self.say(failure("settings", n_!("The wallpaper could not be saved."), &e));
        }
        let m = &self.models.backgrounds;
        for i in 0..m.row_count() {
            if let Some(mut f) = m.row_data(i) {
                let a = f.path.as_str() == path;
                if f.active != a {
                    f.active = a;
                    m.set_row_data(i, f);
                }
            }
        }
    }
}
