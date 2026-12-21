//! BLUETOOTH section: PURE model (tested) above BlueZ (system D-Bus, documented API `org.bluez.Adapter1`,
//! `Device1`, `AgentManager1`, `Agent1`, `ObjectManager`). Remplace blueman.
//! 🛑 No blocking call to BlueZ (a pairing may last tens of seconds): send, wait for the
//! answer as an event. 🛑 Agent `Agent1` (« KeyboardDisplay » capability) on `PATH_AGENT`: its questions
//! (confirm a code, authorise a device or a service) are answered LATER by the user: « Accept »
//! (once) or « Trust » (accepts AND sets `Trusted = true`: the device will not ask again).
//! PIN code entry (`RequestPinCode`/`RequestPasskey`, old devices): refused (declared).

use coquille_foundation::{tr, trf};
use std::collections::BTreeMap;

use super::values::{boolean, field, inputs, integer, sign, text};
use crate::bus::Value;

pub const BLUEZ: &str = "org.bluez";
pub const IFACE_ADAPTER: &str = "org.bluez.Adapter1";
pub const IFACE_DEVICE: &str = "org.bluez.Device1";
/// Battery of a device (BlueZ `org.bluez.Battery1`, `Percentage` y, 0-100, doc bluez `org.bluez.Battery.rst`):
/// present only while the device reports it, on the SAME object path as its `Device1`. Read from
/// `GetManagedObjects`, followed by `InterfacesAdded`/`PropertiesChanged` like `Device1`: never asked on its own.
pub const IFACE_BATTERY: &str = "org.bluez.Battery1";
pub const IFACE_AGENT: &str = "org.bluez.Agent1";
pub const PATH_AGENT: &str = "/fr/coquille/reglages/agent";
pub const ERROR_REFUSED: &str = "org.bluez.Error.Rejected";
pub const ERROR_CANCELLED: &str = "org.bluez.Error.Canceled";
/// Duration of a device search (one-shot `slint::Timer`: the radio does not search endlessly).
pub const DURATION_SEARCH_S: u64 = 30;

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Device {
    pub name: String,
    pub address: String,
    pub icon: String,
    pub paired: bool,
    pub trust: bool,
    pub connected: bool,
    pub rssi: Option<i32>,
    /// Battery level 0-100 (`Battery1.Percentage`); `None` = the device does not report one.
    pub battery: Option<u8>,
}

/// `Battery1` properties applied to `a` (a value beyond 100 is bounded: the spec says 0-100).
pub fn update_battery(a: &mut Device, props: &Value) {
    if let Some(p) = field(props, "Percentage").and_then(integer) {
        a.battery = Some(p.min(100) as u8);
    }
}

/// `InterfacesRemoved(o, as)` applied to the devices: `Battery1` (or another side interface) gone ⇒ the device
/// stays, its level forgotten (BlueZ removes `Battery1` at each disconnection: dropping the whole device then took
/// a paired device off the list); `Device1`/`Adapter1` gone, or no interface list ⇒ the device is removed. Returns whether the OBJECT itself is gone (adapter included).
pub fn interfaces_removed(devices: &mut BTreeMap<String, Device>, path: &str, gone: &[String]) -> bool {
    let whole = gone.is_empty() || gone.iter().any(|i| i == IFACE_DEVICE || i == IFACE_ADAPTER);
    if whole {
        devices.remove(path);
    } else if gone.iter().any(|i| i == IFACE_BATTERY)
        && let Some(a) = devices.get_mut(path)
    {
        a.battery = None;
    }
    whole
}

/// State shown on the device's line: « Connected », or « Connected · battery 80% » when it reports a battery.
pub fn state_line(a: &Device) -> String {
    match a.battery {
        // SAME template as the linked phone (phone.rs): one translation for « battery N% » after a state.
        Some(p) => trf!("{} · battery {}%", state(a), p),
        None => state(a).to_string(),
    }
}

