//! What the pieces ask of the loop: launches, D-Bus, sound, reads.
use super::*;

/// What the pieces ask of the loop (`piece::Engine`), through `Context` only.
impl Engine for Core {
    fn file(&self) -> &File {
        &self.file
    }

    fn defer_reply(&mut self) {
        self.reply_deferred = true;
    }

    fn dbus(&mut self, bus: WhichBus) -> Result<&BusConnection, String> {
        if !self.dbus.contains_key(&bus) {
            let c = BusConnection::open(bus)?;
            self.plug_dbus(bus, c)?;
        }
        Ok(&self.dbus[&bus].0)
    }

    fn launch(&mut self, argv: &[&str], piece: NamePiece) -> Result<u32, String> {
        crate::programs::allowed_argv(argv)?;
        self.launch_with(argv, piece, false, None, &[]).map(|(pid, _)| pid)
    }

    /// USER's application (`Exec` of a `.desktop` file): only door without the `programs::PROGRAMS` list.
    /// 🛑 ONLY door that sets the GRAPHICS CARD chosen in Settings (`bus::gpu`, read at each start: nothing kept).
    fn launch_app(&mut self, argv: &[&str], id: &str, piece: NamePiece) -> Result<u32, String> {
        let id = if id.ends_with(".desktop") { id.to_string() } else { format!("{id}.desktop") };
        let env = crate::bus::gpu::env_for(&id, argv);
        if !env.is_empty() {
            eprintln!("coquille: {id} started with {}", env.iter().map(|(k, v)| format!("{k}={v}")).collect::<Vec<_>>().join(" "));
        }
        let (pid, _) = self.launch_with(argv, piece, APP_PIPE, None, &env)?;
        // 🛑 The user's application LEAVES the coquille's cgroup at once: coquille.service is KillMode=mixed, so
        // everything left in it is killed when the coquille stops (crash restart, update restart, session end).
        // 13/12/2026: every app opened from the dock or the launcher died with the coquille, unsaved work lost.
        // Never remove this move; a failure is said (the app runs, but still dies with the coquille).
        let (name, args) = app_scope(&id, pid);
        let r = crate::bus::Message::call(SYSTEMD, SYSTEMD_PATH, SYSTEMD_MANAGER, "StartTransientUnit").and_then(|mut m| {
            m.add(&args)?;
            m.no_reply();
            self.dbus(WhichBus::Session)?.send(&m)
        });
        if let Err(e) = r {
            eprintln!("coquille: {id}: own scope {name} not created ({e}): it will stop with the coquille");
        }
        Ok(pid)
    }

    /// Like `launch`, but the program's standard INPUT is the file `entree` (opened here read-only):
    /// `wl-copy --type image/png` receives a capture without pipe nor thread (the core reads the file for it).
    fn launch_input(&mut self, argv: &[&str], input: &std::path::Path, piece: NamePiece) -> Result<u32, String> {
        let prog = argv.first().copied().unwrap_or("");
        crate::programs::allowed_argv(argv)?;
        let f = std::fs::File::open(input).map_err(|e| format!("{prog}: open {}: {e}", input.display()))?;
        self.launch_with(argv, piece, false, Some(f), &[]).map(|(pid, _)| pid)
    }

    /// Like `launch`, but the standard output arrives through a NON-BLOCKING pipe returned to the caller (see
    /// `Context::launch_reading`). The end of the program also arrives as `ProcessFinished`.
    fn launch_reading(&mut self, argv: &[&str], piece: NamePiece) -> Result<(u32, OwnedFd), String> {
        crate::programs::allowed_argv(argv)?;
        let (pid, output) = self.launch_with(argv, piece, true, None, &[])?;
        Ok((pid, output.ok_or_else(|| format!("{}: output pipe missing", argv[0]))?))
    }

    /// Like `launch_input`, but the standard input is `texte` in a file in MEMORY (`memfd_create`,
    /// MFD_CLOEXEC): never on disk, never as argument (account password, dconf settings of the proxy).
    fn launch_text(&mut self, argv: &[&str], text: &str, piece: NamePiece) -> Result<u32, String> {
        use std::io::Write as _;
        crate::programs::allowed_argv(argv)?;
        let fd = unsafe { libc::memfd_create(c"coquille-entree".as_ptr(), libc::MFD_CLOEXEC) };
        if fd < 0 {
            return Err(format!("memfd: {}", std::io::Error::last_os_error()));
        }
        let mut f = std::fs::File::from(unsafe { OwnedFd::from_raw_fd(fd) });
        f.write_all(text.as_bytes()).map_err(|e| format!("memfd: {e}"))?;
        // Reading from the start through a NEW descriptor (own position, closed here after the start).
        let input = std::fs::File::open(format!("/proc/self/fd/{fd}")).map_err(|e| format!("memfd: {e}"))?;
        self.launch_with(argv, piece, false, Some(input), &[]).map(|(pid, _)| pid)
    }

    /// Sets the variables given to EVERY program started afterwards (door of `Context::set_env_launched`).
    fn set_env_launched(&mut self, pairs: Vec<(String, String)>) {
        self.env_launched = pairs;
    }

