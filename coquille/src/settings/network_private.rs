//! Settings > Private network and firewall (PURE, tested): WireGuard and OpenVPN VPN through NetworkManager, nftables firewall.
//!
//! Contract read on 30/11/2026: official doc `nm-settings-dbus` (section `wireguard`: `private-key`, `listen-port`,
//! `mtu`, `peers` = `aa{sv}`; `ipv4`/`ipv6`: `method`, `address-data`, `dns-data`, `dns-search`) and
//! `nm-setting-wireguard.h` (attributs d'un pair : `public-key`, `preshared-key`, `endpoint`, `allowed-ips`,
//! `persistent-keepalive`). File read = wg-quick format (`[Interface]`, `[Peer]`), case-insensitive keys.
//! 🛑 Connection created IN THE NAME of the user (`connection.permissions = user:<login>:`, right `settings.modify.own`,
//!    no password) and `autoconnect` = false: « Always on » is the user's choice, never imposed.
//! 🛑 An unknown key of [Interface] (PostUp, Table…) is NOT applied silently: it is NAMED at import.

use coquille_foundation::{failure, n_, tr, trf};
use std::path::Path;

use crate::bus::Value;
use crate::bus::values::{boolean, field, dict_sasv, dict_sv, set, text};

/// Firewall (`firewall.sh`, root through pkexec) and its state (the shell's systemd service).
pub const FIREWALL: [&str; 2] = ["pkexec", "/usr/lib/coquille/parefeu.sh"];
pub const STATE_FIREWALL: [&str; 3] = ["systemctl", "is-active", "coquille-parefeu.service"];
pub const IFACE_ACTIVE: &str = "org.freedesktop.NetworkManager.Connection.Active";
pub const IFACE_CONNECTION: &str = "org.freedesktop.NetworkManager.Settings.Connection";
/// State of an active connection (NMActiveConnectionState): 2 = activated.
pub const ACTIVE: u32 = 2;

/// Une connexion VPN connue de NetworkManager.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Vpn {
    pub path: String,
    pub name: String,
    pub uuid: String,
    /// « Always on » (`connection.autoconnect`, TRUE when the key is absent: NetworkManager's default).
    pub always: bool,
    /// OpenVPN waiting for its login (see `username_required`).
    pub username_required: bool,
}

/// VPN connection from `GetSettings` (`None` = not a VPN: Wi-Fi, wired…).
pub fn read_vpn(settings: &Value, path: &str) -> Option<Vpn> {
    let c = field(settings, "connection")?;
    if !matches!(field(c, "type").and_then(text)?, "wireguard" | "vpn") {
        return None;
    }
    Some(Vpn {
        path: path.into(),
        name: field(c, "id").and_then(text).unwrap_or("VPN").into(),
        uuid: field(c, "uuid").and_then(text).unwrap_or_default().into(),
        always: field(c, "autoconnect").and_then(boolean).unwrap_or(true),
        username_required: username_required(settings),
    })
}

// --- OpenVPN (OS gap 10/21, 05/12/2026). Contract read in NetworkManager-openvpn `shared/nm-service-defines.h`:
// `vpn.data` (a{ss}) `connection-type` (`password`, `password-tls`, `tls`, `static-key`), `username`,
// `password-flags` (0 = kept by NetworkManager, 1 = asked to an agent); `vpn.secrets` (a{ss}) `password`.
// MEASURED (VM, 1.12.5): importing an .ovpn with `auth-user-pass` gives `connection-type = password`,
// `password-flags = 1`, no login, `autoconnect` TRUE and no `permissions` (SYSTEM connection).

/// Plugin service (`vpn.service-type`).
pub const SERVICE_OPENVPN: &str = "org.freedesktop.NetworkManager.openvpn";

/// 🛑 The IMPORT goes through the official plugin (nmcli + libnm-vpn-plugin-openvpn: embedded `<ca>` extracted, directives
/// translated): never a home-made .ovpn reader. Right `settings.modify.system`: granted without a password to a
/// LOCAL `wheel` account (Arch's polkit rule, measured), otherwise the shell's password window.
pub fn import_ovpn(file: &Path) -> Vec<String> {
    ["nmcli", "connection", "import", "type", "openvpn", "file"].iter().map(|s| s.to_string()).chain([file.to_string_lossy().into_owned()]).collect()
}

