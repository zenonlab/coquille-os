//! DISPLAYS section: reading by the Hyprland request `j/monitors` (one-off, on opening the section),
//! applied WITHOUT restarting through `hyprctl eval 'hl.monitor({...})'` (Lua config of Hyprland 0.57: same form as
//! the `hl.monitor` line of hyprland.lua). PURE functions, tested.
//! Persistent: the line is KEPT then applied by the single door `Context::set_hypr` (key `ecran:<name>`,
//! read again at start by hyprland.lua; guard tests/statique/62-reglages-persistants.sh).
//! 🛑 The display name goes INTO Lua code: it is validated (letters, digits, « - », « _ »); never copied raw.

use coquille_foundation::{tr, trf};
use crate::bus::hypr::{self, Lua};
use crate::bus::hypr::Desktop;
use crate::bus::monitors::Monitor;

#[derive(Clone, Debug, PartialEq)]
pub struct Screen {
    pub name: String,
    pub description: String,
    pub width: u32,
    pub height: u32,
    pub frequency: f64,
    pub x: i32,
    pub y: i32,
    pub scale: f64,
    /// Modes offered by the display, Hyprland form « 2560x1440@143.91Hz ».
    pub modes: Vec<String>,
    /// REAL advanced options (j/monitors; « fullscreen only » read again in the kept line: `fix_by_guard`).
    pub advance: Advance,
}


/// Offered scales (the desktop is at 1; HiDPI not handled by the shell, declared in the skill).
pub const SCALES: [f64; 5] = [1.0, 1.25, 1.5, 1.75, 2.0];

/// Displays of the page, from the bus's TYPED `Moniteur` (`ctx.screens_hypr(Which::WithOff)`, off ones included).
pub fn from_monitors(v: &[Monitor]) -> Vec<Screen> {
    v.iter()
        .map(|m| Screen {
            name: m.name.clone(),
            description: m.description.clone(),
            width: m.width,
            height: m.height,
            frequency: m.frequency,
            x: m.x,
            y: m.y,
            scale: m.scale,
            modes: m.modes.clone(),
            advance: Advance {
                off: m.off,
                rotation: match m.rotation { 1 => Rotation::Portrait, 2 => Rotation::LandscapeReturns, 3 => Rotation::PortraitReturns, _ => Rotation::Landscape },
                copy_of: m.copy_of.clone(),
                variable: if m.vrr { Variable::Yes } else { Variable::Non },
                ten_bits: m.ten_bits,
                // Not read from j/monitors (field not measured): the kept line is authoritative (`fix_by_guard`).
                hdr: false,
            },
        })
        .collect()
}

/// Trials: answer `j/monitors` ⇒ displays of the page (through the ONLY reader, `bus::monitors`).
#[cfg(test)]
pub fn read_screens(json: &str) -> Result<Vec<Screen>, String> {
    crate::bus::monitors::read_monitors(json).map(|v| from_monitors(&v))
}

/// « 2560x1440@143.91Hz » ⇒ (2560, 1440, 143.91).
pub fn split_mode(m: &str) -> Option<(u32, u32, f64)> {
    let (size, freq) = m.trim_end_matches("Hz").split_once('@')?;
    let (l, h) = size.split_once('x')?;
    Some((l.parse().ok()?, h.parse().ok()?, freq.parse().ok()?))
}

/// Shown text: « 2560 × 1440 · 144 Hz ».
pub fn mode_readable(l: u32, h: u32, f: f64) -> String {
    format!("{l} × {h} · {} Hz", f.round() as i64)
}

/// Index of the current mode in `modes` (same size, closest refresh rate), otherwise 0.
pub fn index_mode(e: &Screen) -> usize {
    e.modes
        .iter()
        .enumerate()
        .filter_map(|(i, m)| split_mode(m).map(|(l, h, f)| (i, l, h, f)))
        .filter(|&(_, l, h, _)| l == e.width && h == e.height)
        .min_by(|a, b| (a.3 - e.frequency).abs().total_cmp(&(b.3 - e.frequency).abs()))
        .map_or(0, |(i, ..)| i)
}

