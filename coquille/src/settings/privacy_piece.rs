//! Settings > Privacy: permissions of the portals (SESSION bus, permission store) and applications that
//! listen to the microphone or film right now (the core's PipeWire mixer, connection of the Sound section).
//! PURE decisions in `privacy.rs`.
//! 🛑 Nothing at rest: the store is read on ENTERING the section (`List` then `Lookup`, asynchronous), read again on its
//! `Changed` signal ONLY while the section is open; everything is emptied on closing.

use coquille_foundation::{failure, n_, tr};
use std::collections::BTreeMap;

use super::{LineAuthorization, LineUsage, PieceSettings, privacy as c};
use crate::bus::dbus::Genre;
use crate::bus::{Message, WhichBus, Value};
use crate::piece::Context;
use crate::pw::mixer as sound;

/// Answers awaited at most (beyond, the oldest are forgotten).
const CAP_WAITS: usize = 64;

#[derive(Clone, Debug)]
enum Wait {
    List(&'static str),
    Reading(&'static str, String),
    Removal,
}

#[derive(Default)]
pub struct Privacy {
    /// Section open (the `Changed` signal is followed only then).
    open: bool,
    rule_set: bool,
    waits: crate::capped::CappedMap<u32, Wait, CAP_WAITS>,
    /// Key (table, id) ⇒ permissions read; a re-read replaces the whole key.
    read: BTreeMap<(String, String), Vec<c::Authorization>>,
    /// What is shown, in order (index = argument of `conf-remove`).
    shown: Vec<c::Authorization>,
    names: Vec<(String, String)>,
    pub message: String,
    /// Camera cut for every application (udev rule present, `c::RULE_CAMERA`), read on entry.
    camera_off: bool,
    /// `camera.sh` in progress (pid): one at a time.
    camera_pid: Option<u32>,
    /// `cliphist wipe` in progress (pid): one at a time; its end says the result (`c::phrase_wipe`).
    wipe_pid: Option<u32>,
    /// Sentence of the last wipe (cleared, or the failure), shown under the Clipboard card; emptied on closing.
    wipe_message: String,
}

impl Privacy {
    /// Rows shown (index = argument of `conf-remove`), computed again at each reading of the store.
    fn tidy(&mut self) {
        let mut v: Vec<c::Authorization> = self.read.values().flatten().cloned().collect();
        c::sort_by(&mut v);
        self.shown = v;
    }
}

impl PieceSettings {
    /// Camera allowed (no udev rule turning it off) and the reading in flight (a setting asked by key).
    pub(super) fn conf_camera_on(&self) -> bool {
        !self.confid.camera_off
    }

    pub(super) fn conf_busy(&self) -> bool {
        !self.confid.waits.is_empty() || self.confid.camera_pid.is_some() || self.confid.wipe_pid.is_some()
    }

    pub(super) fn conf_enter(&mut self, ctx: &mut Context) {
        let cf = &mut self.confid;
        cf.open = true;
        cf.message.clear();
        cf.names = crate::apps::load().into_iter().map(|a| (a.id, a.name)).collect();
        cf.camera_off = std::path::Path::new(c::RULE_CAMERA).exists();
        if !cf.rule_set {
            let r = ctx
                .dbus(WhichBus::Session)
                .and_then(|b| b.add_rule(&format!("type='signal',interface='{}',member='Changed'", c::STORE)));
            match r {
                Ok(()) => cf.rule_set = true,
                Err(e) => eprintln!("coquille: settings: privacy: D-Bus rule: {e}"),
            }
        }
        self.conf_reread(ctx);
    }

    fn conf_reread(&mut self, ctx: &mut Context) {
        for (table, _) in c::TABLES {
            self.conf_call(ctx, "List", vec![Value::Str(table.into())], Wait::List(table));
        }
    }

    pub(super) fn conf_empty(&mut self) {
        let cf = &mut self.confid;
        cf.open = false;
        cf.waits.clear();
        cf.read.clear();
        cf.shown = Vec::new();
        cf.names = Vec::new();
        cf.message.clear();
        cf.wipe_message.clear();
        self.models.conf_usages.set_vec(Vec::new());
        self.models.conf_authorizations.set_vec(Vec::new());
    }

    pub(super) fn conf_remove(&mut self, i: i32, ctx: &mut Context) {
        let Some(a) = usize::try_from(i).ok().and_then(|i| self.confid.shown.get(i)).cloned() else { return };
        let args = vec![Value::Str(a.table), Value::Str(a.id), Value::Str(a.app)];
        self.conf_call(ctx, "DeletePermission", args, Wait::Removal);
    }

    /// « Camera accessible » switch: cuts or gives back the camera to EVERY application (root through pkexec).
    pub(super) fn conf_camera(&mut self, ctx: &mut Context) {
        if self.confid.camera_pid.is_some() {
            return;
        }
        let argv = c::camera(!self.confid.camera_off);
        let a: Vec<&str> = argv.iter().map(String::as_str).collect();
        match ctx.launch(&a) {
            Ok(pid) => self.confid.camera_pid = Some(pid),
            Err(e) => {
                eprintln!("coquille: settings: camera: {e}");
                self.confid.message = tr!("The camera cannot be changed.").into();
            }
        }
    }

    /// « Clear history » of the Clipboard card: `cliphist wipe` (declared program, short process, nothing at rest).
    /// Its end is read by `conf_finished` (exit code), never assumed.
    pub(super) fn conf_wipe_clipboard(&mut self, ctx: &mut Context) {
        if self.confid.wipe_pid.is_some() {
            return;
        }
        match ctx.launch(&c::CLIPBOARD_WIPE) {
            Ok(pid) => self.confid.wipe_pid = Some(pid),
            Err(e) => self.confid.wipe_message = failure("settings", n_!("The clipboard history could not be cleared."), &e).into(),
        }
    }

    /// `false` = not ours. State READ AGAIN on the disk (never assumed from the request).
    pub(super) fn conf_finished(&mut self, pid: u32, code: Option<i32>) -> bool {
        if self.confid.wipe_pid == Some(pid) {
            self.confid.wipe_pid = None;
            self.confid.wipe_message = match c::phrase_wipe(code) {
                Some(t) => {
                    eprintln!("coquille: settings: clipboard history cleared");
                    t.into()
                }
                None => failure("settings", n_!("The clipboard history could not be cleared."), &format!("cliphist wipe: code {code:?}")).into(),
            };
            return true;
        }
        if self.confid.camera_pid != Some(pid) {
            return false;
        }
        self.confid.camera_pid = None;
        self.confid.camera_off = std::path::Path::new(c::RULE_CAMERA).exists();
        eprintln!("coquille: settings: camera: code {code:?}, off {}", self.confid.camera_off);
        self.confid.message = match code {
            Some(0) => String::new(),
            Some(126) => tr!("Camera unchanged (password cancelled).").into(),
            _ => tr!("The camera could not be changed.").into(),
        };
        true
    }

    fn conf_call(&mut self, ctx: &mut Context, method: &str, args: Vec<Value>, a: Wait) {
        let r = Message::call(c::STORE, c::PATH, c::STORE, method).and_then(|mut m| {
            m.add(&args)?;
            ctx.dbus(WhichBus::Session)?.send(&m)
        });
        match r {
            Ok(n) => {
                self.confid.waits.insert(n, a);
            }
            Err(e) => {
                eprintln!("coquille: settings: privacy: {method}: {e}");
                self.confid.message = tr!("The permission service is not responding.").into();
            }
        }
    }

    /// Session bus message: `true` = the display changes. Answers that are not ours pass.
    pub(super) fn conf_message(&mut self, m: &Message, ctx: &mut Context) -> bool {
        match m.genre() {
            Genre::Signal => {
                let our = m.interface().as_deref() == Some(c::STORE) && m.member().as_deref() == Some("Changed");
                if our && self.confid.open {
                    self.conf_reread(ctx);
                }
                false
            }
            Genre::Reply => {
                let Some(a) = self.confid.waits.remove(&m.number_answered()) else { return false };
                let args = m.arguments();
                match a {
                    Wait::List(table) => {
                        let ids = c::read_list(&args);
                        self.confid.read.retain(|(t, id), _| t != table || ids.contains(id));
                        for id in ids {
                            self.conf_call(ctx, "Lookup", vec![Value::Str(table.into()), Value::Str(id.clone())], Wait::Reading(table, id));
                        }
                    }
                    Wait::Reading(table, id) => {
                        let v = c::read_lookup(table, &id, &args);
                        self.confid.read.insert((table.to_string(), id), v);
                    }
                    Wait::Removal => self.conf_reread(ctx),
                }
                self.confid.tidy();
                true
            }
            Genre::Error => {
                let Some(a) = self.confid.waits.remove(&m.number_answered()) else { return false };
                let name = m.name_error().unwrap_or_default();
                eprintln!("coquille: settings: privacy: {a:?}: {name}");
                match a {
                    // Table never created (no application asked anything yet): nothing to show, not a failure.
                    Wait::List(_) | Wait::Reading(..) if name.ends_with("NotFound") => {}
                    Wait::Removal => self.confid.message = tr!("Permission not removed.").into(),
                    _ => self.confid.message = tr!("The permission service is not responding.").into(),
                }
                true
            }
            _ => false,
        }
    }

    /// Rows shown: sorted permissions, and applications that listen / film (the mixer's state).
    pub(super) fn conf_display(&self) {
        let lines: Vec<LineAuthorization> = self
            .confid
            .shown
            .iter()
            .map(|a| LineAuthorization { app: c::name_app(&a.app, &self.confid.names).into(), what: a.what().into(), state: a.state().into() })
            .collect();
        super::replace(&self.models.conf_authorizations, lines);
        let usages: Vec<LineUsage> = [sound::Genre::Listening, sound::Genre::Filmed]
            .into_iter()
            .flat_map(|g| self.sound.list(g))
            .map(|n| LineUsage {
                id: n.id as i32,
                app: n.title.as_str().into(),
                what: c::usage(n.genre == sound::Genre::Listening).into(),
                mute: n.mute,
                listening: n.genre == sound::Genre::Listening,
            })
            .collect();
        super::replace(&self.models.conf_usages, usages);
        let micro = self.sound.list(sound::Genre::Input).into_iter().find(|n| self.sound.is_default(n)).map(|n| (n.id as i32, n.mute));
        if let Some(u) = &self.ui {
            u.set_conf_micro_id(micro.map_or(-1, |m| m.0));
            u.set_conf_micro_off(micro.is_some_and(|m| m.1));
            u.set_conf_camera_off(self.confid.camera_off);
            u.set_conf_camera_text(c::phrase_camera(self.confid.camera_off).into());
            u.set_conf_camera_busy(self.confid.camera_pid.is_some());
            u.set_conf_wipe_busy(self.confid.wipe_pid.is_some());
            u.set_conf_wipe_message(self.confid.wipe_message.as_str().into());
            u.set_conf_message(self.confid.message.as_str().into());
        }
    }
}
