//! Settings > Mouse and keyboard (29/11/2026): PURE logic (reading of `getoption`, Lua line to apply).
//!
//! Applied at once by `hyprctl eval <lua>` and kept by the door `crate::settings_hypr` (key `CLE`): the SAME
//! line serves both, never two writes that diverge.
//! 🛑 Names MEASURED in Hyprland 0.57 (VM, 29/11): in Lua `touchpad = { tap_to_click = .. }` (`["tap-to-click"]` is
//! refused: « unknown config key »); when reading `getoption input:touchpad:tap-to-click`. DO NOT « harmonise ».
//! ⚠️ The layout comes from the system's own list (`layouts.rs`): no free string enters the kept Lua. 🛑 It is written
//! ONLY once chosen here: the PC's own layout (`/usr/lib/coquille/pc.lua`) belongs to it, a mouse change keeps it.

use super::layouts::{self, Chosen};
use coquille_foundation::{tr, trf};
use crate::bus::hypr::{self, Lua, OptionHypr, Value, ValueHypr};

pub const KEY: &str = "saisie";

/// Options read, in the order of the fields of `Input` (names: `bus::hypr::OptionHypr`, never here).
pub const OPTIONS: [OptionHypr; 11] = [
    OptionHypr::Sensitivity,
    OptionHypr::ScrollNatural,
    OptionHypr::BlockNatural,
    OptionHypr::TouchClick,
    OptionHypr::Layout,
    OptionHypr::Variant,
    OptionHypr::Options,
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
    /// Layout CHOSEN here; `None` = never chosen, the PC keeps its own.
    pub layout: Option<Chosen>,
    /// The layout in use, as Hyprland answers it (`fr`, `fr(bepo)`).
    pub system_layout: String,
    /// Sticky keys (Settings > Accessibility): Shift, Ctrl, Alt, Super pressed one after the other.
    pub sticky: bool,
    /// The XKB options in use, as Hyprland answers them: those of the PC are kept, whatever is chosen here.
    pub system_options: String,
    /// Repeats per second (`repeat_rate`).
    pub repetition: i32,
    /// Wait before repeating, ms (`repeat_delay`).
    pub delay: i32,
    /// Focus follows the pointer (`follow_mouse = 1`) or a click (`2`, the default: the wheel
    /// still serves the window under the pointer). 0 and 3 read as « a click ».
    pub follow_mouse: bool,
    /// Wheel scroll multiplier (`scroll_factor`), `SCROLL` bounds by 0.1.
    pub scroll: f32,
}

