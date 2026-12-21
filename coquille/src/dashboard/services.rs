//! « Services » section (Services tab of Windows' Task Manager): the systemd services of the SYSTEM and
//! of the SESSION, through D-Bus `org.freedesktop.systemd1` (doc « org.freedesktop.systemd1(5) »); never `systemctl`.
//! List = `ListUnits` (state) + `ListUnitFiles` (at startup) on each bus; act = `StartUnit`/`StopUnit`/
//! `RestartUnit` (mode "replace"), `EnableUnitFiles`/`DisableUnitFiles` then `Reload`. On the system bus, polkit
//! decides (the shell's password window (password piece) if the rule requires it). Read on ENTERING the section and after
//! each action, never every second. PURE except the calls, made by the piece.

use coquille_foundation::tr;
use std::collections::HashMap;

use crate::bus::dbus::Value;

pub const DEST: &str = "org.freedesktop.systemd1";
pub const PATH: &str = "/org/freedesktop/systemd1";
pub const IFACE: &str = "org.freedesktop.systemd1.Manager";

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub enum Place {
    #[default]
    System,
    Session,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Service {
    pub place: Place,
    /// `NetworkManager.service`: the key with `place`.
    pub unit: String,
    pub description: String,
    /// `active`, `inactive`, `failed`, `activating`... (ActiveState)
    pub active: String,
    /// `running`, `exited`, `dead`... (SubState)
    pub sub_state: String,
    /// `enabled`, `disabled`, `static`, `masked`... (UnitFileState); empty = unknown.
    pub startup: String,
}

impl Service {
    /// Display order: failed first (to see at once), then running, then the rest; then by name.
    fn rank(&self) -> u8 {
        match self.active.as_str() {
            "failed" => 0,
            "active" | "activating" | "reloading" | "deactivating" => 1,
            _ => 2,
        }
    }
    pub fn state_text(&self) -> &'static str {
        match (self.active.as_str(), self.sub_state.as_str()) {
            ("failed", _) => tr!("Failed"),
            ("active", "running") => tr!("Running"),
            ("active", _) => tr!("Exited (active)"),
            ("activating", _) => tr!("Starting…"),
            ("deactivating", _) => tr!("Stopping…"),
            _ => tr!("Stopped"),
        }
    }
    pub fn startup_text(&self) -> &'static str {
        match self.startup.as_str() {
            "enabled" | "enabled-runtime" | "linked" | "linked-runtime" | "alias" => tr!("Automatic"),
            "static" | "indirect" | "generated" | "transient" => tr!("On demand"),
            "masked" | "masked-runtime" => tr!("Blocked"),
            "disabled" => "Manuel",
            _ => "—",
        }
    }
    /// The « at startup » switch only makes sense for enabled/disabled (static, masked: no switch).
    pub fn toggleable(&self) -> bool {
        matches!(self.startup.as_str(), "enabled" | "disabled")
    }
    pub fn in_progress(&self) -> bool {
        self.rank() == 1
    }
}

fn text(v: Option<&Value>) -> String {
    match v {
        Some(Value::Str(s)) | Some(Value::Path(s)) => s.clone(),
        _ => String::new(),
    }
}

/// Answer of `ListUnits` (`a(ssssssouso)`) ⇒ services only (`.service`), loaded. PURE.
pub fn from_list_units(place: Place, args: &[Value]) -> Vec<Service> {
    let Some(Value::Array(_, v)) = args.first() else { return vec![] };
    v.iter()
        .filter_map(|e| {
            let Value::Struct(c) = e else { return None };
            let unit = text(c.first());
            (unit.ends_with(".service") && text(c.get(2)) != "not-found").then(|| Service {
                place,
                unit,
                description: text(c.get(1)),
                active: text(c.get(3)),
                sub_state: text(c.get(4)),
                startup: String::new(),
            })
        })
        .collect()
}

/// Answer of `ListUnitFiles` (`a(ss)`: path, state) ⇒ file name ⇒ state. PURE.
pub fn from_list_unit_files(args: &[Value]) -> HashMap<String, String> {
    let Some(Value::Array(_, v)) = args.first() else { return HashMap::new() };
    v.iter()
        .filter_map(|e| {
            let Value::Struct(c) = e else { return None };
            let path = text(c.first());
            let name = path.rsplit('/').next()?.to_string();
            name.ends_with(".service").then(|| (name, text(c.get(1))))
        })
        .collect()
}

/// Merge of a bus's two lists: the enabled but unloaded files (service never started) are added,
/// stopped; the templates `nom@.service` stay left out (they are not services that start as they are). PURE.
pub fn merge(place: Place, mut units: Vec<Service>, files: &HashMap<String, String>) -> Vec<Service> {
    for s in units.iter_mut() {
        if let Some(e) = files.get(&s.unit) {
            s.startup = e.clone();
        } else if let Some((base, _)) = s.unit.split_once('@') {
            // Instance `name@x.service`: the state is the template's `nom@.service`.
            if let Some(e) = files.get(&format!("{base}@.service")) {
                s.startup = e.clone();
            }
        }
    }
    let seen: std::collections::HashSet<String> = units.iter().map(|s| s.unit.clone()).collect();
    for (name, state) in files {
        if !seen.contains(name) && !name.contains("@.") {
            units.push(Service { place, unit: name.clone(), active: "inactive".into(), sub_state: "dead".into(), startup: state.clone(), ..Default::default() });
        }
    }
    units
}

