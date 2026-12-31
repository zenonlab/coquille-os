//! WHERE A WINDOW IS, kept so that it can be put back there after a crash of the desktop (31/12/2026: macOS and Windows
//! give each window its desktop, its screen and its size back). A place is TEXT (memory, `coquille/reprise.sh`): one read
//! back is judged again, field by field, before a single character of it enters a gesture.

use super::window::{lua, Gesture};
use super::{lua_move, target, Client, Lua};
use crate::monitors::Monitor;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Place {
    /// Number of the desktop. Never a special one: a window put away comes back on screen, or the user would not find it.
    pub desktop: u32,
    /// Name of its screen (`DP-1`): the numbers change from one start to the next.
    pub screen: String,
    /// Corner, from the corner of the screen: right even if the screens moved.
    pub at: (i32, i32),
    pub size: (i32, i32),
    pub floating: bool,
    pub maximised: bool,
}

fn screen_valid(n: &str) -> bool {
    !n.is_empty() && n.len() <= 64 && n.chars().all(|c| c.is_ascii_alphanumeric() || "-_".contains(c))
}

impl Place {
    /// `None`: put away on a special desktop, or its screen is unknown. PURE.
    pub fn of(c: &Client, screens: &[Monitor]) -> Option<Place> {
        let m = screens.iter().find(|m| m.id == c.screen && screen_valid(&m.name))?;
        Some(Place {
            desktop: c.desktop.parse().ok().filter(|n| *n > 0)?,
            screen: m.name.clone(),
            at: (c.position.0 - m.x, c.position.1 - m.y),
            size: c.size,
            // Full screen or maximised, the size is the screen's, not the window's: tiled, it takes a size that is right.
            floating: c.floating && !c.fullscreen && !c.maximised,
            maximised: c.maximised,
        })
    }

    pub fn text(&self) -> String {
        let (at, size) = (self.at, self.size);
        format!("{} {} {} {} {} {} {} {}", self.desktop, self.screen, at.0, at.1, size.0, size.1, u8::from(self.floating), u8::from(self.maximised))
    }

    pub fn read(text: &str) -> Option<Place> {
        let f: Vec<&str> = text.split(' ').collect();
        let [desktop, screen, x, y, w, h, floating, maximised] = f[..] else { return None };
        let n = |t: &str| t.parse::<i32>().ok().filter(|v| v.abs() <= 65_536);
        let yes = |t: &str| ["0", "1"].contains(&t).then_some(t == "1");
        Some(Place {
            desktop: desktop.parse().ok().filter(|n| *n > 0)?,
            screen: Some(screen).filter(|s| screen_valid(s))?.to_string(),
            at: (n(x)?, n(y)?),
            size: (n(w)?, n(h)?),
            floating: yes(floating)?,
            maximised: yes(maximised)?,
        })
    }