/// `Device1` properties (GetManagedObjects, InterfacesAdded, PropertiesChanged) applied to `a`.
pub fn update_device(a: &mut Device, props: &Value) {
    for (k, v) in inputs(props) {
        match k {
            "Alias" | "Name" => {
                if let Some(t) = text(v) {
                    if k == "Alias" || a.name.is_empty() {
                        a.name = t.to_string();
                    }
                }
            }
            "Address" => a.address = text(v).unwrap_or_default().to_string(),
            "Icon" => a.icon = text(v).unwrap_or_default().to_string(),
            "Paired" => a.paired = boolean(v).unwrap_or(a.paired),
            "Trusted" => a.trust = boolean(v).unwrap_or(a.trust),
            "Connected" => a.connected = boolean(v).unwrap_or(a.connected),
            "RSSI" => a.rssi = sign(v),
            _ => {}
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Adapter {
    pub path: String,
    pub on: bool,
    pub search: bool,
}

pub fn update_adapter(a: &mut Adapter, props: &Value) {
    if let Some(b) = field(props, "Powered").and_then(boolean) {
        a.on = b;
    }
    if let Some(b) = field(props, "Discovering").and_then(boolean) {
        a.search = b;
    }
}

/// Full state read by `GetManagedObjects` (`a{oa{sa{sv}}}`): first adapter + devices.
pub fn read_objects(objects: &Value) -> (Option<Adapter>, BTreeMap<String, Device>) {
    let mut adapter: Option<Adapter> = None;
    let mut devices = BTreeMap::new();
    for (path, ifaces) in inputs(objects) {
        if let Some(p) = field(ifaces, IFACE_ADAPTER)
            && adapter_preferred(adapter.as_ref().map(|a| a.path.as_str()), path)
        {
            let mut a = Adapter { path: path.to_string(), ..Default::default() };
            update_adapter(&mut a, p);
            adapter = Some(a);
        }
        if let Some(p) = field(ifaces, IFACE_DEVICE) {
            let mut a = Device::default();
            update_device(&mut a, p);
            if let Some(b) = field(ifaces, IFACE_BATTERY) {
                update_battery(&mut a, b);
            }
            devices.insert(path.to_string(), a);
        }
    }
    (adapter, devices)
}

/// Adapter kept when there are several (PC with built-in Bluetooth + USB key): the SMALLEST path
/// (`/org/bluez/hci0` first), SAME rule as the bar (`bar::network::StateBluetooth::adapter`, first of a
/// `BTreeMap`). 🛑 Never « the first received »: the order of `GetManagedObjects` is not guaranteed (measured on 29/11 in
/// the VM with 2 controllers: Settings searched on hci1 while the bar turned on hci0).
pub fn adapter_preferred(current: Option<&str>, new: &str) -> bool {
    current.is_none_or(|a| new < a)
}

/// Display order: connected, paired, then the others by signal; a device without a name (only its
/// address) is shown only if paired (otherwise the list fills with anonymous beacons).
/// Only the devices of the kept adapter (`<adapter>/dev_…`): those of a 2nd adapter are not driven from here.
pub fn a_show<'a>(devices: &'a BTreeMap<String, Device>, adapter: Option<&str>) -> Vec<(&'a str, &'a Device)> {
    let Some(prefix) = adapter.map(|a| format!("{a}/")) else { return vec![] };
    let mut v: Vec<(&str, &Device)> = devices
        .iter()
        .filter(|(c, _)| c.starts_with(&prefix))
        .filter(|(_, a)| a.paired || (!a.name.is_empty() && a.name.replace('-', ":") != a.address))
        .map(|(c, a)| (c.as_str(), a))
        .collect();
    v.sort_by(|x, y| {
        let (a, b) = (x.1, y.1);
        b.connected.cmp(&a.connected).then(b.paired.cmp(&a.paired)).then(b.rssi.unwrap_or(-999).cmp(&a.rssi.unwrap_or(-999))).then(a.name.cmp(&b.name))
    });
    v
}

/// Readable state of a device.
pub fn state(a: &Device) -> &'static str {
    if a.connected {
        tr!("Connected")
    } else if a.paired {
        tr!("Paired")
    } else {
        tr!("Available")
    }
}

/// Question de l'agent BlueZ en attente de l'utilisateur.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Question {
    /// `RequestConfirmation(o, u)`: same 6-digit code on both devices?
    Confirm { device: String, code: u32 },
    /// `RequestAuthorization(o)`: pairing without a code.
    Allow { device: String },
    /// `AuthorizeService(o, s)` : un appareil veut utiliser un service.
    Service { device: String, uuid: String },
}

impl Question {
    pub fn device(&self) -> &str {
        match self {
            Question::Confirm { device, .. } | Question::Allow { device } | Question::Service { device, .. } => device,
        }
    }
}