/// Next step in a circular list (`delta` = ±1).
pub fn step(i: usize, n: usize, delta: i32) -> usize {
    if n == 0 {
        return 0;
    }
    (i as i64 + delta as i64).rem_euclid(n as i64) as usize
}

/// Index of the closest scale in `SCALES`.
pub fn index_scale(e: f64) -> usize {
    SCALES.iter().enumerate().min_by(|a, b| (a.1 - e).abs().total_cmp(&(b.1 - e).abs())).map_or(0, |(i, _)| i)
}

/// Rotation of the display (`transform` of Hyprland 0.57: 0 to 3; 4 to 7 = mirrors, not offered, like Windows).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Rotation {
    #[default]
    Landscape,
    Portrait,
    LandscapeReturns,
    PortraitReturns,
}

/// Variable refresh rate (FreeSync, `vrr`: 0 no, 1 yes, 2 fullscreen only: the games' choice).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Variable {
    #[default]
    Non,
    Yes,
    FullScreen,
}

/// ADVANCED options of a display, TYPED (doc coquille-ecrans-hyprland.md): `lua_screen` writes them ALL, default included.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Advance {
    pub off: bool,
    pub rotation: Rotation,
    /// Display whose image this one COPIES (duplicate), name validated like `output`.
    pub copy_of: Option<String>,
    pub variable: Variable,
    pub ten_bits: bool,
    /// HDR (OS gap 21/21): OFF by default, said EXPERIMENTAL on screen (Hyprland wiki); applied as a 15 s TRIAL
    /// like every display option (a black screen comes back by itself).
    pub hdr: bool,
}

/// Value shown for HDR (the choice says « experimental »: Hyprland's wiki does).
pub fn hdr_text(on: bool) -> &'static str {
    if on { tr!("On (experimental)") } else { tr!("Disabled") }
}

impl Rotation {
    pub const ALL: [Rotation; 4] = [Rotation::Landscape, Rotation::Portrait, Rotation::LandscapeReturns, Rotation::PortraitReturns];
    pub fn text(self) -> &'static str {
        match self {
            Rotation::Landscape => tr!("Landscape"),
            Rotation::Portrait => tr!("Portrait"),
            Rotation::LandscapeReturns => tr!("Landscape (flipped)"),
            Rotation::PortraitReturns => tr!("Portrait (flipped)"),
        }
    }
}

impl Variable {
    pub const ALL: [Variable; 3] = [Variable::Non, Variable::Yes, Variable::FullScreen];
    pub fn text(self) -> &'static str {
        match self {
            Variable::Non => tr!("Disabled"),
            Variable::Yes => tr!("Always"),
            Variable::FullScreen => tr!("Full-screen games and videos"),
        }
    }
}