/// Does a file look like an OpenVPN client profile (`.ovpn` with `client` or `remote`)?
pub fn is_ovpn(name: &str, start: &str) -> bool {
    name.to_ascii_lowercase().ends_with(".ovpn")
        && start.lines().map(|l| l.trim().to_ascii_lowercase()).any(|l| l == "client" || l.starts_with("remote "))
}

/// Name the imported connection takes: WireGuard = interface name; OpenVPN = file name without `.ovpn`
/// (nmcli, measured). Serves to no longer offer an already imported file.
pub fn name_imported(file: &Path) -> String {
    let ovpn = file.extension().is_some_and(|e| e.eq_ignore_ascii_case("ovpn"));
    if ovpn { file.file_stem().map(|s| s.to_string_lossy().into_owned()).unwrap_or_default() } else { name_interface(file) }
}

/// Uuid of the created connection, read in the output of `nmcli connection import` (« Connection 'x' (uuid) successfully
/// added. »). `None` = unexpected output (said, never guessed).
pub fn uuid_imported(output: &str) -> Option<String> {
    output.split(['(', ')']).map(str::trim).find(|s| s.len() == 36 && s.chars().all(|c| c.is_ascii_hexdigit() || c == '-') && s.matches('-').count() == 4).map(String::from)
}

fn data_ovpn(settings: &Value) -> Option<&Value> {
    let v = field(settings, "vpn")?;
    (field(v, "service-type").and_then(text)? == SERVICE_OPENVPN).then_some(())?;
    field(v, "data")
}

/// Is the OpenVPN waiting for its login? Password type AND password not yet kept by NetworkManager.
pub fn username_required(settings: &Value) -> bool {
    data_ovpn(settings).is_some_and(|d| {
        matches!(field(d, "connection-type").and_then(text), Some("password" | "password-tls"))
            && field(d, "password-flags").and_then(text) != Some("0")
    })
}

/// 🛑 Right after the import: connection given TO THE USER and never activated on its own (same contract as WireGuard:
/// « Always on » is a choice, never imposed). Rewritten by `Update2` (read, set, send back).
pub fn after_import(settings: &mut Value, login: &str) -> Result<(), String> {
    if login.is_empty() {
        return Err(tr!("unknown user: VPN not made private").into());
    }
    write(settings, &["connection", "autoconnect"], Value::Boolean(false))?;
    write(settings, &["connection", "permissions"], strings_v(&[super::wifi::permission_user(login)]))
}

/// `values::set` refuses in ENGLISH and in technical words (key, D-Bus signature), and its refusal reaches the
/// screen through « VPN not set: {}. » (network_private_piece.rs, declared `traduit` in guard 107). The user reads
/// ONE translated sentence, the detail goes to the journal (porte `failure`).
/// 🛑 NEVER a bare `set(…)?` in `after_import`/`with_username`: « 'data' missing » would be shown in every language.
fn write(settings: &mut Value, path: &[&str], v: Value) -> Result<(), String> {
    set(settings, path, v).map_err(|e| failure("settings", n_!("the VPN settings do not have the expected form"), &e).to_string())
}

/// Login and password of an OpenVPN, KEPT by NetworkManager (`password-flags = 0`: the connection's file,
/// readable by root alone), like Windows' « Remember my sign-in info ».
/// 🛑 The password NEVER goes as a command argument (`/proc/<pid>/cmdline` is readable by all): D-Bus
/// only. Named refusals: empty field, connection that is not an OpenVPN.
pub fn with_username(settings: &mut Value, name: &str, pwd: &str) -> Result<(), String> {
    if name.trim().is_empty() || pwd.is_empty() {
        return Err(tr!("username and password required").into());
    }
    data_ovpn(settings).ok_or(tr!("this VPN is not an OpenVPN one"))?;
    write(settings, &["vpn", "data", "username"], Value::Str(name.trim().into()))?;
    write(settings, &["vpn", "data", "password-flags"], Value::Str("0".into()))?;
    if field(field(settings, "vpn").ok_or(tr!("this VPN has no VPN section"))?, "secrets").is_none() {
        write(settings, &["vpn", "secrets"], Value::Dict("s".into(), "s".into(), vec![]))?;
    }
    write(settings, &["vpn", "secrets", "password"], Value::Str(pwd.into()))
}

