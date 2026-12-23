//! PIECE « disques » (no surface): replaces udiskie (Python, 43 MB at rest measured on 28/11) for USB keys.
//! - UDisks2 through the SYSTEM bus, by EVENTS (`InterfacesAdded`/`InterfacesRemoved`/`PropertiesChanged`): no
//!   thread, no polling. UDisks is started by D-Bus at the first request (`GetManagedObjects`).
//! - Key plugged ⇒ mounted by itself (rule `state::a_mount`: `HintAuto`, never an internal partition) ⇒
//!   « Key "X" mounted » notification with two buttons: Open (Thunar) and Eject.
//! - Eject (button, or `Ouvrir disques ejecter` = every key): `Unmount` of each mounted volume of the drive,
//!   then `PowerOff` (or `Eject`) ⇒ « you can remove it ». Busy ⇒ the reason in the user's language + the button again.
//! - Removed while still mounted ⇒ warning (copies in progress may be lost).
//! 🔑 Notifications go through the public PROTOCOL `org.freedesktop.Notifications` (Notify, ActionInvoked,
//! NotificationClosed), never through the entrails of the `notifications` piece: another notification server
//! would work the same. 🛑 No blocking call: each call is sent, its answer comes back as an event.
//! 🛑 The possible password (polkit) is asked by the shell's password window (piece motdepasse): options `{}` (interaction allowed).

// Core seen under `crate::` (one crate per piece since 29/11/2026: the paths stay those of before).
// Global import: a `use crate::files;` of the piece masks it without conflict.
#[allow(unused_imports)]
use crate::bus::names::{DBUS, NOTIFICATIONS, NOTIFICATIONS_PATH, OBJECT_MANAGER, PROPERTIES, owner_rule};
use coquille_foundation::{tr, trf};
use coquille_foundation::*;

pub mod state;

use crate::capped::CappedMap;

use crate::bus::dbus::Genre;
use crate::bus::values::{strings, dict_sv, inputs, text};
use crate::bus::{Event, Message, WhichBus, Value};
use crate::piece::prelude::*;
use state::{State, IFACE_FS, IFACE_READER, ROOT, UDISKS};

/// Argument of `Ouvrir`: eject every mounted key.
pub const EJECT_ALL: &str = "ejecter";
/// Action keys of the notifications (protocol: `ActionInvoked(id, key)`).
pub const ACTION_OPEN: &str = "ouvrir";
pub const ACTION_EJECT: &str = "ejecter";
/// Cap of the pending calls and followed notifications (a key = a few entries; bounds the space).
const CAP: usize = 64;

/// Call waiting for its answer (matched by bus + number).
#[derive(Clone, Debug)]
enum Wait {
    Objects,
    Mount(String),
    Unmount { volume: String, reader: String },
    /// The name is read BEFORE the power is cut: UDisks removes the volume from the bus before it answers (23/12).
    TurnOff { volume: String, name: String },
    /// Notify sent: the returned identifier is attached to this volume (buttons) or to nothing.
    Notifier(Option<String>),
}

#[derive(Default)]
pub struct PieceDisks {
    state: State,
    waits: CappedMap<(bool, u32), Wait, CAP>,
    /// notification id ⇒ volume (Open / Eject buttons).
    notifs: CappedMap<u32, String, CAP>,
    /// Volume ⇒ id of its notification (replaced by « ejected » instead of stacking a 2nd one).
    notif_of: CappedMap<String, u32, CAP>,
    /// Drive being ejected ⇒ remaining unmounts.
    ejections: CappedMap<String, usize, CAP>,
}

impl PieceDisks {
    fn call(&mut self, ctx: &mut Context, bus: WhichBus, m: Result<Message, String>, a: Wait) {
        match m.and_then(|m| ctx.dbus(bus)?.send(&m)) {
            Ok(n) => {
                self.waits.insert((bus == WhichBus::System, n), a);
            }
            Err(e) => eprintln!("coquille: disks: {a:?}: {e}"),
        }
    }

    fn udisks(&mut self, ctx: &mut Context, path: &str, iface: &str, method: &str, args: Vec<Value>, a: Wait) {
        let m = Message::call(UDISKS, path, iface, method).and_then(|mut m| {
            m.add(&args)?;
            Ok(m)
        });
        self.call(ctx, WhichBus::System, m, a);
    }

    fn notifier(&mut self, ctx: &mut Context, title: &str, body: &str, volume: Option<&str>, buttons: &[(&str, &str)]) {
        let replaces = volume.and_then(|v| self.notif_of.get(v)).copied().unwrap_or(0);
        let actions = buttons.iter().flat_map(|(c, l)| [Value::Str((*c).into()), Value::Str((*l).into())]).collect();
        let args = [
            Value::Str(tr!("USB sticks").into()),
            Value::U32(replaces),
            Value::Str("drive-removable-media".into()),
            Value::Str(title.into()),
            Value::Str(body.into()),
            Value::Array("s".into(), actions),
            dict_sv(vec![]),
            Value::I32(-1),
        ];
        let m = Message::call(NOTIFICATIONS, NOTIFICATIONS_PATH, NOTIFICATIONS, "Notify").and_then(|mut m| {
            m.add(&args)?;
            Ok(m)
        });
        let link = if buttons.is_empty() { None } else { volume.map(str::to_string) };
        self.call(ctx, WhichBus::Session, m, Wait::Notifier(link));
    }