/// « Fullscreen only » (`vrr = 2`) reads FALSE in j/monitors outside fullscreen: the KEPT line (single door,
/// read again at start) is authoritative for this choice. Pure.
pub fn fix_by_guard(screens: &mut [Screen], guards: &[(String, String)]) {
    for e in screens.iter_mut() {
        let key = format!("ecran:{}", e.name);
        if guards.iter().any(|(c, l)| *c == key && l.contains(", vrr = 2")) && e.advance.variable == Variable::Non {
            e.advance.variable = Variable::FullScreen;
        }
        // HDR: not read in j/monitors, the kept line says it (written by `bus::hypr::screen`).
        if guards.iter().any(|(c, l)| *c == key && l.contains(r#", cm = "hdr""#)) {
            e.advance.hdr = true;
        }
    }
}

/// Use of a display (Windows: « Extend / Duplicate / Show only on »): CLOSED list computed
/// from the present displays. Copy is only offered towards a display that is ON and does not copy itself. Pure.
#[derive(Clone, Debug, PartialEq)]
pub enum Use {
    Extend,
    Copy(String),
    TurnOff,
}

impl Use {
    pub fn of(a: &Advance) -> Use {
        match (&a.copy_of, a.off) {
            (_, true) => Use::TurnOff,
            (Some(c), _) => Use::Copy(c.clone()),
            (None, false) => Use::Extend,
        }
    }
    pub fn text(&self) -> String {
        match self {
            Use::Extend => tr!("Extend the desktop").into(),
            Use::Copy(c) => trf!("Mirror {}", c),
            Use::TurnOff => tr!("Turned off").into(),
        }
    }
    /// Sets this choice in `a` (the other options stay).
    pub fn set(&self, a: &mut Advance) {
        a.off = *self == Use::TurnOff;
        a.copy_of = match self { Use::Copy(c) => Some(c.clone()), _ => None };
    }
}

pub fn uses(name: &str, screens: &[Screen]) -> Vec<Use> {
    let mut v = vec![Use::Extend];
    v.extend(screens.iter().filter(|e| e.name != name && !e.advance.off && e.advance.copy_of.is_none()).map(|e| Use::Copy(e.name.clone())));
    v.push(Use::TurnOff);
    v
}

/// 🛑 Named refusal: never ZERO display on that extends the desktop (Windows refuses too: nothing left on screen).
pub fn rest_one_desktop(name: &str, choice: &Advance, screens: &[Screen]) -> Result<(), String> {
    let others = screens.iter().filter(|e| e.name != name && !e.advance.off && e.advance.copy_of.is_none()).count();
    if others == 0 && (choice.off || choice.copy_of.is_some()) {
        return Err(trf!("“{}” is the only screen of the desktop: it can be neither turned off nor mirrored", name));
    }
    Ok(())
}

/// Lua code passed to `hyprctl eval` (same form as hyprland.lua). Named refusal of a malformed name or mode.
pub fn lua_apply(name: &str, mode: &str, x: i32, y: i32, scale: f64) -> Result<Lua, String> {
    lua_screen(name, mode, x, y, scale, &Advance::default())
}

/// Like `lua_apply`, with the advanced options. 🛑 Each field comes from a TYPED value (the line is executed
/// at start); the Lua itself is written by `bus::hypr::screen` (Hyprland dialect isolated, 02/12/2026), which
/// writes EACH field, default included (01/12, route 36: « Reset » without `transform` left portrait).
pub fn lua_screen(name: &str, mode: &str, x: i32, y: i32, scale: f64, a: &Advance) -> Result<Lua, String> {
    let m = if a.off { (0, 0, 0.0) } else { split_mode(mode).ok_or_else(|| format!("mode '{mode}' malformed, nothing applied"))? };
    hypr::screen(&hypr::RuleScreen {
        name,
        off: a.off,
        mode: m,
        x,
        y,
        scale,
        rotation: match a.rotation { Rotation::Landscape => 0, Rotation::Portrait => 1, Rotation::LandscapeReturns => 2, Rotation::PortraitReturns => 3 },
        copy_of: a.copy_of.as_deref().unwrap_or(""),
        variable: match a.variable { Variable::Non => 0, Variable::Yes => 1, Variable::FullScreen => 2 },
        ten_bits: a.ten_bits,
        hdr: a.hdr,
    })
}

// ───── Layout, main display (Windows 11: drag the displays, « Identify », « main display ») ─────

/// Rectangle of a display in the DESKTOP, in LOGICAL pixels (size / scale; width and height swapped in portrait:
/// it is the space where Hyprland arranges the `position`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Rect {
    pub x: i32,
    pub y: i32,
    pub l: i32,
    pub h: i32,
}

pub fn size_logic(l: u32, h: u32, scale: f64, r: Rotation) -> (i32, i32) {
    let e = if scale > 0.0 { scale } else { 1.0 };
    let (l, h) = ((l as f64 / e).round() as i32, (h as f64 / e).round() as i32);
    if matches!(r, Rotation::Portrait | Rotation::PortraitReturns) { (h, l) } else { (l, h) }
}

fn overlaps(a: Rect, b: Rect) -> bool {
    a.x < b.x + b.l && b.x < a.x + a.l && a.y < b.y + b.h && b.y < a.y + a.h
}

/// Side where a display is put against another (keyboard choice, named: AT-SPI, AI, tests).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Side {
    Right,
    Left,
    Above,
    Below,
}

