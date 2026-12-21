//! Network (NetworkManager) and Bluetooth (BlueZ), SYSTEM bus. Replaces waybar's `network` and `bluetooth`
//! modules (and nm-applet/blueman on click, through the settings piece).
//! NO polling: state read ONCE (`GetAll`, `GetManagedObjects`), then `PropertiesChanged`,
//! `InterfacesAdded/Removed`, `NameOwnerChanged` signals. 🛑 Never a BLOCKING call to NM/BlueZ: everything leaves
//! asynchronously, the answer arrives as `Event::MessageDBus` (matched by `number_answered`).
//! PURE, tested models `StateNetwork` / `StateBluetooth`.

use std::collections::{BTreeMap, HashMap};

use super::icons;
use crate::bus::values::{boolean, strings, integer_large, inputs, nu, text};
use crate::bus::dbus::{BusConnection, Genre, Message};
use crate::bus::Value;

pub const NM: &str = "org.freedesktop.NetworkManager";
const NM_PATH: &str = "/org/freedesktop/NetworkManager";
const NM_AP: &str = "org.freedesktop.NetworkManager.AccessPoint";
const NM_ACTIVE: &str = "org.freedesktop.NetworkManager.Connection.Active";
pub const BLUEZ: &str = "org.bluez";
const PROPS: &str = "org.freedesktop.DBus.Properties";

/// Display of a two-half button: icon (left half), text (right half), on or not, present or not.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Button {
    pub visible: bool,
    pub icon: &'static str,
    pub text: String,
    pub on: bool,
}

// ---------------------------------------------------------------- NetworkManager (PUR)

#[derive(Clone, Debug, Default, PartialEq)]
pub struct StateNetwork {
    pub present: bool,
    /// `NMState`: 70 = connected (global), 60 = site, 50 = local, 40 = connecting, 20 = disconnected, 10 = asleep.
    pub state: u32,
    pub type_main: String,
    pub connection_main: String,
    pub wifi_active: bool,
    /// Access point of the primary connection (Wi-Fi) and its strength.
    pub point_access: String,
    pub force: Option<u8>,
}

impl StateNetwork {
    pub fn properties(&mut self, props: &[(&str, &Value)]) {
        for (k, v) in props {
            match *k {
                "State" => self.state = integer_large(v).unwrap_or(0) as u32,
                "PrimaryConnectionType" => self.type_main = text(v).unwrap_or_default().to_string(),
                "PrimaryConnection" => self.connection_main = text(v).unwrap_or_default().to_string(),
                "WirelessEnabled" => self.wifi_active = boolean(v).unwrap_or(false),
                _ => {}
            }
        }
    }

    pub fn wifi(&self) -> bool {
        self.type_main == "802-11-wireless"
    }

    pub fn button(&self) -> Button {
        if !self.present {
            return Button { visible: true, icon: icons::DISCONNECTED, text: String::new(), on: false };
        }
        let connected = self.state >= 50 && self.connection_main.len() > 1;
        let (icon, text) = if connected && self.wifi() {
            (icons::WIFI, self.force.map(|f| coquille_foundation::trf!("{}%", f)).unwrap_or_default())
        } else if connected {
            (icons::ETHERNET, String::new())
        } else if !self.wifi_active {
            (icons::WIFI_OFF, String::new())
        } else {
            (icons::DISCONNECTED, String::new())
        };
        Button { visible: true, icon, text, on: self.wifi_active }
    }
}

// ---------------------------------------------------------------- BlueZ (PUR)

#[derive(Clone, Debug, Default, PartialEq)]
pub struct StateBluetooth {
    /// path ⇒ on.
    pub adapters: BTreeMap<String, bool>,
    /// path ⇒ connected.
    pub devices: BTreeMap<String, bool>,
}

impl StateBluetooth {
    /// Interfaces of an object (`a{sa{sv}}`): `GetManagedObjects` or `InterfacesAdded`.
    pub fn interfaces(&mut self, path: &str, ifaces: &Value) {
        for (iface, props) in inputs(ifaces) {
            self.properties(path, iface, &inputs(props));
        }
    }