// --- Post-quantum IKEv2 (strongSwan, OS gap 2026-12-05). Contract read in strongSwan's NetworkManager plugin
// (`src/frontends/gnome/properties/nm-strongswan.c`): `vpn.data` (a{ss}) `address`, `method` (`eap` = username and
// password), `user`, `virtual` (ask for an inner address), `encap`, `ipcomp`, `proposal` = "yes" makes `ike` and `esp`
// the ONLY proposals offered, written with `;` between proposals; `vpn.secrets` `password`.
// MEASURED in the VM (strongSwan 6.1.0, 2026-12-05): charon-nm loads the `ml` plugin and a real strongSwan server
// selected `IKE:AES_GCM_16_256/PRF_HMAC_SHA2_384/CURVE_25519/KE1_ML_KEM_768` (RFC 9370 hybrid key exchange).

/// Service of the plugin (`vpn.service-type`).
pub const SERVICE_STRONGSWAN: &str = "org.freedesktop.NetworkManager.strongswan";
/// 🛑 Post-quantum proposals, strongest first. ML-KEM-1024 + ECP-384 is NSA CNSA 2.0; ML-KEM-768 + X25519 is the
/// hybrid deployed by Cloudflare and the IETF default. The classic exchange always STAYS in (hybrid): if ML-KEM were
/// ever broken, the connection is still as strong as today's. NEVER add a proposal without ML-KEM here: offering one
/// would let an attacker downgrade the exchange to a classic one, which a quantum computer later breaks
/// ("harvest now, decrypt later"). Syntax: strongSwan writes `prfsha384` with no dash (measured: `prf-sha384` is
/// refused with "algorithm 'prf' not recognized").
pub const IKE_POST_QUANTUM: &str = "aes256gcm16-prfsha384-ecp384-ke1_mlkem1024;aes256gcm16-prfsha384-x25519-ke1_mlkem768";
/// ESP (the tunnel): same key exchanges for rekeying, so every new key is post-quantum too.
pub const ESP_POST_QUANTUM: &str = "aes256gcm16-ecp384-ke1_mlkem1024;aes256gcm16-x25519-ke1_mlkem768";

/// One IKEv2 VPN as typed in the form.
pub struct Ikev2<'a> {
    pub server: &'a str,
    pub user: &'a str,
    pub password: &'a str,
    pub post_quantum: bool,
}

/// A server is a host name or an address: no space, no scheme, no path (named refusal, never guessed).
pub fn server_valid(s: &str) -> bool {
    !s.is_empty() && s.len() <= 253 && s.chars().all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | ':' | '[' | ']'))
}

fn string_map(pairs: &[(&str, &str)]) -> Value {
    Value::Dict("s".into(), "s".into(), pairs.iter().map(|(k, v)| (Value::Str((*k).into()), Value::Str((*v).into()))).collect())
}