    fn mount_what_must_be(&mut self, ctx: &mut Context) {
        for v in self.state.take_a_mount() {
            self.udisks(ctx, &v, IFACE_FS, "Mount", vec![dict_sv(vec![])], Wait::Mount(v.clone()));
        }
    }

    fn eject(&mut self, ctx: &mut Context, volume: &str) {
        let reader = self.state.volumes.get(volume).map(|v| v.reader.clone()).unwrap_or_default();
        let mounted = self.state.mounted_from_the_same_drive(volume);
        if mounted.is_empty() {
            self.turn_off(ctx, volume, &reader);
            return;
        }
        self.ejections.insert(reader.clone(), mounted.len());
        for v in mounted {
            self.udisks(ctx, &v, IFACE_FS, "Unmount", vec![dict_sv(vec![])], Wait::Unmount { volume: volume.to_string(), reader: reader.clone() });
        }
    }

    /// After the last unmount: cut the key's power (or eject it), otherwise it is over.
    fn turn_off(&mut self, ctx: &mut Context, volume: &str, reader: &str) {
        let name = self.state.name(volume);
        let method = match self.state.readers.get(reader) {
            Some(l) if l.turn_off => "PowerOff",
            Some(l) if l.ejectable => "Eject",
            _ => return self.ejected(ctx, volume, &name),
        };
        self.udisks(ctx, reader, IFACE_READER, method, vec![dict_sv(vec![])], Wait::TurnOff { volume: volume.to_string(), name });
    }

    fn ejected(&mut self, ctx: &mut Context, volume: &str, name: &str) {
        self.notifier(ctx, &trf!("Stick “{}” ejected", name), tr!("You can remove it."), Some(volume), &[]);
        self.notif_of.remove(volume);
    }

    fn reply(&mut self, a: Wait, m: &Message, ctx: &mut Context) {
        match a {
            Wait::Objects => {
                if let Some(objects) = m.arguments().first() {
                    for (path, ifaces) in inputs(objects) {
                        self.state.add(path, ifaces);
                    }
                }
                self.mount_what_must_be(ctx);
            }
            Wait::Mount(v) => {
                let point = m.arguments().first().and_then(text).unwrap_or_default().to_string();
                if let Some(x) = self.state.volumes.get_mut(&v)
                    && x.points.is_empty()
                    && !point.is_empty()
                {
                    x.points.push(point.clone());
                }
                let name = self.state.name(&v);
                crate::sounds::play(ctx, crate::sounds::Sound::KeyUsb);
                self.notifier(ctx, &trf!("Stick “{}” mounted", name), tr!("Eject it before removing it."), Some(&v), &[(ACTION_OPEN, tr!("Open")), (ACTION_EJECT, tr!("Eject"))]);
            }
            Wait::Unmount { volume, reader } => {
                let rest = self.ejections.get(&reader).map_or(0, |n| n.saturating_sub(1));
                if rest == 0 {
                    self.ejections.remove(&reader);
                    self.turn_off(ctx, &volume, &reader);
                } else {
                    self.ejections.insert(reader, rest);
                }
            }
            Wait::TurnOff { volume, name } => self.ejected(ctx, &volume, &name),
            Wait::Notifier(link) => {
                if let (Some(v), Some(Value::U32(id))) = (link, m.arguments().first()) {
                    self.notifs.insert(*id, v.clone());
                    self.notif_of.insert(v, *id);
                }
            }
        }
    }

    fn error(&mut self, a: Wait, m: &Message, ctx: &mut Context) {
        let name = m.name_error().unwrap_or_default();
        let detail = m.arguments().first().and_then(|v| v.string().map(String::from)).unwrap_or_default();
        eprintln!("coquille: disks: {a:?}: {name}: {detail}");
        let phrase = state::phrase_error(&name);
        match a {
            Wait::Mount(v) => {
                let n = self.state.name(&v);
                self.notifier(ctx, &trf!("Cannot open the stick “{}”", n), phrase, None, &[]);
            }
            Wait::Unmount { volume, reader } => {
                self.ejections.remove(&reader);
                let n = self.state.name(&volume);
                self.notifier(ctx, &trf!("Cannot eject “{}”", n), phrase, Some(&volume), &[(ACTION_EJECT, tr!("Eject"))]);
            }
            // Unmounted but the power could not be cut: removing it is already safe.
            Wait::TurnOff { volume, name } => self.ejected(ctx, &volume, &name),
            Wait::Objects | Wait::Notifier(_) => {}
        }
    }

