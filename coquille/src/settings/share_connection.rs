//! Settings > Wi-Fi > HOTSPOT (OS gap 8/21, 04/12/2026): NetworkManager's Wi-Fi access point,
//! PURE model (tested); the piece sends `AddAndActivateConnection` / `ActivateConnection` / `DeactivateConnection`.
//! Settings = those of `nmcli device wifi hotspot` (NetworkManager 1.58, MEASURED in the VM on 04/12: mode `ap`,
//! `autoconnect` no, `wpa-psk` + `rsn`/`ccmp`/`ccmp`, `ipv4.method shared`, `ipv6.method ignore`): the sharing
//! (dnsmasq, NAT) is NetworkManager's business, never a program of the shell.
//! 🛑 OFF BY DEFAULT and never turned on again by itself (`autoconnect` FALSE): dnsmasq only lives during the sharing (measured:
//! 0 process once off). 🛑 USER connection (`connection.permissions`), like Wi-Fi (wifi.rs).
//! 🛑 A connection in `ap` mode is NEVER a « known » Wi-Fi network (it would otherwise carry the hotspot's name in
//! the list of networks): `is_share` decides, mod.rs removes it from the known ones.

use coquille_foundation::{tr, trf};
use super::values::{field, dict_sasv, dict_sv, bytes, text};
use super::wifi::{pwd_valid, permission_user};
use crate::bus::Value;

/// Name of the connection in NetworkManager (`connection.id`), the one nmcli and the other tools show.
pub const ID_CONNECTION: &str = "Partage de connexion";
/// Name of the shared network if the machine's name is unreadable.
pub const NAME_DEFAULT: &str = "Hotspot";
/// Length of the randomly drawn password (WPA: 8 to 63) and its alphabet, without characters confused by eye
/// (0/O, 1/l/I): it is copied by hand on a phone.
pub const LENGTH_PWD: usize = 12;
const ALPHABET: &[u8] = b"abcdefghijkmnopqrstuvwxyz23456789";

/// The hotspot as kept by NetworkManager.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Share {
    /// Path of the connection (`Settings/N`).
    pub path: String,
    pub name: String,
    /// `connection.uuid`: links the connection to its ACTIVE connection (state followed by `network_private_piece`).
    pub uuid: String,
}

/// Valid SSID: 1 to 32 bytes (IEEE 802.11).
pub fn name_valid(name: &str) -> bool {
    (1..=32).contains(&name.len())
}

/// Name offered at the first sharing: the machine's name (like Windows), otherwise `NAME_DEFAULT`.
pub fn name_proposed(name_machine: &str) -> String {
    let n = name_machine.trim();
    if name_valid(n) { n.into() } else { NAME_DEFAULT.into() }
}

/// Password drawn from `random` (bytes of /dev/urandom): `LENGTH_PWD` characters of `ALPHABET`.
/// `None` if randomness is missing (never a predictable password).
pub fn pwd_tire(random: &[u8]) -> Option<String> {
    if random.len() < LENGTH_PWD {
        return None;
    }
    Some(random[..LENGTH_PWD].iter().map(|b| ALPHABET[*b as usize % ALPHABET.len()] as char).collect())
}

/// `a{sa{sv}}` settings of the access point for `AddAndActivateConnection` (or `Update` of an existing connection).
pub fn settings(name: &str, pwd: &str, login: &str) -> Result<Value, String> {
    if login.is_empty() {
        return Err(tr!("Connection sharing: unknown user, nothing is created").into());
    }
    if !name_valid(name) {
        return Err(tr!("network name: 1 to 32 characters").into());
    }
    if !pwd_valid(pwd) {
        return Err(tr!("password: 8 to 63 characters").into());
    }
    let list = |v: &str| Value::Array("s".into(), vec![Value::Str(v.into())]);
    Ok(dict_sasv(vec![
        ("connection", dict_sv(vec![
            ("id", Value::Str(ID_CONNECTION.into())),
            ("type", Value::Str("802-11-wireless".into())),
            ("autoconnect", Value::Boolean(false)),
            ("permissions", list(&permission_user(login))),
        ])),
        ("802-11-wireless", dict_sv(vec![("ssid", Value::Bytes(name.as_bytes().to_vec())), ("mode", Value::Str("ap".into()))])),
        ("802-11-wireless-security", dict_sv(vec![
            ("key-mgmt", Value::Str("wpa-psk".into())),
            ("psk", Value::Str(pwd.into())),
            ("proto", list("rsn")),
            ("pairwise", list("ccmp")),
            ("group", list("ccmp")),
        ])),
        ("ipv4", dict_sv(vec![("method", Value::Str("shared".into()))])),
        ("ipv6", dict_sv(vec![("method", Value::Str("ignore".into()))])),
    ]))
}