impl Default for Input {
    /// Hyprland's defaults measured on 29/11.
    fn default() -> Self {
        Input { speed: 0.0, mouse_natural: false, block_natural: false, touch_click: true, layout: None, system_layout: String::new(), sticky: false, system_options: String::new(), repetition: 25, delay: 600, follow_mouse: false, scroll: 1.0 }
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

/// XKB option of the sticky keys: our own rule (`coquille/xkb/`), libxkbcommon has the action, no layout uses it.
pub const STICKY: &str = "coquille:sticky";

/// XKB options to apply: those of the PC, then the switch between two layouts (without Latin letters) and the sticky
/// keys, each only if chosen. 🛑 Only maker of this list: two writers would each drop the other's option.
pub fn options(s: &Input) -> String {
    let toggle = s.layout.as_ref().map(|c| c.xkb().2);
    let safe = |w: &&str| !w.is_empty() && w.bytes().all(|b| b.is_ascii_alphanumeric() || b"_:-+().".contains(&b));
    let kept = |w: &&str| *w != STICKY && !(toggle.is_some() && *w == layouts::TOGGLE);
    let ours = [toggle.unwrap_or_default(), if s.sticky { STICKY } else { "" }];
    s.system_options.split(',').map(str::trim).filter(safe).filter(kept).chain(ours).filter(|w| !w.is_empty()).collect::<Vec<_>>().join(",")
}

/// The state read NOW (section entered, switch toggled), never at rest: Hyprland's REAL one, then the KEPT line over it
/// (`read_kept`): the live value lags an `eval` just sent.
pub fn now(ctx: &crate::piece::Context) -> Input {
    let mut s = Input::default();
    for o in OPTIONS {
        if let Some(v) = ctx.option_hypr(o) {
            read_option(&mut s, o, &v);
        }
    }
    if let Some(k) = crate::settings_hypr::get(KEY) {
        read_kept(&mut s, &k);
    }
    s
}

/// Kept in the form `options` writes (no space, no empty word): « a, b » is not a change to write back.
fn read_options(s: &mut Input, options: &str) {
    let words: Vec<_> = options.split(',').map(str::trim).filter(|w| !w.is_empty()).collect();
    s.sticky = words.contains(&STICKY);
    s.system_options = words.join(",");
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
                s.system_layout = layouts::id_of(c, "");
            }
        }
        // Read after the layout (order of `OPTIONS`).
        OptionHypr::Variant => {
            if let Some(c) = v.text() {
                s.system_layout = layouts::id_of(layouts::split(&s.system_layout).0, c);
            }
        }
        OptionHypr::Options => {
            if let Some(c) = v.text() {
                read_options(s, c);
            }
        }
        OptionHypr::RepetitionSpeed => s.repetition = v.number().map(|n| n as i32).unwrap_or(s.repetition),
        OptionHypr::RepetitionDelay => s.delay = v.number().map(|n| n as i32).unwrap_or(s.delay),
        OptionHypr::FollowMouse => s.follow_mouse = v.number().map_or(s.follow_mouse, |n| n == 1.0),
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
    if let Some(l) = v("input.kb_layout") {
        let id = layouts::id_of(&l, &v("input.kb_variant").unwrap_or_default());
        if !id.is_empty() { s.layout = Some(Chosen { id, latin: !l.contains(',') }); }
    }
    if let Some(o) = v("input.kb_options") { read_options(s, &o); }
    if let Some(n) = num("input.repeat_rate") { s.repetition = (n as i32).clamp(REPETITION.0, REPETITION.1); }
    if let Some(n) = num("input.repeat_delay") { s.delay = (n as i32).clamp(DELAY.0, DELAY.1); }
    if let Some(b) = yes("input.touchpad.natural_scroll") { s.block_natural = b; }
    if let Some(b) = yes("input.touchpad.tap_to_click") { s.touch_click = b; }
    if let Some(n) = num("input.follow_mouse") { s.follow_mouse = n == 1.0; }
    if let Some(f) = num("input.scroll_factor") { s.scroll = (f as f32).clamp(SCROLL.0, SCROLL.1); }
}

/// SINGLE Lua line (applied AND kept) of a change: what the user chose, never the page's other values
/// (`hypr::config_chosen`). `kept` = the line kept so far. `None` = nothing chosen.
pub fn lua_chosen(before: &Input, after: &Input, kept: Option<&str>) -> Option<Lua> {
    hypr::config_chosen(&page(before), &page(after), kept)
}

/// Every option of the page. Values bounded here: a caller cannot slip anything in. The layout went through
/// `layouts::id_of` or the system's list (letters, digits, `_`, `-`), its variant always written with it: the PC's variant
/// belongs to the PC's layout.
fn page(s: &Input) -> Vec<(&'static str, Value)> {
    let mut options = vec![
        ("input.sensitivity", Value::Decimal(s.speed.clamp(-1.0, 1.0) as f64, 2)),
        ("input.natural_scroll", Value::Yes(s.mouse_natural)),
        ("input.repeat_rate", Value::Integer(s.repetition.clamp(REPETITION.0, REPETITION.1) as i64)),
        ("input.repeat_delay", Value::Integer(s.delay.clamp(DELAY.0, DELAY.1) as i64)),
        ("input.touchpad.natural_scroll", Value::Yes(s.block_natural)),
        ("input.touchpad.tap_to_click", Value::Yes(s.touch_click)),
        ("input.follow_mouse", Value::Integer(if s.follow_mouse { 1 } else { 2 })),
        ("input.scroll_factor", Value::Decimal(f64::from(s.scroll.clamp(SCROLL.0, SCROLL.1)), 1)),
    ];
    if let Some(c) = &s.layout {
        let (layout, variant, _) = c.xkb();
        options.push(("input.kb_layout", Value::Text(layout)));
        options.push(("input.kb_variant", Value::Text(variant)));
    }
    // Written once something here changes them (or is on): untouched, the PC's own stay in its own file.
    let xkb = self::options(s);
    if xkb != s.system_options || s.sticky || s.layout.as_ref().is_some_and(|c| !c.latin) {
        options.push(("input.kb_options", Value::Text(xkb)));
    }
    options
}

