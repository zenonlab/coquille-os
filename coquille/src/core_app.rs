//! The loop at work: events given to the pieces, D-Bus calls answered, AT-SPI served.
use super::*;

impl App {
    pub(super) fn context_and_piece(&mut self, i: usize) -> (Context<'_>, &mut Box<dyn Piece>) {
        let App { bridge, core, pieces, .. } = self;
        let (p, _) = &mut pieces[i];
        let name = p.name();
        (Context::new(bridge, core, name), p)
    }

    /// Empties the queue: each event goes to the addressed pieces, in order. Then reads D-Bus again (a blocking call
    /// of a piece may have left messages read ahead there) and starts again as long as something arrives.
    pub fn dispatch(&mut self) {
        let mut n = 0;
        loop {
            while let Some((a, ev)) = self.core.file.take() {
                n += 1;
                if let Event::Hypr(e) = &ev {
                    if crate::bus::hypr::window::clicked(e) {
                        self.bridge.where_clicked();
                        continue;
                    }
                    self.bridge.windows_changed(e);
                }
                for i in 0..self.pieces.len() {
                    let (name, ab) = (self.pieces[i].0.name(), self.pieces[i].1);
                    let waits = self.waiting.contains(&i);
                    match delivery(waits, recipient(a, &ev, name, ab), matches!(a, Address::Piece(_))) {
                        Delivery::Skip => continue,
                        Delivery::StartThenDeliver => {
                            no_longer_waiting(&mut self.waiting, i);
                            no_longer_waiting(&mut self.second_wave, i);
                            start_pieces(self, &[i]);
                        }
                        Delivery::Deliver => {}
                    }
                    let (mut ctx, p) = self.context_and_piece(i);
                    p.event(&ev, &mut ctx);
                }
                if n >= CAP_BY_PASS {
                    eprintln!("coquille: {n} events in one pass, a piece loops on itself; the rest at the next pass");
                    return;
                }
            }
            let open: Vec<WhichBus> = self.core.dbus.keys().copied().collect();
            let mut received = 0;
            for bus in open {
                received += self.receive_dbus(bus);
            }
            if received == 0 && self.core.file.length() == 0 {
                return;
            }
        }
    }

    /// Reads the pending messages on `bus` and routes them. Returns their number.
    pub fn receive_dbus(&mut self, bus: WhichBus) -> usize {
        let Some((c, _)) = self.core.dbus.get(&bus) else { return 0 };
        let c = c.clone();
        let messages = match c.read() {
            Ok(m) => m,
            Err(e) => {
                eprintln!("coquille: bus {bus:?}: {e}");
                drop(c);
                self.core.close_dbus(bus);
                return 0;
            }
        };
        let n = messages.len();
        for m in messages {
            // Reply to `GetAddress` (accessibility bus): read here, never waited for.
            if bus == WhichBus::Session && self.core.atspi_address.is_some_and(|s| s == m.number_answered()) {
                self.core.atspi_address = None;
                let a = m.arguments().first().and_then(Value::string).map(str::to_string);
                match (m.genre(), a) {
                    (Genre::Reply, Some(a)) => {
                        if let Err(e) = self.core.open_atspi(&a) {
                            eprintln!("coquille: accessibility (AT-SPI) unavailable: {e}");
                        }
                    }
                    _ => eprintln!("coquille: accessibility (AT-SPI): address refused ({:?})", m.name_error()),
                }
                continue;
            }
            match m.genre() {
                Genre::Call => self.call_dbus(bus, &c, m),
                Genre::Signal | Genre::Reply | Genre::Error => {
                    self.core.file.push(Address::All, Event::MessageDBus { bus, message: m })
                }
                Genre::Unknown => {}
            }
        }
        n
    }