/// What to answer to an agent call? `Ok(Some(q))` = ask the user (deferred answer);
/// `Ok(None)` = answer « done » at once; `Err(name)` = answer this error at once.
pub fn decide_agent(member: &str, args: &[Value]) -> Result<Option<Question>, &'static str> {
    let path = || args.first().and_then(|v| v.string()).unwrap_or_default().to_string();
    match member {
        "RequestConfirmation" => {
            let code = args.get(1).and_then(super::values::integer).unwrap_or(0);
            Ok(Some(Question::Confirm { device: path(), code }))
        }
        "RequestAuthorization" => Ok(Some(Question::Allow { device: path() })),
        "AuthorizeService" => {
            let uuid = args.get(1).and_then(|v| v.string()).unwrap_or_default().to_string();
            Ok(Some(Question::Service { device: path(), uuid }))
        }
        // Displays (the code also shows in the question) and end of life: nothing to ask.
        "DisplayPinCode" | "DisplayPasskey" | "Release" | "Cancel" => Ok(None),
        // Code entry: not handled (declared).
        "RequestPinCode" | "RequestPasskey" => Err(ERROR_REFUSED),
        _ => Err("org.freedesktop.DBus.Error.UnknownMethod"),
    }
}

/// Text of the question, in the user's language.
pub fn text_question(q: &Question, name: &str) -> String {
    match q {
        Question::Confirm { code, .. } => trf!("“{}” wants to pair. Is the code {} also shown on the device?", name, format!("{code:06}")),
        Question::Allow { .. } => trf!("“{}” wants to pair with this computer.", name),
        Question::Service { .. } => trf!("“{}” wants to connect to this computer.", name),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::values::dict_sv;

    fn objects() -> Value {
        let ifaces = |name: &str, props: Value| Value::Dict("s".into(), "a{sv}".into(), vec![(Value::Str(name.into()), props)]);
        Value::Dict(
            "o".into(),
            "a{sa{sv}}".into(),
            vec![
                (Value::Path("/org/bluez/hci0".into()), ifaces(IFACE_ADAPTER, dict_sv(vec![("Powered", Value::Boolean(true))]))),
                (
                    Value::Path("/org/bluez/hci0/dev_AA".into()),
                    ifaces(IFACE_DEVICE, dict_sv(vec![("Alias", Value::Str("Casque".into())), ("Paired", Value::Boolean(true)), ("Connected", Value::Boolean(true))])),
                ),
                (
                    Value::Path("/org/bluez/hci0/dev_BB".into()),
                    ifaces(IFACE_DEVICE, dict_sv(vec![("Alias", Value::Str("Souris".into())), ("RSSI", Value::I16(-50))])),
                ),
                (
                    Value::Path("/org/bluez/hci0/dev_CC".into()),
                    ifaces(IFACE_DEVICE, dict_sv(vec![("Alias", Value::Str("CC-DD".into())), ("Address", Value::Str("CC:DD".into()))])),
                ),
            ],
        )
    }

    #[test]
    fn objects_read_and_order() {
        let (a, ap) = read_objects(&objects());
        assert_eq!(a, Some(Adapter { path: "/org/bluez/hci0".into(), on: true, search: false }));
        let m = a_show(&ap, a.as_ref().map(|a| a.path.as_str()));
        assert_eq!(m.iter().map(|x| x.1.name.as_str()).collect::<Vec<_>>(), ["Casque", "Souris"], "anonymous beacon hidden");
        assert_eq!(state(m[0].1), "Connected");
        assert_eq!(state(m[1].1), "Available");
        assert_eq!(m[1].1.rssi, Some(-50));
    }

    #[test]
    fn two_adapters_shortest_path_and_only_its_devices() {
        // hci1 received BEFORE hci0 (non-guaranteed order of GetManagedObjects, seen on 29/11 with 2 virtual controllers).
        let ifaces = |name: &str, props: Value| Value::Dict("s".into(), "a{sv}".into(), vec![(Value::Str(name.into()), props)]);
        let dev = |alias: &str| ifaces(IFACE_DEVICE, dict_sv(vec![("Alias", Value::Str(alias.into()))]));
        let o = Value::Dict(
            "o".into(),
            "a{sa{sv}}".into(),
            vec![
                (Value::Path("/org/bluez/hci1".into()), ifaces(IFACE_ADAPTER, dict_sv(vec![]))),
                (Value::Path("/org/bluez/hci1/dev_00".into()), dev("PC vu de la clé")),
                (Value::Path("/org/bluez/hci0".into()), ifaces(IFACE_ADAPTER, dict_sv(vec![]))),
                (Value::Path("/org/bluez/hci0/dev_01".into()), dev("Casque")),
            ],
        );
        let (a, ap) = read_objects(&o);
        assert_eq!(a.as_ref().map(|a| a.path.as_str()), Some("/org/bluez/hci0"), "same adapter as the bar");
        let m = a_show(&ap, Some("/org/bluez/hci0"));
        assert_eq!(m.iter().map(|x| x.1.name.as_str()).collect::<Vec<_>>(), ["Casque"], "hci1's devices hidden");
        assert!(a_show(&ap, None).is_empty());
        assert!(adapter_preferred(None, "/org/bluez/hci1") && !adapter_preferred(Some("/org/bluez/hci0"), "/org/bluez/hci1"));
    }

    #[test]
    fn properties_changed() {
        let mut a = Device { name: "Casque".into(), ..Default::default() };
        update_device(&mut a, &dict_sv(vec![("Connected", Value::Boolean(true)), ("Name", Value::Str("WH-1000".into()))]));
        assert!(a.connected);
        assert_eq!(a.name, "Casque", "the alias keeps control of the name");
        let mut ad = Adapter::default();
        update_adapter(&mut ad, &dict_sv(vec![("Discovering", Value::Boolean(true))]));
        assert!(ad.search && !ad.on);
    }

    #[test]
    fn battery_read_followed_and_shown() {
        // Read with its device in GetManagedObjects (same path, second interface).
        let ifaces = Value::Dict(
            "s".into(),
            "a{sv}".into(),
            vec![
                (Value::Str(IFACE_DEVICE.into()), dict_sv(vec![("Alias", Value::Str("Casque".into())), ("Connected", Value::Boolean(true))])),
                (Value::Str(IFACE_BATTERY.into()), dict_sv(vec![("Percentage", Value::Octet(80))])),
            ],
        );
        let o = Value::Dict("o".into(), "a{sa{sv}}".into(), vec![(Value::Path("/org/bluez/hci0/dev_AA".into()), ifaces)]);
        let (_, ap) = read_objects(&o);
        let a = &ap["/org/bluez/hci0/dev_AA"];
        assert_eq!(a.battery, Some(80));
        assert_eq!(state_line(a), "Connected · battery 80%");
        // Followed (PropertiesChanged), bounded to 100; a device without Battery1 shows its state alone.
        let mut b = Device { connected: true, ..Default::default() };
        assert_eq!(state_line(&b), "Connected");
        update_battery(&mut b, &dict_sv(vec![("Percentage", Value::Octet(250))]));
        assert_eq!(b.battery, Some(100));
        update_battery(&mut b, &dict_sv(vec![("Other", Value::Octet(5))]));
        assert_eq!(b.battery, Some(100), "another property leaves the level");
        // Disconnection: Battery1 alone removed ⇒ device kept, level forgotten; Device1 removed ⇒ device gone.
        let mut m = BTreeMap::from([("/d".to_string(), b)]);
        assert!(!interfaces_removed(&mut m, "/d", &[IFACE_BATTERY.to_string()]));
        assert_eq!(m["/d"].battery, None, "level forgotten");
        assert!(m.contains_key("/d"), "device kept");
        assert!(interfaces_removed(&mut m, "/d", &[IFACE_DEVICE.to_string(), IFACE_BATTERY.to_string()]));
        assert!(m.is_empty());
        assert!(interfaces_removed(&mut m, "/org/bluez/hci0", &[]), "no list ⇒ whole object");
    }

    #[test]
    fn agent_decide() {
        let dev = Value::Path("/org/bluez/hci0/dev_AA".into());
        assert_eq!(
            decide_agent("RequestConfirmation", &[dev.clone(), Value::U32(4242)]),
            Ok(Some(Question::Confirm { device: "/org/bluez/hci0/dev_AA".into(), code: 4242 }))
        );
        assert!(matches!(decide_agent("AuthorizeService", &[dev.clone(), Value::Str("0000110b".into())]), Ok(Some(Question::Service { .. }))));
        assert_eq!(decide_agent("Release", &[]), Ok(None));
        assert_eq!(decide_agent("RequestPinCode", &[dev]), Err(ERROR_REFUSED));
        let q = Question::Confirm { device: String::new(), code: 42 };
        assert!(text_question(&q, "Casque").contains("000042"));
    }
}
