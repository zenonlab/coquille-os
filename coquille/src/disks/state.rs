//! PURE model (tested) of the removable disks seen by UDisks2 (documented API: `org.freedesktop.UDisks2.Block`,
//! `.Filesystem`, `.Drive`, `org.freedesktop.DBus.ObjectManager`). No I/O: the piece (`mod.rs`) sends the calls.
//!
//! 🛑 AUTOMATIC MOUNT RULE (`a_mount`): a volume mounts by itself ONLY if UDisks says it is made for that
//! (`HintAuto` true), neither hidden (`HintIgnore`) nor system (`HintSystem`), carries a file system and is not already
//! mounted. ⚠️ NEVER widen it (e.g. « any file system »): the internal partitions (Windows on C:, Arch on
//! E:) would be mounted and exposed. It is GNOME's criterion (« should be automatically started »).
//! ⚠️ Declared gap with udiskie (which mounted any external volume): a key in ext2/3/4 is NOT mounted by itself, because
//! e2fsprogs' `64-ext4.rules` sets `UDISKS_AUTO=0` (the distribution's security choice, measured in the VM on 28/11);
//! Thunar opens it with a click. FAT, exFAT, NTFS keys are mounted by themselves.
//! 🛑 ONE attempt per appearance (`attempted`): a volume unmounted by the user (Thunar) is NEVER mounted again
//! behind their back; a failure is never replayed in a loop. The attempt is forgotten when the volume disappears.

use coquille_foundation::tr;
use std::collections::{BTreeMap, BTreeSet};

use crate::bus::Value;
use crate::bus::values::{boolean, field, inputs, nu, strings, text};

