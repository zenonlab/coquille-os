//! MENU of a dock icon (right click, 30/12/2026): its windows by their title, a new one, pin, close. PURE.

use coquille_foundation::*;

use crate::bus::hypr::Client;
use coquille_menu::{item, separator, LineMenu};

/// Longest list of windows shown: beyond, the launcher's list of windows.
const WINDOWS_MAX: usize = 12;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Choice {
    /// Brings this window forward.
    Show(String),
    /// Starts the application.
    Launch,
    /// Pins or unpins.
    Pin,
    /// Closes every window of the application.
    Close(Vec<String>),
}

/// The lines for an application: its windows (`mine`, addresses) among `clients`, pinned or not.
pub fn lines(mine: &[String], clients: &[Client], pinned: bool) -> Vec<(LineMenu, Option<Choice>)> {
    let line = || (separator(), None);
    let mut v = Vec::new();
    if mine.len() > 1 {
        let titled = clients.iter().filter(|c| mine.contains(&c.address)).take(WINDOWS_MAX);
        v.extend(titled.map(|c| (item(if c.title.is_empty() { c.class.as_str() } else { c.title.as_str() }), Some(Choice::Show(c.address.clone())))));
        v.push(line());
    }
    v.push((item(if mine.is_empty() { tr!("Open") } else { tr!("New window") }), Some(Choice::Launch)));
    v.push((item(if pinned { tr!("Remove from the dock") } else { tr!("Keep in the dock") }), Some(Choice::Pin)));
    if !mine.is_empty() {
        v.push(line());
        v.push((item(if mine.len() > 1 { tr!("Close all windows") } else { tr!("Close") }), Some(Choice::Close(mine.to_vec()))));
    }
    v
}

#[cfg(test)]
mod tests {
    use super::*;

    fn choices(mine: &[&str], pinned: bool) -> (Vec<String>, Vec<Choice>) {
        let c = |a: &str, title: &str| Client { address: a.into(), title: title.into(), class: "foot".into(), ..Default::default() };
        let clients = [c("a", "Shell"), c("b", ""), c("z", "Another application")];
        let mine: Vec<String> = mine.iter().map(|s| s.to_string()).collect();
        let l = lines(&mine, &clients, pinned);
        (l.iter().filter(|(l, _)| !l.separator).map(|(l, _)| l.text.to_string()).collect(), l.into_iter().filter_map(|(_, c)| c).collect())
    }

    #[test]
    fn the_menu_follows_the_windows() {
        assert_eq!(choices(&[], true).1, [Choice::Launch, Choice::Pin]);
        assert_eq!(choices(&["a"], false).1, [Choice::Launch, Choice::Pin, Choice::Close(vec!["a".into()])]);
        let (texts, several) = choices(&["a", "b"], false);
        assert_eq!(several[..2], [Choice::Show("a".into()), Choice::Show("b".into())], "one line per window, none of another application");
        assert_eq!(texts[..2], ["Shell", "foot"], "its title, else its class");
        assert_eq!(several.last(), Some(&Choice::Close(vec!["a".into(), "b".into()])));
        assert_ne!(choices(&[], true).0, choices(&[], false).0, "pinned or not");
    }
}