    /// Gestures that put this window back, in order; the user's eyes are not taken along. Its screen unplugged since: its
    /// desktop and its state only, never a corner out of sight. PURE.
    pub fn gestures(&self, c: &Client, screens: &[Monitor]) -> Vec<Lua> {
        let Some(w) = target(&c.address) else { return Vec::new() };
        let desktop = self.desktop.to_string();
        let mut l: Vec<Lua> = lua_move(&c.address, &desktop).filter(|_| c.desktop != desktop).into_iter().collect();
        let screen = screens.iter().find(|m| m.name == self.screen);
        if screen.is_some() && screens.len() > 1 {
            l.push(Lua(format!("hl.dsp.workspace.move({{ workspace = \"{desktop}\", monitor = \"{}\" }})", self.screen)));
        }
        if let Some(m) = screen.filter(|_| self.floating && self.size.0 > 0 && self.size.1 > 0) {
            l.push(Lua(format!("hl.dsp.window.float({{ {w}, action = \"set\" }})")));
            l.push(Lua(format!("hl.dsp.window.resize({{ {w}, x = {}, y = {} }})", self.size.0, self.size.1)));
            l.push(Lua(format!("hl.dsp.window.move({{ {w}, x = {}, y = {} }})", m.x + self.at.0, m.y + self.at.1)));
        }
        if self.maximised {
            l.extend(lua(&c.address, Gesture::Maximize));
        }
        l
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn screen(id: i64, name: &str, x: i32) -> Monitor {
        Monitor { id, name: name.into(), x, ..Monitor::default() }
    }

    fn window(desktop: &str, screen: i64) -> Client {
        Client { address: "0xab".into(), desktop: desktop.into(), screen, position: (2600, 90), size: (700, 480), floating: true, ..Client::default() }
    }

    fn texts(l: &[Lua]) -> Vec<&str> {
        l.iter().map(Lua::text).collect()
    }

    #[test]
    fn a_window_goes_back_to_its_desktop_its_screen_and_its_size() {
        let two = [screen(0, "DP-1", 0), screen(1, "HDMI-A-1", 2560)];
        let p = Place::of(&window("4", 1), &two).unwrap();
        assert_eq!((p.at, p.text().as_str()), ((40, 90), "4 HDMI-A-1 40 90 700 480 1 0"));
        assert_eq!(Place::read(&p.text()), Some(p.clone()));
        let back = Client { desktop: "1".into(), ..window("1", 0) };
        // The second screen is on the left now: the corner follows it.
        let moved = [screen(0, "DP-1", 1920), screen(1, "HDMI-A-1", 0)];
        assert_eq!(
            texts(&p.gestures(&back, &moved)),
            [
                "hl.dsp.window.move({ window = \"address:0xab\", workspace = \"4\", follow = false })",
                "hl.dsp.workspace.move({ workspace = \"4\", monitor = \"HDMI-A-1\" })",
                "hl.dsp.window.float({ window = \"address:0xab\", action = \"set\" })",
                "hl.dsp.window.resize({ window = \"address:0xab\", x = 700, y = 480 })",
                "hl.dsp.window.move({ window = \"address:0xab\", x = 40, y = 90 })",
            ]
        );
        assert_eq!(p.gestures(&back, &two[..1]).len(), 1, "screen unplugged: the desktop alone");
        assert_eq!(p.gestures(&window("4", 0), &two[..1]).len(), 0, "already there");
    }

    #[test]
    fn a_large_window_is_large_again_and_a_put_away_one_is_shown() {
        let one = [screen(0, "DP-1", 0)];
        let p = Place::of(&Client { maximised: true, ..window("2", 0) }, &one).unwrap();
        assert!(!p.floating, "the size of a maximised window is the screen's");
        assert_eq!(texts(&p.gestures(&window("2", 0), &one)), ["hl.dsp.window.fullscreen({ window = \"address:0xab\", mode = \"maximized\", action = \"set\" })"]);
        assert!(!Place::of(&Client { fullscreen: true, ..window("2", 0) }, &one).unwrap().floating);
        assert_eq!([Place::of(&window("special:coquille-behind", 0), &one), Place::of(&window("0", 0), &one), Place::of(&window("2", 7), &one)], [None, None, None]);
        assert!(p.gestures(&Client::default(), &one).is_empty(), "no address, no gesture");
    }

    #[test]
    fn a_text_that_is_not_a_place_never_enters_a_gesture() {
        for t in ["", "4 DP-1 0 0 1 1 1", "x DP-1 0 0 1 1 1 0", "0 DP-1 0 0 1 1 1 0", "4 DP\"1 0 0 1 1 1 0", "4 DP-1 0 0 1 1 2 0", "4 DP-1 99999999 0 1 1 1 0", "4 DP-1 0 0 1 1 1 0 9"] {
            assert_eq!(Place::read(t), None, "{t:?}");
        }
        let empty = Place { floating: true, ..Place::read("4 DP-1 0 0 0 0 1 0").unwrap() };
        assert!(empty.gestures(&window("4", 0), &[screen(0, "DP-1", 0)]).is_empty(), "no size, nothing resized");
    }
}
