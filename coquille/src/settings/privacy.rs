//! Settings > Privacy (PURE, tested): permissions given to applications by the PORTALS (xdg-desktop-portal's
//! permission store) and applications listening to the microphone or filming RIGHT NOW (`pw::mixer`).
//!
//! Contract read on 30/11/2026: official doc `org.freedesktop.impl.portal.PermissionStore` (v2: `List(s) -> as`,
//! `Lookup(ss) -> (a{sas}, v)`, `DeletePermission(sss)`, signal `Changed`); table and id names in
//! xdg-desktop-portal 1.18.4's source code (`src/*.c`, `#define PERMISSION_TABLE`). A table's ids
//! are READ through `List` (never guessed), except their label.
//! 🛑 A native application (outside a sandbox) has no application id: the store files it under ""; it goes
//! through a portal only if it wants to. The WHO LISTENS / WHO FILMS check therefore comes from PipeWire, which everything goes through.

use coquille_foundation::{n_, tr};
use crate::bus::Value;

pub const STORE: &str = "org.freedesktop.impl.portal.PermissionStore";
pub const PATH: &str = "/org/freedesktop/impl/portal/PermissionStore";

/// Store tables shown (CLOSED list, display order) and their label when the id says nothing more.
pub const TABLES: [(&str, &str); 7] = [
    ("devices", n_!("Device")),
    ("screencast", n_!("Screen sharing")),
    ("screenshot", n_!("Screenshots")),
    ("location", n_!("Location")),
    ("background", n_!("Background work")),
    ("notifications", n_!("Notifications")),
    ("wallpaper", n_!("Wallpaper")),
];

/// A permission kept by the store: (table, id, application) = the key of `DeletePermission`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Authorization {
    pub table: String,
    pub id: String,
    pub app: String,
    pub values: Vec<String>,
}

impl Authorization {
    /// What is allowed, said for the user.
    pub fn what(&self) -> String {
        match (self.table.as_str(), self.id.as_str()) {
            ("devices", "camera") => tr!("Camera").into(),
            ("devices", "microphone") => tr!("Microphone").into(),
            ("devices", "speakers") => tr!("Speakers").into(),
            (t, _) => TABLES.iter().find(|(n, _)| *n == t).map(|(_, l)| crate::i18n::translate(*l).to_string()).unwrap_or_else(|| t.to_string()),
        }
    }

    /// Kept state. Position: the first value is the PRECISION (`NONE` = refused); screen sharing: a remembered
    /// screen choice (replayed without asking); elsewhere `yes` / `no` / `ask`.
    pub fn state(&self) -> &'static str {
        let v = self.values.first().map(String::as_str).unwrap_or("");
        match self.table.as_str() {
            "location" if v == "NONE" => tr!("Refused"),
            "location" => tr!("Allowed"),
            "screencast" => tr!("Choice remembered"),
            _ => match v {
                "yes" => tr!("Allowed"),
                "no" => tr!("Refused"),
                "ask" => tr!("Ask every time"),
                _ => tr!("Unknown"),
            },
        }
    }
}

/// Shown name of a store application: "" = system applications (outside a sandbox); otherwise the name of its `.desktop`
/// (`<id>.desktop`), failing that the id itself.
pub fn name_app(id: &str, names: &[(String, String)]) -> String {
    if id.is_empty() {
        return tr!("System apps").into();
    }
    let file = format!("{id}.desktop");
    names.iter().find(|(i, _)| *i == file).map(|(_, n)| n.clone()).unwrap_or_else(|| id.to_string())
}

/// Answer of `List(table)`: the ids (`as`).
pub fn read_list(args: &[Value]) -> Vec<String> {
    match args.first() {
        Some(Value::Array(_, v)) => v.iter().filter_map(|x| x.string().map(String::from)).collect(),
        _ => Vec::new(),
    }
}

/// Answer of `Lookup(table, id)`: `a{sas}` (application ⇒ values), the `v` data is ignored.
pub fn read_lookup(table: &str, id: &str, args: &[Value]) -> Vec<Authorization> {
    let Some(Value::Dict(_, _, inputs)) = args.first() else { return Vec::new() };
    inputs
        .iter()
        .filter_map(|(k, v)| {
            let app = k.string()?.to_string();
            let values = match v {
                Value::Array(_, l) => l.iter().filter_map(|x| x.string().map(String::from)).collect(),
                _ => Vec::new(),
            };
            Some(Authorization { table: table.into(), id: id.into(), app, values })
        })
        .collect()
}

/// Stable display order: by table (order of `TABLES`), then application, then id.
pub fn sort_by(v: &mut [Authorization]) {
    let rank = |t: &str| TABLES.iter().position(|(n, _)| *n == t).unwrap_or(TABLES.len());
    v.sort_by(|a, b| rank(&a.table).cmp(&rank(&b.table)).then(a.app.cmp(&b.app)).then(a.id.cmp(&b.id)));
}

/// « Right now » sentence of a stream: listening to the microphone, or reading a camera / a screen.
pub fn usage(listening: bool) -> &'static str {
    if listening { tr!("listens to the microphone") } else { tr!("uses the camera or records the screen") }
}

/// udev rule set by `camera.sh cut`: its PRESENCE is the « camera off » state (read on entry, no process).
pub const RULE_CAMERA: &str = "/etc/udev/rules.d/71-coquille-camera-coupee.rules";

