//! Settings > Mouse and keyboard (29/11/2026): PURE logic (reading of `getoption`, Lua line to apply).
//!
//! Applied at once by `hyprctl eval <lua>` and kept by the door `crate::settings_hypr` (key `CLE`): the SAME
//! line serves both, never two writes that diverge.
//! 🛑 Names MEASURED in Hyprland 0.57 (VM, 29/11): in Lua `touchpad = { tap_to_click = .. }` (`["tap-to-click"]` is
//! refused: « unknown config key »); when reading `getoption input:touchpad:tap-to-click`. DO NOT « harmonise ».
//! ⚠️ The layout comes from the CLOSED list `LAYOUTS`: no free string enters the kept Lua.

use coquille_foundation::{n_, tr, trf};
use crate::bus::hypr::{self, Lua, OptionHypr, Value, ValueHypr};

pub const KEY: &str = "saisie";

/// Offered layouts (XKB code, French name). Order = order of the ‹ › button.
pub const LAYOUTS: [(&str, &str); 8] = [
    ("fr", n_!("French (AZERTY)")),
    ("be", n_!("Belgian (AZERTY)")),
    ("ch", n_!("Swiss")),
    ("ca", n_!("Canadian French")),
    ("us", n_!("US English (QWERTY)")),
    ("gb", n_!("UK English")),
    ("de", n_!("German (QWERTZ)")),
    ("es", n_!("Spanish")),
];

/// Options read, in the order of the fields of `Input` (names: `bus::hypr::OptionHypr`, never here).
pub const OPTIONS: [OptionHypr; 9] = [
    OptionHypr::Sensitivity,
    OptionHypr::ScrollNatural,
    OptionHypr::BlockNatural,
    OptionHypr::TouchClick,
    OptionHypr::Layout,
    OptionHypr::RepetitionSpeed,
    OptionHypr::RepetitionDelay,
    OptionHypr::FollowMouse,
    OptionHypr::ScrollFactor,
];

#[derive(Clone, Debug, PartialEq)]
pub struct Input {
    /// Pointer speed, -1 to 1 (0 = normal).
    pub speed: f32,
    pub mouse_natural: bool,
    pub block_natural: bool,
    pub touch_click: bool,
    /// Index in `LAYOUTS` (0 if the read code is not there).
    pub layout: usize,
    /// Repeats per second (`repeat_rate`).
    pub repetition: i32,
    /// Wait before repeating, ms (`repeat_delay`).
    pub delay: i32,
    /// Focus follows the pointer (`follow_mouse = 1`) or a click (`0`). Hyprland's 2 and 3 read as « yes ».
    pub follow_mouse: bool,
    /// Wheel scroll multiplier (`scroll_factor`), `SCROLL` bounds by 0.1.
    pub scroll: f32,
}

impl Default for Input {
    /// Hyprland's defaults measured on 29/11 (+ the desktop's fr).
    fn default() -> Self {
        Input { speed: 0.0, mouse_natural: false, block_natural: false, touch_click: true, layout: 0, repetition: 25, delay: 600, follow_mouse: true, scroll: 1.0 }
    }
}

/// Slider bounds (same numbers as ui.slint).
pub const REPETITION: (i32, i32) = (10, 60);
pub const DELAY: (i32, i32) = (150, 1000);
/// Scroll speed bounds (multiplier, step 0.1).
pub const SCROLL: (f32, f32) = (0.2, 3.0);

/// Slider position 0..1 ⇒ scroll multiplier on its 0.1 step.
pub fn scroll_from_position(v: f32) -> f32 {
    ((SCROLL.0 + v.clamp(0.0, 1.0) * (SCROLL.1 - SCROLL.0)) * 10.0).round() / 10.0
}

/// Scroll multiplier ⇒ slider position 0..1.
pub fn scroll_position(f: f32) -> f32 {
    ((f - SCROLL.0) / (SCROLL.1 - SCROLL.0)).clamp(0.0, 1.0)
}

