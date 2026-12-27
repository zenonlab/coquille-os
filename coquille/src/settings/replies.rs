//! D-Bus answers and signals of the services Settings talks to.
use super::*;

impl PieceSettings {
    pub(super) fn reply(&mut self, a: Wait, m: &Message, ctx: &mut Context) {
        let args = m.arguments();
        let first = args.first();
        match a {
            Wait::NmMain => {
                if let Some(b) = first.and_then(|d| field(d, "WirelessEnabled")).and_then(boolean) {
                    self.nm_on = b;
                }
            }
            Wait::NmDevices => {
                for d in first.map(strings).unwrap_or_default() {
                    self.get_all(ctx, NM, &d, NM_DEVICE, Wait::NmDevice(d.clone()));
                }
            }
            Wait::NmDevice(d) => {
                if self.nm_device.is_none() && first.and_then(|p| field(p, "DeviceType")).and_then(integer) == Some(wifi::TYPE_WIFI) {
                    self.nm_device = Some(d.clone());
                    self.nm_state = first.and_then(|p| field(p, "State")).and_then(integer).unwrap_or(0);
                    self.get_all(ctx, NM, &d, wifi::IFACE_WITHOUT_THREAD, Wait::NmWithoutThread(d.clone()));
                }
            }
            Wait::NmWithoutThread(_) => {
                let Some(p) = first else { return };
                self.nm_active = field(p, "ActiveAccessPoint").and_then(text).filter(|c| *c != "/").map(String::from);
                for ap in field(p, "AccessPoints").map(strings).unwrap_or_default() {
                    self.get_all(ctx, NM, &ap, NM_ACCESS_POINT, Wait::NmPoint(ap.clone()));
                }
            }
            Wait::NmPoint(ap) => {
                if let Some(p) = first {
                    let point = self.points.entry(ap).or_insert(wifi::PointAccess { ssid: vec![], force: 0, flags: 0, wpa: 0, rsn: 0 });
                    wifi::update_point(point, p);
                }
            }
            Wait::NmConnections => {
                for c in first.map(strings).unwrap_or_default() {
                    self.call(ctx, NM, &c, NM_CONNECTION, "GetSettings", vec![], Wait::NmConnection(c.clone()));
                }
            }
            Wait::VpnActives => {
                let a = first.and_then(|p| field(p, "ActiveConnections")).map(strings).unwrap_or_default();
                self.pn_actives(a, ctx);
            }
            Wait::ShareSecrets => {
                self.pc_secrets(first);
                self.pc_fields();
            }
            Wait::ShareWritten(c) => self.pc_activate(c, ctx),
            Wait::OvpnImported => self.pn_ovpn_imported(first.and_then(text).map(String::from), ctx),
            Wait::OvpnSettings(c, username) => self.pn_ovpn_settings(c, username, first, ctx),
            Wait::OvpnWritten(c, connect) => self.pn_ovpn_written(c, connect, ctx),
            Wait::VpnActive(c) => {
                let p = first;
                let uuid = p.and_then(|p| field(p, "Uuid")).and_then(text).map(String::from);
                self.pn_active(c, uuid, p.and_then(|p| field(p, "State")).and_then(integer));
            }
            Wait::NmConnection(c) => {
                match first.and_then(|p| network_private::read_vpn(p, &c)) {
                    Some(v) => {
                        self.pn.vpns.insert(c.clone(), v);
                        self.pn.tidy();
                    }
                    None => {
                        self.pn.vpns.remove(&c);
                    }
                }
                // 🛑 Sharing (« ap » mode) is never a known network: its name would mix with the list.
                let share = first.is_some_and(|p| self.pc_read(p, &c));
                if !share && let Some(ssid) = first.and_then(wifi::ssid_of_settings) {
                    self.known.insert(ssid.clone(), c.clone());
                    self.ssid_connection.insert(c, ssid);
                }
            }
            Wait::BzObjects => {
                if let Some(o) = first {
                    let (a, ap) = bluetooth::read_objects(o);
                    self.bt_adapter = a;
                    self.bt_devices = ap;
                }
            }
            Wait::BzRecording => {
                self.call(ctx, BLUEZ, BLUEZ_PATH, BLUEZ_AGENTS, "RequestDefaultAgent",
                    vec![Value::Path(bluetooth::PATH_AGENT.into())], Wait::BzDefault);
            }
            // 🛑 Journaled (20/12/2026): bluez keeps the LAST default agent, and this reply may come after the adapter list
            // (« Rechercher » shown). A test or tool that needs another default agent waits for THIS line, never an order.
            Wait::BzDefault => eprintln!("coquille: settings: bluetooth default agent set"),
            Wait::BzPairing(d) => {
                self.call(ctx, BLUEZ, &d, BLUEZ_DEVICE, "Connect", vec![], Wait::Action(n_!("Bluetooth connection")));
            }
            Wait::Action(_) => {}
            Wait::TdProps => {
                let Some(p) = first else { return };
                let d = &mut self.date;
                d.timezone = field(p, "Timezone").and_then(text).unwrap_or_default().to_string();
                d.ntp = field(p, "NTP").and_then(boolean).unwrap_or(false);
                d.ntp_possible = field(p, "CanNTP").and_then(boolean).unwrap_or(false);
                d.synced = field(p, "NTPSynchronized").and_then(boolean).unwrap_or(false);
                self.display();
            }
            Wait::LcProps => {
                let Some(p) = first else { return };
                let read = |n: &str| field(p, n).and_then(text).unwrap_or_default().to_string();
                self.login = Login {
                    layout: layouts::login(&read("X11Layout"), &read("X11Variant"), &read("VConsoleKeymap")),
                    model: read("X11Model"),
                };
                let d = &mut self.date;
                let locale = field(p, "Locale").map(strings).unwrap_or_default();
                let read = date::language_of(&locale);
                let format = date::format_of(&locale);
                d.choice_language = date::choice_after_reading(&d.languages, &d.language, &read, d.choice_language);
                if let Some(l) = date::language_to_follow(std::mem::take(&mut d.language_applied), &read) {
                    ctx.change_language(l); // the shell follows at once (LanguageChanged redraws this page)
                    coquille_foundation::lock_screen::write_words();
                }
                d.choice_format = date::choice_after_reading(&d.languages, &d.format, &format, d.choice_format);
                d.language = read;
                d.format = format;
                d.locale = locale;
                self.display();
            }
            Wait::TdTimezones => {
                self.date.timezones = first.map(strings).unwrap_or_default();
                self.display();
            }
            Wait::Date(l) => {
                eprintln!("coquille: settings: {l} changed");
                self.date.language_applied |= l == n_!("System language");
                self.reread_date(ctx);
            }
            Wait::PpdPresent => {
                if first.and_then(boolean) == Some(true) {
                    self.get_all(ctx, power::PPD, power::PATH_PPD, power::PPD, Wait::PpdProps);
                }
            }
            Wait::PpdProps => {
                let Some(p) = first else { return };
                if let Some(a) = field(p, "ActiveProfile").and_then(text) {
                    self.power.profile = a.to_string();
                }
                if let Some(Value::Array(_, l)) = field(p, "Profiles").map(values::nu) {
                    self.power.profiles = l.iter().filter_map(|d| field(d, "Profile").and_then(text)).map(String::from).collect();
                }
            }
            Wait::Battery => {
                let Some(p) = first else { return };
                let n = |c: &str| field(p, c).and_then(values::integer_large).unwrap_or(0);
                self.power.battery = power::text_battery(
                    field(p, "IsPresent").and_then(boolean).unwrap_or(false),
                    field(p, "Percentage").and_then(values::real).unwrap_or(0.0),
                    n("State") as u32,
                    n("TimeToEmpty"),
                    n("TimeToFull"),
                );
            }
            Wait::HostProps => {
                let Some(p) = first else { return };
                let n = field(p, "StaticHostname").and_then(text).unwrap_or_default().to_string();
                // The FIELD is set only here (on a reading), never in `display`: that would erase what the user types.
                if let Some(u) = &self.ui {
                    u.set_computer_name(n.as_str().into());
                }
                self.computer_name = Some(n);
            }
            Wait::Host(l) => {
                eprintln!("coquille: settings: {l} changed");
                self.get_all(ctx, computer_name::HOSTNAME1, computer_name::PATH_HOSTNAME1, computer_name::HOSTNAME1, Wait::HostProps);
            }
            Wait::EthernetDevices => {
                self.ethernet = Some(BTreeMap::new());
                for d in first.map(strings).unwrap_or_default() {
                    self.get_all(ctx, NM, &d, NM_DEVICE, Wait::EthernetDevice(d.clone()));
                }
            }
            Wait::EthernetDevice(d) => {
                let Some((w, ip4)) = first.and_then(ethernet::read_device) else { return };
                // A Bluetooth network has no cable: its NAME is read instead (Device.Bluetooth).
                let (iface, wait) = match w.bluetooth {
                    Some(_) => (ethernet::IFACE_BLUETOOTH, Wait::EthernetBluetooth(d.clone())),
                    None => (ethernet::IFACE_WIRED, Wait::EthernetWired(d.clone())),
                };
                self.ethernet.get_or_insert_with(BTreeMap::new).insert(d.clone(), w);
                self.get_all(ctx, NM, &d, iface, wait);
                if let Some(ip4) = ip4 {
                    self.get_all(ctx, NM, &ip4, ethernet::IFACE_IP4, Wait::EthernetIp(d));
                }
            }
            Wait::EthernetWired(d) => {
                if let Some(w) = self.ethernet.as_mut().and_then(|e| e.get_mut(&d)) {
                    w.carrier = first.and_then(ethernet::read_carrier);
                }
            }
            Wait::EthernetBluetooth(d) => {
                if let Some(w) = self.ethernet.as_mut().and_then(|e| e.get_mut(&d)) {
                    w.bluetooth = Some(first.and_then(ethernet::read_bluetooth_name).unwrap_or_default());
                }
            }
            Wait::EthernetIp(d) => {
                if let Some(w) = self.ethernet.as_mut().and_then(|e| e.get_mut(&d)) {
                    w.ip = first.and_then(|p| field(p, "AddressData")).and_then(ethernet::first_address);
                }
            }
            Wait::BatteryDevices => {
                for d in first.map(strings).unwrap_or_default() {
                    if d != power::PATH_BATTERY {
                        self.get_all(ctx, UPOWER, &d, power::IFACE_DEVICE, Wait::BatteryHealth);
                    }
                }
            }
            Wait::BatteryHealth => {
                let Some(p) = first else { return };
                self.power.health = power::health_merge(
                    self.power.health,
                    field(p, "Type").and_then(integer).unwrap_or(0),
                    field(p, "PowerSupply").and_then(boolean).unwrap_or(false),
                    field(p, "Capacity").and_then(values::real).unwrap_or(0.0),
                );
            }
            Wait::OnBattery => {
                let Some(p) = first else { return };
                self.ba_ac(field(p, "OnBattery").and_then(boolean).unwrap_or(false));
            }
            Wait::Power(l) => {
                eprintln!("coquille: settings: {l} changed");
                self.get_all(ctx, power::PPD, power::PATH_PPD, power::PPD, Wait::PpdProps);
            }
            Wait::Radio(r) => {
                eprintln!("coquille: settings: {} radio switched", r.label());
                match r {
                    Radio::Wifi => self.get_all(ctx, NM, NM_PATH, NM, Wait::NmMain),
                    Radio::Bluetooth(p) => self.get_all(ctx, BLUEZ, &p.clone(), BLUEZ_ADAPTER, Wait::BzAdapter(p)),
                }
            }
            Wait::FpDevice => self.fp_device(first.and_then(text), ctx),
            Wait::FpFingers => self.fp_fingers(first.map(strings).unwrap_or_default()),
            Wait::BzAdapter(p) => {
                if let (Some(a), Some(props)) = (self.bt_adapter.as_mut().filter(|a| a.path == p), first) {
                    bluetooth::update_adapter(a, props);
                }
            }
        }
        self.display();
    }

