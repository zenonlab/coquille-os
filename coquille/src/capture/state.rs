//! Capture: PURE logic of the selection (mouse, keyboard, toolbar) ⇒ action. No input/output.

use super::image::{Rect, window_sub};

/// Toolbar mode (order = order of the buttons, indices of `ui.slint`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mode {
    /// Area drawn with the mouse (default, Super+Shift+S).
    Zone,
    /// Window under the mouse, highlighted; click = capture.
    Window,
    /// Whole screen (choosing this mode captures at once).
    Screen,
}

impl Mode {
    pub const ALL: [Mode; 3] = [Mode::Zone, Mode::Window, Mode::Screen];
    pub fn index(self) -> i32 {
        Mode::ALL.iter().position(|m| *m == self).unwrap_or(0) as i32
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Action {
    Nothing,
    /// The display changes (selection, mode).
    Redraw,
    /// Capture this rectangle of the frozen image.
    Capture(Rect),
    Cancel,
}

#[derive(Debug)]
pub struct State {
    pub mode: Mode,
    screen: (i32, i32),
    windows: Vec<Rect>,
    press: Option<(i32, i32)>,
    /// Selection shown (area in progress, hovered window).
    pub salt: Option<Rect>,
}

impl State {
    pub fn new(mode: Mode, screen: (i32, i32), windows: Vec<Rect>) -> State {
        State { mode, screen, windows, press: None, salt: None }
    }

    fn all(&self) -> Rect {
        Rect { x: 0, y: 0, l: self.screen.0, h: self.screen.1 }
    }

    pub fn choose(&mut self, m: Mode) -> Action {
        if m == Mode::Screen {
            return Action::Capture(self.all());
        }
        self.mode = m;
        self.press = None;
        self.salt = None;
        Action::Redraw
    }

    pub fn press(&mut self, x: i32, y: i32) -> Action {
        match self.mode {
            Mode::Zone => {
                self.press = Some((x, y));
                self.salt = None;
                Action::Redraw
            }
            _ => Action::Nothing,
        }
    }

    pub fn moved(&mut self, x: i32, y: i32) -> Action {
        let before = self.salt;
        match self.mode {
            Mode::Zone => {
                if let Some(a) = self.press {
                    self.salt = Some(Rect::from_points(a, (x, y), self.screen));
                }
            }
            Mode::Window => self.salt = window_sub(&self.windows, x, y),
            Mode::Screen => {}
        }
        if self.salt != before { Action::Redraw } else { Action::Nothing }
    }

    pub fn released(&mut self, x: i32, y: i32) -> Action {
        match self.mode {
            Mode::Zone => {
                let Some(a) = self.press.take() else { return Action::Nothing };
                let r = Rect::from_points(a, (x, y), self.screen);
                if r.is_empty() {
                    // Click without dragging: we keep control, nothing is captured.
                    self.salt = None;
                    Action::Redraw
                } else {
                    Action::Capture(r)
                }
            }
            Mode::Window => window_sub(&self.windows, x, y).map_or(Action::Nothing, Action::Capture),
            Mode::Screen => Action::Capture(self.all()),
        }
    }

    /// Enter: the selection shown (drawn area or hovered window).
    pub fn input(&self) -> Action {
        match self.salt {
            Some(r) if !r.is_empty() => Action::Capture(r),
            _ => Action::Nothing,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn state(m: Mode) -> State {
        State::new(m, (200, 100), vec![Rect { x: 10, y: 10, l: 50, h: 40 }, Rect { x: 0, y: 0, l: 200, h: 100 }])
    }

    #[test]
    fn area_drawn_then_released() {
        let mut e = state(Mode::Zone);
        assert_eq!(e.moved(5, 5), Action::Nothing, "hover without press: nothing");
        assert_eq!(e.press(150, 80), Action::Redraw);
        assert_eq!(e.moved(100, 50), Action::Redraw);
        assert_eq!(e.salt, Some(Rect { x: 100, y: 50, l: 50, h: 30 }));
        assert_eq!(e.input(), Action::Capture(Rect { x: 100, y: 50, l: 50, h: 30 }));
        assert_eq!(e.released(300, 20), Action::Capture(Rect { x: 150, y: 20, l: 50, h: 60 }), "bounded by the screen");
        assert_eq!(e.released(1, 1), Action::Nothing, "release without press");
    }

    #[test]
    fn click_without_drag_does_not_capture() {
        let mut e = state(Mode::Zone);
        e.press(50, 50);
        assert_eq!(e.released(51, 52), Action::Redraw);
        assert_eq!(e.salt, None);
        assert_eq!(e.input(), Action::Nothing);
    }

    #[test]
    fn window_hovered_then_clicked() {
        let mut e = state(Mode::Window);
        assert_eq!(e.press(20, 20), Action::Nothing);
        assert_eq!(e.moved(20, 20), Action::Redraw);
        assert_eq!(e.salt, Some(Rect { x: 10, y: 10, l: 50, h: 40 }), "the topmost");
        assert_eq!(e.moved(21, 21), Action::Nothing, "same window: no drawing");
        assert_eq!(e.released(150, 90), Action::Capture(Rect { x: 0, y: 0, l: 200, h: 100 }));
    }

    #[test]
    fn bar_modes() {
        let mut e = state(Mode::Zone);
        e.press(1, 1);
        e.moved(50, 50);
        assert_eq!(e.choose(Mode::Window), Action::Redraw);
        assert_eq!((e.mode, e.salt), (Mode::Window, None), "changing mode clears the selection");
        assert_eq!(e.choose(Mode::Screen), Action::Capture(Rect { x: 0, y: 0, l: 200, h: 100 }));
        assert_eq!(Mode::Screen.index(), 2);
    }
}