impl Side {
    pub const ALL: [Side; 4] = [Side::Right, Side::Left, Side::Above, Side::Below];
    /// Named placement against screen `ecran`, one WHOLE template per side (word order belongs to the catalogue).
    pub fn placement(self, screen: &str) -> String {
        match self {
            Side::Right => trf!("Right of {}", screen),
            Side::Left => trf!("Left of {}", screen),
            Side::Above => trf!("Above {}", screen),
            Side::Below => trf!("Below {}", screen),
        }
    }
}

/// Position of a display `l`×`h` stuck against `o` on side `c`, edges aligned (top on the right/left, left above/below).
pub fn paste(l: i32, h: i32, o: Rect, c: Side) -> (i32, i32) {
    match c {
        Side::Right => (o.x + o.l, o.y),
        Side::Left => (o.x - l, o.y),
        Side::Above => (o.x, o.y - h),
        Side::Below => (o.x, o.y + o.h),
    }
}

/// 🛑 A display that EXTENDS the desktop is NEVER applied over another one (13/12/2026, measured in the VM: « Extend »
/// after « Mirror » sent the mirrored position 0x0, Virtual-2 lay over Virtual-1 and the mouse could not reach it). If
/// the wanted rectangle overlaps an extending display, it goes to the RIGHT of the right-most one (Windows' default
/// when a duplicate is extended). Mirror or off: the position is the copied one, unchanged. Pure.
pub fn position_free(name: &str, wanted: Rect, choice: &Advance, screens: &[Screen]) -> (i32, i32) {
    if choice.off || choice.copy_of.is_some() {
        return (wanted.x, wanted.y);
    }
    let others: Vec<Rect> = screens
        .iter()
        .filter(|e| e.name != name && !e.advance.off && e.advance.copy_of.is_none())
        .map(|e| {
            let (l, h) = size_logic(e.width, e.height, e.scale, e.advance.rotation);
            Rect { x: e.x, y: e.y, l, h }
        })
        .collect();
    if !others.iter().any(|o| overlaps(wanted, *o)) {
        return (wanted.x, wanted.y);
    }
    match others.iter().copied().max_by_key(|o| o.x + o.l) {
        Some(last) => paste(wanted.l, wanted.h, last, Side::Right),
        None => (wanted.x, wanted.y),
    }
}

/// Gap (logical pixels) under which the magnet aligns two edges (Windows aligns too).
pub const ALIGN: i32 = 48;

/// MAGNET of the mouse drag (Windows 11): dropped position ⇒ the closest position where the display TOUCHES another
/// display by an edge, without overlapping any; edges aligned under `ALIGN`. 🛑 Never a display floating
/// apart nor over another: Hyprland would accept it, the mouse could no longer go there. No other ⇒ (0, 0). Pure.
pub fn snap(wanted: Rect, others: &[Rect]) -> (i32, i32) {
    let align = |v: i32, start: i32, end: i32, size: i32| {
        if (v - start).abs() <= ALIGN {
            start
        } else if (v + size - end).abs() <= ALIGN {
            end - size
        } else {
            v
        }
    };
    let mut best: Option<((i32, i32), i64)> = None;
    for o in others {
        let y = align(wanted.y.clamp(o.y - wanted.h + 1, o.y + o.h - 1), o.y, o.y + o.h, wanted.h);
        let x = align(wanted.x.clamp(o.x - wanted.l + 1, o.x + o.l - 1), o.x, o.x + o.l, wanted.l);
        for (cx, cy) in [(o.x + o.l, y), (o.x - wanted.l, y), (x, o.y - wanted.h), (x, o.y + o.h)] {
            let r = Rect { x: cx, y: cy, ..wanted };
            if others.iter().any(|a| overlaps(r, *a)) {
                continue;
            }
            let d = (cx - wanted.x) as i64 * (cx - wanted.x) as i64 + (cy - wanted.y) as i64 * (cy - wanted.y) as i64;
            if best.is_none_or(|(_, m)| d < m) {
                best = Some(((cx, cy), d));
            }
        }
    }
    best.map_or((0, 0), |(p, _)| p)
}

/// Position choice by keyboard: each side of each other display of the desktop (on, not a copy). Pure.
pub fn placements(name: &str, others: &[(String, Rect)]) -> Vec<(Side, String)> {
    others.iter().filter(|(n, _)| n != name).flat_map(|(n, _)| Side::ALL.iter().map(move |c| (*c, n.clone()))).collect()
}