    pub fn properties(&mut self, path: &str, iface: &str, props: &[(&str, &Value)]) {
        let (table, key) = match iface {
            "org.bluez.Adapter1" => (&mut self.adapters, "Powered"),
            "org.bluez.Device1" => (&mut self.devices, "Connected"),
            _ => return,
        };
        let e = table.entry(path.to_string()).or_insert(false);
        if let Some(b) = props.iter().find(|(k, _)| *k == key).and_then(|(_, v)| boolean(v)) {
            *e = b;
        }
    }

    pub fn remove(&mut self, path: &str, ifaces: &[String]) {
        for i in ifaces {
            match i.as_str() {
                "org.bluez.Adapter1" => {
                    self.adapters.remove(path);
                }
                "org.bluez.Device1" => {
                    self.devices.remove(path);
                }
                _ => {}
            }
        }
    }

    /// First adapter (order of the paths: `/org/bluez/hci0` first).
    pub fn adapter(&self) -> Option<(&String, bool)> {
        self.adapters.iter().next().map(|(c, p)| (c, *p))
    }

    pub fn button(&self) -> Button {
        let Some((_, on)) = self.adapter() else { return Button::default() }; // no adapter: hidden
        let n = self.devices.values().filter(|c| **c).count();
        match (on, n) {
            (false, _) => Button { visible: true, icon: icons::BLUETOOTH_OFF, text: String::new(), on: false },
            (true, 0) => Button { visible: true, icon: icons::BLUETOOTH, text: String::new(), on: true },
            (true, n) => Button { visible: true, icon: icons::BLUETOOTH_CONNECTED, text: n.to_string(), on: true },
        }
    }
}

// ---------------------------------------------------------------- System D-Bus I/O

#[derive(Clone, Debug, PartialEq)]
enum Wait {
    NmAll,
    NmActive,
    NmPointAccess(String),
    BluezObjects,
}

#[derive(Default)]
pub struct Network {
    pub nm: StateNetwork,
    pub bt: StateBluetooth,
    wait: HashMap<u32, Wait>,
}

fn props_get_all(dest: &str, path: &str, iface: &str) -> Result<Message, String> {
    let mut m = Message::call(dest, path, PROPS, "GetAll")?;
    m.add(&[Value::Str(iface.into())])?;
    Ok(m)
}

fn props_set(dest: &str, path: &str, iface: &str, name: &str, v: Value) -> Result<Message, String> {
    let mut m = Message::call(dest, path, PROPS, "Set")?;
    m.add(&[Value::Str(iface.into()), Value::Str(name.into()), Value::Variant(Box::new(v))])?;
    Ok(m)
}

impl Network {
    fn send(&mut self, c: &BusConnection, m: Result<Message, String>, a: Wait) {
        match m.and_then(|m| c.send(&m)) {
            Ok(n) => {
                self.wait.insert(n, a);
            }
            Err(e) => eprintln!("coquille: bar: {a:?}: {e}"),
        }
    }

    pub fn start(&mut self, c: &BusConnection) -> Result<(), String> {
        for r in [
            format!("type='signal',sender='{NM}',interface='{PROPS}',member='PropertiesChanged'"),
            format!("type='signal',sender='{BLUEZ}',interface='{PROPS}',member='PropertiesChanged'"),
            format!("type='signal',sender='{BLUEZ}',interface='org.freedesktop.DBus.ObjectManager'"),
            format!("type='signal',sender='org.freedesktop.DBus',member='NameOwnerChanged',arg0='{NM}'"),
            format!("type='signal',sender='org.freedesktop.DBus',member='NameOwnerChanged',arg0='{BLUEZ}'"),
        ] {
            c.add_rule(&r)?;
        }
        self.reread_nm(c);
        self.reread_bluez(c);
        Ok(())
    }

    fn reread_nm(&mut self, c: &BusConnection) {
        self.send(c, props_get_all(NM, NM_PATH, NM), Wait::NmAll);
    }

