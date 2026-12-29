//! WHAT OPENS IS SEEN: which of the coquille's windows hide a program's window that just came forward.
//! Hyprland always draws a floating window above a tiled one, whatever has the keyboard: Settings floats, so ANY program
//! opened while it was there (dock, launcher, shortcut, its own buttons) stayed behind it (29/12/2026).
//! As on every desktop, ours goes BEHIND: kept as it is on `BEHIND`, never closed (closing lost the page being filled,
//! routes 64 and 106), and back in its place once all that opened over it is gone.
//! 🛑 ONE rule for the whole desktop, never one per piece: decided here, applied by `bridge/front.rs` alone. A window
//! says once, in its declaration, that it stays (`SpecWindow::gives_way`).

use super::{address, Client};

/// Where a window of ours waits behind a program: a special workspace, so never on screen by itself.
pub const BEHIND: &str = "special:coquille-behind";
/// Class prefix of every window of the coquille (`SpecWindow::validate` imposes it).
const OURS: &str = "coquille-";

/// A program's window that a floating one hides. A floating program (dialog, file choice, picture in picture) is drawn
/// above by Hyprland itself: nothing hides it.
fn can_be_hidden(c: &Client) -> bool {
    !c.floating && !c.class.starts_with(OURS)
}

/// The two windows share at least one pixel.
fn overlap(a: &Client, b: &Client) -> bool {
    let along = |pa: i32, la: i32, pb: i32, lb: i32| pa.max(pb) < (pa + la).min(pb + lb);
    along(a.position.0, a.size.0, b.position.0, b.size.0) && along(a.position.1, a.size.1, b.position.1, b.size.1)
}

/// The coquille's windows that hide the window `opened`. PURE.
pub fn hiding<'a>(clients: &'a [Client], opened: &str) -> Vec<&'a Client> {
    let opened = address(opened);
    let Some(new) = clients.iter().find(|c| c.address == opened && can_be_hidden(c)) else { return Vec::new() };
    clients.iter().filter(|c| c.class.starts_with(OURS) && c.floating && c.desktop_id == new.desktop_id && overlap(c, new)).collect()
}

/// The windows already on the desktop of `ours` when `opened` comes over it: they never keep it away. PURE.
pub fn already_there(clients: &[Client], ours: &Client, opened: &str) -> Vec<String> {
    let opened = address(opened);
    clients.iter().filter(|c| c.address != opened && c.address != ours.address && c.desktop == ours.desktop).map(|c| c.address.clone()).collect()
}

/// `ours`, behind, would hide nothing that opened over it on its desktop `home` once the window `closing` is gone: it
/// comes back, over the windows `already` there before as it was. PURE.
pub fn place_free(clients: &[Client], ours: &Client, home: &str, closing: &str, already: &[String]) -> bool {
    let closing = address(closing);
    !clients.iter().any(|c| c.address != closing && !already.contains(&c.address) && c.desktop == home && can_be_hidden(c) && overlap(c, ours))
}

/// Every other window left on `home` when `closing` leaves is under ours: ours, back, takes the keyboard. PURE.
pub fn alone(clients: &[Client], ours: &Client, home: &str, closing: &str) -> bool {
    let closing = address(closing);
    !clients.iter().any(|c| c.address != closing && c.address != ours.address && c.desktop == home && !(can_be_hidden(c) && overlap(c, ours)))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn window(address: &str, class: &str, floating: bool, x: i32) -> Client {
        Client { address: address.into(), class: class.into(), floating, desktop_id: 1, desktop: "1".into(), position: (x, 40), size: (900, 600), ..Default::default() }
    }

    #[test]
    fn a_program_that_opens_is_never_hidden_by_the_coquille() {
        let settings = window("1", "coquille-reglages", true, 500);
        let hidden = |new: Client| hiding(&[new, settings.clone()], "0x2").len();
        assert_eq!(hiding(&[window("2", "net.lutris.Lutris", false, 0), settings.clone()], "0x2"), [&settings]);
        assert_eq!(hidden(window("2", "steam", false, 1399)), 1, "one shared column hides");
        assert_eq!(hidden(window("2", "steam", false, 1400)), 0, "side by side: Settings stays");
        assert_eq!(hidden(Client { position: (500, 640), ..window("2", "steam", false, 0) }), 0, "one above the other: Settings stays");
        assert_eq!(hidden(Client { desktop_id: 2, ..window("2", "steam", false, 500) }), 0, "opened on another desktop");
        assert_eq!(hidden(window("2", "xdg-desktop-portal-gtk", true, 500)), 0, "a dialog is above by itself");
        assert_eq!(hidden(window("2", "coquille-motdepasse", false, 500)), 0, "never one of ours against another");
        assert_eq!(hidden(window("3", "steam", false, 500)), 0, "another window than the one that opens");
        let beside = Client { floating: false, ..settings.clone() };
        assert!(hiding(&[window("2", "steam", false, 0), beside, window("4", "mpv", true, 0)], "2").is_empty(), "only a floating window of ours");
    }

    #[test]
    fn a_window_behind_comes_back_when_nothing_is_hidden_any_more() {
        let ours = Client { desktop: BEHIND.into(), ..window("1", "coquille-reglages", true, 500) };
        let free = |others: Vec<Client>| place_free(&others, &ours, "1", "0x2", &[]);
        assert!(free(vec![ours.clone(), window("2", "steam", false, 0)]), "the program leaves, still in the list");
        assert!(!free(vec![window("2", "steam", false, 0), window("3", "foot", false, 0)]), "another one is still under it");
        assert!(free(vec![window("3", "foot", false, 1400)]), "beside");
        assert!(free(vec![Client { desktop: "2".into(), ..window("3", "foot", false, 0) }]), "on another desktop");
        assert!(free(vec![window("3", "mpv", true, 0)]), "a floating program is never hidden");
        let shown = Client { desktop: "1".into(), ..ours.clone() };
        let before = [window("2", "steam", false, 0), window("3", "foot", false, 0), shown.clone(), Client { desktop: "2".into(), ..window("4", "foot", false, 0) }];
        let already = already_there(&before, &shown, "0x2");
        assert_eq!(already, ["3"], "neither the one that opens, nor ours, nor another desktop's");
        assert!(place_free(&before, &ours, "1", "2", &already), "the terminal was there before: Settings comes back over it");
        assert!(!place_free(&before, &ours, "1", "5", &already), "the program that opened is still there");
        let keyboard = |others: Vec<Client>| alone(&others, &ours, "1", "0x2");
        assert!(keyboard(vec![ours.clone(), window("2", "steam", false, 0)]), "nobody else: ours takes the keyboard");
        assert!(!keyboard(vec![ours.clone(), window("3", "foot", false, 1400)]), "the one beside keeps it");
        assert!(keyboard(vec![ours.clone(), window("3", "foot", false, 0)]), "under ours: ours is the one seen");
        assert!(!keyboard(vec![ours.clone(), window("3", "mpv", true, 500)]), "a floating one is above ours");
        assert!(keyboard(vec![Client { desktop: "2".into(), ..window("3", "foot", false, 0) }]), "elsewhere does not count");
    }
}
