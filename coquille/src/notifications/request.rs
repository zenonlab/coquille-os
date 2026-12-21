//! DECODING of `org.freedesktop.Notifications.Notify` (« Desktop Notifications » specification 1.2) into a typed and
//! BOUNDED `Request`. PURE functions: tested without a bus (the `Value`s are built by hand).
//!
//! 🛑 Everything coming from the bus is UNTRUSTED (any program of the session can call `Notify`):
//! each text is truncated (`MAX_*`), markup is removed, an image is accepted only if its dimensions
//! fit in its bytes (otherwise a malicious client would make us read outside the array). None of these bounds
//! is ever removed: they guard the shell's memory.

use crate::bus::Value;

/// Bounds of what a notification can bring (characters, number of actions, image bytes).
pub const MAX_APP: usize = 64;
pub const MAX_TITLE: usize = 200;
pub const MAX_BODY: usize = 2_000;
pub const MAX_ACTIONS: usize = 6;
pub const MAX_LABEL: usize = 40;
/// 256 × 256 × 4 bytes: beyond, the image is ignored (the application icon stays). × MAX_ACTIVES = 8 MiB at worst.
pub const MAX_BYTES_IMAGE: usize = 256 * 256 * 4;
/// Default display duration (mako.ini `default-timeout=5000`).
pub const DELAY_DEFAULT_MS: u32 = 5_000;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Urgency {
    Low,
    Normal,
    Critical,
}

/// When the card disappears by itself.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Delay {
    /// The server's delay (5 s): the client sent -1.
    Default,
    /// The client asked for a precise duration (in ms): « timed » card, countdown bar.
    Minute(u32),
    /// Stays until a click (0 sent, or critical urgency without a precise duration).
    Never,
}

impl Delay {
    /// Effective duration before expiry (`None` = never).
    pub fn duration_ms(self) -> Option<u32> {
        match self {
            Delay::Default => Some(DELAY_DEFAULT_MS),
            Delay::Minute(ms) => Some(ms),
            Delay::Never => None,
        }
    }
}

/// Raw pixels of the `image-data` hint (`(iiibiiay)`), VALIDATED: `octets` holds at least `height × pas`.
#[derive(Clone, Debug, PartialEq)]
pub struct Pixels {
    pub width: u32,
    pub height: u32,
    pub step: u32,
    pub alpha: bool,
    pub bytes: std::rc::Rc<Vec<u8>>,
}

/// The card's image, in the specification's order of preference: image-data, image-path, app_icon.
#[derive(Clone, Debug, PartialEq)]
pub enum Icon {
    None,
    /// Theme icon name (`dialog-information`, `firefox`).
    Name(String),
    /// File path (`file://` removed).
    Path(String),
    Pixels(Pixels),
}

/// A decoded `Notify` request.
#[derive(Clone, Debug, PartialEq)]
pub struct Request {
    pub app: String,
    pub replaces: u32,
    pub icon: Icon,
    pub title: String,
    pub body: String,
    /// (key, label). The `default` key = click on the card; it has no button.
    pub actions: Vec<(String, String)>,
    pub urgency: Urgency,
    pub delay: Delay,
    /// `transient` hint: never kept in the history.
    pub transient: bool,
    /// `desktop-entry` hint (name of the .desktop): a safer grouping key than the shown name.
    pub input_desktop: Option<String>,
}

/// Cuts at `max` characters (never in the middle of a character), with « … » if cut.
pub fn bound(s: &str, max: usize) -> String {
    let mut it = s.char_indices();
    match it.nth(max) {
        None => s.to_string(),
        Some((i, _)) => {
            let mut t = s[..i].trim_end().to_string();
            t.push('…');
            t
        }
    }
}

/// Removes markup (`<b>`, `<a href>`, `<img>`) and decodes the common entities. The shell does NOT announce
/// `body-markup` but the specification still asks to clean it (some clients send it anyway).
pub fn without_markup(s: &str) -> String {
    let mut output = String::with_capacity(s.len());
    let mut inside_tag = false;
    for c in s.chars() {
        match (inside_tag, c) {
            (false, '<') => inside_tag = true,
            (true, '>') => inside_tag = false,
            (false, c) => output.push(c),
            (true, _) => {}
        }
    }
    // `&amp;` LAST: otherwise « &amp;lt; » would become « < » instead of « &lt; ».
    output.replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", "\"").replace("&apos;", "'").replace("&#39;", "'").replace("&amp;", "&")
}