/// Sorts: failed, running, rest; then place (system first) and name. PURE.
pub fn sort_by(v: &mut [Service]) {
    v.sort_by(|a, b| a.rank().cmp(&b.rank()).then((a.place == Place::Session).cmp(&(b.place == Place::Session))).then_with(|| a.unit.to_lowercase().cmp(&b.unit.to_lowercase())));
}

/// Search filter (name or description, case ignored). PURE.
pub fn correspond(s: &Service, search: &str) -> bool {
    let r = search.trim().to_lowercase();
    r.is_empty() || s.unit.to_lowercase().contains(&r) || s.description.to_lowercase().contains(&r)
}

/// Action asked on a service.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Action {
    Start,
    Stop,
    Restart,
    Activate,
    Disable,
}

/// D-Bus method and arguments of an action (doc org.freedesktop.systemd1(5)). PURE.
pub fn call(a: Action, unit: &str) -> (&'static str, Vec<Value>) {
    let name = Value::Str(unit.to_string());
    let files = Value::Array("s".into(), vec![name.clone()]);
    match a {
        Action::Start => ("StartUnit", vec![name, Value::Str("replace".into())]),
        Action::Stop => ("StopUnit", vec![name, Value::Str("replace".into())]),
        Action::Restart => ("RestartUnit", vec![name, Value::Str("replace".into())]),
        // runtime = false (permanent), force = false (does not replace another's existing link).
        Action::Activate => ("EnableUnitFiles", vec![files, Value::Boolean(false), Value::Boolean(false)]),
        Action::Disable => ("DisableUnitFiles", vec![files, Value::Boolean(false)]),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn unit(n: &str, d: &str, load: &str, a: &str, s: &str) -> Value {
        let c = |x: &str| Value::Str(x.into());
        Value::Struct(vec![c(n), c(d), c(load), c(a), c(s), c(""), Value::Path("/x".into()), Value::U32(0), c(""), Value::Path("/".into())])
    }

    #[test]
    fn merged_and_sorted_list() {
        let units = vec![Value::Array(
            "(ssssssouso)".into(),
            vec![
                unit("NetworkManager.service", "Network Manager", "loaded", "active", "running"),
                unit("cups.service", "CUPS", "loaded", "failed", "failed"),
                unit("ghost.service", "absent", "not-found", "inactive", "dead"),
                unit("dev-sda.device", "disque", "loaded", "active", "plugged"),
                unit("getty@tty1.service", "Getty tty1", "loaded", "active", "running"),
            ],
        )];
        let f = |p: &str, e: &str| Value::Struct(vec![Value::Str(p.into()), Value::Str(e.into())]);
        let files = vec![Value::Array(
            "(ss)".into(),
            vec![
                f("/usr/lib/systemd/system/NetworkManager.service", "enabled"),
                f("/usr/lib/systemd/system/cups.service", "disabled"),
                f("/usr/lib/systemd/system/getty@.service", "enabled"),
                f("/usr/lib/systemd/system/sshd.service", "enabled"),
                f("/usr/lib/systemd/system/modele@.service", "static"),
            ],
        )];
        let mut v = merge(Place::System, from_list_units(Place::System, &units), &from_list_unit_files(&files));
        sort_by(&mut v);
        let names: Vec<&str> = v.iter().map(|s| s.unit.as_str()).collect();
        assert_eq!(names, ["cups.service", "getty@tty1.service", "NetworkManager.service", "sshd.service"], "failed first; .device, not-found and templates left out");
        assert_eq!((v[0].state_text(), v[0].startup_text()), ("Failed", "Manuel"));
        assert_eq!(v[1].startup_text(), "Automatic", "instance: the template's state");
        assert_eq!((v[3].state_text(), v[3].startup_text()), ("Stopped", "Automatic"), "enabled never loaded: listed, stopped");
        assert!(v[2].toggleable() && v[2].in_progress());
        assert!(correspond(&v[2], "network") && correspond(&v[2], "") && !correspond(&v[2], "bluetooth"));
    }

    #[test]
    fn calls_follow_systemd_contract() {
        let (m, a) = call(Action::Restart, "x.service");
        assert_eq!((m, a.len()), ("RestartUnit", 2));
        let (m, a) = call(Action::Activate, "x.service");
        assert_eq!(m, "EnableUnitFiles");
        assert_eq!(a.iter().map(Value::signature).collect::<String>(), "asbb");
        let (m, a) = call(Action::Disable, "x.service");
        assert_eq!((m, a.iter().map(Value::signature).collect::<String>()), ("DisableUnitFiles", "asb".into()));
        let s = Service { startup: "static".into(), ..Default::default() };
        assert!(!s.toggleable(), "static: no switch");
    }
}