    fn signal_system(&mut self, m: &Message, ctx: &mut Context) {
        let path = m.path().unwrap_or_default();
        let args = m.arguments();
        match (m.interface().as_deref(), m.member().as_deref()) {
            (Some(OBJECT_MANAGER), Some("InterfacesAdded")) if path == ROOT => {
                if let (Some(o), Some(ifaces)) = (args.first().and_then(text), args.get(1)) {
                    self.state.add(o, ifaces);
                    self.mount_what_must_be(ctx);
                }
            }
            (Some(OBJECT_MANAGER), Some("InterfacesRemoved")) if path == ROOT => {
                if let (Some(o), Some(l)) = (args.first().and_then(text), args.get(1)) {
                    let name = self.state.name(o);
                    if let Some(v) = self.state.remove(o, &strings(l))
                        && !v.points.is_empty()
                        && v.auto
                    {
                        self.notifier(ctx, &trf!("Stick “{}” removed without being ejected", name), tr!("A copy in progress may have been lost: eject it next time."), Some(o), &[]);
                        self.notif_of.remove(o);
                    }
                }
            }
            (Some(PROPERTIES), Some("PropertiesChanged")) if path.starts_with(ROOT) => {
                if let (Some(iface), Some(props)) = (args.first().and_then(text), args.get(1)) {
                    self.state.properties(&path, iface, props);
                }
            }
            // UDisks restarted: read everything again (its objects may have changed during its absence).
            (Some(DBUS), Some("NameOwnerChanged")) if args.first().and_then(text) == Some(UDISKS) => {
                if args.get(2).and_then(text).is_some_and(|n| !n.is_empty()) {
                    self.read_all(ctx);
                }
            }
            _ => {}
        }
    }

    fn signal_session(&mut self, m: &Message, ctx: &mut Context) {
        if m.interface().as_deref() != Some(NOTIFICATIONS) {
            return;
        }
        let args = m.arguments();
        let Some(Value::U32(id)) = args.first() else { return };
        match m.member().as_deref() {
            Some("ActionInvoked") => {
                let Some(v) = self.notifs.remove(id) else { return };
                self.notif_of.remove(&v);
                match args.get(1).and_then(text) {
                    Some(ACTION_OPEN) => {
                        if let Some(p) = self.state.volumes.get(&v).and_then(|x| x.points.first()).cloned()
                            && let Err(e) = ctx.launch_app(&["thunar", &p], "thunar")
                        {
                            eprintln!("coquille: disks: open: {e}");
                        }
                    }
                    Some(ACTION_EJECT) => self.eject(ctx, &v),
                    _ => {}
                }
            }
            Some("NotificationClosed") => {
                if let Some(v) = self.notifs.remove(id) {
                    self.notif_of.remove(&v);
                }
            }
            _ => {}
        }
    }

    fn read_all(&mut self, ctx: &mut Context) {
        let m = Message::call(UDISKS, ROOT, OBJECT_MANAGER, "GetManagedObjects");
        self.call(ctx, WhichBus::System, m, Wait::Objects);
    }
}

impl Piece for PieceDisks {
    fn name(&self) -> NamePiece {
        NamePiece::Disks
    }

    fn start(&mut self, ctx: &mut Context) -> Result<(), String> {
        // Rules = LOCAL D-Bus daemon (short call). UDisks' signals + its (re)start; the notifications' buttons.
        let system = [
            format!("type='signal',sender='{UDISKS}'"),
            owner_rule(UDISKS),
        ];
        let c = ctx.dbus(WhichBus::System).map_err(|e| format!("system bus: {e}"))?;
        for r in system {
            c.add_rule(&r).map_err(|e| format!("rule '{r}': {e}"))?;
        }
        let r = "type='signal',interface='org.freedesktop.Notifications',path='/org/freedesktop/Notifications'";
        ctx.dbus(WhichBus::Session)?.add_rule(r).map_err(|e| format!("rule '{r}': {e}"))?;
        self.read_all(ctx);
        Ok(())
    }

    fn event(&mut self, ev: &Event, ctx: &mut Context) {
        match ev {
            Event::Open { argument } if argument == EJECT_ALL => {
                let mounted = self.state.removable_mounted();
                let mut facts = std::collections::BTreeSet::new();
                for v in mounted {
                    let l = self.state.volumes.get(&v).map(|x| x.reader.clone()).unwrap_or_default();
                    if l == "/" || facts.insert(l) {
                        self.eject(ctx, &v);
                    }
                }
            }
            Event::Open { argument } => eprintln!("coquille: disks: unknown argument « {argument} » ({EJECT_ALL})"),
            Event::MessageDBus { bus, message } => match message.genre() {
                Genre::Reply | Genre::Error => {
                    let Some(a) = self.waits.remove(&(*bus == WhichBus::System, message.number_answered())) else { return };
                    if message.genre() == Genre::Reply {
                        self.reply(a, message, ctx)
                    } else {
                        self.error(a, message, ctx)
                    }
                }
                Genre::Signal if *bus == WhichBus::System => self.signal_system(message, ctx),
                Genre::Signal => self.signal_session(message, ctx),
                _ => {}
            },
            _ => {}
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ceiling_bounds_the_space() {
        let mut m: CappedMap<u32, (), CAP> = CappedMap::new();
        (0..200).for_each(|i| {
            m.insert(i, ());
        });
        assert_eq!(m.len(), CAP);
        assert_eq!(m.keys().next(), Some(&(200 - CAP as u32)), "the oldest leave first");
    }
}