/// Current placement of a display `r` among `placements` (its position equals the one it gives), otherwise `None` (free). Pure.
pub fn placement_of(r: Rect, choice: &[(Side, String)], others: &[(String, Rect)]) -> Option<usize> {
    choice.iter().position(|(c, n)| others.iter().find(|(a, _)| a == n).is_some_and(|(_, o)| paste(r.l, r.h, *o, *c) == (r.x, r.y)))
}

/// Cell of the preview (Windows: the numbered rectangles): preview pixels, number = rank in the list of displays.
#[derive(Clone, Debug, PartialEq)]
pub struct Case {
    pub name: String,
    pub number: usize,
    pub x: f32,
    pub y: f32,
    pub l: f32,
    pub h: f32,
}

/// Preview of the layout in a box `bl`×`bh`: the whole desktop fits in the centre with a margin (90 %). Returns the
/// cells and the FACTOR (preview pixels per logical pixel), which converts a drag into a real move. Pure.
pub fn preview(screens: &[(String, usize, Rect)], bl: f32, bh: f32) -> (Vec<Case>, f32) {
    if screens.is_empty() {
        return (vec![], 1.0);
    }
    let x0 = screens.iter().map(|e| e.2.x).min().unwrap_or(0);
    let y0 = screens.iter().map(|e| e.2.y).min().unwrap_or(0);
    let x1 = screens.iter().map(|e| e.2.x + e.2.l).max().unwrap_or(1);
    let y1 = screens.iter().map(|e| e.2.y + e.2.h).max().unwrap_or(1);
    let (w, h) = ((x1 - x0).max(1) as f32, (y1 - y0).max(1) as f32);
    let f = (bl * 0.9 / w).min(bh * 0.9 / h);
    let (ox, oy) = ((bl - w * f) / 2.0, (bh - h * f) / 2.0);
    let cases = screens
        .iter()
        .map(|(n, k, r)| Case { name: n.clone(), number: *k, x: ox + (r.x - x0) as f32 * f, y: oy + (r.y - y0) as f32 * f, l: r.l as f32 * f, h: r.h as f32 * f })
        .collect();
    (cases, f)
}

/// Kept key of the main display (door `set_hypr`, read again at start).
pub const KEY_MAIN: &str = "ecran-principal";

/// Main display (Windows: « Make this my main display ») = the display of workspace 1. 🛑 Hyprland has NO
/// « main » field for a display: do not invent one. Lua written by `bus::hypr::screen_main`.
pub fn lua_main(name: &str) -> Result<Lua, String> {
    hypr::screen_main(name)
}

/// TRANSIENT gesture that brings workspace 1 AT ONCE to the main display (the rule only counts at its creation):
/// `ctx.gesture_hypr`, never a kept setting (nothing to keep).
pub fn lua_desktop_1_to(name: &str) -> Result<Lua, String> {
    hypr::desktop_1_to(name)
}

/// READ main display: the kept line is authoritative; otherwise the display that holds workspace 1 (`ctx.desktops_hypr`). Pure.
pub fn main_read(guards: &[(String, String)], desktops: Option<&[Desktop]>) -> Option<String> {
    if let Some((_, l)) = guards.iter().find(|(c, _)| c == KEY_MAIN) {
        let n = l.split("monitor = \"").nth(1).and_then(|r| r.split('"').next());
        if let Some(n) = n.filter(|n| crate::bus::hypr::name_on(n).is_ok()) {
            return Some(n.to_string());
        }
    }
    desktops?.iter().find(|b| b.id == 1).map(|b| b.screen.clone())
}

#[cfg(test)]
mod tests {
    use super::*;

