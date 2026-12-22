//! NAMES OF THE SYSTEM, ONE COPY: D-Bus services, interfaces, objects and errors, schemas and kernel files that more
//! than one file of the shell names. A piece never writes such a name again: it imports it from here (guard
//! `pieces::a_system_name_is_written_once`, 22/12/2026: `org.freedesktop.DBus.Properties` was written in 8 files).
//! A name ONE file uses stays in that file.

pub const DBUS: &str = "org.freedesktop.DBus";
pub const DBUS_PATH: &str = "/org/freedesktop/DBus";
pub const PROPERTIES: &str = "org.freedesktop.DBus.Properties";
pub const OBJECT_MANAGER: &str = "org.freedesktop.DBus.ObjectManager";
pub const INTROSPECTABLE: &str = "org.freedesktop.DBus.Introspectable";
pub const ERROR_INVALID_ARGS: &str = "org.freedesktop.DBus.Error.InvalidArgs";
pub const ERROR_UNKNOWN_METHOD: &str = "org.freedesktop.DBus.Error.UnknownMethod";
pub const ERROR_UNKNOWN_OBJECT: &str = "org.freedesktop.DBus.Error.UnknownObject";
pub const ERROR_UNKNOWN_PROPERTY: &str = "org.freedesktop.DBus.Error.UnknownProperty";
pub const NM: &str = "org.freedesktop.NetworkManager";
pub const NM_PATH: &str = "/org/freedesktop/NetworkManager";
pub const NM_ACCESS_POINT: &str = "org.freedesktop.NetworkManager.AccessPoint";
pub const NM_ACTIVE: &str = "org.freedesktop.NetworkManager.Connection.Active";
pub const NM_DEVICE: &str = "org.freedesktop.NetworkManager.Device";
pub const NM_SETTINGS: &str = "org.freedesktop.NetworkManager.Settings";
pub const NM_CONNECTION: &str = "org.freedesktop.NetworkManager.Settings.Connection";
pub const BLUEZ: &str = "org.bluez";
pub const BLUEZ_PATH: &str = "/org/bluez";
pub const BLUEZ_AGENTS: &str = "org.bluez.AgentManager1";
pub const BLUEZ_ADAPTER: &str = "org.bluez.Adapter1";
pub const BLUEZ_DEVICE: &str = "org.bluez.Device1";
pub const UPOWER: &str = "org.freedesktop.UPower";
pub const UPOWER_PATH: &str = "/org/freedesktop/UPower";
pub const SYSTEMD: &str = "org.freedesktop.systemd1";
pub const SYSTEMD_PATH: &str = "/org/freedesktop/systemd1";
pub const SYSTEMD_MANAGER: &str = "org.freedesktop.systemd1.Manager";
pub const NOTIFICATIONS: &str = "org.freedesktop.Notifications";
pub const NOTIFICATIONS_PATH: &str = "/org/freedesktop/Notifications";
pub const A11Y_BUS: &str = "org.a11y.Bus";
pub const A11Y_BUS_PATH: &str = "/org/a11y/bus";
pub const COQUILLE: &str = "fr.coquille.Coquille";
pub const SETTINGS_PATH: &str = "/fr/coquille/Reglages";
pub const LOUPE: &str = "org.gnome.Loupe";
pub const GNOME_INTERFACE: &str = "org.gnome.desktop.interface";
pub const SMAPS_ROLLUP: &str = "/proc/self/smaps_rollup";

/// Match rule « tell me when `name` starts, stops or restarts » (the D-Bus daemon's own signal).
pub fn owner_rule(name: &str) -> String {
    format!("type='signal',sender='{DBUS}',interface='{DBUS}',member='NameOwnerChanged',arg0='{name}'")
}

#[cfg(test)]
mod tests {
    #[test]
    fn a_service_is_followed_by_its_owner() {
        assert_eq!(
            super::owner_rule("org.bluez"),
            "type='signal',sender='org.freedesktop.DBus',interface='org.freedesktop.DBus',member='NameOwnerChanged',arg0='org.bluez'"
        );
    }
}
