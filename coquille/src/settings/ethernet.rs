//! Settings > Network: ETHERNET state (OS gap, 07/12/2026), PURE model (tested) above NetworkManager (system D-Bus,
//! documented API: `org.freedesktop.NetworkManager.Device` `DeviceType` 1 = ethernet, `State`, `Interface`,
//! `Ip4Config`; `Device.Wired` `Carrier`; `IP4Config` `AddressData` aa{sv} « address » / « prefix »).
//! - Read at each entry of the Wi-Fi/network page (`GetDevices`, then `GetAll` per device): nothing at rest, no
//!   polling. The calls and their `Wait`s live in `mod.rs`.
//! - 🛑 « Plugged » comes from `Carrier` (the cable), never from `State` alone: a plugged cable without DHCP stays at
//!   30 (disconnected), an unplugged one at 20 (unavailable). `Carrier` unread ⇒ `State` 20 is taken as unplugged.
//! - Known, not done: IPv6 address, live follow-up while the page stays open (read again at the next entry).

use coquille_foundation::{tr, trf};
use std::collections::BTreeMap;

use super::values::{boolean, field, integer, nu, text};
use crate::bus::Value;

pub const TYPE_ETHERNET: u32 = 1;
/// `NM_DEVICE_TYPE_BT` (NetworkManager D-Bus API, `NMDeviceType`): a Bluetooth device offering a network (a phone
/// sharing its connection, PAN/NAP); its IP link is `IpInterface` (bnep0), `Interface` being the Bluetooth address.
pub const TYPE_BLUETOOTH: u32 = 5;
pub const IFACE_DEVICE: &str = "org.freedesktop.NetworkManager.Device";
pub const IFACE_WIRED: &str = "org.freedesktop.NetworkManager.Device.Wired";
pub const IFACE_BLUETOOTH: &str = "org.freedesktop.NetworkManager.Device.Bluetooth";
pub const IFACE_IP4: &str = "org.freedesktop.NetworkManager.IP4Config";

/// One Ethernet port as NetworkManager reports it.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Wired {
    /// Kernel name (`enp3s0`).
    pub interface: String,
    /// `NMDeviceState`: 10 unmanaged, 20 unavailable, 30 disconnected, 40-90 connecting, 100 activated.
    pub state: u32,
    /// Cable plugged (`Device.Wired.Carrier`); `None` = not read yet.
    pub carrier: Option<bool>,
    /// First IPv4 address with its prefix (`192.168.1.20/24`); `None` = none.
    pub ip: Option<String>,
    /// `Some` = a Bluetooth network (its device name once read, `Device.Bluetooth.Name`), never a cable.
    pub bluetooth: Option<String>,
}

/// `Device.Bluetooth` properties: the device's name (« Pixel 8 »), empty ⇒ `None`.
pub fn read_bluetooth_name(props: &Value) -> Option<String> {
    field(props, "Name").and_then(text).filter(|n| !n.is_empty()).map(String::from)
}

/// First IPv4 address of `AddressData` (aa{sv}), written « address/prefix »; empty or absent ⇒ `None`.
pub fn first_address(address_data: &Value) -> Option<String> {
    let Value::Array(_, l) = nu(address_data) else { return None };
    l.iter().find_map(|d| {
        let a = field(d, "address").and_then(text).filter(|a| !a.is_empty())?;
        Some(match field(d, "prefix").and_then(integer) {
            Some(p) => format!("{a}/{p}"),
            None => a.to_string(),
        })
    })
}

/// `Device` properties of an ethernet port or a Bluetooth network (`GetAll`), or `None` for any other device.
pub fn read_device(props: &Value) -> Option<(Wired, Option<String>)> {
    let bluetooth = match field(props, "DeviceType").and_then(integer) {
        Some(TYPE_ETHERNET) => false,
        Some(TYPE_BLUETOOTH) => true,
        _ => return None,
    };
    // A Bluetooth network is named by its IP link once up (bnep0), else by its address (`Interface`).
    let ip_link = field(props, "IpInterface").and_then(text).filter(|i| bluetooth && !i.is_empty());
    let w = Wired {
        interface: ip_link.or_else(|| field(props, "Interface").and_then(text)).unwrap_or_default().to_string(),
        state: field(props, "State").and_then(integer).unwrap_or(0),
        bluetooth: bluetooth.then(String::new),
        ..Default::default()
    };
    // IPv4 configuration object, "/" = none (NetworkManager's convention for an empty path).
    let ip4 = field(props, "Ip4Config").and_then(text).filter(|p| *p != "/").map(String::from);
    Some((w, ip4))
}

