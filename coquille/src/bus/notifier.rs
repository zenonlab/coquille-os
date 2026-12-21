//! freedesktop notification (« Desktop Notifications » 1.2) sent by the shell itself, on the session bus:
//! NON BLOCKING `Notify` (the answer — the notification's number — arrives later as `MessageDBus`), then the
//! `ActionInvoked` signal on a click. Used by `capture` (thumbnail + « Edit ») and `tableau` (end of a
//! recording). 🛑 The server may be the shell itself (notifications piece): NEVER wait for the answer
//! (deadlock on the single thread), everything goes through the loop.

use std::path::Path;

use crate::bus::dbus::{BusConnection, Genre};
use crate::bus::{Message, Value};

pub const DESTINATION: &str = "org.freedesktop.Notifications";
pub const PATH: &str = "/org/freedesktop/Notifications";
/// Rule to add ONCE per piece (libdbus counts the rules: never one per notification).
pub const RULE_ACTION: &str =
    "type='signal',interface='org.freedesktop.Notifications',member='ActionInvoked',path='/org/freedesktop/Notifications'";

/// Arguments de `Notify` (susa{sv}i... signature `susssasa{sv}i`). PURE.
pub fn arguments(app: &str, title: &str, body: &str, image: Option<&Path>, actions: &[(&str, &str)]) -> Vec<Value> {
    let icon = image.map(|p| p.display().to_string()).unwrap_or_default();
    let mut indices = vec![];
    if let Some(p) = image {
        indices.push((Value::Str("image-path".into()), Value::Variant(Box::new(Value::Str(format!("file://{}", p.display()))))));
    }
    vec![
        Value::Str(app.into()),
        Value::U32(0),
        Value::Str(icon),
        Value::Str(title.into()),
        Value::Str(body.into()),
        Value::Array("s".into(), actions.iter().flat_map(|(key, text)| [Value::Str((*key).into()), Value::Str((*text).into())]).collect()),
        Value::Dict("s".into(), "v".into(), indices),
        Value::I32(-1),
    ]
}

/// Sends `Notify`; returns the CALL NUMBER (the answer will carry it in `number_answered`).
pub fn notifier(c: &BusConnection, title: &str, body: &str, image: Option<&Path>, actions: &[(&str, &str)]) -> Result<u32, String> {
    let mut m = Message::call(DESTINATION, PATH, DESTINATION, "Notify")?;
    m.add(&arguments("Coquille", title, body, image, actions))?;
    c.send(&m)
}

/// Answer to a `Notify`: (call number, notification id).
pub fn reply_notify(m: &Message) -> Option<(u32, u32)> {
    if m.genre() != Genre::Reply {
        return None;
    }
    match m.arguments().first() {
        Some(Value::U32(id)) => Some((m.number_answered(), *id)),
        _ => None,
    }
}

/// Signal `ActionInvoked(u id, s key)`.
pub fn action_invoked(m: &Message) -> Option<(u32, String)> {
    if m.genre() != Genre::Signal || m.member().as_deref() != Some("ActionInvoked") || m.interface().as_deref() != Some(DESTINATION) {
        return None;
    }
    match m.arguments().as_slice() {
        [Value::U32(id), Value::Str(key), ..] => Some((*id, key.clone())),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn signature_of_notify() {
        let a = arguments("Coquille", "Screenshot copied", "body", Some(Path::new("/home/t/Images/Captures/C.png")), &[("default", "Edit")]);
        let sig: String = a.iter().map(Value::signature).collect();
        assert_eq!(sig, "susssasa{sv}i", "signature required by the specification");
        assert_eq!(a[2], Value::Str("/home/t/Images/Captures/C.png".into()));
        match &a[6] {
            Value::Dict(_, _, v) => assert_eq!(v[0].1, Value::Variant(Box::new(Value::Str("file:///home/t/Images/Captures/C.png".into())))),
            other => panic!("{other:?}"),
        }
        let without = arguments("Coquille", "t", "c", None, &[]);
        assert_eq!(without.iter().map(Value::signature).collect::<String>(), "susssasa{sv}i", "empty array typed");
    }
}