/// `AddConnection` settings (`a{sa{sv}}`): the user's IKEv2 VPN, never activated on its own, password kept by
/// NetworkManager (`password-flags` 0: root-only file), server certificate checked against the system authorities
/// (no `certificate` key: strongSwan reads `/etc/ssl/certs`). 🛑 The password travels over D-Bus only, never in a
/// command line (`/proc/<pid>/cmdline` is readable by everyone).
pub fn ikev2_settings(v: &Ikev2, login: &str) -> Result<Value, String> {
    let server = v.server.trim();
    if login.is_empty() {
        return Err(tr!("unknown user: VPN not created").into());
    }
    if !server_valid(server) {
        return Err(tr!("invalid server address").into());
    }
    if v.user.trim().is_empty() || v.password.is_empty() {
        return Err(tr!("username and password required").into());
    }
    let mut data = vec![
        ("address", server),
        ("method", "eap"),
        ("user", v.user.trim()),
        ("virtual", "yes"),
        ("encap", "no"),
        ("ipcomp", "no"),
        ("password-flags", "0"),
    ];
    if v.post_quantum {
        data.extend([("proposal", "yes"), ("ike", IKE_POST_QUANTUM), ("esp", ESP_POST_QUANTUM)]);
    }
    let connection = dict_sv(vec![
        ("id", Value::Str(server.into())),
        ("type", Value::Str("vpn".into())),
        ("autoconnect", Value::Boolean(false)),
        ("permissions", strings_v(&[super::wifi::permission_user(login)])),
    ]);
    let vpn = dict_sv(vec![
        ("service-type", Value::Str(SERVICE_STRONGSWAN.into())),
        ("data", string_map(&data)),
        ("secrets", string_map(&[("password", v.password)])),
    ]);
    let auto = || dict_sv(vec![("method", Value::Str("auto".into()))]);
    Ok(dict_sasv(vec![("connection", connection), ("vpn", vpn), ("ipv4", auto()), ("ipv6", auto())]))
}

/// Is this VPN an IKEv2 that offers ONLY post-quantum proposals (shown on its line)?
pub fn post_quantum(settings: &Value) -> bool {
    let Some(v) = field(settings, "vpn") else { return false };
    let Some(d) = field(v, "data") else { return false };
    field(v, "service-type").and_then(text) == Some(SERVICE_STRONGSWAN)
        && field(d, "proposal").and_then(text) == Some("yes")
        && field(d, "ike").and_then(text).is_some_and(|i| !i.is_empty() && i.split(';').all(|p| p.contains("ke1_mlkem")))
}