    pub(super) fn call_dbus(&mut self, bus: WhichBus, c: &BusConnection, m: Message) {
        // 🛑 `org.freedesktop.DBus.Peer` on EVERY path and EVERY bus (D-Bus specification): libdbus only does it by itself
        // with its filters, which the shell does not use (`read` pops). Paid on 29/11: the AT-SPI registry
        // sends `Peer.Ping` on « / » every 30 s (registryd/registry.c `ping_applications`) and sets aside
        // any application that answers an error: the shell disappeared from the standard after 30 s at most.
        let reply = if m.interface().as_deref() == Some(PEER) {
            answer_peer(&m)
        } else if bus == WhichBus::Accessibility {
            self.call_atspi(c, &m)
        } else if bus == WhichBus::Session && m.path().as_deref() == Some(PATH_DBUS) && m.interface().as_deref() == Some(COQUILLE) {
            self.call_of_foundation(&m)
        } else {
            let mut r = None;
            for i in 0..self.pieces.len() {
                self.core.reply_deferred = false;
                if !self.pieces[i].1.calls.contains(&bus) {
                    continue;
                }
                let (mut ctx, p) = self.context_and_piece(i);
                let rep = p.call_dbus(bus, &m, &mut ctx);
                match issue(rep, self.core.reply_deferred) {
                    Issue::Answer(rep) => {
                        r = Some(Ok(rep));
                        break;
                    }
                    Issue::Deferred => {
                        self.core.reply_deferred = false;
                        return;
                    }
                    Issue::Next => {}
                }
            }
            r.unwrap_or_else(|| m.error(ERROR_UNKNOWN_METHOD, "no piece of the shell handles this call"))
        };
        if m.without_reply() {
            return;
        }
        match reply {
            Ok(r) => {
                if let Err(e) = c.send(&r) {
                    eprintln!("coquille: D-Bus reply: {e}");
                }
            }
            Err(e) => eprintln!("coquille: D-Bus reply impossible: {e}"),
        }
    }

    pub(super) fn call_of_foundation(&mut self, m: &Message) -> Result<Message, String> {
        match m.member().as_deref() {
            Some("Ouvrir") => {
                let args = m.arguments();
                let piece = args.first().and_then(Value::string).unwrap_or("");
                let argument = args.get(1).and_then(Value::string).unwrap_or("").to_string();
                match NamePiece::from_text(piece) {
                    Some(n) if self.pieces.iter().any(|(p, _)| p.name() == n) => {
                        self.core.file.push(Address::Piece(n), Event::Open { argument });
                        m.reply()
                    }
                    _ => m.error("fr.coquille.Coquille.Error.PieceInconnue", &format!("unknown piece: '{piece}'")),
                }
            }
            Some("Pieces") => {
                let names = self.pieces.iter().map(|(p, _)| Value::Str(p.name().text().into())).collect();
                let mut r = m.reply()?;
                r.add(&[Value::Array("s".into(), names)])?;
                Ok(r)
            }
            Some("Memoire") => {
                let mut r = m.reply()?;
                r.add(&[Value::U64(crate::memory::live_heap())])?;
                Ok(r)
            }
            Some("Couverture") if self.core.coverage.is_some() => {
                let what = m.arguments().first().and_then(Value::string).unwrap_or("").to_string();
                match self.core.coverage.map(|f| f(&what)) {
                    Some(Ok(())) => m.reply(),
                    Some(Err(e)) => m.error("fr.coquille.Coquille.Error.Couverture", &e),
                    None => m.error(ERROR_UNKNOWN_METHOD, "coverage missing"),
                }
            }
            _ => m.error(ERROR_UNKNOWN_METHOD, "methods: Ouvrir(ss), Pieces(), Memoire(); elements by name: AT-SPI (coquille ordi)"),
        }
    }
}

impl App {
    /// SYNCHRONOUS collection of the visible targets (contract in targets.rs): each piece increments `Targets.request`, then
    /// Slint runs the `changed` (`update_timers_and_animations` starts them, read in i-slint-core 1.19 context.rs).
    pub(super) fn collect_targets(&mut self) {
        // Tree instantiated as at the click (Pont::instancier): collection and click see the SAME layout.
        self.bridge.instantiate();
        crate::targets::empty();
        for i in 0..self.pieces.len() {
            let (mut ctx, p) = self.context_and_piece(i);
            p.event(&Event::CollectTargets, &mut ctx);
        }
        slint::platform::update_timers_and_animations();
    }

