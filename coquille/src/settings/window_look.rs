//! Settings > Wallpaper > Windows (gap « corners, gaps, border », 07/12/2026): PURE logic (reading of
//! `getoption`, Lua line to apply AND keep through `ctx.set_hypr(KEY, …)`, the same line for both).
//! - Four values, in this order everywhere: 0 `decoration.rounding`, 1 `general.gaps_in`, 2 `general.gaps_out`,
//!   3 `general.border_size`. Defaults = hyprland.lua (rounding 8, gaps 6 / 14, border 1).
//! - 🛑 Values bounded HERE (`BOUNDS`): a caller (window, key, agent) cannot slip anything else into the kept Lua.
//! - ⚠️ `gaps_in`/`gaps_out` are CSS gaps: 0.57.2 answers `css` with the four sides GLUED (« 7777 », « 14141414 »,
//!   measured 08/12): unreadable, never read. The Lua line writes ONE integer (form already used by `hypr::mode_game`).
//! - 🛑 The KEPT line WINS over `getoption` (`read_kept`, 08/12/2026, route 75): `hyprctl eval` returns BEFORE
//!   Hyprland applies, so a key set right after another read the OLD live value and rewrote the line without it (six
//!   keys in a row: gaps 6 / 14 kept instead of 7 / 9). The line is what the user chose; live values fill the rest.
//! - 🛑 Game mode reads this kept line back when a fullscreen ends (`hypr::mode_game(false)`, integers after
//!   `gaps_in = `, `gaps_out = `, `border_size = `): if you change the form of `lua`, keep these three `name = N`.

use crate::bus::hypr::{self, Lua, OptionHypr, Value, ValueHypr};

/// Key of the `settings_hypr` door (one kept Lua line). SINGLE copy in the socle: game mode reads it too.
pub const KEY: &str = crate::settings_hypr::KEY_LOOK;

/// Options read at the section's entry, in the order of `Look::values`.
pub const OPTIONS: [OptionHypr; 4] = [OptionHypr::Rounding, OptionHypr::GapsIn, OptionHypr::GapsOut, OptionHypr::BorderSize];

/// Dotted Lua paths, same order.
const PATHS: [&str; 4] = ["decoration.rounding", "general.gaps_in", "general.gaps_out", "general.border_size"];

/// Bounds in pixels, same order (sliders 0..1 map onto them).
pub const BOUNDS: [(i32, i32); 4] = [(0, 20), (0, 20), (0, 40), (0, 4)];

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Look {
    pub values: [i32; 4],
}

impl Default for Look {
    /// hyprland.lua's values (rounding 8, gaps_in 6, gaps_out 14, border_size 1).
    fn default() -> Self {
        Look { values: [8, 6, 14, 1] }
    }
}

fn index(o: OptionHypr) -> Option<usize> {
    OPTIONS.iter().position(|x| *x == o)
}

fn bound(i: usize, v: i32) -> i32 {
    let (lo, hi) = BOUNDS[i.min(3)];
    v.clamp(lo, hi)
}

/// Applies the TYPED value of option `o` (number, or CSS gap text « 6 6 6 6 »: its first number). Other: nothing.
pub fn read_option(a: &mut Look, o: OptionHypr, v: &ValueHypr) {
    let Some(i) = index(o) else { return };
    let n = v.number().or_else(|| v.text().and_then(|t| t.split_whitespace().next()).and_then(|w| w.parse::<f64>().ok()));
    if let Some(n) = n {
        a.values[i] = bound(i, n.round() as i32);
    }
}

/// The KEPT line (`settings_hypr::get(KEY)`) over what `getoption` gave: each integer written after `rounding = `,
/// `gaps_in = `, `gaps_out = `, `border_size = ` wins (bounded); a missing one keeps the live value.
pub fn read_kept(a: &mut Look, kept: &str) {
    for (i, p) in PATHS.iter().enumerate() {
        let name = p.rsplit('.').next().unwrap_or(p);
        if let Some(n) = hypr::kept_integer(kept, name) {
            a.values[i] = bound(i, i32::try_from(n).unwrap_or(i32::MAX));
        }
    }
}

/// Slider position 0..1 of value `which` ⇒ pixels (bounded, rounded).
pub fn from_position(which: usize, v: f32) -> i32 {
    let (lo, hi) = BOUNDS[which.min(3)];
    lo + (v.clamp(0.0, 1.0) * (hi - lo) as f32).round() as i32
}

/// Pixels ⇒ slider position 0..1.
pub fn position(which: usize, px: i32) -> f32 {
    let (lo, hi) = BOUNDS[which.min(3)];
    (bound(which, px) - lo) as f32 / (hi - lo) as f32
}