/// Is the connection (`GetSettings`) an access point?
pub fn is_share(conn: &Value) -> bool {
    field(conn, "802-11-wireless").and_then(|w| field(w, "mode")).and_then(text) == Some("ap")
}

/// The hotspot described by `conn`, `None` if it is not an access point.
pub fn read(conn: &Value, path: &str) -> Option<Share> {
    if !is_share(conn) {
        return None;
    }
    let ssid = field(conn, "802-11-wireless").and_then(|w| field(w, "ssid")).and_then(bytes)?;
    let uuid = field(conn, "connection").and_then(|c| field(c, "uuid")).and_then(text).unwrap_or_default().into();
    Some(Share { path: path.into(), name: String::from_utf8_lossy(&ssid).into_owned(), uuid })
}

/// Password read in the answer of `GetSecrets("802-11-wireless-security")`.
pub fn pwd_of_secrets(secrets: &Value) -> Option<String> {
    field(secrets, "802-11-wireless-security").and_then(|s| field(s, "psk")).and_then(text).map(String::from)
}

/// State sentence shown under the switch (`state_active` = `State` of the active connection, `None` = off).
pub fn phrase(state_active: Option<u32>, name: &str) -> String {
    match state_active {
        Some(super::network_private::ACTIVE) => trf!("Shared: “{}”", name),
        Some(1) => tr!("Starting the sharing…").into(),
        Some(3) => tr!("Stopping the sharing…").into(),
        _ => tr!("Off: nothing runs in the background").into(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn section<'a>(r: &'a Value, s: &str, k: &str) -> Option<&'a Value> {
        field(r, s).and_then(|d| field(d, k))
    }

    #[test]
    fn settings_of_nmcli() {
        let r = settings("Mon-PC", "abcdefgh12", "arch").unwrap();
        assert_eq!(section(&r, "802-11-wireless", "mode").and_then(text), Some("ap"));
        assert_eq!(section(&r, "802-11-wireless-security", "key-mgmt").and_then(text), Some("wpa-psk"));
        assert_eq!(section(&r, "ipv4", "method").and_then(text), Some("shared"));
        assert_eq!(section(&r, "ipv6", "method").and_then(text), Some("ignore"));
        assert_eq!(section(&r, "connection", "autoconnect").and_then(super::super::values::boolean), Some(false), "never turned on again by itself");
        assert!(is_share(&r));
        assert_eq!(read(&r, "/c/1"), Some(Share { path: "/c/1".into(), name: "Mon-PC".into(), uuid: String::new() }));
    }

    #[test]
    fn refusal_named() {
        assert!(settings("PC", "abcdefgh12", "").is_err());
        assert!(settings("", "abcdefgh12", "arch").is_err());
        assert!(settings(&"x".repeat(33), "abcdefgh12", "arch").is_err());
        assert!(settings("PC", "court", "arch").is_err());
    }

    #[test]
    fn client_network_is_not_a_hotspot() {
        let client = super::super::wifi::settings_new(b"Box", super::super::wifi::Security::Psk, "abcdefgh12", "arch").unwrap();
        assert!(!is_share(&client));
        assert_eq!(read(&client, "/c/2"), None);
    }

    #[test]
    fn password_drawn() {
        assert_eq!(pwd_tire(&[0; 4]), None, "randomness too short: no password");
        let m = pwd_tire(&(0..=255).collect::<Vec<u8>>()).unwrap();
        assert_eq!(m.len(), LENGTH_PWD);
        assert!(pwd_valid(&m));
        assert!(!m.contains(['0', 'o', '1', 'l', 'I', 'O']), "ambiguous character in {m}");
    }

    #[test]
    fn name_and_phrase() {
        assert_eq!(name_proposed("archlinux\n"), "archlinux");
        assert_eq!(name_proposed(""), NAME_DEFAULT);
        assert_eq!(phrase(None, "x"), "Off: nothing runs in the background");
        assert_eq!(phrase(Some(super::super::network_private::ACTIVE), "PC"), "Shared: “PC”");
        let s = dict_sasv(vec![("802-11-wireless-security", dict_sv(vec![("psk", Value::Str("abcdefgh12".into()))]))]);
        assert_eq!(pwd_of_secrets(&s).as_deref(), Some("abcdefgh12"));
    }
}
