//! Settings > Wi-Fi > Hotspot (OS gap 8/21): the piece above the PURE model `share_connection.rs`.
//! 🛑 Nothing at rest: the hotspot connection is read with the others at startup (`Wait::NmConnection`); its
//! password (`GetSecrets`) and the state of the active connections only on ENTERING the Wi-Fi section; the state
//! follows the private network's active connections (`rp.actives`, window open only).
//! 🛑 Name and password change only with the hotspot OFF (fields greyed otherwise, as the help sentence says): the
//! connection is rewritten (`Update`) then activated, never two hotspot connections.

use coquille_foundation::{n_, tr, trf};
use super::{Wait, PieceSettings, login, share_connection as pc, network_private as pn, wifi};
use crate::bus::Value;
use crate::piece::Context;
use std::borrow::Cow;
use std::collections::BTreeMap;

const CAP_NAME_MACHINE: u64 = 256;

#[derive(Default)]
pub struct ShareConnection {
    /// The hotspot connection kept by NetworkManager (`None` = never created).
    pub conn: Option<pc::Share>,
    pub name: String,
    pub pwd: String,
}

/// Machine name (`/etc/hostname`, bounded read); empty if unreadable.
fn name_machine() -> String {
    use std::io::Read as _;
    let mut t = String::new();
    let _ = std::fs::File::open("/etc/hostname").map(|f| f.take(CAP_NAME_MACHINE).read_to_string(&mut t));
    t
}

/// Bytes of the kernel's randomness for a new password; empty if unreadable (`pwd_tire` then refuses).
fn random() -> Vec<u8> {
    use std::io::Read as _;
    let mut h = vec![0u8; pc::LENGTH_PWD];
    match std::fs::File::open("/dev/urandom").and_then(|mut f| f.read_exact(&mut h)) {
        Ok(()) => h,
        Err(_) => Vec::new(),
    }
}

impl PieceSettings {
    /// State of the hotspot's ACTIVE connection (`None` = off).
    pub(super) fn pc_state(&self) -> Option<u32> {
        let uuid = &self.pc.conn.as_ref()?.uuid;
        self.pn.actives.values().find(|(u, _)| u == uuid).map(|(_, e)| *e)
    }

    /// Access points to LIST and active point. 🛑 Hotspot on: the card's active point is the one it EMITS
    /// (mode `ap`), never a network to join ⇒ removed from the list, no « Connected » network (seen on a screenshot on
    /// 04/12: « Home · Connected » = the hotspot itself). Every list of networks MUST go through here.
    pub(super) fn pc_points_seen(&self) -> (Cow<'_, BTreeMap<String, wifi::PointAccess>>, Option<&str>) {
        let emitted = matches!(self.pc_state(), Some(pn::ACTIVE) | Some(1));
        match self.nm_active.as_deref() {
            Some(a) if emitted => {
                let mut p = self.points.clone();
                p.remove(a);
                (Cow::Owned(p), None)
            }
            active => (Cow::Borrowed(&self.points), active),
        }
    }

    /// Entering the Wi-Fi section: active connections read again; the hotspot's password read if it exists, otherwise the
    /// machine name and a random password offered (nothing is created before the switch).
    pub(super) fn pc_enter(&mut self, ctx: &mut Context) {
        self.pn_reread_actives(ctx);
        match self.pc.conn.clone() {
            Some(c) => {
                self.pc.name = c.name;
                self.call(ctx, wifi::NM, &c.path, pn::IFACE_CONNECTION, "GetSecrets", vec![Value::Str("802-11-wireless-security".into())], Wait::ShareSecrets);
            }
            None => {
                if self.pc.name.is_empty() {
                    self.pc.name = pc::name_proposed(&name_machine());
                }
                if self.pc.pwd.is_empty() {
                    self.pc.pwd = pc::pwd_tire(&random()).unwrap_or_default();
                }
            }
        }
    }

    /// Connection read (`GetSettings`): kept if it is the hotspot. Returns true if it is one (never a « known »
    /// network of the Wi-Fi list).
    pub(super) fn pc_read(&mut self, conn: &Value, path: &str) -> bool {
        match pc::read(conn, path) {
            Some(p) => {
                self.pc.name = p.name.clone();
                self.pc.conn = Some(p);
                true
            }
            None => false,
        }
    }

    pub(super) fn pc_forgot(&mut self, path: &str) {
        if self.pc.conn.as_ref().is_some_and(|c| c.path == path) {
            self.pc.conn = None;
        }
    }

    /// Switch: off ⇒ active connection deactivated; on ⇒ connection written (created or rewritten) then activated
    /// on the Wi-Fi card.
    pub(super) fn pc_toggle(&mut self, name: String, pwd: String, ctx: &mut Context) {
        if self.pc_state().is_some() {
            let uuid = self.pc.conn.as_ref().map(|c| c.uuid.clone()).unwrap_or_default();
            if let Some(active) = self.pn.actives.iter().find(|(_, (u, _))| *u == uuid).map(|(c, _)| c.clone()) {
                self.call(ctx, wifi::NM, wifi::PATH_NM, wifi::NM, "DeactivateConnection", vec![Value::Path(active)], Wait::Action(tr!("stopping connection sharing")));
            }
            return;
        }
        let Some(dev) = self.nm_device.clone() else { return self.say(tr!("Connection sharing: no Wi-Fi card.")) };
        (self.pc.name, self.pc.pwd) = (name, pwd);
        let settings = match pc::settings(&self.pc.name, &self.pc.pwd, &login()) {
            Ok(r) => r,
            Err(e) => return self.say(&trf!("Mobile hotspot: {}.", e)),
        };
        match self.pc.conn.clone() {
            Some(c) => self.call(ctx, wifi::NM, &c.path, pn::IFACE_CONNECTION, "Update", vec![settings], Wait::ShareWritten(c.path.clone())),
            None => self.call(ctx, wifi::NM, wifi::PATH_NM, wifi::NM, "AddAndActivateConnection",
                vec![settings, Value::Path(dev), Value::Path("/".into())], Wait::Action(n_!("Mobile hotspot"))),
        }
    }

    /// Connection rewritten: activated on the Wi-Fi card.
    pub(super) fn pc_activate(&mut self, path: String, ctx: &mut Context) {
        let Some(dev) = self.nm_device.clone() else { return };
        self.call(ctx, wifi::NM, wifi::PATH_NM, wifi::NM, "ActivateConnection",
            vec![Value::Path(path), Value::Path(dev), Value::Path("/".into())], Wait::Action(n_!("Mobile hotspot")));
    }

    /// Name and password set in their fields. 🛑 Only on entry and on reading the secret, NEVER in
    /// `display` (called on each signal: it would overwrite the typing in progress).
    pub(super) fn pc_fields(&self) {
        if let Some(u) = &self.ui {
            u.set_share_name(self.pc.name.as_str().into());
            u.set_share_pwd(self.pc.pwd.as_str().into());
        }
    }

    pub(super) fn pc_secrets(&mut self, secrets: Option<&Value>) {
        if let Some(m) = secrets.and_then(pc::pwd_of_secrets) {
            self.pc.pwd = m;
        }
    }
}