/// SINGLE Lua line (applied AND kept) of a change: what the user chose, never the page's other values
/// (`hypr::config_chosen`). `kept` = the line kept so far. `None` = nothing chosen.
pub fn lua_chosen(before: &Look, after: &Look, kept: Option<&str>) -> Option<Lua> {
    hypr::config_chosen(&page(before), &page(after), kept)
}

/// Every option of the page, bounded.
fn page(a: &Look) -> Vec<(&'static str, Value)> {
    PATHS.iter().enumerate().map(|(i, p)| (*p, Value::Integer(i64::from(bound(i, a.values[i]))))).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The whole page in one line, as kept before 30/12/2026.
    fn lua(a: &Look) -> Lua {
        hypr::config(&page(a)).expect("fixed options, integers")
    }

    #[test]
    fn only_what_the_user_changed_is_kept() {
        let start = Look::default();
        let gaps = Look { values: [8, 3, 14, 1] };
        let first = lua_chosen(&start, &gaps, None).expect("one change");
        assert_eq!(first.text(), "hl.config({ general = { gaps_in = 3 } })");
        let border = lua_chosen(&gaps, &Look { values: [8, 3, 14, 2] }, Some(first.text())).expect("two changes");
        assert_eq!(border.text(), "hl.config({ general = { gaps_in = 3, border_size = 2 } })");
        assert_eq!(
            hypr::mode_game_with(false, Some(first.text())).text(),
            "hl.config({ animations = { enabled = true }, general = { gaps_in = 3, gaps_out = 14, border_size = 1 } })",
            "game mode: the choice, then the shipped values"
        );
    }

    #[test]
    fn lua_line_is_bounded_and_complete() {
        assert_eq!(
            lua(&Look::default()).text(),
            "hl.config({ decoration = { rounding = 8 }, general = { gaps_in = 6, gaps_out = 14, border_size = 1 } })"
        );
        let l = lua(&Look { values: [99, -3, 41, 7] }).text().to_string();
        assert!(l.contains("rounding = 20") && l.contains("gaps_in = 0") && l.contains("gaps_out = 40") && l.contains("border_size = 4"), "{l}");
        assert_eq!((from_position(0, 0.4), from_position(2, 1.0), from_position(3, 2.0), from_position(1, -1.0)), (8, 40, 4, 0));
        assert_eq!(position(3, 1), 0.25);
    }

    /// CONTRACT with game mode: the line kept here is the one `mode_game(false)` reads back (values chosen win).
    #[test]
    fn game_mode_end_reads_the_kept_line() {
        let l = lua(&Look { values: [5, 3, 22, 2] });
        assert_eq!(
            hypr::mode_game_with(false, Some(l.text())).text(),
            "hl.config({ animations = { enabled = true }, general = { gaps_in = 3, gaps_out = 22, border_size = 2 } })"
        );
    }

    /// Route 75's red (08/12): six keys in a row lost the gaps because each re-read the live value Hyprland had not
    /// applied yet. The kept line is read back over the live one: what was chosen survives the next key.
    #[test]
    fn kept_line_wins_over_the_live_value() {
        let mut a = Look { values: [3, 6, 14, 1] };
        read_kept(&mut a, lua(&Look { values: [3, 7, 9, 2] }).text());
        assert_eq!(a.values, [3, 7, 9, 2], "the kept line is what the user chose");
        let mut b = Look { values: [12, 6, 14, 1] };
        read_kept(&mut b, "hl.config({ general = { gaps_in = 99 } })");
        assert_eq!(b.values, [12, 20, 14, 1], "missing integers keep the live value; bounds still hold");
    }

    #[test]
    fn reads_numbers_and_css_gaps() {
        let mut a = Look::default();
        let v = |j: &str| hypr::value_option(j).expect("readable answer");
        read_option(&mut a, OptionHypr::Rounding, &v(r#"{"option":"decoration:rounding","int":12,"set":true}"#));
        read_option(&mut a, OptionHypr::GapsIn, &v(r#"{"option":"general:gaps_in","custom":"3 3 3 3","set":true}"#));
        read_option(&mut a, OptionHypr::BorderSize, &v(r#"{"option":"general:border_size","int":9,"set":true}"#));
        read_option(&mut a, OptionHypr::GapsOut, &v(r#"{"str":"wide"}"#));
        read_option(&mut a, OptionHypr::Animations, &v(r#"{"int":0}"#));
        assert_eq!(a.values, [12, 3, 14, 4], "CSS gap: first number; out of bounds clamped; unreadable or foreign: nothing");
    }
}
