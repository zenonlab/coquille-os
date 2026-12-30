//! MENUS of the bar (30/12/2026): the tools, the desktops, the active window. PURE: the lines and what each one does.
//! 🛑 A shortcut of hyprland.lua always has a way with the mouse, here or on a button: guard 238 reads this file.

use coquille_foundation::*;

use super::window::Shown;
use crate::bus::hypr::window::{close_desktop, drop_down_terminal, new_desktop, Gesture};
use crate::bus::hypr::{common::NB_DESKTOPS, show_desktop, Lua};
use crate::bus::TOGGLE_DO_NOT_DISTURB;
use crate::piece::NamePiece;
use coquille_menu::{item, separator, ticked, LineMenu};

/// What a line does.
#[derive(Clone, Copy, Debug)]
pub enum Choice {
    /// On the window shown by the bar.
    Window(Gesture),
    /// Opens a piece.
    Open(NamePiece, &'static str),
    /// On the desktop.
    Desktop(fn() -> Lua),
    /// Opens the list of the desktops where the window can go.
    SendTo,
}

/// The lines, each with what it does (separator: nothing).
pub type Lines = Vec<(LineMenu, Option<Choice>)>;

fn open(text: impl Into<slint::SharedString>, piece: NamePiece, argument: &'static str) -> (LineMenu, Option<Choice>) {
    (item(text), Some(Choice::Open(piece, argument)))
}

fn on_window(text: impl Into<slint::SharedString>, g: Gesture) -> (LineMenu, Option<Choice>) {
    (item(text), Some(Choice::Window(g)))
}

/// Everything the computer offers besides the applications.
pub fn tools(do_not_disturb: bool) -> Lines {
    use NamePiece::{Capture, Dashboard, Dictation, Launcher, Notifications, Settings};
    let line = || (separator(), None);
    vec![
        open(tr!("Settings"), Settings, "son"),
        open(tr!("Dashboard"), Dashboard, ""),
        open(tr!("Task manager"), Dashboard, "processus"),
        line(),
        open(tr!("Capture the screen"), Capture, "zone"),
        open(tr!("Copy text from the screen"), Capture, "texte"),
        open(tr!("Record the screen"), Dashboard, "enregistrer"),
        line(),
        open(tr!("Dictate text"), Dictation, ""),
        open(tr!("Clipboard history"), Launcher, "presse-papiers"),
        open(tr!("Insert an emoji"), Launcher, "emojis"),
        (item(tr!("Drop-down terminal")), Some(Choice::Desktop(drop_down_terminal))),
        line(),
        (ticked(tr!("Do not disturb"), do_not_disturb), Some(Choice::Open(Notifications, TOGGLE_DO_NOT_DISTURB))),
        open(tr!("Keyboard shortcuts"), Launcher, "aide"),
    ]
}

pub fn desktops() -> Lines {
    vec![
        open(tr!("See all open windows"), NamePiece::Launcher, "fenetres"),
        (item(tr!("Show the desktop")), Some(Choice::Desktop(show_desktop))),
        (separator(), None),
        (item(tr!("New desktop")), Some(Choice::Desktop(new_desktop))),
        (item(tr!("Close this desktop")), Some(Choice::Desktop(close_desktop))),
    ]
}

/// The window shown; `screens`: how many are lit.
pub fn window(w: &Shown, screens: usize) -> Lines {
    let mut v = vec![
        on_window(tr!("Minimise"), Gesture::Minimize),
        if w.maximised { on_window(tr!("Restore"), Gesture::Restore) } else { on_window(tr!("Maximise"), Gesture::Maximize) },
        (separator(), None),
        on_window(tr!("Move to the left"), Gesture::Left),
        on_window(tr!("Move to the right"), Gesture::Right),
        (LineMenu { sub_menu: true, ..item(tr!("Send to a desktop")) }, Some(Choice::SendTo)),
    ];
    if screens > 1 {
        v.push(on_window(tr!("Send to the other screen"), Gesture::NextScreen));
    }
    v.extend([
        (ticked(tr!("Floating window"), w.floating), Some(Choice::Window(Gesture::Float))),
        (separator(), None),
        open(tr!("Capture this window"), NamePiece::Capture, "fenetre-active"),
        on_window(tr!("Close"), Gesture::Close),
    ]);
    v
}

pub fn send_to() -> Lines {
    (1..=NB_DESKTOPS).map(|n| on_window(trf!("Desktop {}", n), Gesture::Desktop(n))).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn all() -> Vec<Lines> {
        vec![tools(false), desktops(), window(&Shown::default(), 1), window(&Shown::default(), 2), send_to()]
    }

    /// A line without an effect would be a dead button; a separator never does anything.
    #[test]
    fn every_line_does_something_and_fits() {
        for l in all() {
            for (line, choice) in &l {
                assert_eq!(line.separator, choice.is_none(), "{:?}", line.text);
                assert!(line.separator || !line.text.is_empty());
            }
            assert!(!l.first().unwrap().0.separator && !l.last().unwrap().0.separator);
            assert!(l.len() <= coquille_menu::LINES_MAX);
        }
    }

    #[test]
    fn the_window_menu_follows_its_state() {
        let gestures = |w: Shown, screens| -> Vec<Gesture> {
            window(&w, screens).iter().filter_map(|(_, c)| match c { Some(Choice::Window(g)) => Some(*g), _ => None }).collect()
        };
        use Gesture::*;
        assert_eq!(gestures(Shown::default(), 1), [Minimize, Maximize, Left, Right, Float, Close]);
        assert_eq!(gestures(Shown { maximised: true, ..Default::default() }, 2), [Minimize, Restore, Left, Right, NextScreen, Float, Close]);
        let boxed = |on| window(&Shown { floating: on, ..Default::default() }, 1).iter().map(|(l, _)| l.checked).filter(|c| *c >= 0).collect::<Vec<_>>();
        assert_eq!((boxed(false), boxed(true)), (vec![0], vec![1]));
    }

    #[test]
    fn the_box_of_do_not_disturb_says_the_state() {
        let on = |npd| tools(npd).iter().map(|(l, _)| l.checked).filter(|c| *c >= 0).collect::<Vec<_>>();
        assert_eq!((on(false), on(true)), (vec![0], vec![1]));
        assert_eq!(send_to().len(), NB_DESKTOPS as usize);
    }
}