/// Root command (pkexec) that cuts or gives back the camera to every application (camera.sh, action fr.coquille.camera).
pub fn camera(cut: bool) -> Vec<String> {
    ["pkexec", "/usr/lib/coquille/camera.sh", if cut { "couper" } else { "rendre" }].map(String::from).to_vec()
}

/// Clipboard history emptied (OS gap, 07/12/2026): `cliphist wipe` deletes every entry of cliphist's database, the
/// same store the launcher (`presse-papiers` mode) and the dashboard read.
/// 🛑 argv[0] MUST stay in `programs::PROGRAMS` (`ctx.launch` refuses otherwise; test `clipboard_wipe_declared`).
/// ⚠️ NEVER delete cliphist's database file by hand: cliphist owns its format and its lock.
pub const CLIPBOARD_WIPE: [&str; 2] = ["cliphist", "wipe"];

/// Sentence once `cliphist wipe` ended (PURE): code 0 = emptied. `None` = failure (killed included), said by the
/// caller through `failure` (detail to the journal, never on screen).
pub fn phrase_wipe(code: Option<i32>) -> Option<&'static str> {
    match code {
        Some(0) => Some(tr!("Clipboard history cleared.")),
        _ => None,
    }
}

/// Sentence of the camera's state (switch of the « Right now » card).
pub fn phrase_camera(off: bool) -> &'static str {
    if off { tr!("Camera turned off for every app") } else { tr!("Camera available to apps") }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn camera_cut_or_restored_by_root_script() {
        assert_eq!(camera(true), ["pkexec", "/usr/lib/coquille/camera.sh", "couper"]);
        assert_eq!(camera(false), ["pkexec", "/usr/lib/coquille/camera.sh", "rendre"]);
        assert!(include_str!("../../camera.sh").contains(RULE_CAMERA.rsplit('/').next().unwrap()), "same rule file as camera.sh");
        assert_eq!(phrase_camera(true), "Camera turned off for every app");
    }

    #[test]
    fn clipboard_wipe_declared() {
        assert_eq!(CLIPBOARD_WIPE, ["cliphist", "wipe"]);
        assert!(crate::programs::allowed(CLIPBOARD_WIPE[0]).is_ok(), "cliphist missing from programs::PROGRAMS: ctx.launch would refuse");
        assert_eq!(phrase_wipe(Some(0)), Some("Clipboard history cleared."));
        assert_eq!(phrase_wipe(Some(1)), None, "a failed wipe is never said cleared");
        assert_eq!(phrase_wipe(None), None, "killed by a signal = failure");
    }

    fn strings(v: &[&str]) -> Value {
        Value::Array("s".into(), v.iter().map(|s| Value::Str(s.to_string())).collect())
    }

    #[test]
    fn list_and_lookup_read() {
        assert_eq!(read_list(&[strings(&["camera", "microphone"])]), vec!["camera".to_string(), "microphone".into()]);
        assert!(read_list(&[]).is_empty());
        let d = Value::Dict(
            "s".into(),
            "as".into(),
            vec![(Value::Str("org.mozilla.firefox".into()), strings(&["yes"])), (Value::Str("".into()), strings(&["no"]))],
        );
        let v = read_lookup("devices", "camera", &[d, Value::Variant(Box::new(Value::Bytes(vec![])))]);
        assert_eq!(v.len(), 2);
        assert_eq!(v[0].app, "org.mozilla.firefox");
        assert_eq!((v[0].what(), v[0].state()), ("Camera".to_string(), "Allowed"));
        assert_eq!(v[1].state(), "Refused");
        assert!(read_lookup("x", "y", &[Value::Str("not a dict".into())]).is_empty());
    }

    #[test]
    fn states_by_table() {
        let a = |t: &str, id: &str, v: &[&str]| Authorization { table: t.into(), id: id.into(), app: "a".into(), values: v.iter().map(|s| s.to_string()).collect() };
        assert_eq!(a("location", "location", &["NONE", "0"]).state(), "Refused");
        assert_eq!(a("location", "location", &["EXACT", "0"]).state(), "Allowed");
        assert_eq!(a("screencast", "jeton", &[]).state(), "Choice remembered");
        assert_eq!(a("notifications", "notification", &["ask"]).state(), "Ask every time");
        assert_eq!(a("background", "background", &[]).state(), "Unknown");
        assert_eq!(a("screencast", "jeton", &[]).what(), "Screen sharing");
        assert_eq!(a("autre", "x", &[]).what(), "autre");
    }

    #[test]
    fn names_and_order() {
        let names = vec![("org.mozilla.firefox.desktop".to_string(), "Firefox".to_string())];
        assert_eq!(name_app("org.mozilla.firefox", &names), "Firefox");
        assert_eq!(name_app("", &names), "System apps");
        assert_eq!(name_app("com.inconnue", &names), "com.inconnue");
        let a = |t: &str, ap: &str| Authorization { table: t.into(), id: "i".into(), app: ap.into(), values: vec![] };
        let mut v = vec![a("location", "b"), a("devices", "z"), a("devices", "a")];
        sort_by(&mut v);
        assert_eq!(v.iter().map(|x| (x.table.as_str(), x.app.as_str())).collect::<Vec<_>>(), vec![("devices", "a"), ("devices", "z"), ("location", "b")]);
    }
}