fn text(v: Option<&Value>) -> String {
    v.and_then(Value::string).unwrap_or("").to_string()
}

fn sub_variant(v: &Value) -> &Value {
    match v {
        Value::Variant(x) => sub_variant(x),
        x => x,
    }
}

/// `(iiibiiay)` ⇒ validated `Pixels`. `None` = image refused (inconsistent dimensions, too big, unknown format).
pub fn decoder_pixels(v: &Value) -> Option<Pixels> {
    let Value::Struct(c) = sub_variant(v) else { return None };
    let integer = |i: usize| match c.get(i) {
        Some(Value::I32(x)) if *x > 0 => Some(*x as u32),
        _ => None,
    };
    let (width, height, step) = (integer(0)?, integer(1)?, integer(2)?);
    let alpha = matches!(c.get(3), Some(Value::Boolean(true)));
    let bits = integer(4)?;
    let channels = integer(5)?;
    let Some(Value::Bytes(bytes)) = c.get(6) else { return None };
    if bits != 8 || channels != if alpha { 4 } else { 3 } {
        return None;
    }
    let line = (width as usize).checked_mul(channels as usize)?;
    let total = (step as usize).checked_mul(height as usize)?;
    // The last line may not be padded up to the stride (specification): we require the strict minimum.
    let needed = (step as usize).checked_mul(height as usize - 1)?.checked_add(line)?;
    if (step as usize) < line || bytes.len() < needed || total > MAX_BYTES_IMAGE + step as usize {
        return None;
    }
    Some(Pixels { width, height, step, alpha, bytes: std::rc::Rc::new(bytes.clone()) })
}

fn icon_text(s: &str) -> Icon {
    let s = s.trim();
    if s.is_empty() {
        Icon::None
    } else if let Some(c) = s.strip_prefix("file://") {
        Icon::Path(c.to_string())
    } else if s.starts_with('/') {
        Icon::Path(s.to_string())
    } else {
        Icon::Name(bound(s, 128))
    }
}