/// Applies the TYPED value of option `o`. Value of another type: nothing changes.
pub fn read_option(s: &mut Input, o: OptionHypr, v: &ValueHypr) {
    match o {
        OptionHypr::Sensitivity => {
            if let Some(f) = v.number() {
                s.speed = (f as f32).clamp(-1.0, 1.0);
            }
        }
        OptionHypr::ScrollNatural => s.mouse_natural = v.yes().unwrap_or(s.mouse_natural),
        OptionHypr::BlockNatural => s.block_natural = v.yes().unwrap_or(s.block_natural),
        OptionHypr::TouchClick => s.touch_click = v.yes().unwrap_or(s.touch_click),
        OptionHypr::Layout => {
            if let Some(c) = v.text() {
                let first = c.split(',').next().unwrap_or("");
                s.layout = LAYOUTS.iter().position(|(k, _)| *k == first).unwrap_or(0);
            }
        }
        OptionHypr::RepetitionSpeed => s.repetition = v.number().map(|n| n as i32).unwrap_or(s.repetition),
        OptionHypr::RepetitionDelay => s.delay = v.number().map(|n| n as i32).unwrap_or(s.delay),
        OptionHypr::FollowMouse => s.follow_mouse = v.yes().unwrap_or(s.follow_mouse),
        OptionHypr::ScrollFactor => {
            if let Some(f) = v.number() {
                s.scroll = (f as f32).clamp(SCROLL.0, SCROLL.1);
            }
        }
        _ => {}
    }
}

/// 🛑 The KEPT line over what `getoption` gave (08/12/2026, same class as route 75): `eval` returns before Hyprland
/// applies, so a key set right after another re-read the OLD live value and dropped the first one from the line.
/// Each field written in the line wins (bounded as in `lua`); a missing one keeps the live value.
pub fn read_kept(s: &mut Input, kept: &str) {
    let v = |p: &str| hypr::kept_value(kept, p);
    let yes = |p: &str| v(p).and_then(|t| t.parse::<bool>().ok());
    let num = |p: &str| v(p).and_then(|t| t.parse::<f64>().ok());
    if let Some(f) = num("input.sensitivity") { s.speed = (f as f32).clamp(-1.0, 1.0); }
    if let Some(b) = yes("input.natural_scroll") { s.mouse_natural = b; }
    if let Some(i) = v("input.kb_layout").and_then(|t| LAYOUTS.iter().position(|(k, _)| *k == t)) { s.layout = i; }
    if let Some(n) = num("input.repeat_rate") { s.repetition = (n as i32).clamp(REPETITION.0, REPETITION.1); }
    if let Some(n) = num("input.repeat_delay") { s.delay = (n as i32).clamp(DELAY.0, DELAY.1); }
    if let Some(b) = yes("input.touchpad.natural_scroll") { s.block_natural = b; }
    if let Some(b) = yes("input.touchpad.tap_to_click") { s.touch_click = b; }
    if let Some(n) = num("input.follow_mouse") { s.follow_mouse = n != 0.0; }
    if let Some(f) = num("input.scroll_factor") { s.scroll = (f as f32).clamp(SCROLL.0, SCROLL.1); }
}

/// SINGLE Lua line (applied AND kept). Values bounded here: a caller cannot slip anything in.
/// Lua written by `bus::hypr::config` (isolated dialect); layout = CLOSED list `LAYOUTS` (`expect` safe).
pub fn lua(s: &Input) -> Lua {
    let d = LAYOUTS.get(s.layout).unwrap_or(&LAYOUTS[0]).0;
    hypr::config(&[
        ("input.sensitivity", Value::Decimal(s.speed.clamp(-1.0, 1.0) as f64, 2)),
        ("input.natural_scroll", Value::Yes(s.mouse_natural)),
        ("input.kb_layout", Value::Text(d.into())),
        ("input.repeat_rate", Value::Integer(s.repetition.clamp(REPETITION.0, REPETITION.1) as i64)),
        ("input.repeat_delay", Value::Integer(s.delay.clamp(DELAY.0, DELAY.1) as i64)),
        ("input.touchpad.natural_scroll", Value::Yes(s.block_natural)),
        ("input.touchpad.tap_to_click", Value::Yes(s.touch_click)),
        ("input.follow_mouse", Value::Integer(i64::from(s.follow_mouse))),
        ("input.scroll_factor", Value::Decimal(f64::from(s.scroll.clamp(SCROLL.0, SCROLL.1)), 1)),
    ])
    .expect("fixed options, layout from the closed list")
}

/// Speed in words: « Normal » at 0, otherwise signed percent (-1 ⇒ « -100 % »).
pub fn text_speed(v: f32) -> String {
    let p = (v * 100.0).round() as i32;
    if p == 0 { tr!("Normal").into() } else { trf!("{}%", format!("{p:+}")) }
}