/// Shown state of a VPN from its active connection (`None` = not active).
pub fn state(active: Option<u32>) -> &'static str {
    match active {
        Some(ACTIVE) => tr!("Connected"),
        Some(1) => tr!("Connecting…"),
        Some(3) => tr!("Disconnecting…"),
        _ => tr!("Disconnected"),
    }
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Pair {
    pub key_public: String,
    pub key_shared: Option<String>,
    pub point: Option<String>,
    pub ips: Vec<String>,
    pub hold: Option<u32>,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct ConfWg {
    pub key_private: String,
    pub addresses: Vec<String>,
    pub dns: Vec<String>,
    pub domains: Vec<String>,
    pub port: Option<u32>,
    pub mtu: Option<u32>,
    pub pairs: Vec<Pair>,
    /// Keys present but not applied (said to the user).
    pub ignored: Vec<String>,
}

/// WireGuard key: 32 bytes in base64 (44 characters, final `=`).
pub fn key_valid(c: &str) -> bool {
    c.len() == 44 && c.ends_with('=') && c[..43].bytes().all(|b| b.is_ascii_alphanumeric() || b == b'+' || b == b'/')
}

fn list(v: &str) -> Vec<String> {
    v.split(',').map(str::trim).filter(|s| !s.is_empty()).map(String::from).collect()
}

fn is_ip(s: &str) -> bool {
    s.parse::<std::net::IpAddr>().is_ok()
}

/// Reads a wg-quick file. Error = sentence in the user's language (shown as is).
pub fn read_conf(t: &str) -> Result<ConfWg, String> {
    let mut c = ConfWg::default();
    let mut section = "";
    for l in t.lines() {
        let l = l.split('#').next().unwrap_or("").trim();
        if l.is_empty() {
            continue;
        }
        if l.starts_with('[') {
            section = if l.eq_ignore_ascii_case("[interface]") { "i" } else if l.eq_ignore_ascii_case("[peer]") { "p" } else { "?" };
            if section == "p" {
                c.pairs.push(Pair::default());
            }
            continue;
        }
        let Some((k, v)) = l.split_once('=') else { return Err(trf!("unreadable line: {}", l)) };
        let (k, v) = (k.trim().to_ascii_lowercase(), v.trim());
        let number = || v.parse::<u32>().map_err(|_| trf!("number expected for {}: {}", k, v));
        match (section, k.as_str()) {
            ("i", "privatekey") => c.key_private = v.into(),
            ("i", "address") => c.addresses.extend(list(v)),
            ("i", "dns") => {
                for x in list(v) {
                    if is_ip(&x) { c.dns.push(x) } else { c.domains.push(x) }
                }
            }
            ("i", "listenport") => c.port = Some(number()?),
            ("i", "mtu") => c.mtu = Some(number()?),
            ("p", "publickey") => c.pairs.last_mut().expect("section [Peer]").key_public = v.into(),
            ("p", "presharedkey") => c.pairs.last_mut().expect("section [Peer]").key_shared = Some(v.into()),
            ("p", "endpoint") => c.pairs.last_mut().expect("section [Peer]").point = Some(v.into()),
            ("p", "allowedips") => c.pairs.last_mut().expect("section [Peer]").ips.extend(list(v)),
            ("p", "persistentkeepalive") => c.pairs.last_mut().expect("section [Peer]").hold = Some(number()?),
            _ => c.ignored.push(k),
        }
    }
    if !key_valid(&c.key_private) {
        return Err(tr!("private key missing or invalid").into());
    }
    if c.addresses.is_empty() {
        return Err(tr!("no address (Address)").into());
    }
    if c.pairs.is_empty() || c.pairs.iter().any(|p| !key_valid(&p.key_public) || p.key_shared.as_deref().is_some_and(|k| !key_valid(k))) {
        return Err(tr!("server (Peer) missing or public key invalid").into());
    }
    for a in &c.addresses {
        address(a).ok_or_else(|| trf!("invalid address: {}", a))?;
    }
    Ok(c)
}

/// « 10.0.0.2/24 » ⇒ (address, prefix, IPv6?). Without a prefix: /32 or /128.
fn address(a: &str) -> Option<(String, u32, bool)> {
    let (ip, p) = a.split_once('/').map(|(i, p)| (i, Some(p))).unwrap_or((a, None));
    let v6 = ip.parse::<std::net::IpAddr>().ok()?.is_ipv6();
    let max = if v6 { 128 } else { 32 };
    let p = match p {
        Some(p) => p.parse::<u32>().ok().filter(|p| *p <= max)?,
        None => max,
    };
    Some((ip.into(), p, v6))
}

/// Interface name from the file name (≤ 15 characters, `[a-z0-9_-]`, Linux kernel).
pub fn name_interface(file: &Path) -> String {
    let s: String = file
        .file_stem()
        .map(|s| s.to_string_lossy().to_lowercase())
        .unwrap_or_default()
        .chars()
        .map(|c| if c.is_ascii_alphanumeric() || c == '_' || c == '-' { c } else { '-' })
        .take(15)
        .collect();
    if s.is_empty() { "vpn".into() } else { s }
}

fn strings_v(v: &[String]) -> Value {
    Value::Array("s".into(), v.iter().map(|s| Value::Str(s.clone())).collect())
}

fn ip_section(c: &ConfWg, v6: bool) -> Value {
    let addresses: Vec<Value> = c
        .addresses
        .iter()
        .filter_map(|a| address(a))
        .filter(|(_, _, six)| *six == v6)
        .map(|(ip, p, _)| dict_sv(vec![("address", Value::Str(ip)), ("prefix", Value::U32(p))]))
        .collect();
    if addresses.is_empty() {
        return dict_sv(vec![("method", Value::Str("disabled".into()))]);
    }
    let dns: Vec<String> = c.dns.iter().filter(|d| d.parse::<std::net::IpAddr>().is_ok_and(|i| i.is_ipv6() == v6)).cloned().collect();
    dict_sv(vec![
        ("method", Value::Str("manual".into())),
        ("address-data", Value::Array("a{sv}".into(), addresses)),
        ("dns-data", strings_v(&dns)),
        ("dns-search", strings_v(&c.domains)),
    ])
}

/// `AddConnection` settings `a{sa{sv}}`: the user's WireGuard connection, never activated on its own.
pub fn settings_wireguard(name: &str, iface: &str, c: &ConfWg, login: &str) -> Result<Value, String> {
    if login.is_empty() {
        return Err(tr!("unknown user: VPN not created").into());
    }
    let pairs: Vec<Value> = c
        .pairs
        .iter()
        .map(|p| {
            let mut v = vec![("public-key", Value::Str(p.key_public.clone())), ("allowed-ips", strings_v(&p.ips))];
            if let Some(e) = &p.point {
                v.push(("endpoint", Value::Str(e.clone())));
            }
            if let Some(k) = &p.key_shared {
                v.push(("preshared-key", Value::Str(k.clone())));
                v.push(("preshared-key-flags", Value::U32(0)));
            }
            if let Some(m) = p.hold {
                v.push(("persistent-keepalive", Value::U32(m)));
            }
            dict_sv(v)
        })
        .collect();
    let mut wg = vec![("private-key", Value::Str(c.key_private.clone())), ("peers", Value::Array("a{sv}".into(), pairs))];
    if let Some(p) = c.port {
        wg.push(("listen-port", Value::U32(p)));
    }
    if let Some(m) = c.mtu {
        wg.push(("mtu", Value::U32(m)));
    }
    let connection = dict_sv(vec![
        ("id", Value::Str(name.into())),
        ("type", Value::Str("wireguard".into())),
        ("interface-name", Value::Str(iface.into())),
        ("autoconnect", Value::Boolean(false)),
        ("permissions", strings_v(&[super::wifi::permission_user(login)])),
    ]);
    Ok(dict_sasv(vec![("connection", connection), ("wireguard", dict_sv(wg)), ("ipv4", ip_section(c, false)), ("ipv6", ip_section(c, true))]))
}

/// Does a file look like a WireGuard config (`.conf` with `[Interface]` and `PrivateKey`)?
pub fn is_conf_wg(name: &str, start: &str) -> bool {
    name.ends_with(".conf") && start.to_ascii_lowercase().contains("[interface]") && start.to_ascii_lowercase().contains("privatekey")
}

#[cfg(test)]
mod tests {
    use super::*;

    const K1: &str = "yAnz5TF+lXXJte14tji3zlMNq+hd2rYUIgJBgB3fBmk=";
    const K2: &str = "xTIBA5rboUvnH4htodjb6e697QjLERt1NAB4mZqp8Dg=";

    fn conf() -> String {
        format!(
            "[Interface]\nPrivateKey = {K1}\nAddress = 10.66.0.2/32, fd66::2/128\nDNS = 10.66.0.1, maison.lan\n\
             PostUp = iptables -A x\n\n[Peer] # serveur\nPublicKey = {K2}\nEndpoint = 192.0.2.1:51820\n\
             AllowedIPs = 0.0.0.0/0, ::/0\nPersistentKeepalive = 25\n"
        )
    }

    #[test]
    fn conf_wg_read() {
        let c = read_conf(&conf()).expect("valide");
        assert_eq!(c.key_private, K1);
        assert_eq!(c.addresses, vec!["10.66.0.2/32".to_string(), "fd66::2/128".into()]);
        assert_eq!((c.dns.clone(), c.domains.clone()), (vec!["10.66.0.1".to_string()], vec!["maison.lan".to_string()]));
        assert_eq!(c.ignored, vec!["postup".to_string()]);
        assert_eq!(c.pairs.len(), 1);
        assert_eq!((c.pairs[0].point.as_deref(), c.pairs[0].hold), (Some("192.0.2.1:51820"), Some(25)));
    }

    #[test]
    fn conf_wg_refusal() {
        assert!(read_conf("[Interface]\nAddress = 10.0.0.2/32\n").is_err());
        assert!(read_conf(&conf().replace(K2, "courte")).is_err());
        assert!(read_conf(&conf().replace("10.66.0.2/32", "10.66.0.2/40")).is_err());
        assert!(read_conf(&conf().replace("PersistentKeepalive = 25", "PersistentKeepalive = x")).is_err());
        assert!(read_conf(&conf().replace("[Peer] # serveur", "")).is_err());
    }

    #[test]
    fn settings_networkmanager() {
        let c = read_conf(&conf()).unwrap();
        let r = settings_wireguard("Maison", "maison", &c, "arch").unwrap();
        let co = field(&r, "connection").unwrap();
        assert_eq!(field(co, "type").and_then(text), Some("wireguard"));
        assert_eq!(field(co, "autoconnect").and_then(boolean), Some(false));
        assert_eq!(r.signature(), "a{sa{sv}}");
        let v4 = field(&r, "ipv4").unwrap();
        assert_eq!(field(v4, "method").and_then(text), Some("manual"));
        assert!(settings_wireguard("M", "m", &c, "").is_err());
        let mut only_4 = c.clone();
        only_4.addresses.truncate(1);
        let r = settings_wireguard("M", "m", &only_4, "arch").unwrap();
        assert_eq!(field(field(&r, "ipv6").unwrap(), "method").and_then(text), Some("disabled"));
    }

    #[test]
    fn vpn_read_and_states() {
        let r = dict_sasv(vec![("connection", dict_sv(vec![("type", Value::Str("wireguard".into())), ("id", Value::Str("Maison".into()))]))]);
        let v = read_vpn(&r, "/c/1").unwrap();
        assert_eq!((v.name.as_str(), v.always), ("Maison", true));
        let wifi = dict_sasv(vec![("connection", dict_sv(vec![("type", Value::Str("802-11-wireless".into()))]))]);
        assert!(read_vpn(&wifi, "/c/2").is_none());
        assert_eq!((state(Some(2)), state(Some(1)), state(None)), ("Connected", "Connecting…", "Disconnected"));
    }

    #[test]
    fn files_and_names() {
        // The Downloads folder is read by crate::xdg::user_dir (test user_dirs_read_like_the_shell).
        assert_eq!(name_interface(Path::new("/x/Mon VPN Maison très long.conf")), "mon-vpn-maison-");
        assert!(is_conf_wg("a.conf", "[Interface]\nPrivateKey = x"));
        assert!(!is_conf_wg("a.txt", "[Interface]\nPrivateKey = x"));
        assert!(key_valid(K1) && !key_valid("abc"));
    }

    /// Settings as `GetSettings` returns them after the measured import (1.12.5): a{ss} under a variant.
    fn ovpn_imported() -> Value {
        let ss = string_map;
        dict_sasv(vec![
            ("connection", dict_sv(vec![("id", Value::Str("essai".into())), ("type", Value::Str("vpn".into())), ("uuid", Value::Str("u".into()))])),
            ("vpn", dict_sv(vec![
                ("service-type", Value::Str(SERVICE_OPENVPN.into())),
                ("data", ss(&[("connection-type", "password"), ("password-flags", "1"), ("remote", "10.77.0.1:1194")])),
            ])),
        ])
    }

    #[test]
    fn ikev2_post_quantum_settings() {
        let v = Ikev2 { server: " vpn.example.org ", user: " alice ", password: "secret", post_quantum: true };
        let r = ikev2_settings(&v, "arch").unwrap();
        assert_eq!(r.signature(), "a{sa{sv}}");
        let co = field(&r, "connection").unwrap();
        assert_eq!(field(co, "type").and_then(text), Some("vpn"));
        assert_eq!(field(co, "id").and_then(text), Some("vpn.example.org"));
        assert_eq!(field(co, "autoconnect").and_then(boolean), Some(false), "never activated on its own");
        assert_eq!(field(co, "permissions").map(crate::bus::values::strings), Some(vec!["user:arch:".to_string()]));
        let vpn = field(&r, "vpn").unwrap();
        assert_eq!(field(vpn, "service-type").and_then(text), Some(SERVICE_STRONGSWAN));
        let d = field(vpn, "data").unwrap();
        for (k, want) in [("address", "vpn.example.org"), ("method", "eap"), ("user", "alice"), ("virtual", "yes"), ("password-flags", "0"), ("proposal", "yes")] {
            assert_eq!(field(d, k).and_then(text), Some(want), "{k}");
        }
        assert_eq!(field(field(vpn, "secrets").unwrap(), "password").and_then(text), Some("secret"));
        assert!(post_quantum(&r) && read_vpn(&r, "/c/3").is_some());
        // 🛑 Every offered proposal carries ML-KEM, both NSA CNSA 2.0 (1024) and the hybrid default (768).
        for list in [IKE_POST_QUANTUM, ESP_POST_QUANTUM] {
            assert!(list.split(';').all(|p| p.contains("-ke1_mlkem")), "a classic-only proposal would allow a downgrade: {list}");
            assert!(list.contains("ke1_mlkem1024") && list.contains("ke1_mlkem768") && !list.contains("prf-"));
        }
    }

    #[test]
    fn ikev2_refusals_and_classic() {
        let ok = |s, u, p| ikev2_settings(&Ikev2 { server: s, user: u, password: p, post_quantum: true }, "arch");
        assert!(ok("", "a", "p").is_err() && ok("https://x.org", "a", "p").is_err() && ok("a b", "a", "p").is_err());
        assert!(ok("x.org", " ", "p").is_err() && ok("x.org", "a", "").is_err());
        assert!(ikev2_settings(&Ikev2 { server: "x.org", user: "a", password: "p", post_quantum: true }, "").is_err());
        assert!(server_valid("10.78.0.1") && server_valid("[2001:db8::1]") && server_valid("vpn-1.example.org"));
        let classic = ikev2_settings(&Ikev2 { server: "x.org", user: "a", password: "p", post_quantum: false }, "arch").unwrap();
        let d = field(field(&classic, "vpn").unwrap(), "data").unwrap();
        assert!(field(d, "proposal").is_none() && field(d, "ike").is_none() && !post_quantum(&classic), "classic = strongSwan defaults");
        assert!(!post_quantum(&ovpn_imported()));
    }

    #[test]
    fn openvpn_import_then_username() {
        assert!(is_ovpn("Bureau.OVPN", "# x\nclient\ndev tun") && is_ovpn("a.ovpn", "remote 1.2.3.4 1194"));
        assert!(!is_ovpn("a.conf", "client") && !is_ovpn("a.ovpn", "[Interface]"));
        assert_eq!(name_imported(Path::new("/t/Mon Bureau.ovpn")), "Mon Bureau");
        assert_eq!(name_imported(Path::new("/t/Mon Bureau.conf")), "mon-bureau");
        assert_eq!(import_ovpn(Path::new("/t/a b.ovpn")).last().map(String::as_str), Some("/t/a b.ovpn"), "a single argument, spaces kept");
        assert_eq!(uuid_imported("Connection 'essai' (f788e76d-b2c5-4db5-b32e-1f66bae353fa) successfully added.\n").as_deref(), Some("f788e76d-b2c5-4db5-b32e-1f66bae353fa"));
        assert_eq!(uuid_imported("Error: failed (x)"), None);
        let mut r = ovpn_imported();
        assert!(username_required(&r) && read_vpn(&r, "/c/9").unwrap().username_required);
        after_import(&mut r, "arch").unwrap();
        let co = field(&r, "connection").unwrap();
        assert_eq!(field(co, "autoconnect").and_then(boolean), Some(false));
        assert_eq!(field(co, "permissions").map(crate::bus::values::strings), Some(vec!["user:arch:".to_string()]));
        assert!(after_import(&mut ovpn_imported(), "").is_err());
        // A malformed connection: the TRANSLATED sentence, never the English detail of `values::set` (guard 107).
        assert_eq!(after_import(&mut dict_sasv(vec![]), "arch"), Err("the VPN settings do not have the expected form".to_string()));
        assert!(with_username(&mut r, " ", "x").is_err() && with_username(&mut r, "essai", "").is_err());
        with_username(&mut r, " essai ", "mot de passe").unwrap();
        let v = field(&r, "vpn").unwrap();
        assert_eq!(field(field(v, "data").unwrap(), "username").and_then(text), Some("essai"));
        assert_eq!(field(field(v, "secrets").unwrap(), "password").and_then(text), Some("mot de passe"));
        assert!(!username_required(&r), "password kept by NetworkManager: nothing more to ask");
        assert_eq!(r.signature(), "a{sa{sv}}");
        let mut wg = dict_sasv(vec![("connection", dict_sv(vec![("type", Value::Str("wireguard".into()))]))]);
        assert!(with_username(&mut wg, "a", "b").is_err() && !username_required(&wg), "WireGuard: never a login");
    }
}