/// Decodes the 8 arguments of `Notify(susssasa{sv}i)`. Named refusal if the signature does not match.
pub fn decoder_notify(args: &[Value]) -> Result<Request, String> {
    if args.len() != 8 {
        return Err(format!("Notify expects 8 arguments (susssasa{{sv}}i), got {}", args.len()));
    }
    let replaces = match &args[1] {
        Value::U32(x) => *x,
        other => return Err(format!("Notify: replaces_id must be 'u', got '{}'", other.signature())),
    };
    let expire = match &args[7] {
        Value::I32(x) => *x,
        other => return Err(format!("Notify: expire_timeout must be 'i', got '{}'", other.signature())),
    };
    let actions_raw: Vec<String> = match &args[5] {
        Value::Array(_, v) => v.iter().filter_map(|x| x.string().map(str::to_string)).collect(),
        _ => Vec::new(),
    };
    let actions = actions_raw
        .chunks_exact(2)
        .take(MAX_ACTIONS)
        .map(|p| (bound(&p[0], MAX_LABEL), bound(&without_markup(&p[1]), MAX_LABEL)))
        .collect();
    let mut urgency = Urgency::Normal;
    let mut image: Option<Icon> = None;
    let mut path_image: Option<Icon> = None;
    let mut transient = false;
    let mut input_desktop = None;
    if let Value::Dict(_, _, inputs) = &args[6] {
        for (key, val) in inputs {
            let val = sub_variant(val);
            match key.string().unwrap_or("") {
                "urgency" => {
                    urgency = match val {
                        Value::Octet(0) => Urgency::Low,
                        Value::Octet(2) => Urgency::Critical,
                        _ => Urgency::Normal,
                    }
                }
                // Three historical names of the same hint (1.2, 1.1, 1.0), in the specification's order of preference.
                "image-data" | "image_data" | "icon_data" => {
                    if image.is_none() {
                        image = decoder_pixels(val).map(Icon::Pixels);
                    }
                }
                "image-path" | "image_path" => path_image = val.string().map(icon_text),
                "transient" => transient = matches!(val, Value::Boolean(true)),
                "desktop-entry" => input_desktop = val.string().map(|s| bound(s, MAX_APP)).filter(|s| !s.is_empty()),
                _ => {}
            }
        }
    }
    let icon = image.or(path_image).unwrap_or_else(|| icon_text(&text(args.get(2))));
    let delay = match (expire, urgency) {
        (0, _) => Delay::Never,
        (x, _) if x > 0 => Delay::Minute(x as u32),
        // -1 (or any negative value) = the server chooses; critical ⇒ stays (mako.ini `default-timeout=0`).
        (_, Urgency::Critical) => Delay::Never,
        _ => Delay::Default,
    };
    Ok(Request {
        app: bound(text(args.first()).trim(), MAX_APP),
        replaces,
        icon,
        title: bound(&without_markup(&text(args.get(3))), MAX_TITLE),
        body: bound(without_markup(&text(args.get(4))).trim(), MAX_BODY),
        actions,
        urgency,
        delay,
        transient,
        input_desktop,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn notify(app: &str, replaces: u32, icon: &str, title: &str, body: &str, actions: &[&str], hints: Vec<(&str, Value)>, expire: i32) -> Vec<Value> {
        vec![
            Value::Str(app.into()),
            Value::U32(replaces),
            Value::Str(icon.into()),
            Value::Str(title.into()),
            Value::Str(body.into()),
            Value::Array("s".into(), actions.iter().map(|a| Value::Str((*a).into())).collect()),
            Value::Dict("s".into(), "v".into(), hints.into_iter().map(|(k, v)| (Value::Str(k.into()), Value::Variant(Box::new(v)))).collect()),
            Value::I32(expire),
        ]
    }

    #[test]
    fn notify_simple_default_delay() {
        let d = decoder_notify(&notify("Firefox", 0, "firefox", "Téléchargement fini", "rapport.pdf", &[], vec![], -1)).unwrap();
        assert_eq!(d.app, "Firefox");
        assert_eq!(d.icon, Icon::Name("firefox".into()));
        assert_eq!(d.urgency, Urgency::Normal);
        assert_eq!(d.delay, Delay::Default);
        assert_eq!(d.delay.duration_ms(), Some(5_000));
        assert!(d.actions.is_empty() && !d.transient);
    }

    #[test]
    fn critical_urgency_stays_and_explicit_timeout() {
        let crit = notify("Batterie", 0, "", "5 %", "", &[], vec![("urgency", Value::Octet(2))], -1);
        assert_eq!(decoder_notify(&crit).unwrap().delay, Delay::Never);
        let crit_timed = notify("Batterie", 0, "", "5 %", "", &[], vec![("urgency", Value::Octet(2))], 8000);
        let d = decoder_notify(&crit_timed).unwrap();
        assert_eq!((d.urgency, d.delay), (Urgency::Critical, Delay::Minute(8000)));
        assert_eq!(decoder_notify(&notify("a", 0, "", "t", "", &[], vec![], 0)).unwrap().delay, Delay::Never);
        assert_eq!(decoder_notify(&notify("a", 0, "", "t", "", &[], vec![("urgency", Value::Octet(0))], -1)).unwrap().urgency, Urgency::Low);
    }

    #[test]
    fn actions_in_bounded_pairs_and_odd_one_ignored() {
        let d = decoder_notify(&notify("Discord", 3, "", "t", "", &["default", "Ouvrir", "repondre", "<b>Répondre</b>", "orpheline"], vec![], -1)).unwrap();
        assert_eq!(d.replaces, 3);
        assert_eq!(d.actions, vec![("default".into(), "Ouvrir".into()), ("repondre".into(), "Répondre".into())]);
        let many: Vec<String> = (0..40).map(|i| format!("a{i}")).collect();
        let refs: Vec<&str> = many.iter().map(String::as_str).collect();
        assert_eq!(decoder_notify(&notify("x", 0, "", "t", "", &refs, vec![], -1)).unwrap().actions.len(), MAX_ACTIONS);
    }

    #[test]
    fn markup_removed_entities_decoded_texts_bounded() {
        assert_eq!(without_markup("<b>Gras</b> &amp; <a href=\"x\">lien</a> &lt;3 &amp;lt;"), "Gras & lien <3 &lt;");
        let long = "é".repeat(5_000);
        let d = decoder_notify(&notify(&long, 0, "", &long, &long, &[], vec![], -1)).unwrap();
        assert_eq!(d.app.chars().count(), MAX_APP + 1);
        assert_eq!(d.title.chars().count(), MAX_TITLE + 1);
        assert_eq!(d.body.chars().count(), MAX_BODY + 1);
        assert!(d.body.ends_with('…'));
        assert_eq!(bound("court", 10), "court");
    }

    fn image(l: i32, h: i32, step: i32, alpha: bool, channels: i32, n: usize) -> Value {
        Value::Struct(vec![
            Value::I32(l),
            Value::I32(h),
            Value::I32(step),
            Value::Boolean(alpha),
            Value::I32(8),
            Value::I32(channels),
            Value::Bytes(vec![7; n]),
        ])
    }

    #[test]
    fn image_data_validated_and_preferred_to_icon() {
        let d = decoder_notify(&notify("Discord", 0, "discord", "t", "", &[], vec![("image-data", image(2, 2, 8, true, 4, 16))], -1)).unwrap();
        match d.icon {
            Icon::Pixels(p) => assert_eq!((p.width, p.height, p.step, p.alpha, p.bytes.len()), (2, 2, 8, true, 16)),
            other => panic!("{other:?}"),
        }
        // Last line not padded up to the stride: allowed.
        assert!(decoder_pixels(&image(3, 2, 12, false, 3, 12 + 9)).is_some());
        // Insufficient bytes, stride too small, inconsistent channels, giant: refused ⇒ the application icon stays.
        assert!(decoder_pixels(&image(2, 2, 8, true, 4, 15)).is_none());
        assert!(decoder_pixels(&image(4, 1, 8, true, 4, 16)).is_none());
        assert!(decoder_pixels(&image(2, 2, 8, true, 3, 16)).is_none());
        assert!(decoder_pixels(&image(2, 2, 8, true, 4, 0)).is_none());
        assert!(decoder_pixels(&image(i32::MAX, i32::MAX, i32::MAX, true, 4, 16)).is_none());
        assert!(decoder_pixels(&image(2048, 2048, 8192, true, 4, 8192 * 2048)).is_none());
        let d = decoder_notify(&notify("x", 0, "discord", "t", "", &[], vec![("image-data", image(2, 2, 8, true, 4, 3))], -1)).unwrap();
        assert_eq!(d.icon, Icon::Name("discord".into()));
    }

    #[test]
    fn paths_hints_and_named_refusals() {
        let d = decoder_notify(&notify("x", 0, "file:///tmp/a.svg", "t", "", &[], vec![("transient", Value::Boolean(true)), ("desktop-entry", Value::Str("org.gnome.Loupe".into()))], -1)).unwrap();
        assert_eq!(d.icon, Icon::Path("/tmp/a.svg".into()));
        assert!(d.transient);
        assert_eq!(d.input_desktop.as_deref(), Some("org.gnome.Loupe"));
        let d = decoder_notify(&notify("x", 0, "firefox", "t", "", &[], vec![("image-path", Value::Str("/i.svg".into()))], -1)).unwrap();
        assert_eq!(d.icon, Icon::Path("/i.svg".into()));
        assert!(decoder_notify(&[]).unwrap_err().contains("8 arguments"));
        let mut fake = notify("x", 0, "", "t", "", &[], vec![], -1);
        fake[1] = Value::Str("1".into());
        assert!(decoder_notify(&fake).unwrap_err().contains("replaces_id"));
    }

    /// Round trip through a REAL libdbus message (same path as the bus): decoding holds on what libdbus returns.
    #[test]
    fn libdbus_message_decoding() {
        let args = notify("notify-send", 0, "dialog-information", "Bonjour", "<i>corps</i>", &["default", ""], vec![("urgency", Value::Octet(1))], 3000);
        let mut m = crate::bus::Message::call("org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications", "Notify").unwrap();
        m.add(&args).unwrap();
        let d = decoder_notify(&m.arguments()).unwrap();
        assert_eq!((d.title.as_str(), d.body.as_str(), d.delay), ("Bonjour", "corps", Delay::Minute(3000)));
    }
}