/// Sentence of a Bluetooth network: only while it is in use (connecting or connected); a paired phone that
/// merely COULD share is no line (every paired phone would otherwise read « not connected » here).
pub fn text_bluetooth(w: &Wired, name: &str) -> Option<String> {
    let name = if name.is_empty() { w.interface.as_str() } else { name };
    match (w.state, &w.ip) {
        (100, Some(ip)) => Some(trf!("{} (Bluetooth): connected, IP address {}", name, ip).into()),
        (100, None) => Some(trf!("{} (Bluetooth): connected", name).into()),
        (40..=90, _) => Some(trf!("{} (Bluetooth): connecting…", name).into()),
        _ => None,
    }
}

/// Sentence of one port; `None` = nothing to show (a Bluetooth network not in use).
pub fn text_line(w: &Wired) -> Option<String> {
    match &w.bluetooth {
        Some(name) => text_bluetooth(w, name),
        None => Some(text_port(w)),
    }
}

/// Sentence of one cable port.
pub fn text_port(w: &Wired) -> String {
    let unplugged = w.carrier == Some(false) || (w.carrier.is_none() && w.state == 20);
    match (w.state, &w.ip) {
        (10, _) => trf!("{}: not managed by NetworkManager", w.interface),
        _ if unplugged => trf!("{}: cable unplugged", w.interface),
        (100, Some(ip)) => trf!("{}: connected, IP address {}", w.interface, ip),
        (100, None) => trf!("{}: connected", w.interface),
        (40..=90, _) => trf!("{}: connecting…", w.interface),
        _ => trf!("{}: cable plugged in, not connected", w.interface),
    }
}

/// Whole text of the ETHERNET card: one line per port, by path (stable order); none ⇒ said.
pub fn text_all(ports: &BTreeMap<String, Wired>) -> String {
    let lines: Vec<String> = ports.values().filter_map(text_line).collect();
    if lines.is_empty() {
        return tr!("No Ethernet port managed by NetworkManager.").into();
    }
    lines.join("\n")
}