    pub(super) fn signal(&mut self, m: &Message, ctx: &mut Context) {
        let (Some(iface), Some(member), Some(path)) = (m.interface(), m.member(), m.path()) else { return };
        let args = m.arguments();
        match (iface.as_str(), member.as_str()) {
            (PROPERTIES, "PropertiesChanged") => {
                let (Some(i), Some(p)) = (args.first().and_then(|v| v.string()), args.get(1)) else { return };
                match i {
                    NM_ACCESS_POINT => {
                        if let Some(point) = self.points.get_mut(&path) {
                            wifi::update_point(point, p);
                        }
                    }
                    NM_DEVICE if Some(&path) == self.nm_device.as_ref() => {
                        if let Some(e) = field(p, "State").and_then(integer) {
                            self.nm_state = e;
                        }
                    }
                    wifi::IFACE_WITHOUT_THREAD if Some(&path) == self.nm_device.as_ref() => {
                        if let Some(a) = field(p, "ActiveAccessPoint").and_then(text) {
                            self.nm_active = Some(a.to_string()).filter(|c| c != "/");
                        }
                    }
                    UPOWER if path == UPOWER_PATH => {
                        if let Some(b) = field(p, "OnBattery").and_then(boolean) {
                            self.ba_ac(b);
                            self.display();
                        }
                    }
                    NM if path == NM_PATH => {
                        if let Some(b) = field(p, "WirelessEnabled").and_then(boolean) {
                            self.nm_on = b;
                        }
                        if self.ui.is_some()
                            && let Some(a) = field(p, "ActiveConnections")
                        {
                            self.pn_actives(strings(a), ctx);
                        }
                    }
                    BLUEZ_DEVICE => {
                        if let Some(a) = self.bt_devices.get_mut(&path) {
                            bluetooth::update_device(a, p);
                        }
                    }
                    bluetooth::IFACE_BATTERY => {
                        if let Some(a) = self.bt_devices.get_mut(&path) {
                            bluetooth::update_battery(a, p);
                        }
                    }
                    BLUEZ_ADAPTER => {
                        if let Some(a) = self.bt_adapter.as_mut().filter(|a| a.path == path) {
                            bluetooth::update_adapter(a, p);
                        }
                    }
                    _ => return,
                }
            }
            (wifi::IFACE_WITHOUT_THREAD, "AccessPointAdded") => {
                if let Some(ap) = args.first().and_then(|v| v.string()) {
                    self.get_all(ctx, NM, ap, NM_ACCESS_POINT, Wait::NmPoint(ap.to_string()));
                }
                return;
            }
            (wifi::IFACE_WITHOUT_THREAD, "AccessPointRemoved") => {
                if let Some(ap) = args.first().and_then(|v| v.string()) {
                    self.points.remove(ap);
                }
            }
            (NM_SETTINGS, "NewConnection") => {
                if let Some(c) = args.first().and_then(|v| v.string()) {
                    self.call(ctx, NM, c, NM_CONNECTION, "GetSettings", vec![], Wait::NmConnection(c.to_string()));
                }
                return;
            }
            (NM_SETTINGS, "ConnectionRemoved") => {
                if let Some(c) = args.first().and_then(|v| v.string()) {
                    self.pn.vpns.remove(c);
                    self.pc_forgot(c);
                    if let Some(ssid) = self.ssid_connection.remove(c) {
                        self.known.remove(&ssid);
                    }
                }
            }
            // VPN modified (« always on »): read again. Active connection changing state: followed while the window is open.
            (NM_CONNECTION, "Updated") if self.pn.vpns.contains_key(&path) => {
                self.call(ctx, NM, &path, NM_CONNECTION, "GetSettings", vec![], Wait::NmConnection(path.clone()));
                return;
            }
            (NM_ACTIVE, "StateChanged") => {
                if let Some(e) = args.first().and_then(integer) {
                    self.pn_active(path, None, Some(e));
                }
            }
            (OBJECT_MANAGER, "InterfacesAdded") => {
                let (Some(o), Some(ifaces)) = (args.first().and_then(|v| v.string()), args.get(1)) else { return };
                if let Some(p) = field(ifaces, BLUEZ_DEVICE) {
                    let mut a = bluetooth::Device::default();
                    bluetooth::update_device(&mut a, p);
                    self.bt_devices.insert(o.to_string(), a);
                }
                // Battery1 arrives with its device, or later on the same path (device connected afterwards).
                if let Some(p) = field(ifaces, bluetooth::IFACE_BATTERY)
                    && let Some(a) = self.bt_devices.get_mut(o)
                {
                    bluetooth::update_battery(a, p);
                }
                if let Some(p) = field(ifaces, BLUEZ_ADAPTER)
                    && bluetooth::adapter_preferred(self.bt_adapter.as_ref().map(|a| a.path.as_str()), o)
                {
                    let mut a = bluetooth::Adapter { path: o.to_string(), ..Default::default() };
                    bluetooth::update_adapter(&mut a, p);
                    self.bt_adapter = Some(a);
                }
            }
            (OBJECT_MANAGER, "InterfacesRemoved") => {
                if let Some(o) = args.first().and_then(|v| v.string()) {
                    let gone = args.get(1).map(strings).unwrap_or_default();
                    // Only the battery gone (device disconnected) ⇒ the device stays listed, its level forgotten.
                    if bluetooth::interfaces_removed(&mut self.bt_devices, o, &gone) && self.bt_adapter.as_ref().is_some_and(|a| a.path == o) {
                        self.bt_adapter = None;
                    }
                }
            }
            (DBUS, "NameOwnerChanged") => {
                // NetworkManager or BlueZ (re)started: its agents and its state are to redo (it forgot everything).
                let name = args.first().and_then(|v| v.string()).unwrap_or("");
                let new = args.get(2).and_then(|v| v.string()).unwrap_or("");
                match (name, new.is_empty()) {
                    (NM, false) => {
                        self.nm_forget();
                        self.initialize_nm(ctx);
                    }
                    (BLUEZ, false) => self.initialize_bluez(ctx),
                    (BLUEZ, true) => {
                        self.bt_adapter = None;
                        self.bt_devices.clear();
                    }
                    (NM, true) => self.nm_forget(),
                    _ => return,
                }
            }
            _ => return,
        }
        self.display();
    }
}
