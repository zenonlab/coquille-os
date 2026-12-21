//! WI-FI section: PURE model (tested) over NetworkManager (system D-Bus, documented API « NetworkManager
//! D-Bus API », 1.x). Replaces nm-applet (list, connection, password on the spot, SECRET AGENT) and the part
//! Wi-Fi de nm-connection-editor.
//! 🛑 No blocking call to NetworkManager: the piece sends, the answer comes back as an event (number matched).
//! 🛑 Secret agent: object `/org/freedesktop/NetworkManager/SecretAgent` (path IMPOSED by NetworkManager),
//! registered by `AgentManager.Register`; `GetSecrets` is answered LATER (the user types the password).
//! Enterprise (802.1X) and WEP: not handled (declared) — the agent answers « no secret » instead of making it wait.

use coquille_foundation::tr;
use std::collections::BTreeMap;

use super::values::{field, dict_sasv, dict_sv, integer, bytes};
use crate::bus::Value;

pub const NM: &str = "org.freedesktop.NetworkManager";
pub const PATH_NM: &str = "/org/freedesktop/NetworkManager";
pub const PATH_SETTINGS: &str = "/org/freedesktop/NetworkManager/Settings";
pub const PATH_AGENTS: &str = "/org/freedesktop/NetworkManager/AgentManager";
pub const PATH_AGENT: &str = "/org/freedesktop/NetworkManager/SecretAgent";
pub const IFACE_AGENT: &str = "org.freedesktop.NetworkManager.SecretAgent";
pub const IFACE_WITHOUT_THREAD: &str = "org.freedesktop.NetworkManager.Device.Wireless";
pub const IFACE_DEVICE: &str = "org.freedesktop.NetworkManager.Device";
pub const IFACE_POINT: &str = "org.freedesktop.NetworkManager.AccessPoint";
/// The agent's identifier with NetworkManager.
pub const NAME_AGENT: &str = "fr.coquille.reglages";
/// `NM_DEVICE_TYPE_WIFI`.
pub const TYPE_WIFI: u32 = 2;
/// Flags of `GetSecrets` (`NMSecretAgentGetSecretsFlags`, doc « nm-dbus-types », read on 29/11/2026):
/// `ALLOW_INTERACTION` 0x1, `REQUEST_NEW` 0x2 (« NetworkManager thinks the existing secret is WRONG »; the doc says
/// it IMPLIES interaction: 🛑 NEVER test 0x1 alone, otherwise a wrong password receives « no secret »).
pub const SECRETS_INTERACTION: u32 = 0x1;
pub const SECRETS_NEW: u32 = 0x2;
/// The agent's documented errors.
pub const ERROR_CANCELLED: &str = "org.freedesktop.NetworkManager.SecretAgent.UserCanceled";
pub const ERROR_WITHOUT_SECRET: &str = "org.freedesktop.NetworkManager.SecretAgent.NoSecrets";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Security {
    Open,
    /// Encrypted open (OWE, « Enhanced Open »).
    Owe,
    Psk,
    Sae,
    /// 802.1X or WEP: not handled here.
    NonHandled,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PointAccess {
    pub ssid: Vec<u8>,
    pub force: u8,
    pub flags: u32,
    pub wpa: u32,
    pub rsn: u32,
}

/// Properties of an access point (`GetAll` or `PropertiesChanged`) applied to `p`.
pub fn update_point(p: &mut PointAccess, props: &Value) {
    if let Some(s) = field(props, "Ssid").and_then(bytes) {
        p.ssid = s.into_owned();
    }
    if let Some(f) = field(props, "Strength").and_then(integer) {
        p.force = f.min(100) as u8;
    }
    if let Some(x) = field(props, "Flags").and_then(integer) {
        p.flags = x;
    }
    if let Some(x) = field(props, "WpaFlags").and_then(integer) {
        p.wpa = x;
    }
    if let Some(x) = field(props, "RsnFlags").and_then(integer) {
        p.rsn = x;
    }
}

/// Security of an access point (`NM80211ApSecurityFlags` bits: PSK 0x100, 802.1X 0x200, SAE 0x400, OWE 0x800).
pub fn security(p: &PointAccess) -> Security {
    let management = p.wpa | p.rsn;
    if management & 0x200 != 0 {
        Security::NonHandled
    } else if management & 0x100 != 0 {
        Security::Psk
    } else if management & 0x400 != 0 {
        Security::Sae
    } else if management & 0x800 != 0 {
        Security::Owe
    } else if p.flags & 1 != 0 {
        Security::NonHandled // WEP
    } else {
        Security::Open
    }
}

/// 0..=4 barres.
pub fn bars(force: u8) -> u8 {
    match force {
        0..=10 => 0,
        11..=30 => 1,
        31..=55 => 2,
        56..=75 => 3,
        _ => 4,
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Network {
    pub ssid: String,
    pub ssid_bytes: Vec<u8>,
    /// Best access point of this network (targeted connection).
    pub path: String,
    pub force: u8,
    pub security: Security,
    pub connected: bool,
    /// Connection in progress to this network (association, password, IP address): « Connecting… », never « Connected ».
    pub in_progress: bool,
    /// A saved profile exists (connection without asking the password again).
    pub known: bool,
}

/// `NMDeviceState` (doc « nm-dbus-types »): 100 = ACTIVATED. 40 (PREPARE) to 90 (SECONDARIES), NEED_AUTH (60) included,
/// = activation in progress. 🛑 `ActiveAccessPoint` is set FROM the association: using it alone showed « Connected »
/// while NetworkManager waited for the password (seen on 29/11 in the VM, capture materiel-wifi).
pub const STATE_ACTIVE: u32 = 100;
pub fn en_activation(state: u32) -> bool {
    (40..STATE_ACTIVE).contains(&state)
}

/// Networks to show: one per SSID (the strongest point), hidden SSID omitted, connected then known then by strength.
/// `actif` = the card's `ActiveAccessPoint`, `state` = its `State` (NMDeviceState).
/// O(N log N) (grouping by sorted tree, then sort), N = visible access points.
pub fn networks(points: &BTreeMap<String, PointAccess>, active: Option<&str>, state: u32, known: &BTreeMap<Vec<u8>, String>) -> Vec<Network> {
    let mut by_ssid: BTreeMap<&[u8], (&str, &PointAccess)> = BTreeMap::new();
    for (path, p) in points {
        if p.ssid.is_empty() {
            continue;
        }
        let active_here = active == Some(path.as_str());
        let e = by_ssid.entry(&p.ssid).or_insert((path, p));
        if active_here || (active != Some(e.0) && p.force > e.1.force) {
            *e = (path, p);
        }
    }
    let mut v: Vec<Network> = by_ssid
        .into_values()
        .map(|(path, p)| Network {
            ssid: String::from_utf8_lossy(&p.ssid).into_owned(),
            ssid_bytes: p.ssid.clone(),
            path: path.to_string(),
            force: p.force,
            security: security(p),
            connected: active == Some(path) && state == STATE_ACTIVE,
            in_progress: active == Some(path) && en_activation(state),
            known: known.contains_key(&p.ssid),
        })
        .collect();
    v.sort_by(|a, b| (b.connected || b.in_progress).cmp(&(a.connected || a.in_progress)).then(b.known.cmp(&a.known)).then(b.force.cmp(&a.force)).then(a.ssid.cmp(&b.ssid)));
    v
}

/// « Known networks » (Windows « Manage known networks », macOS « Known Networks »): every saved Wi-Fi profile,
/// visible or not, as (name shown, connection path), sorted by name without case. « Forget » = `Delete` on the path
/// (NetworkManager `Settings.Connection.Delete`); the list follows `ConnectionRemoved`, never a guess.
/// O(N log N), N = saved profiles.
pub fn known_networks(known: &BTreeMap<Vec<u8>, String>) -> Vec<(String, String)> {
    let mut v: Vec<(String, String)> = known.iter().map(|(s, c)| (String::from_utf8_lossy(s).into_owned(), c.clone())).collect();
    v.sort_by_cached_key(|(n, c)| (n.to_lowercase(), c.clone()));
    v
}

/// Can the agent ask the user for the password? `REQUEST_NEW` implies interaction (official doc).
pub fn interaction_allowed(flags: u32) -> bool {
    flags & (SECRETS_INTERACTION | SECRETS_NEW) != 0
}

/// Sentence shown under the field when NetworkManager asks the password again because the old one was REFUSED by
/// the network (`REQUEST_NEW`); empty for a first request.
pub fn phrase_request(flags: u32) -> &'static str {
    if flags & SECRETS_NEW != 0 { tr!("Password refused by the network: check it and type it again.") } else { "" }
}

/// Does the network ask for a password at the FIRST connection?
pub fn request_pwd(s: Security) -> bool {
    matches!(s, Security::Psk | Security::Sae)
}

/// WPA: 8 to 63 printable ASCII characters, or 64 hexadecimal digits (IEEE 802.11i).
pub fn pwd_valid(pwd: &str) -> bool {
    let ascii = (8..=63).contains(&pwd.len()) && pwd.bytes().all(|b| (0x20..0x7f).contains(&b));
    let hex = pwd.len() == 64 && pwd.bytes().all(|b| b.is_ascii_hexdigit());
    ascii || hex
}

/// Settings of a NEW connection for `AddAndActivateConnection` (NetworkManager completes the rest).
/// The password is given here: NetworkManager keeps it (« system » secret, flags 0).
/// 🛑 The connection MUST be the user's (`connection.permissions = ["user:<login>:"]`), like nm-applet and
/// GNOME: a connection for ALL asks `settings.modify.system`, `auth_admin_keep` in Arch's policy (measured
/// on 29/11 in the VM: « Insufficient privileges », no password window), whereas `settings.modify.own`
/// is `yes` for the active session. Empty login ⇒ named refusal (never a connection for all silently).
pub fn settings_new(ssid: &[u8], s: Security, pwd: &str, login: &str) -> Result<Value, String> {
    if login.is_empty() {
        return Err(tr!("Wi-Fi: unknown user, connection not created").into());
    }
    let without_thread = dict_sv(vec![("ssid", Value::Bytes(ssid.to_vec())), ("mode", Value::Str("infrastructure".into()))]);
    let security = match s {
        Security::Open => None,
        Security::Owe => Some(dict_sv(vec![("key-mgmt", Value::Str("owe".into()))])),
        Security::Psk | Security::Sae => {
            if !pwd_valid(pwd) {
                return Err(tr!("Wi-Fi password: 8 to 63 characters").into());
            }
            let km = if s == Security::Sae { "sae" } else { "wpa-psk" };
            Some(dict_sv(vec![("key-mgmt", Value::Str(km.into())), ("psk", Value::Str(pwd.into()))]))
        }
        Security::NonHandled => return Err(tr!("enterprise or WEP network: not handled by the shell").into()),
    };
    let rights = Value::Array("s".into(), vec![Value::Str(permission_user(login))]);
    let mut sections = vec![("connection", dict_sv(vec![("permissions", rights)])), ("802-11-wireless", without_thread)];
    if let Some(sec) = security {
        sections.push(("802-11-wireless-security", sec));
    }
    Ok(dict_sasv(sections))
}

/// Right of a connection reserved to the user (`connection.permissions`, official form « [type]:[id]:[reserved] »).
pub fn permission_user(login: &str) -> String {
    format!("user:{login}:")
}

/// SSID of a connection (`GetSettings`, or the argument of `GetSecrets`). `None` = not a Wi-Fi connection.
pub fn ssid_of_settings(conn: &Value) -> Option<Vec<u8>> {
    field(conn, "802-11-wireless").and_then(|w| field(w, "ssid")).and_then(bytes).map(std::borrow::Cow::into_owned)
}

/// The agent's answer to `GetSecrets` for the `802-11-wireless-security` section.
pub fn reply_secrets(pwd: &str) -> Value {
    dict_sasv(vec![("802-11-wireless-security", dict_sv(vec![("psk", Value::Str(pwd.into()))]))])
}

#[cfg(test)]
mod tests {
    use super::*;

    fn point(ssid: &str, force: u8, rsn: u32) -> PointAccess {
        PointAccess { ssid: ssid.as_bytes().to_vec(), force, flags: if rsn != 0 { 1 } else { 0 }, wpa: 0, rsn }
    }

    #[test]
    fn securities() {
        assert_eq!(security(&point("a", 1, 0)), Security::Open);
        assert_eq!(security(&point("a", 1, 0x188)), Security::Psk);
        assert_eq!(security(&point("a", 1, 0x488)), Security::Sae);
        assert_eq!(security(&point("a", 1, 0x588)), Security::Psk, "WPA2/WPA3 transition: PSK accepted");
        assert_eq!(security(&point("a", 1, 0x288)), Security::NonHandled);
        assert_eq!(security(&point("a", 1, 0x800)), Security::Owe);
        assert_eq!(security(&PointAccess { flags: 1, ..point("a", 1, 0) }), Security::NonHandled, "WEP");
    }

    #[test]
    fn one_network_per_ssid_strongest_or_active() {
        let mut p = BTreeMap::new();
        p.insert("/ap/1".to_string(), point("Maison", 40, 0x188));
        p.insert("/ap/2".to_string(), point("Maison", 80, 0x188));
        p.insert("/ap/3".to_string(), point("Cafe", 90, 0));
        p.insert("/ap/4".to_string(), point("", 99, 0));
        p.insert("/ap/5".to_string(), point("Voisin", 95, 0x188));
        let mut known = BTreeMap::new();
        known.insert(b"Cafe".to_vec(), "/s/1".to_string());
        let r = networks(&p, Some("/ap/1"), STATE_ACTIVE, &known);
        assert_eq!(r.iter().map(|x| x.ssid.as_str()).collect::<Vec<_>>(), ["Maison", "Cafe", "Voisin"]);
        assert_eq!((r[0].path.as_str(), r[0].connected, r[0].in_progress), ("/ap/1", true, false), "the active one stays the shown point");
        assert!(r[1].known && !r[2].known);
        // NEED_AUTH (60): active point but NOT connected (seen on 29/11: « Connected » during the password request).
        let r = networks(&p, Some("/ap/1"), 60, &known);
        assert_eq!((r[0].ssid.as_str(), r[0].connected, r[0].in_progress), ("Maison", false, true), "in progress, first");
        assert!(!en_activation(30) && !en_activation(STATE_ACTIVE) && en_activation(40) && en_activation(90));
        let r = networks(&p, None, 30, &BTreeMap::new());
        assert_eq!(r.iter().find(|x| x.ssid == "Maison").unwrap().path, "/ap/2");
    }

    #[test]
    fn known_networks_sorted_without_case() {
        let mut known = BTreeMap::new();
        known.insert(b"maison".to_vec(), "/s/2".to_string());
        known.insert(b"Cafe".to_vec(), "/s/1".to_string());
        known.insert(b"Bureau\xff".to_vec(), "/s/3".to_string());
        let v = known_networks(&known);
        assert_eq!(v.iter().map(|(n, _)| n.as_str()).collect::<Vec<_>>(), ["Bureau\u{FFFD}", "Cafe", "maison"]);
        assert_eq!(v[1].1, "/s/1", "each name keeps ITS connection path (Forget deletes that one)");
        assert!(known_networks(&BTreeMap::new()).is_empty());
    }

    #[test]
    fn words_of_pass() {
        assert!(!pwd_valid("court"));
        assert!(pwd_valid("assez-long"));
        assert!(pwd_valid(&"a".repeat(64)));
        assert!(!pwd_valid(&"g".repeat(64)));
        assert!(!pwd_valid("accentué!"));
        assert!(request_pwd(Security::Sae) && !request_pwd(Security::Open));
        // REQUEST_NEW alone (password refused) MUST open the question, with the refusal sentence.
        assert!(interaction_allowed(SECRETS_NEW) && interaction_allowed(SECRETS_INTERACTION) && !interaction_allowed(0x4));
        assert_eq!(phrase_request(SECRETS_INTERACTION), "");
        assert!(phrase_request(SECRETS_INTERACTION | SECRETS_NEW).starts_with("Password refused"));
        assert_eq!(bars(0), 0);
        assert_eq!(bars(100), 4);
    }

    #[test]
    fn settings_and_secrets() {
        let r = settings_new(b"Maison", Security::Sae, "secret-123", "zoe").unwrap();
        assert_eq!(r.signature(), "a{sa{sv}}");
        assert_eq!(ssid_of_settings(&r), Some(b"Maison".to_vec()));
        let sec = field(&r, "802-11-wireless-security").unwrap();
        assert_eq!(field(sec, "key-mgmt").and_then(|v| v.string()), Some("sae"));
        let rights = field(&r, "connection").and_then(|c| field(c, "permissions")).map(crate::bus::values::strings);
        assert_eq!(rights, Some(vec!["user:zoe:".to_string()]), "the user's connection, never for all");
        assert!(settings_new(b"M", Security::Open, "", "").is_err(), "unknown login: named refusal");
        assert!(settings_new(b"M", Security::Psk, "court", "zoe").is_err());
        assert!(settings_new(b"M", Security::NonHandled, "", "zoe").is_err());
        let open = settings_new(b"Cafe", Security::Open, "", "zoe").unwrap();
        assert_eq!(field(&open, "802-11-wireless-security"), None);
        let s = reply_secrets("abc");
        assert_eq!(field(field(&s, "802-11-wireless-security").unwrap(), "psk").and_then(|v| v.string()), Some("abc"));
        // The agent must be able to put its answer into a real D-Bus message.
        let mut m = crate::bus::Message::signal("/t", "fr.coquille.Test", "T").unwrap();
        m.add(&[s.clone(), r]).unwrap();
        assert_eq!(m.arguments()[0], s);
    }
}