/// `Device.Wired` properties: the cable.
pub fn read_carrier(props: &Value) -> Option<bool> {
    field(props, "Carrier").and_then(boolean)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::values::dict_sv;

    fn port(state: u32, carrier: Option<bool>, ip: Option<&str>) -> Wired {
        Wired { interface: "enp3s0".into(), state, carrier, ip: ip.map(String::from), bluetooth: None }
    }

    #[test]
    fn bluetooth_network_shown_only_in_use() {
        let bt = dict_sv(vec![
            ("DeviceType", Value::U32(5)),
            ("Interface", Value::Str("AA:BB:CC:DD:EE:FF".into())),
            ("IpInterface", Value::Str("bnep0".into())),
            ("State", Value::U32(100)),
        ]);
        let (mut w, _) = read_device(&bt).expect("a Bluetooth network is read");
        assert_eq!((w.interface.as_str(), w.bluetooth.as_deref()), ("bnep0", Some("")), "named by its IP link");
        let idle = dict_sv(vec![("DeviceType", Value::U32(5)), ("Interface", Value::Str("AA:BB".into())), ("IpInterface", Value::Str("".into()))]);
        assert_eq!(read_device(&idle).unwrap().0.interface, "AA:BB", "no IP link yet: its address");
        assert_eq!(read_device(&dict_sv(vec![("DeviceType", Value::U32(6))])), None, "other types ignored");
        w.ip = Some("192.168.44.2/24".into());
        w.bluetooth = read_bluetooth_name(&dict_sv(vec![("Name", Value::Str("Phone".into()))]));
        assert_eq!(text_line(&w).as_deref(), Some("Phone (Bluetooth): connected, IP address 192.168.44.2/24"));
        w.ip = None;
        assert_eq!(text_line(&w).as_deref(), Some("Phone (Bluetooth): connected"));
        w.state = 50;
        assert_eq!(text_line(&w).as_deref(), Some("Phone (Bluetooth): connecting…"));
        w.state = 30;
        assert_eq!(text_line(&w), None, "a phone that could share but does not: no line");
        w.bluetooth = Some(String::new());
        w.state = 100;
        assert_eq!(text_line(&w).as_deref(), Some("bnep0 (Bluetooth): connected"), "name unread: the link");
        assert_eq!(read_bluetooth_name(&dict_sv(vec![("Name", Value::Str("".into()))])), None);
        let only_idle = BTreeMap::from([("/d/9".to_string(), Wired { state: 30, bluetooth: Some("Phone".into()), ..Default::default() })]);
        assert_eq!(text_all(&only_idle), "No Ethernet port managed by NetworkManager.", "nothing shown ⇒ said");
    }

    #[test]
    fn device_read_only_if_ethernet() {
        let wired = dict_sv(vec![
            ("DeviceType", Value::U32(1)),
            ("Interface", Value::Str("enp3s0".into())),
            ("State", Value::U32(100)),
            ("Ip4Config", Value::Path("/org/freedesktop/NetworkManager/IP4Config/3".into())),
        ]);
        let (w, ip4) = read_device(&wired).unwrap();
        assert_eq!((w.interface.as_str(), w.state), ("enp3s0", 100));
        assert_eq!(ip4.as_deref(), Some("/org/freedesktop/NetworkManager/IP4Config/3"));
        let no_ip = dict_sv(vec![("DeviceType", Value::U32(1)), ("Ip4Config", Value::Path("/".into()))]);
        assert_eq!(read_device(&no_ip).unwrap().1, None, "« / » = no configuration");
        assert!(read_device(&dict_sv(vec![("DeviceType", Value::U32(2))])).is_none(), "Wi-Fi is not ethernet");
        assert_eq!(read_carrier(&dict_sv(vec![("Carrier", Value::Boolean(true))])), Some(true));
        assert_eq!(read_carrier(&dict_sv(vec![])), None);
    }

    #[test]
    fn address_and_prefix() {
        let one = |a: &str, p: u32| dict_sv(vec![("address", Value::Str(a.into())), ("prefix", Value::U32(p))]);
        let data = Value::Array("a{sv}".into(), vec![one("192.168.1.20", 24), one("10.0.0.2", 8)]);
        assert_eq!(first_address(&data).as_deref(), Some("192.168.1.20/24"), "the first address");
        assert_eq!(first_address(&Value::Array("a{sv}".into(), vec![])), None);
        assert_eq!(first_address(&Value::Str("x".into())), None);
    }

    #[test]
    fn sentences() {
        assert_eq!(text_port(&port(100, Some(true), Some("192.168.1.20/24"))), "enp3s0: connected, IP address 192.168.1.20/24");
        assert_eq!(text_port(&port(100, Some(true), None)), "enp3s0: connected");
        assert_eq!(text_port(&port(20, Some(false), None)), "enp3s0: cable unplugged");
        assert_eq!(text_port(&port(20, None, None)), "enp3s0: cable unplugged", "carrier unread: state 20 = unplugged");
        assert_eq!(text_port(&port(30, Some(true), None)), "enp3s0: cable plugged in, not connected");
        assert_eq!(text_port(&port(30, Some(false), None)), "enp3s0: cable unplugged", "the cable decides, not the state");
        assert_eq!(text_port(&port(70, Some(true), None)), "enp3s0: connecting…");
        assert_eq!(text_port(&port(10, None, None)), "enp3s0: not managed by NetworkManager");
        assert_eq!(text_all(&BTreeMap::new()), "No Ethernet port managed by NetworkManager.");
        let two = BTreeMap::from([("/d/1".to_string(), port(100, Some(true), None)), ("/d/2".to_string(), Wired { interface: "enp4s0".into(), state: 20, carrier: Some(false), ip: None, bluetooth: None })]);
        assert_eq!(text_all(&two), "enp3s0: connected\nenp4s0: cable unplugged");
    }
}
