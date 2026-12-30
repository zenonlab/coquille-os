//! freedesktop notification (« Desktop Notifications » 1.2) sent by the shell itself, on the session bus:
//! NON BLOCKING `Notify` (the answer — the notification's number — arrives later as `MessageDBus`), then the
//! `ActionInvoked` signal on a click. Used by `capture` (thumbnail + « Edit ») and `tableau` (end of a
//! recording). 🛑 The server may be the shell itself (notifications piece): NEVER wait for the answer
//! (deadlock on the single thread), everything goes through the loop.

use crate::names::{NOTIFICATIONS, NOTIFICATIONS_PATH};
use std::path::Path;

use crate::dbus::{BusConnection, Genre};
use crate::values::dict_sv;
use crate::{Message, Value};

/// Rule to add ONCE per piece (libdbus counts the rules: never one per notification).
pub const RULE_ACTION: &str =
    "type='signal',interface='org.freedesktop.Notifications',member='ActionInvoked',path='/org/freedesktop/Notifications'";

/// A `Notify` to send: ONE maker of its arguments (`susssasa{sv}i`) for every piece and every test.
pub struct Notify<'a> {
    pub app: &'a str,
    /// Notification this one takes the place of (0 = a new one).
    pub replaces: u32,
    /// Icon name of the theme, or absolute path.
    pub icon: &'a str,
    pub title: &'a str,
    pub body: &'a str,
    /// Key, text, key, text…
    pub actions: Vec<&'a str>,
    pub hints: Vec<(&'a str, Value)>,
    /// Milliseconds; -1 = the server decides, 0 = never.
    pub expire: i32,
}

impl Default for Notify<'_> {
    fn default() -> Self {
        Notify { app: "Coquille", replaces: 0, icon: "", title: "", body: "", actions: Vec::new(), hints: Vec::new(), expire: -1 }
    }
}

impl Notify<'_> {
    /// PURE.
    pub fn arguments(self) -> Vec<Value> {
        vec![
            Value::Str(self.app.into()),
            Value::U32(self.replaces),
            Value::Str(self.icon.into()),
            Value::Str(self.title.into()),
            Value::Str(self.body.into()),
            Value::Array("s".into(), self.actions.into_iter().map(|t| Value::Str(t.into())).collect()),
            dict_sv(self.hints),
            Value::I32(self.expire),
        ]
    }

    pub fn message(self) -> Result<Message, String> {
        Message::call_with(NOTIFICATIONS, NOTIFICATIONS_PATH, NOTIFICATIONS, "Notify", &self.arguments())
    }
}

/// Buttons (key, text) as `Notify::actions` wants them.
pub fn buttons<'a>(b: &[(&'a str, &'a str)]) -> Vec<&'a str> {
    b.iter().flat_map(|(key, text)| [*key, *text]).collect()
}

/// The notification of `notifier`: the image shown is also its icon. PURE.
fn with_image<'a>(title: &'a str, body: &'a str, image: Option<&'a str>, actions: &[(&'a str, &'a str)]) -> Notify<'a> {
    let hints = image.map(|p| ("image-path", Value::Str(format!("file://{p}")))).into_iter().collect();
    Notify { icon: image.unwrap_or(""), title, body, actions: buttons(actions), hints, ..Default::default() }
}

/// Sends `Notify`; returns the CALL NUMBER (the answer will carry it in `number_answered`).
pub fn notifier(c: &BusConnection, title: &str, body: &str, image: Option<&Path>, actions: &[(&str, &str)]) -> Result<u32, String> {
    let image = image.map(|p| p.display().to_string());
    c.send(&with_image(title, body, image.as_deref(), actions).message()?)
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
    if m.genre() != Genre::Signal || m.member().as_deref() != Some("ActionInvoked") || m.interface().as_deref() != Some(NOTIFICATIONS) {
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
        let a = with_image("Screenshot copied", "body", Some("/home/t/Images/Captures/C.png"), &[("default", "Edit")]).arguments();
        let sig: String = a.iter().map(Value::signature).collect();
        assert_eq!(sig, "susssasa{sv}i", "signature required by the specification");
        assert_eq!(a[2], Value::Str("/home/t/Images/Captures/C.png".into()));
        match &a[6] {
            Value::Dict(_, _, v) => assert_eq!(v[0].1, Value::Variant(Box::new(Value::Str("file:///home/t/Images/Captures/C.png".into())))),
            other => panic!("{other:?}"),
        }
        let without = with_image("t", "c", None, &[]).arguments();
        assert_eq!(without.iter().map(Value::signature).collect::<String>(), "susssasa{sv}i", "empty array typed");
    }
}