/// Speed in words: « Normal » at 0, otherwise signed percent (-1 ⇒ « -100 % »).
pub fn text_speed(v: f32) -> String {
    let p = (v * 100.0).round() as i32;
    if p == 0 { tr!("Normal").into() } else { trf!("{}%", format!("{p:+}")) }
}

/// The layout in use (key `keyboard-layout`): the one chosen here, else the PC's own.
pub fn layout_shown(s: &Input) -> &str {
    s.layout.as_ref().map_or(&s.system_layout, |c| &c.id)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The whole page in one line, as kept before 30/12/2026.
    fn lua(s: &Input) -> Lua {
        hypr::config(&page(s)).expect("fixed options, layout from the system's list")
    }

    /// Paid on the real PC (30/12): a mouse speed kept the day's `follow_mouse` with it, and the corrected default never came.
    #[test]
    fn only_what_the_user_changed_is_kept() {
        let start = Input::default();
        let faster = Input { speed: 0.5, ..start.clone() };
        let first = lua_chosen(&start, &faster, None).expect("one change");
        assert_eq!(first.text(), "hl.config({ input = { sensitivity = 0.50 } })");
        let wheel = Input { scroll: 2.0, ..faster.clone() };
        let second = lua_chosen(&faster, &wheel, Some(first.text())).expect("two changes");
        assert_eq!(second.text(), "hl.config({ input = { sensitivity = 0.50, scroll_factor = 2.0 } })", "the earlier choice stays");
        let back = lua_chosen(&wheel, &Input { speed: 0.0, ..wheel.clone() }, Some(second.text())).expect("a choice too");
        assert_eq!(back.text(), "hl.config({ input = { sensitivity = 0.00, scroll_factor = 2.0 } })", "set back by hand: applied and kept");
        let layout = Input { layout: Some(Chosen { id: "fr".into(), latin: true }), ..start.clone() };
        assert_eq!(lua_chosen(&start, &layout, None).expect("layout").text(), "hl.config({ input = { kb_layout = \"fr\", kb_variant = \"\" } })", "the variant goes with its layout");
        assert_eq!(lua_chosen(&start, &start, None), None, "nothing changed, nothing kept");
    }

    /// Same class as route 75 (08/12): every field written by `lua` is read back by `read_kept`, the touchpad's
    /// `natural_scroll` apart from the mouse's (same leaf name, two tables).
    #[test]
    fn kept_line_round_trip() {
        let ru = Input { layout: Some(Chosen { id: "ru(phonetic)".into(), latin: false }), ..Input::default() };
        let mut again = Input::default();
        read_kept(&mut again, lua(&ru).text());
        assert_eq!(again, Input { system_options: layouts::TOGGLE.into(), ..ru }, "a layout without Latin letters keeps its US companion");
        let chosen = Input { speed: -0.5, mouse_natural: true, block_natural: false, touch_click: false, layout: Some(Chosen { id: "fr(bepo)".into(), latin: true }), system_layout: String::new(), sticky: true, system_options: STICKY.into(), repetition: 40, delay: 300, follow_mouse: true, scroll: 2.5 };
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
        assert_eq!((&s.layout, layout_shown(&s)), (&None, "fr"), "last layout of the read list, nothing chosen");
        read_option(&mut s, OptionHypr::Variant, &v(r#"{"option":"input:kb_variant","str":",bepo","set":true}"#));
        assert_eq!(layout_shown(&s), "fr(bepo)");
        assert_eq!((s.repetition, s.delay), (40, 600), "unreadable answer: nothing changes");
        read_option(&mut s, OptionHypr::FollowMouse, &v(r#"{"option":"input:follow_mouse","int":1,"set":true}"#));
        assert!(s.follow_mouse, "1 = the pointer decides");
        read_option(&mut s, OptionHypr::FollowMouse, &v(r#"{"option":"input:follow_mouse","int":2,"set":true}"#));
        read_option(&mut s, OptionHypr::ScrollFactor, &v(r#"{"option":"input:scroll_factor","float":1.500000,"set":true}"#));
        assert_eq!((s.follow_mouse, s.scroll), (false, 1.5));
    }

    #[test]
    fn lua_line_is_bounded_and_carries_measured_names() {
        let s = Input { speed: 3.0, repetition: 500, delay: 1, layout: Some(Chosen { id: "us".into(), latin: true }), ..Input::default() };
        let l = lua(&s).text().to_string();
        assert!(l.contains("sensitivity = 1.00") && l.contains("repeat_rate = 60") && l.contains("repeat_delay = 150"), "{l}");
        assert!(l.contains("kb_layout = \"us\"") && l.contains("kb_variant = \"\"") && !l.contains("kb_options"), "a chosen layout leaves with its variant: {l}");
        let greek = lua(&Input { layout: Some(Chosen { id: "gr".into(), latin: false }), ..Input::default() }).text().to_string();
        assert!(greek.contains("kb_layout = \"us,gr\"") && greek.contains("kb_options = \"grp:alt_shift_toggle\""), "a password can still be typed: {greek}");
        assert!(l.contains("tap_to_click = true") && !l.contains("tap-to-click"), "measured Lua name");
        assert!(!l.contains('\n'));
        assert!(l.contains("follow_mouse = 2") && l.contains("scroll_factor = 1.0"), "defaults: focus by click, normal speed: {l}");
        let off = lua(&Input { follow_mouse: true, scroll: 9.0, ..Input::default() }).text().to_string();
        assert!(off.contains("follow_mouse = 1") && off.contains("scroll_factor = 3.0"), "focus follows, speed bounded: {off}");
        assert_eq!((scroll_from_position(0.0), scroll_from_position(1.0), scroll_from_position(0.3)), (0.2, 3.0, 1.0));
        assert!((scroll_position(1.0) - 0.8 / 2.8).abs() < 1e-6);
        assert_eq!((text_speed(0.0).as_str(), text_speed(-0.25).as_str(), text_speed(0.5).as_str()), ("Normal", "-25%", "+50%"));
    }

    /// Sticky keys on then off: the PC's own options stay, nothing of ours is left behind.
    #[test]
    fn sticky_keys_join_the_pcs_own_options() {
        let mut s = Input::default();
        read_option(&mut s, OptionHypr::Options, &ValueHypr::Text("compose:menu, caps:escape".into()));
        assert!(!s.sticky && !lua(&s).text().contains("kb_options"), "untouched: not written");
        s.sticky = true;
        assert_eq!(options(&s), "compose:menu,caps:escape,coquille:sticky");
        s.layout = Some(Chosen { id: "ru".into(), latin: false });
        assert_eq!(options(&s), "compose:menu,caps:escape,grp:alt_shift_toggle,coquille:sticky");
        assert!(lua(&s).text().contains("kb_options = \"compose:menu,caps:escape,grp:alt_shift_toggle,coquille:sticky\""));
        let mut again = Input::default();
        read_kept(&mut again, lua(&s).text());
        assert!(again.sticky, "read again from the kept line");
        let off = Input { sticky: false, layout: Some(Chosen { id: "fr".into(), latin: true }), ..again };
        assert_eq!(options(&off), "compose:menu,caps:escape", "back to the PC's own");
        assert!(lua(&off).text().contains("kb_options = \"compose:menu,caps:escape\""), "written: the live one must go");
        assert_eq!(options(&Input { system_options: "a\"b,grp:alt_shift_toggle".into(), ..Input::default() }), "grp:alt_shift_toggle", "unsafe word dropped, the PC's own toggle kept");
    }

    /// The PC's own layout is shown and survives every other change of the page.
    #[test]
    fn the_pcs_own_layout_is_never_rewritten() {
        let mut s = Input::default();
        read_option(&mut s, OptionHypr::Layout, &ValueHypr::Text("it".into()));
        read_kept(&mut s, "hl.config({ input = { sensitivity = 0.50 } })");
        assert_eq!((&s.layout, layout_shown(&s)), (&None, "it"));
        let l = lua(&Input { mouse_natural: true, ..s.clone() }).text().to_string();
        assert!(!l.contains("kb_layout") && !l.contains("kb_variant"), "nothing chosen, nothing written: {l}");
        s.layout = Some(Chosen { id: "de".into(), latin: true });
        assert_eq!(layout_shown(&s), "de", "the choice wins over the live value");
    }
}
