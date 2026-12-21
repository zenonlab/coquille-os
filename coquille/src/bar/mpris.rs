//! Music playing (MPRIS 2.2, SESSION bus): title + play/pause, replaces waybar's `mpris` module and
//! `playerctl play-pause`. NO polling: list of names ONCE at startup (`ListNames`), then signals
//! `NameOwnerChanged` (player arriving/leaving) and `PropertiesChanged` (title, state).
//! The model (`Readers`) is PURE and tested; `Mpris` only sends/receives the messages.

use std::collections::HashMap;

use crate::bus::values::{inputs, nu, text};
use crate::bus::dbus::{BusConnection, Genre, Message};
use crate::bus::Value;

pub const PREFIX: &str = "org.mpris.MediaPlayer2.";
const PATH: &str = "/org/mpris/MediaPlayer2";
const IFACE_READER: &str = "org.mpris.MediaPlayer2.Player";
/// Shown length of the title (waybar: `title-len: 32`).
pub const LENGTH_TITLE: usize = 32;

/// Cuts a text at `n` characters (not bytes: accents, emojis) with « … ». (Came from the old `bar/values.rs`,
/// removed on 28/11: it is not a D-Bus reading, it lives with its only reader.)
pub fn truncate(s: &str, n: usize) -> String {
    if s.chars().count() <= n {
        return s.to_string();
    }
    let mut r: String = s.chars().take(n.saturating_sub(1)).collect();
    r.push('…');
    r
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Status {
    Reading,
    Pause,
    Stop,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Reader {
    /// Nom connu (`org.mpris.MediaPlayer2.firefox.instance123`).
    pub name: String,
    /// Unique name (`:1.42`): the signals arrive with it.
    pub owner: String,
    pub title: String,
    pub status: Status,
    /// Order of the last change (the most recent wins at equal status).
    pub tour: u64,
}

/// Every known player. PURE.
#[derive(Default, Debug)]
pub struct Readers {
    pub list: Vec<Reader>,
    tour: u64,
}

impl Readers {
    /// A player (re)seen with its properties (answer `GetAll` or `PropertiesChanged`).
    pub fn properties(&mut self, name: Option<&str>, owner: &str, props: &[(&str, &Value)]) {
        self.tour += 1;
        let i = match self.list.iter().position(|l| l.owner == owner || Some(l.name.as_str()) == name) {
            Some(i) => i,
            None => {
                let Some(name) = name else { return }; // signal from an unknown one: its GetAll answer will follow
                self.list.push(Reader {
                    name: name.to_string(),
                    owner: owner.to_string(),
                    title: String::new(),
                    status: Status::Stop,
                    tour: 0,
                });
                self.list.len() - 1
            }
        };
        let l = &mut self.list[i];
        l.owner = owner.to_string();
        l.tour = self.tour;
        for (key, v) in props {
            match *key {
                "PlaybackStatus" => {
                    l.status = match text(v).as_deref() {
                        Some("Playing") => Status::Reading,
                        Some("Paused") => Status::Pause,
                        _ => Status::Stop,
                    }
                }
                "Metadata" => {
                    l.title = inputs(v).into_iter().find(|(k, _)| *k == "xesam:title").and_then(|(_, t)| text(t)).unwrap_or_default().to_string()
                }
                _ => {}
            }
        }
    }

    /// The known name lost its owner (player closed).
    pub fn gone(&mut self, name: &str) {
        self.list.retain(|l| l.name != name);
    }

    /// The player shown: playing first, otherwise paused; on a tie the most recently changed. Stopped or without
    /// title ⇒ nothing (the module disappears, like waybar).
    pub fn shows(&self) -> Option<&Reader> {
        self.list
            .iter()
            .filter(|l| l.status != Status::Stop && !l.title.is_empty())
            .max_by_key(|l| (l.status == Status::Reading, l.tour))
    }

    /// (icon, cut title) to show.
    pub fn display(&self) -> Option<(&'static str, String)> {
        self.shows().map(|l| (if l.status == Status::Reading { super::icons::READING } else { super::icons::PAUSE }, truncate(&l.title, LENGTH_TITLE)))
    }
}

/// Partie I/O : messages D-Bus.
#[derive(Default)]
pub struct Mpris {
    pub readers: Readers,
    /// Number of the `ListNames` call.
    list_names: u32,
    /// `GetAll` call number ⇒ known name queried.
    en_wait: HashMap<u32, String>,
}

impl Mpris {
    pub fn start(&mut self, c: &BusConnection) -> Result<(), String> {
        // NameOwnerChanged is shared with the tray: the rule is added ONCE by the bar (mod.rs).
        c.add_rule(&format!("type='signal',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged',path='{PATH}'"))?;
        let m = Message::call("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "ListNames")?;
        self.list_names = c.send(&m)?;
        Ok(())
    }

    fn ask(&mut self, c: &BusConnection, name: &str) {
        let r = Message::call(name, PATH, "org.freedesktop.DBus.Properties", "GetAll").and_then(|mut m| {
            m.add(&[Value::Str(IFACE_READER.into())])?;
            c.send(&m)
        });
        match r {
            Ok(n) => {
                self.en_wait.insert(n, name.to_string());
            }
            Err(e) => eprintln!("coquille: bar: MPRIS {name}: {e}"),
        }
    }

    /// A name changed owner (shared signal read by mod.rs). True = the display may change.
    pub fn name_change(&mut self, c: &BusConnection, name: &str, new: &str) -> bool {
        if !name.starts_with(PREFIX) {
            return false;
        }
        if new.is_empty() {
            self.readers.gone(name);
        } else {
            self.ask(c, name);
        }
        true
    }

    /// Message D-Bus de session. Vrai = l'affichage peut changer.
    pub fn message(&mut self, c: &BusConnection, m: &Message) -> bool {
        match m.genre() {
            Genre::Reply | Genre::Error => {
                let n = m.number_answered();
                if n == self.list_names && n != 0 {
                    self.list_names = 0;
                    if let Some(names) = m.arguments().first() {
                        for name in crate::bus::values::strings(names).into_iter().filter(|n| n.starts_with(PREFIX)) {
                            self.ask(c, &name);
                        }
                    }
                    return false;
                }
                let Some(name) = self.en_wait.remove(&n) else { return false };
                if m.genre() == Genre::Error {
                    return false;
                }
                let (Some(prop), Some(exp)) = (m.arguments().first().cloned(), m.sender()) else { return false };
                self.readers.properties(Some(&name), &exp, &inputs(&prop));
                true
            }
            Genre::Signal if m.member().as_deref() == Some("PropertiesChanged") && m.path().as_deref() == Some(PATH) => {
                let a = m.arguments();
                if a.first().and_then(|v| nu(v).string()) != Some(IFACE_READER) {
                    return false;
                }
                let (Some(exp), Some(props)) = (m.sender(), a.get(1)) else { return false };
                self.readers.properties(None, &exp, &inputs(props));
                true
            }
            _ => false,
        }
    }

    /// Click: play/pause of the player shown (`playerctl play-pause`).
    pub fn toggle(&self, c: &BusConnection) {
        let Some(l) = self.readers.shows() else { return };
        if let Err(e) = Message::call(&l.name, PATH, IFACE_READER, "PlayPause").and_then(|m| c.send(&m)) {
            eprintln!("coquille: bar: PlayPause: {e}");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn meta(title: &str) -> Value {
        Value::Dict("s".into(), "v".into(), vec![(Value::Str("xesam:title".into()), Value::Variant(Box::new(Value::Str(title.into()))))])
    }

    #[test]
    fn off_en_characters() {
        assert_eq!(truncate("abc", 5), "abc");
        assert_eq!(truncate("Éléphant rose", 5), "Élép…");
        assert_eq!(truncate("abcdef", 6), "abcdef");
    }

    #[test]
    fn priority_read_then_most_recent() {
        let mut l = Readers::default();
        let st = Value::Str("Paused".into());
        let mt = meta("Chanson A");
        l.properties(Some("org.mpris.MediaPlayer2.mpv"), ":1.5", &[("PlaybackStatus", &st), ("Metadata", &mt)]);
        assert_eq!(l.display(), Some((super::super::icons::PAUSE, "Chanson A".to_string())));
        let play = Value::Str("Playing".into());
        let mb = meta("Une très longue chanson qui dépasse largement la limite");
        l.properties(Some("org.mpris.MediaPlayer2.firefox"), ":1.9", &[("PlaybackStatus", &play), ("Metadata", &mb)]);
        let (icon, title) = l.display().unwrap();
        assert_eq!(icon, super::super::icons::READING);
        assert_eq!(title.chars().count(), LENGTH_TITLE);
        assert!(title.ends_with('…'));
        // mpv goes back to pause afterwards: firefox (playing) stays shown.
        l.properties(None, ":1.5", &[("PlaybackStatus", &st)]);
        assert_eq!(l.shows().unwrap().name, "org.mpris.MediaPlayer2.firefox");
        // firefox part : mpv revient.
        l.gone("org.mpris.MediaPlayer2.firefox");
        assert_eq!(l.shows().unwrap().owner, ":1.5");
    }

    #[test]
    fn stopped_or_untitled_hidden() {
        let mut l = Readers::default();
        let stop = Value::Str("Stopped".into());
        let mt = meta("X");
        l.properties(Some("org.mpris.MediaPlayer2.mpv"), ":1.5", &[("PlaybackStatus", &stop), ("Metadata", &mt)]);
        assert_eq!(l.display(), None);
        let play = Value::Str("Playing".into());
        let empty = meta("");
        l.properties(None, ":1.5", &[("PlaybackStatus", &play), ("Metadata", &empty)]);
        assert_eq!(l.display(), None);
    }

    #[test]
    fn signal_from_unknown_ignored() {
        let mut l = Readers::default();
        let play = Value::Str("Playing".into());
        l.properties(None, ":1.77", &[("PlaybackStatus", &play)]);
        assert!(l.list.is_empty());
    }
}