    /// Element outside the area that shows it (its list, its page, the window): that area scrolls (wheel over it, like the
    /// user), then the element's NEW position is collected; returns the `y` to aim at. Bounded to 4 turns; no progress
    /// (nothing scrolls) ⇒ we stop.
    pub(super) fn bring_en_view(&mut self, surface: crate::bridge::IdSurface, x: f32, mut y: f32, name: &str, window: &str) -> f32 {
        // Rank among the homonyms, taken BEFORE scrolling: the aimed element is followed, never the first of the name.
        let r = crate::targets::rank(&crate::targets::snapshot(), window, name, x, y);
        for _ in 0..4 {
            let Some(target) = crate::targets::of_rank(&crate::targets::snapshot(), window, name, r) else { break };
            let Some([left, top, right, bottom]) = self.bridge.view_of(surface, target.edges()) else { break };
            let Some(dy) = crate::targets::scroll(y, top, bottom) else { break };
            if !self.bridge.scroll(surface, x.clamp(left, right), (top + bottom) / 2.0, dy) {
                break;
            }
            self.collect_targets();
            let Some((_, new)) = crate::targets::of_rank(&crate::targets::snapshot(), window, name, r).and_then(|t| t.center()) else { break };
            if (new - y).abs() < 1.0 {
                break;
            }
            y = new;
        }
        y
    }

    /// AT-SPI question: collection on demand, PURE reply of `atspi::answer`, action injected into the window.
    pub(super) fn call_atspi(&mut self, c: &BusConnection, m: &Message) -> Result<Message, String> {
        let path = m.path().unwrap_or_default();
        if !crate::atspi::known(&path) {
            return m.error(ERROR_UNKNOWN_OBJECT, "object unknown to the shell");
        }
        self.collect_targets();
        let tree = crate::atspi::tree(crate::targets::snapshot());
        let Some(o) = crate::atspi::object(&tree, &path) else {
            return m.error(ERROR_UNKNOWN_OBJECT, "element gone (tree changed)");
        };
        let me = c.name_unique().unwrap_or_default();
        let (iface, member) = (m.interface().unwrap_or_default(), m.member().unwrap_or_default());
        match crate::atspi::answer(&tree, &me, self.core.atspi_id, o, &iface, &member, &m.arguments()) {
            crate::atspi::Suite::Values(v) => {
                let mut r = m.reply()?;
                r.add(&v)?;
                Ok(r)
            }
            crate::atspi::Suite::Error(name, text) => m.error(name, &text),
            crate::atspi::Suite::Activate { surface, x, y, name, window } => {
                let y = self.bring_en_view(surface, x, y, &name, &window);
                let done = self.bridge.activate(surface, x, y);
                // Trace of what an AI (or a test) does on the machine: always in the journal.
                // Aimed point and height of the window in the journal: a « nothing under the point » reads without guessing (02/12).
                let h = self.bridge.height(surface).unwrap_or_default();
                if done {
                    eprintln!("coquille: AT-SPI: « {name} » of {window} activated");
                } else {
                    eprintln!("coquille: AT-SPI: « {name} » of {window} not taken (nothing under the point {x:.0}, {y:.0}; window {h:.0} high)");
                }
                let mut r = m.reply()?;
                r.add(&[Value::Boolean(done)])?;
                Ok(r)
            }
            crate::atspi::Suite::Write { surface, x, y, name, window, text, secret } => {
                let y = self.bring_en_view(surface, x, y, &name, &window);
                let done = self.bridge.activate(surface, x, y) && self.bridge.write(surface, &text);
                // 🛑 A masked field NEVER gives its text to the journal (password): only its length.
                let said = if secret { format!("{} hidden character(s)", text.chars().count()) } else { format!("« {text} »") };
                eprintln!("coquille: AT-SPI: « {name} » of {window} {}", if done { format!("written: {said}") } else { "not taken".into() });
                let mut r = m.reply()?;
                r.add(&[Value::Boolean(done)])?;
                Ok(r)
            }
            crate::atspi::Suite::SetId(id) => {
                self.core.atspi_id = id;
                m.reply()
            }
        }
    }
}