    const TWO: &str = r#"[{"id":0,"name":"DP-1","description":"Ecran 32","width":2560,"height":1440,"refreshRate":143.91200,"x":0,"y":0,"scale":1.00,
        "availableModes":["2560x1440@143.91Hz","2560x1440@59.95Hz","1920x1080@60.00Hz"]},
        {"id":1,"name":"HDMI-A-1","description":"","width":1920,"height":1080,"refreshRate":60.0,"x":2560,"y":0,"scale":1.25,"availableModes":[]}]"#;

    #[test]
    fn reads_two_screens() {
        let e = read_screens(TWO).unwrap();
        assert_eq!(e.len(), 2);
        assert_eq!((e[0].name.as_str(), e[0].width, e[0].modes.len()), ("DP-1", 2560, 3));
        assert_eq!((e[1].x, e[1].scale), (2560, 1.25));
        assert_eq!(index_mode(&e[0]), 0);
        assert_eq!(index_mode(&e[1]), 0, "no mode: 0");
        assert!(read_screens("{}").is_err());
    }

    #[test]
    fn modes_and_step() {
        assert_eq!(split_mode("2560x1440@59.95Hz"), Some((2560, 1440, 59.95)));
        assert_eq!(split_mode("n'importe"), None);
        assert_eq!(mode_readable(2560, 1440, 143.912), "2560 × 1440 · 144 Hz");
        assert_eq!(step(0, 3, -1), 2);
        assert_eq!(step(2, 3, 1), 0);
        assert_eq!(step(0, 0, 1), 0);
        assert_eq!(index_scale(1.3), 1);
        assert_eq!(index_scale(9.0), 4);
    }

    #[test]
    fn valid_lua_and_refusals() {
        assert_eq!(
            lua_apply("DP-1", "2560x1440@143.91Hz", 0, 0, 1.25).unwrap(),
            r#"hl.monitor({ output = "DP-1", mode = "2560x1440@143.91", position = "0x0", scale = 1.25, disabled = false, transform = 0, mirror = "", vrr = 0, bitdepth = 8, cm = "srgb" })"#
        );
        assert!(lua_apply("DP-1\"; os.exit()", "2560x1440@60Hz", 0, 0, 1.0).unwrap_err().contains("malformed"));
        assert!(lua_apply("DP-1", "grand", 0, 0, 1.0).unwrap_err().contains("mode"));
    }

    #[test]
    fn options_advanced_typed() {
        let m = "2560x1440@143.91Hz";
        assert_eq!(lua_screen("DP-1", m, 0, 0, 1.0, &Advance::default()).unwrap(), lua_apply("DP-1", m, 0, 0, 1.0).unwrap());
        // Regression of 01/12: the default line MUST reset each value (an absent field keeps the old one).
        assert!(lua_apply("DP-1", m, 0, 0, 1.0).unwrap().ends_with(", transform = 0, mirror = \"\", vrr = 0, bitdepth = 8, cm = \"srgb\" })"));
        // « Extend » after « Copy »: the copy MUST be erased explicitly (02/12, Hyprland 0.57.2 source).
        let mut a = Advance::default();
        Use::Copy("HDMI-A-1".into()).set(&mut a);
        Use::Extend.set(&mut a);
        assert!(lua_screen("DP-1", m, 0, 0, 1.0, &a).unwrap().contains(r#", mirror = "","#), "Extend without empty mirror = copy kept");
        let a = Advance { rotation: Rotation::Portrait, copy_of: Some("HDMI-A-1".into()), variable: Variable::FullScreen, ten_bits: true, ..Advance::default() };
        assert_eq!(
            lua_screen("DP-1", m, 0, 0, 1.0, &a).unwrap(),
            r#"hl.monitor({ output = "DP-1", mode = "2560x1440@143.91", position = "0x0", scale = 1, disabled = false, transform = 1, mirror = "HDMI-A-1", vrr = 2, bitdepth = 10, cm = "srgb" })"#
        );
        // HDR (gap 21/21): off by default, `cm = "hdr"` + 10 bits when on, read back from the kept line.
        assert!(!Advance::default().hdr);
        let h = lua_screen("DP-1", m, 0, 0, 1.0, &Advance { hdr: true, ..Advance::default() }).unwrap();
        assert!(h.text().ends_with(r#", bitdepth = 10, cm = "hdr" })"#), "{}", h.text());
        let mut e = read_screens(TWO).unwrap();
        fix_by_guard(&mut e, &[("ecran:DP-1".into(), h.text().to_string())]);
        assert_eq!((e[0].advance.hdr, e[1].advance.hdr), (true, false), "HDR read from ITS display's kept line only");
        assert_eq!((hdr_text(false), hdr_text(true)), ("Disabled", "On (experimental)"));
        assert_eq!(lua_screen("DP-1", "n'importe", 0, 0, 1.0, &Advance { off: true, ..Advance::default() }).unwrap(), r#"hl.monitor({ output = "DP-1", disabled = true })"#);
        assert!(lua_screen("DP-1", m, 0, 0, 1.0, &Advance { copy_of: Some("DP-1".into()), ..Advance::default() }).unwrap_err().contains("itself"));
        assert!(lua_screen("DP-1", m, 0, 0, 1.0, &Advance { copy_of: Some("x\"; os.exit()".into()), ..Advance::default() }).unwrap_err().contains("malformed"));
        assert_eq!(lua_screen("DP-1", m, 0, 0, 1.0, &Advance { variable: Variable::Yes, ..Advance::default() }).unwrap().matches("vrr = ").count(), 1);
    }

    #[test]
    fn copy_read_by_screen_number() {
        // MEASURED on 02/12 in the VM (0.57.2): `mirrorOf` = NUMBER (`id`) of the copied display, never its name.
        let j = r#"[{"id":0,"name":"Virtual-1","width":1280,"height":800,"mirrorOf":"none","disabled":false},
            {"id":1,"name":"Virtual-2","width":1920,"height":1080,"mirrorOf":"0","disabled":false}]"#;
        let e = read_screens(j).unwrap();
        assert_eq!(e[1].advance.copy_of.as_deref(), Some("Virtual-1"), "number translated into a name");
        assert_eq!(e[0].advance.copy_of, None);
        assert_eq!(Use::of(&e[1].advance).text(), "Mirror Virtual-1");
        // Unknown number: no invented copy (named « 7 », the line would write a display that does not exist).
        let e = read_screens(r#"[{"id":0,"name":"A","width":1,"height":1,"mirrorOf":"7"}]"#).unwrap();
        assert_eq!(e[0].advance.copy_of, None);
    }

    #[test]
    fn real_state_uses_and_refusals() {
        let j = r#"[{"id":0,"name":"DP-1","width":2560,"height":1440,"transform":1,"vrr":true,"currentFormat":"XRGB2101010","mirrorOf":"none","disabled":false},
            {"id":1,"name":"HDMI-A-1","width":1920,"height":1080,"mirrorOf":"0","disabled":false},{"id":2,"name":"DP-2","width":1920,"height":1080,"disabled":true}]"#;
        let mut e = read_screens(j).unwrap();
        assert_eq!(e[0].advance, Advance { rotation: Rotation::Portrait, variable: Variable::Yes, ten_bits: true, ..Advance::default() });
        assert_eq!((e[1].advance.copy_of.as_deref(), e[2].advance.off), (Some("DP-1"), true));
        assert_eq!(uses("HDMI-A-1", &e), vec![Use::Extend, Use::Copy("DP-1".into()), Use::TurnOff], "neither off nor copying");
        assert!(rest_one_desktop("DP-1", &Advance { off: true, ..Advance::default() }, &e).unwrap_err().contains("only screen"));
        assert!(rest_one_desktop("HDMI-A-1", &Advance { off: true, ..Advance::default() }, &e).is_ok());
        e[0].advance.variable = Variable::Non;
        fix_by_guard(&mut e, &[("ecran:DP-1".into(), r#"hl.monitor({ output = "DP-1", vrr = 2 })"#.into())]);
        assert_eq!(e[0].advance.variable, Variable::FullScreen);
        let mut a = Advance::default();
        Use::Copy("DP-1".into()).set(&mut a);
        assert_eq!((Use::of(&a).text(), a.off), ("Mirror DP-1".to_string(), false));
    }

    #[test]
    fn extend_after_mirror_never_over_another_display() {
        let s = |name: &str, x: i32, copy: Option<&str>| Screen {
            name: name.into(),
            description: String::new(),
            width: if name == "V1" { 1280 } else { 1920 },
            height: if name == "V1" { 800 } else { 1080 },
            frequency: 60.0,
            x,
            y: 0,
            scale: 1.0,
            modes: vec![],
            advance: Advance { copy_of: copy.map(Into::into), ..Advance::default() },
        };
        let screens = [s("V1", 0, None), s("V2", 0, Some("V1"))];
        let wanted = Rect { x: 0, y: 0, l: 1920, h: 1080 };
        assert_eq!(position_free("V2", wanted, &Advance::default(), &screens), (1280, 0), "extended to the right of V1");
        let mirror = Advance { copy_of: Some("V1".into()), ..Advance::default() };
        assert_eq!(position_free("V2", wanted, &mirror, &screens), (0, 0), "a mirror keeps the copied position");
        let apart = Rect { x: 1280, ..wanted };
        assert_eq!(position_free("V2", apart, &Advance::default(), &screens), (1280, 0), "already free: unchanged");
        let off = Advance { off: true, ..Advance::default() };
        assert_eq!(position_free("V2", wanted, &off, &screens), (0, 0), "off: unchanged");
    }

    #[test]
    fn layout_magnet_and_placements() {
        assert_eq!(size_logic(2560, 1440, 1.25, Rotation::Landscape), (2048, 1152));
        assert_eq!(size_logic(1920, 1080, 1.0, Rotation::Portrait), (1080, 1920));
        let a = Rect { x: 0, y: 0, l: 2560, h: 1440 };
        let v = |x, y| Rect { x, y, l: 1920, h: 1080 };
        // Dropped a bit to the right and below: stuck to the right edge, top aligned (gap < ALIGNER).
        assert_eq!(snap(v(2600, 30), &[a]), (2560, 0));
        // Dropped over it, closer to the bottom: never an overlap, put below.
        assert_eq!(snap(v(300, 1200), &[a]), (300, 1440));
        // Dropped far to the left, bottom almost aligned: stuck to the left, BOTTOM aligned.
        assert_eq!(snap(v(-4000, 380), &[a]), (-1920, 360));
        assert_eq!(snap(v(5, 5), &[]), (0, 0), "single display: at the origin");
        let others = vec![("DP-1".to_string(), a)];
        let p = placements("HDMI-A-1", &others);
        assert_eq!(p.len(), 4);
        assert_eq!(placement_of(v(2560, 0), &p, &others), Some(0));
        assert_eq!(placement_of(v(0, 1440), &p, &others), Some(3));
        assert_eq!(placement_of(v(17, 3), &p, &others), None, "position libre");
        assert_eq!(Side::Below.placement("DP-1"), "Below DP-1");
        let (c, f) = preview(&[("DP-1".into(), 1, a), ("HDMI-A-1".into(), 2, v(2560, 0))], 560.0, 200.0);
        assert!((f - 560.0 * 0.9 / 4480.0).abs() < 1e-4);
        assert_eq!((c[1].number, c[0].x.round(), c[1].x.round()), (2, 28.0, 316.0));
        assert!(preview(&[], 560.0, 200.0).0.is_empty());
    }

    #[test]
    fn main_screen_read_and_written() {
        assert_eq!(lua_main("DP-1").unwrap(), r#"hl.workspace_rule({ workspace = "1", monitor = "DP-1", default = true })"#);
        assert_eq!(lua_desktop_1_to("DP-1").unwrap(), r#"hl.dsp.workspace.move({ workspace = "1", monitor = "DP-1" })"#);
        assert!(lua_main("x\"; os.exit()").is_err() && lua_desktop_1_to("").is_err());
        let b = &crate::bus::hypr::desktops_read(r#"[{"id":2,"monitor":"DP-1"},{"id":1,"monitor":"HDMI-A-1"}]"#).unwrap()[..];
        assert_eq!(main_read(&[], Some(b)).as_deref(), Some("HDMI-A-1"));
        let g = vec![(KEY_MAIN.to_string(), lua_main("DP-1").unwrap().to_string())];
        assert_eq!(main_read(&g, Some(b)).as_deref(), Some("DP-1"), "the kept line is authoritative");
        assert_eq!(main_read(&[], None), None);
    }
}