    fn watch_fd(&mut self, fd: OwnedFd, token: u64, piece: NamePiece) -> Result<(), String> {
        let file = self.file.clone();
        let t = self
            .event_loop
            .insert_source(Generic::new(fd, Interest::READ, Mode::Level), move |_, _, _| {
                file.push(Address::Piece(piece), Event::Fd { token });
                Ok(PostAction::Continue)
            })
            .map_err(|e| format!("watch descriptor {token}: {e}"))?;
        if let Some(old) = self.fds.insert((piece, token), t) {
            self.event_loop.remove(old);
        }
        Ok(())
    }

    fn forget_fd(&mut self, token: u64, piece: NamePiece) {
        if let Some(t) = self.fds.remove(&(piece, token)) {
            self.event_loop.remove(t);
        }
    }

    fn keep_output(&mut self, piece: NamePiece, keep: bool) {
        if keep {
            self.kept.insert(piece);
        } else {
            self.kept.remove(&piece);
        }
    }

    /// Opens the shared sound connection if it is closed (start of a reader, gesture after a lost connection).
    /// Idempotent: the second reader finds it open. An error is SAID; the readers keep `known: false`.
    fn sound_connect(&mut self) {
        if self.sound.is_some() {
            return;
        }
        let (s, fd) = match crate::pw::sound::Sound::open() {
            Ok(x) => x,
            Err(e) => return eprintln!("coquille: sound: {e}"),
        };
        let t = self.event_loop.insert_source(Generic::new(fd, Interest::READ, Mode::Level), |_, _, app: &mut App| {
            app.core.sound_pump();
            Ok(PostAction::Continue)
        });
        match t {
            Ok(t) => {
                self.sound = Some((s, t));
                self.sound_pump();
            }
            Err(e) => eprintln!("coquille: sound: PipeWire in the loop: {e}"),
        }
    }

    /// Last state sent (`known: false` while PipeWire said nothing or the connection is closed).
    fn sound_state(&self) -> crate::pw::sound::StateSound {
        self.sound_last.clone()
    }
}

impl Core {
    /// Puts an open connection into the loop (readable ⇒ `receive_dbus`).
    pub(super) fn plug_dbus(&mut self, bus: WhichBus, c: BusConnection) -> Result<(), String> {
        {
            let c = Rc::new(c);
            let fd = c.fd()?;
            let token = self
                .event_loop
                .insert_source(Generic::new(FdBorrowed(fd), Interest::READ, Mode::Level), move |_, _, app: &mut App| {
                    app.receive_dbus(bus);
                    Ok(PostAction::Continue)
                })
                .map_err(|e| format!("D-Bus in the loop: {e}"))?;
            self.dbus.insert(bus, (c, token));
        }
        Ok(())
    }

    /// Opens the accessibility bus at `adresse` and registers with the registry (`Socket.Embed`, reply ignored: the
    /// registry sets our `Id` through `Properties.Set`).
    pub(super) fn open_atspi(&mut self, address: &str) -> Result<(), String> {
        let c = BusConnection::open_address(address)?;
        let me = c.name_unique().ok_or("accessibility bus: no unique name")?;
        let mut m = Message::call(crate::atspi::REGISTRY, crate::atspi::ROOT, "org.a11y.atspi.Socket", "Embed")?;
        m.add(&[Value::Struct(vec![Value::Str(me), Value::Path(crate::atspi::ROOT.into())])])?;
        c.send(&m)?;
        eprintln!("coquille: accessibility (AT-SPI): registered with the registry");
        self.plug_dbus(WhichBus::Accessibility, c)
    }

    pub(super) fn close_dbus(&mut self, bus: WhichBus) {
        if let Some((c, token)) = self.dbus.remove(&bus) {
            // ⚠️ MANDATORY order: remove the watching of the fd BEFORE closing the connection that owns it.
            self.event_loop.remove(token);
            drop(c);
        }
    }

    pub(super) fn launch_with(&mut self, argv: &[&str], piece: NamePiece, pipe: bool, input: Option<std::fs::File>, env: &[(String, String)]) -> Result<(u32, Option<OwnedFd>), String> {
        let prog = argv.first().copied().unwrap_or("");
        // Variables set live first, then those of the call (graphics card) which win.
        let env: Vec<(String, String)> = self.env_launched.iter().chain(env).cloned().collect();
        let (child, output) = spawn(argv, pipe, input, &env)?;
        let pid = child.id();
        // pidfd (Linux ≥ 5.3): the kernel makes this descriptor readable when the program ends.
        let fd = unsafe { libc::syscall(libc::SYS_pidfd_open, pid as libc::c_int, 0) } as RawFd;
        if fd < 0 {
            return Err(format!("pidfd_open({pid}) refused: the end of {prog} would never be seen"));
        }
        let fd = unsafe { OwnedFd::from_raw_fd(fd) };
        let file = self.file.clone();
        let mut child = Some(child);
        self.event_loop
            .insert_source(Generic::new(fd, Interest::READ, Mode::Level), move |_, _, _| {
                if let Some(mut e) = child.take() {
                    // The process is finished (pidfd readable): try_wait REAPS it, no zombie.
                    let code = e.try_wait().ok().flatten().and_then(|s| s.code());
                    file.push(Address::Piece(piece), Event::ProcessFinished { pid, code });
                }
                Ok(PostAction::Remove)
            })
            .map_err(|e| format!("surveiller {prog} : {e}"))?;
        Ok((pid, output))
    }

}