/// Next (+1) or previous (-1) layout, looping.
pub fn layout_neighbor(i: usize, direction: i32) -> usize {
    let n = LAYOUTS.len() as i32;
    ((i as i32 + direction).rem_euclid(n)) as usize
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Same class as route 75 (08/12): every field written by `lua` is read back by `read_kept`, the touchpad's
    /// `natural_scroll` apart from the mouse's (same leaf name, two tables).
    #[test]
    fn kept_line_round_trip() {
        let chosen = Input { speed: -0.5, mouse_natural: true, block_natural: false, touch_click: false, layout: 4, repetition: 40, delay: 300, follow_mouse: false, scroll: 2.5 };
        let mut live = Input::default();
        read_kept(&mut live, lua(&chosen).text());
        assert_eq!(live, chosen);
        let mut other = Input { block_natural: true, ..Input::default() };
        read_kept(&mut other, "hl.config({ input = { touchpad = { natural_scroll = false }, repeat_rate = 999 } })");
        assert_eq!((other.mouse_natural, other.block_natural, other.repetition), (false, false, REPETITION.1));
    }

    #[test]
    fn reads_measured_hyprland_replies() {
        let mut s = Input::default();
        let v = |j: &str| hypr::value_option(j).expect("readable answer");
        read_option(&mut s, OptionHypr::Sensitivity, &v(r#"{"option":"input:sensitivity","float":-0.250000,"set":true}"#));
        read_option(&mut s, OptionHypr::TouchClick, &v(r#"{"option":"input:touchpad:tap-to-click","bool":false,"set":true}"#));
        read_option(&mut s, OptionHypr::Layout, &v(r#"{"option":"input:kb_layout","str":"us,fr","set":true}"#));
        read_option(&mut s, OptionHypr::RepetitionSpeed, &v(r#"{"option":"input:repeat_rate","int":40,"set":true}"#));
        assert_eq!(hypr::value_option("not json"), None, "unreadable answer: nothing to apply");
        assert_eq!(s.speed, -0.25);
        assert!(!s.touch_click);
        assert_eq!(LAYOUTS[s.layout].0, "us", "first layout of the read list");
        assert_eq!((s.repetition, s.delay), (40, 600), "unreadable answer: nothing changes");
        read_option(&mut s, OptionHypr::FollowMouse, &v(r#"{"option":"input:follow_mouse","int":0,"set":true}"#));
        read_option(&mut s, OptionHypr::ScrollFactor, &v(r#"{"option":"input:scroll_factor","float":1.500000,"set":true}"#));
        assert_eq!((s.follow_mouse, s.scroll), (false, 1.5));
    }

    #[test]
    fn lua_line_is_bounded_and_carries_measured_names() {
        let s = Input { speed: 3.0, repetition: 500, delay: 1, layout: 99, ..Input::default() };
        let l = lua(&s).text().to_string();
        assert!(l.contains("sensitivity = 1.00") && l.contains("repeat_rate = 60") && l.contains("repeat_delay = 150"), "{l}");
        assert!(l.contains("kb_layout = \"fr\""), "index outside the list: the first");
        assert!(l.contains("tap_to_click = true") && !l.contains("tap-to-click"), "measured Lua name");
        assert!(!l.contains('\n'));
        assert!(l.contains("follow_mouse = 1") && l.contains("scroll_factor = 1.0"), "defaults: focus follows, normal speed: {l}");
        let off = lua(&Input { follow_mouse: false, scroll: 9.0, ..Input::default() }).text().to_string();
        assert!(off.contains("follow_mouse = 0") && off.contains("scroll_factor = 3.0"), "click to focus, speed bounded: {off}");
        assert_eq!((scroll_from_position(0.0), scroll_from_position(1.0), scroll_from_position(0.3)), (0.2, 3.0, 1.0));
        assert!((scroll_position(1.0) - 0.8 / 2.8).abs() < 1e-6);
        assert_eq!(layout_neighbor(0, -1), LAYOUTS.len() - 1);
        assert_eq!(layout_neighbor(LAYOUTS.len() - 1, 1), 0);
        assert_eq!((text_speed(0.0).as_str(), text_speed(-0.25).as_str(), text_speed(0.5).as_str()), ("Normal", "-25%", "+50%"));
    }
}