pub const UDISKS: &str = "org.freedesktop.UDisks2";
/// Path of UDisks' ObjectManager (its InterfacesAdded/Removed signals carry THIS path).
pub const ROOT: &str = "/org/freedesktop/UDisks2";
pub const IFACE_BLOC: &str = "org.freedesktop.UDisks2.Block";
pub const IFACE_FS: &str = "org.freedesktop.UDisks2.Filesystem";
pub const IFACE_READER: &str = "org.freedesktop.UDisks2.Drive";
/// A disk's own health (SMART), read by UDisks when it starts then every 10 minutes: no program of ours, no polling.
pub const IFACE_ATA: &str = "org.freedesktop.UDisks2.Drive.Ata";
pub const IFACE_NVME: &str = "org.freedesktop.UDisks2.NVMe.Controller";
/// NVMe warnings that do NOT announce a dying disk (UDisks' documented values): a hot disk cools down.
const NVME_PASSING: [&str; 1] = ["temperature"];

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Volume {
    /// `Drive` object (« / » = none: loop image).
    pub reader: String,
    pub auto: bool,
    pub ignore: bool,
    pub system: bool,
    /// Porte l'interface `Filesystem` (montable).
    pub fs: bool,
    pub points: Vec<String>,
    pub label: String,
    pub peripheral: String,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Reader {
    pub turn_off: bool,
    pub ejectable: bool,
    pub model: String,
    /// The disk itself says it is about to fail.
    pub failing: bool,
    /// Already told to the user (once per session of the shell).
    pub told: bool,
}

/// Mount by itself? (see the RULE at the top of the file)
pub fn a_mount(v: &Volume) -> bool {
    v.fs && v.auto && !v.ignore && !v.system && v.points.is_empty()
}

/// Paths of an `aay` (mount points, NUL-terminated bytes).
pub fn paths_bytes(v: &Value) -> Vec<String> {
    match nu(v) {
        Value::Array(_, l) => l.iter().filter_map(bytes_text).filter(|s| !s.is_empty()).collect(),
        _ => vec![],
    }
}

fn bytes_text(v: &Value) -> Option<String> {
    match nu(v) {
        Value::Bytes(o) => Some(String::from_utf8_lossy(o.split(|b| *b == 0).next().unwrap_or_default()).into_owned()),
        _ => None,
    }
}

#[derive(Debug, Default)]
pub struct State {
    pub volumes: BTreeMap<String, Volume>,
    pub readers: BTreeMap<String, Reader>,
    /// Volumes already tried since their appearance (one mount attempt per appearance).
    pub attempted: BTreeSet<String>,
}

impl State {
    /// Interfaces of an object (`a{sa{sv}}` of GetManagedObjects or InterfacesAdded) merged into the state.
    pub fn add(&mut self, path: &str, ifaces: &Value) {
        for (iface, props) in inputs(ifaces) {
            self.properties(path, iface, props);
            if iface == IFACE_FS {
                self.volumes.entry(path.to_string()).or_default().fs = true;
            }
        }
    }

    /// Properties of ONE interface (`a{sv}`): addition or `PropertiesChanged`.
    pub fn properties(&mut self, path: &str, iface: &str, props: &Value) {
        match iface {
            IFACE_BLOC => {
                let v = self.volumes.entry(path.to_string()).or_default();
                for (k, x) in inputs(props) {
                    match k {
                        "Drive" => v.reader = text(x).unwrap_or("/").to_string(),
                        "HintAuto" => v.auto = boolean(x).unwrap_or(false),
                        "HintIgnore" => v.ignore = boolean(x).unwrap_or(true),
                        "HintSystem" => v.system = boolean(x).unwrap_or(true),
                        "IdLabel" => v.label = text(x).unwrap_or_default().to_string(),
                        "PreferredDevice" | "Device" if v.peripheral.is_empty() || k == "PreferredDevice" => {
                            v.peripheral = bytes_text(x).unwrap_or_default()
                        }
                        _ => {}
                    }
                }
            }
            IFACE_FS => {
                let v = self.volumes.entry(path.to_string()).or_default();
                v.fs = true;
                if let Some(p) = field(props, "MountPoints") {
                    v.points = paths_bytes(p);
                }
            }
            IFACE_READER => {
                let l = self.readers.entry(path.to_string()).or_default();
                for (k, x) in inputs(props) {
                    match k {
                        "CanPowerOff" => l.turn_off = boolean(x).unwrap_or(false),
                        "Ejectable" => l.ejectable = boolean(x).unwrap_or(false),
                        "Model" => l.model = text(x).unwrap_or_default().trim().to_string(),
                        _ => {}
                    }
                }
            }
            IFACE_ATA => {
                if let Some(b) = field(props, "SmartFailing").and_then(boolean) {
                    self.readers.entry(path.to_string()).or_default().failing = b;
                }
            }
            IFACE_NVME => {
                if let Some(w) = field(props, "SmartCriticalWarning") {
                    let dying = strings(w).iter().any(|x| !NVME_PASSING.contains(&x.as_str()));
                    self.readers.entry(path.to_string()).or_default().failing = dying;
                }
            }
            _ => {}
        }
    }

    /// Disks that say they are about to fail and were not told yet: their names (told once).
    pub fn take_failing(&mut self) -> Vec<String> {
        self.readers
            .iter_mut()
            .filter(|(_, r)| r.failing && !r.told)
            .map(|(path, r)| {
                r.told = true;
                if r.model.is_empty() { path.rsplit('/').next().unwrap_or_default().to_string() } else { r.model.clone() }
            })
            .collect()
    }

    /// `InterfacesRemoved`: the removed volume (if it loses its `Block` interface), to say « removed without ejecting ».
    pub fn remove(&mut self, path: &str, ifaces: &[String]) -> Option<Volume> {
        if ifaces.iter().any(|i| i == IFACE_READER) {
            self.readers.remove(path);
        }
        if ifaces.iter().any(|i| i == IFACE_BLOC) {
            self.attempted.remove(path);
            return self.volumes.remove(path);
        }
        if ifaces.iter().any(|i| i == IFACE_FS)
            && let Some(v) = self.volumes.get_mut(path)
        {
            v.fs = false;
            v.points.clear();
        }
        None
    }

    /// Volumes to mount NOW (marked as tried: only once per appearance).
    pub fn take_a_mount(&mut self) -> Vec<String> {
        let l: Vec<String> = self.volumes.iter().filter(|(c, v)| a_mount(v) && !self.attempted.contains(*c)).map(|(c, _)| c.clone()).collect();
        self.attempted.extend(l.iter().cloned());
        l
    }

    /// Name shown to the user: label, otherwise the drive's model, otherwise the device file.
    pub fn name(&self, path: &str) -> String {
        let Some(v) = self.volumes.get(path) else { return tr!("stick").into() };
        if !v.label.is_empty() {
            return v.label.clone();
        }
        match self.readers.get(&v.reader) {
            Some(l) if !l.model.is_empty() => l.model.clone(),
            _ => v.peripheral.trim_start_matches("/dev/").to_string(),
        }
    }

    /// MOUNTED volumes of the same drive as `path` (a key with two partitions is ejected whole). Without a drive
    /// (« / », loop image): the volume alone.
    pub fn mounted_from_the_same_drive(&self, path: &str) -> Vec<String> {
        let Some(v) = self.volumes.get(path) else { return vec![] };
        if v.reader.is_empty() || v.reader == "/" {
            return if v.points.is_empty() { vec![] } else { vec![path.to_string()] };
        }
        self.volumes.iter().filter(|(_, x)| x.reader == v.reader && !x.points.is_empty()).map(|(c, _)| c.clone()).collect()
    }

    /// Mounted removable volumes (for `Ouvrir disques ejecter`: eject everything).
    pub fn removable_mounted(&self) -> Vec<String> {
        self.volumes.iter().filter(|(_, v)| v.auto && !v.system && !v.points.is_empty()).map(|(c, _)| c.clone()).collect()
    }
}

/// Sentence in the user's language for an UDisks error (the technical name goes to the journal, never to the screen).
pub fn phrase_error(name: &str) -> &'static str {
    match name {
        "org.freedesktop.UDisks2.Error.DeviceBusy" => tr!("A file on the stick is still open: close it, then eject again."),
        "org.freedesktop.UDisks2.Error.NotAuthorized" | "org.freedesktop.UDisks2.Error.NotAuthorizedCanObtain" => {
            tr!("Access refused by the system.")
        }
        "org.freedesktop.UDisks2.Error.NotAuthorizedDismissed" => tr!("Password cancelled."),
        "org.freedesktop.UDisks2.Error.AlreadyMounted" => tr!("The stick is already open."),
        "org.freedesktop.DBus.Error.ServiceUnknown" | "org.freedesktop.DBus.Error.NameHasNoOwner" => {
            tr!("The disk service (udisks2) is not responding.")
        }
        _ => tr!("The system refused the operation."),
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;
    use crate::bus::values::dict_sv;

    pub fn bytes(s: &str) -> Value {
        let mut o = s.as_bytes().to_vec();
        o.push(0);
        Value::Bytes(o)
    }

    fn ifaces(l: Vec<(&str, Value)>) -> Value {
        Value::Dict("s".into(), "a{sv}".into(), l.into_iter().map(|(k, v)| (Value::Str(k.into()), v)).collect())
    }

    /// A USB key as UDisks describes it (InterfacesAdded).
    pub fn key(auto: bool, system: bool, mounted: Option<&str>) -> Value {
        let points = Value::Array("ay".into(), mounted.map(bytes).into_iter().collect());
        ifaces(vec![
            (
                IFACE_BLOC,
                dict_sv(vec![
                    ("Drive", Value::Path("/org/freedesktop/UDisks2/drives/Cle".into())),
                    ("HintAuto", Value::Boolean(auto)),
                    ("HintIgnore", Value::Boolean(false)),
                    ("HintSystem", Value::Boolean(system)),
                    ("IdLabel", Value::Str("PHOTOS".into())),
                    ("Device", bytes("/dev/sdb1")),
                ]),
            ),
            (IFACE_FS, dict_sv(vec![("MountPoints", points)])),
        ])
    }

    const B: &str = "/org/freedesktop/UDisks2/block_devices/sdb1";

    #[test]
    fn removable_stick_mounted_once() {
        let mut e = State::default();
        e.add(B, &key(true, false, None));
        assert_eq!(e.take_a_mount(), [B]);
        assert!(e.take_a_mount().is_empty(), "one attempt per appearance");
        // Unmounted by the user: never mounted again behind their back.
        e.properties(B, IFACE_FS, &dict_sv(vec![("MountPoints", Value::Array("ay".into(), vec![]))]));
        assert!(e.take_a_mount().is_empty());
        // Removed then plugged again: new appearance, new attempt.
        e.remove(B, &[IFACE_BLOC.into(), IFACE_FS.into()]);
        e.add(B, &key(true, false, None));
        assert_eq!(e.take_a_mount(), [B]);
    }

    #[test]
    fn internal_or_hidden_partition_never_mounted() {
        for (auto, system) in [(false, false), (true, true), (false, true)] {
            let mut e = State::default();
            e.add(B, &key(auto, system, None));
            assert!(e.take_a_mount().is_empty(), "auto={auto} systeme={system}");
        }
        let mut v = Volume { fs: true, auto: true, ignore: true, ..Default::default() };
        assert!(!a_mount(&v));
        v.ignore = false;
        assert!(a_mount(&v));
        v.fs = false;
        assert!(!a_mount(&v), "without a file system: nothing to mount");
    }

    #[test]
    fn already_mounted_and_points_read() {
        let mut e = State::default();
        e.add(B, &key(true, false, Some("/run/media/arch/PHOTOS")));
        assert!(e.take_a_mount().is_empty());
        assert_eq!(e.volumes[B].points, ["/run/media/arch/PHOTOS"]);
        assert_eq!(e.name(B), "PHOTOS");
        assert_eq!(e.removable_mounted(), [B]);
        assert_eq!(e.mounted_from_the_same_drive(B), [B]);
        let v = e.remove(B, &[IFACE_BLOC.into()]).expect("volume removed");
        assert!(!v.points.is_empty(), "removed while mounted: the piece says it");
    }

    #[test]
    fn two_partitions_ejected_together_and_fallback_name() {
        let mut e = State::default();
        let b2 = "/org/freedesktop/UDisks2/block_devices/sdb2";
        e.add(B, &key(true, false, Some("/run/media/arch/A")));
        e.add(b2, &key(true, false, Some("/run/media/arch/B")));
        assert_eq!(e.mounted_from_the_same_drive(B), [B, b2]);
        e.volumes.get_mut(B).unwrap().label.clear();
        assert_eq!(e.name(B), "sdb1");
        e.properties("/org/freedesktop/UDisks2/drives/Cle", IFACE_READER, &dict_sv(vec![("Model", Value::Str(" Cruzer ".into())), ("CanPowerOff", Value::Boolean(true))]));
        assert_eq!(e.name(B), "Cruzer");
        assert!(e.readers["/org/freedesktop/UDisks2/drives/Cle"].turn_off);
        assert_eq!(e.name("/inconnu"), "stick");
    }

    #[test]
    fn a_dying_disk_is_told_once_a_hot_one_never() {
        let list = |l: &[&str]| Value::Array("s".into(), l.iter().map(|s| Value::Str((*s).into())).collect());
        let (ssd, disk) = ("/org/freedesktop/UDisks2/drives/Ssd", "/org/freedesktop/UDisks2/drives/Disk_1");
        let mut e = State::default();
        e.properties(ssd, IFACE_READER, &dict_sv(vec![("Model", Value::Str("Fast SSD".into()))]));
        e.properties(ssd, IFACE_NVME, &dict_sv(vec![("SmartCriticalWarning", list(&[]))]));
        e.properties(disk, IFACE_ATA, &dict_sv(vec![("SmartFailing", Value::Boolean(false))]));
        assert!(e.take_failing().is_empty(), "healthy disks");
        e.properties(ssd, IFACE_NVME, &dict_sv(vec![("SmartCriticalWarning", list(&["temperature"]))]));
        assert!(e.take_failing().is_empty(), "a hot disk is not a dying one");
        e.properties(ssd, IFACE_NVME, &dict_sv(vec![("SmartCriticalWarning", list(&["temperature", "spare"]))]));
        assert_eq!(e.take_failing(), ["Fast SSD"]);
        e.properties(ssd, IFACE_NVME, &dict_sv(vec![("SmartUpdated", Value::Boolean(true))]));
        assert!(e.take_failing().is_empty(), "told once");
        e.properties(disk, IFACE_ATA, &dict_sv(vec![("SmartFailing", Value::Boolean(true))]));
        assert_eq!(e.take_failing(), ["Disk_1"], "no model: the name UDisks gives");
    }

    #[test]
    fn errors_said_translated() {
        assert!(phrase_error("org.freedesktop.UDisks2.Error.DeviceBusy").contains("open"));
        assert!(!phrase_error("org.x.Inconnue").contains("org."));
    }
}