    fn reread_bluez(&mut self, c: &BusConnection) {
        self.send(c, Message::call(BLUEZ, "/", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects"), Wait::BluezObjects);
    }

    /// Wi-Fi: reads the active connection again to find its access point (its strength).
    fn follow_point_access(&mut self, c: &BusConnection) {
        self.nm.force = None;
        self.nm.point_access.clear();
        if self.nm.wifi() && self.nm.connection_main.len() > 1 {
            let path = self.nm.connection_main.clone();
            self.send(c, props_get_all(NM, &path, NM_ACTIVE), Wait::NmActive);
        }
    }

    /// Message of the system bus. True = the display may change.
    pub fn message(&mut self, c: &BusConnection, m: &Message) -> bool {
        match m.genre() {
            Genre::Reply | Genre::Error => {
                let Some(a) = self.wait.remove(&m.number_answered()) else { return false };
                let error = m.genre() == Genre::Error;
                let args = m.arguments();
                match a {
                    Wait::NmAll => {
                        self.nm.present = !error;
                        if let (false, Some(p)) = (error, args.first()) {
                            self.nm.properties(&inputs(p));
                        }
                        self.follow_point_access(c);
                    }
                    Wait::NmActive => {
                        let ap = args.first().map(inputs).unwrap_or_default().into_iter().find(|(k, _)| *k == "SpecificObject").and_then(|(_, v)| text(v)).map(String::from);
                        if let Some(ap) = ap.filter(|a| a.len() > 1) {
                            self.nm.point_access = ap.clone();
                            self.send(c, props_get_all(NM, &ap, NM_AP), Wait::NmPointAccess(ap));
                        }
                    }
                    Wait::NmPointAccess(ap) => {
                        if ap == self.nm.point_access
                            && let Some(f) = args.first().map(inputs).unwrap_or_default().into_iter().find(|(k, _)| *k == "Strength")
                        {
                            self.nm.force = integer_large(f.1).map(|x| x.clamp(0, 100) as u8);
                        }
                    }
                    Wait::BluezObjects => {
                        self.bt = StateBluetooth::default();
                        if let (false, Some(objects)) = (error, args.first()) {
                            if let Value::Dict(_, _, e) = nu(objects) {
                                for (path, ifaces) in e {
                                    if let Some(ch) = path.string() {
                                        self.bt.interfaces(ch, ifaces);
                                    }
                                }
                            }
                        }
                    }
                }
                true
            }
            Genre::Signal => {
                let args = m.arguments();
                let path = m.path().unwrap_or_default();
                match m.member().as_deref() {
                    Some("NameOwnerChanged") => {
                        let name = args.first().and_then(text).unwrap_or_default().to_string();
                        let new = args.get(2).and_then(text).unwrap_or_default().to_string();
                        match name.as_str() {
                            NM => {
                                if new.is_empty() {
                                    self.nm = StateNetwork::default();
                                } else {
                                    self.reread_nm(c);
                                }
                                true
                            }
                            BLUEZ => {
                                if new.is_empty() {
                                    self.bt = StateBluetooth::default();
                                } else {
                                    self.reread_bluez(c);
                                }
                                true
                            }
                            _ => false,
                        }
                    }
                    Some("PropertiesChanged") => {
                        let iface = args.first().and_then(text).unwrap_or_default();
                        let props = args.get(1).map(inputs).unwrap_or_default();
                        if iface == NM && path == NM_PATH {
                            let before = (self.nm.connection_main.clone(), self.nm.type_main.clone());
                            self.nm.properties(&props);
                            if before != (self.nm.connection_main.clone(), self.nm.type_main.clone()) {
                                self.follow_point_access(c);
                            }
                            true
                        } else if iface == NM_AP && path == self.nm.point_access {
                            if let Some((_, f)) = props.into_iter().find(|(k, _)| *k == "Strength") {
                                self.nm.force = integer_large(f).map(|x| x.clamp(0, 100) as u8);
                            }
                            true
                        } else if iface.starts_with("org.bluez.") {
                            self.bt.properties(&path, &iface, &props);
                            true
                        } else {
                            false
                        }
                    }
                    Some("InterfacesAdded") if m.sender().is_some() => {
                        if let (Some(ch), Some(i)) = (args.first().and_then(text), args.get(1)) {
                            self.bt.interfaces(&ch, i);
                        }
                        true
                    }
                    Some("InterfacesRemoved") => {
                        if let (Some(ch), Some(i)) = (args.first().and_then(text), args.get(1)) {
                            self.bt.remove(&ch, &strings(i));
                        }
                        true
                    }
                    _ => false,
                }
            }
            _ => false,
        }
    }

    /// Left half of the network button: turns Wi-Fi on/off (`WirelessEnabled`, allowed by polkit to the user
    /// of the active session). Answer ignored: the change comes back through `PropertiesChanged`.
    pub fn toggle_wifi(&self, c: &BusConnection) {
        if !self.nm.present {
            return;
        }
        if let Err(e) = props_set(NM, NM_PATH, NM, "WirelessEnabled", Value::Boolean(!self.nm.wifi_active)).and_then(|m| c.send(&m)) {
            eprintln!("coquille: bar: Wi-Fi: {e}");
        }
    }

    /// Left half of the Bluetooth button: turns the first adapter on/off (`Powered`).
    pub fn toggle_bluetooth(&self, c: &BusConnection) {
        let Some((path, on)) = self.bt.adapter() else { return };
        if let Err(e) = props_set(BLUEZ, path, "org.bluez.Adapter1", "Powered", Value::Boolean(!on)).and_then(|m| c.send(&m)) {
            eprintln!("coquille: bar: Bluetooth: {e}");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn v(x: Value) -> Value {
        Value::Variant(Box::new(x))
    }

    #[test]
    fn network_ethernet_wifi_off_missing() {
        let mut r = StateNetwork { present: true, ..Default::default() };
        let (state, t, c, w) = (v(Value::U32(70)), v(Value::Str("802-3-ethernet".into())), v(Value::Path("/org/freedesktop/NetworkManager/ActiveConnection/1".into())), v(Value::Boolean(true)));
        r.properties(&[("State", &state), ("PrimaryConnectionType", &t), ("PrimaryConnection", &c), ("WirelessEnabled", &w)]);
        assert_eq!(r.button(), Button { visible: true, icon: icons::ETHERNET, text: String::new(), on: true });
        let wifi = v(Value::Str("802-11-wireless".into()));
        r.properties(&[("PrimaryConnectionType", &wifi)]);
        r.force = Some(62);
        assert_eq!(r.button().icon, icons::WIFI);
        assert_eq!(r.button().text, "62%");
        let (decoration, off, nothing) = (v(Value::U32(20)), v(Value::Boolean(false)), v(Value::Path("/".into())));
        r.properties(&[("State", &decoration), ("WirelessEnabled", &off), ("PrimaryConnection", &nothing)]);
        assert_eq!(r.button(), Button { visible: true, icon: icons::WIFI_OFF, text: String::new(), on: false });
        assert_eq!(StateNetwork::default().button().icon, icons::DISCONNECTED);
    }

    #[test]
    fn bluetooth_adapter_devices() {
        let mut b = StateBluetooth::default();
        assert!(!b.button().visible, "no adapter: button hidden");
        let ifaces = Value::Dict(
            "s".into(),
            "a{sv}".into(),
            vec![(Value::Str("org.bluez.Adapter1".into()), Value::Dict("s".into(), "v".into(), vec![(Value::Str("Powered".into()), v(Value::Boolean(true)))]))],
        );
        b.interfaces("/org/bluez/hci0", &ifaces);
        assert_eq!(b.button().icon, icons::BLUETOOTH);
        let yes = v(Value::Boolean(true));
        b.properties("/org/bluez/hci0/dev_AA", "org.bluez.Device1", &[("Connected", &yes)]);
        b.properties("/org/bluez/hci0/dev_BB", "org.bluez.Device1", &[("Connected", &yes)]);
        assert_eq!(b.button(), Button { visible: true, icon: icons::BLUETOOTH_CONNECTED, text: "2".into(), on: true });
        b.remove("/org/bluez/hci0/dev_BB", &["org.bluez.Device1".into()]);
        assert_eq!(b.button().text, "1");
        let non = v(Value::Boolean(false));
        b.properties("/org/bluez/hci0", "org.bluez.Adapter1", &[("Powered", &non)]);
        assert_eq!(b.button().icon, icons::BLUETOOTH_OFF);
        assert!(!b.button().on);
        b.remove("/org/bluez/hci0", &["org.bluez.Adapter1".into()]);
        assert!(!b.button().visible);
    }
}
