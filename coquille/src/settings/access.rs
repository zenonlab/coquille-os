//! Settings > Accessibility (PURE, tested): offered values, reading of the real state, commands and Lua lines.
//! Sources read on 30/11/2026: GSettings schemas `org.gnome.desktop.interface` (text-scaling-factor, cursor-size,
//! enable-animations), `org.gnome.desktop.a11y.interface` (high-contrast), `org.gnome.desktop.a11y.applications`
//! (screen-reader-enabled) ; wiki Hyprland (Variables : `cursor:zoom_factor` ≥ 1, `animations:enabled` ; hyprctl :
//! `setcursor <theme> <size>`); `orca --help` of orca 51.2 READ in the VM on 01/12: `--replace`, NO option
//! to quit (`--quit` written here on 30/11 WITHOUT reading: « not valid ») ⇒ stop by SIGTERM (measured clean).
//! 🛑 Windows 11 gestures kept: Super+= / Super+- = magnifier (Win+Plus / Win+Minus), Super+Ctrl+Enter = screen
//!    reader (Narrator's Win+Ctrl+Enter). Arrive through `Ouvrir reglages acces:<gesture>` WITHOUT opening the window.
//! 🛑 Nothing at rest: state read on ENTERING the section (3 `gsettings list-recursively`, 2 Hyprland getoption);
//!    the screen reader runs ONLY if enabled.

pub const SCHEMAS: [&str; 3] = [GNOME_INTERFACE, "org.gnome.desktop.a11y.interface", "org.gnome.desktop.a11y.applications"];
use crate::bus::names::GNOME_INTERFACE;
use coquille_foundation::{n_, tr};
use crate::bus::hypr::{self, Lua, Value};

/// Text size of applications (GTK factor), from the smallest to the largest.
pub const TEXTS: [f64; 5] = [1.0, 1.25, 1.5, 1.75, 2.0];
/// Pointer size in pixels.
pub const POINTERS: [u32; 5] = [24, 32, 48, 64, 96];
/// Magnifier zoom (1 = off).
pub const MAGNIFIER: [f64; 6] = [1.0, 1.5, 2.0, 3.0, 4.0, 6.0];
pub const OPTIONS: [crate::bus::hypr::OptionHypr; 3] =
    [crate::bus::hypr::OptionHypr::ZoomCursor, crate::bus::hypr::OptionHypr::Animations, crate::bus::hypr::OptionHypr::ScreenShader];
/// Keys of the `settings_hypr` door (one kept Lua line each).
pub const KEY_ANIMATIONS: &str = "acces-animations";
pub const KEY_POINTER: &str = "acces-pointeur";
pub const KEY_FILTER: &str = "acces-filtre";

// ---------------------------------------------------------------------------------------------------------------
// COLOUR FILTERS (OS gap 18/21, Windows 11 « Colour filters »): Hyprland's `decoration:screen_shader` = a GLSL file
// applied to the whole screen. The shader is GENERATED here (one source, tested), written to
// `$XDG_CONFIG_HOME/coquille/<shader_file(code)>` (one small file per filter used: at most 4, bounded), and the
// option kept by the `set_hypr` door (survives a reboot). None = empty path. 🛑 A screen shader makes Hyprland draw
// every frame through one more full-screen pass on the GPU: OFF by default, opt-in only (performance law).
// Correction = daltonize (Fidaner, Lin, Ozguven 2005): the colours a deficiency cannot tell apart are simulated in
// LMS space, the lost difference is moved to the channels it still sees.
// ---------------------------------------------------------------------------------------------------------------

/// (code, label). Code = value of the key `colour-filter` and part of the file name: ⚠️ DO NOT CHANGE a shipped code.
pub const FILTERS: [(&str, &str); 5] = [
    ("none", n_!("No filter")),
    ("greyscale", n_!("Greyscale")),
    ("deuteranopia", n_!("Red-green, green weak (deuteranopia)")),
    ("protanopia", n_!("Red-green, red weak (protanopia)")),
    ("tritanopia", n_!("Blue-yellow (tritanopia)")),
];

/// Name of the shader file of a filter code.
pub fn shader_file(code: &str) -> String {
    format!("filtre-{code}.frag")
}

/// Filter shown by the screen shader Hyprland reports (a path): ours by its file name, anything else (empty, a
/// shader set by hand) ⇒ 0 (none of ours).
pub fn filter_from_shader(path: &str) -> usize {
    let name = path.rsplit('/').next().unwrap_or(path);
    FILTERS.iter().position(|(c, _)| *c != "none" && shader_file(c) == name).unwrap_or(0)
}

/// GLSL ES 3.00 of filter `i` (Hyprland's screen shader form: `v_texcoord`, `tex`, `fragColor`); 0 or out of the
/// list ⇒ `None` (no file: the empty path removes the shader).
pub fn shader(i: usize) -> Option<String> {
    let code = FILTERS.get(i)?.0;
    // LMS simulation of the deficiency (one cone type missing, rebuilt from the two others).
    let simulation = match code {
        "greyscale" => None,
        "protanopia" => Some("lms.x = 2.02344 * lms.y - 2.52581 * lms.z;"),
        "deuteranopia" => Some("lms.y = 0.494207 * lms.x + 1.24827 * lms.z;"),
        "tritanopia" => Some("lms.z = -0.395913 * lms.x + 0.801109 * lms.y;"),
        _ => return None,
    };
    let body = match simulation {
        // Rec. 709 luminance: the brightness the eye perceives, kept.
        None => "    float y = dot(c.rgb, vec3(0.2126, 0.7152, 0.0722));\n    fragColor = vec4(vec3(y), c.a);\n".to_string(),
        Some(s) => format!(
            "    vec3 lms = mat3(17.8824, 3.45565, 0.0299566, 43.5161, 27.1554, 0.184309, 4.11935, 3.86714, 1.46709) * c.rgb;\n    \
             {s}\n    \
             vec3 seen = mat3(0.0809444479, -0.0102485335, -0.000365296938, -0.130504409, 0.0540193266, -0.00412161469, \
             0.116721066, -0.113614708, 0.693511405) * lms;\n    \
             vec3 lost = c.rgb - seen;\n    \
             vec3 moved = vec3(0.0, 0.7 * lost.r + lost.g, 0.7 * lost.r + lost.b);\n    \
             fragColor = vec4(clamp(c.rgb + moved, 0.0, 1.0), c.a);\n"
        ),
    };
    Some(format!(
        "#version 300 es\n// Coquille colour filter « {code} »: written by Settings > Accessibility, rewritten at each choice.\n\
         precision highp float;\nin vec2 v_texcoord;\nuniform sampler2D tex;\nlayout(location = 0) out vec4 fragColor;\n\n\
         void main() {{\n    vec4 c = texture(tex, v_texcoord);\n{body}}}\n"
    ))
}

/// Kept and applied: the screen shader path (`""` = none). A path with a quote or `\` ⇒ `None` (refused by the dialect).
pub fn lua_filter(path: &str) -> Option<Lua> {
    hypr::config(&[("decoration.screen_shader", Value::Text(path.into()))])
}
/// Starting the screen reader when the session opens (`~/.config/autostart/`, read by systemd).
pub const READER_AUTOSTART: &str = "coquille-lecteur-ecran.desktop";
pub const READER_DESKTOP: &str = "[Desktop Entry]\nType=Application\nName=Screen reader\nExec=orca\nNoDisplay=true\n";

/// Screen reader command: on ⇒ `orca --replace`; off ⇒ `pkill -TERM -x orca` (no exit option).
pub fn command_reader(on: bool) -> Vec<String> {
    let c: &[&str] = if on { &["orca", "--replace"] } else { &["pkill", "-TERM", "-x", "orca"] };
    c.iter().map(|s| s.to_string()).collect()
}

// ---------------------------------------------------------------------------------------------------------------
// ON-SCREEN KEYBOARD (OS gap 19/21, Windows 11 « On-screen keyboard », Ctrl+Win+O): squeekboard (official repo,
// Wayland layer-shell + virtual-keyboard-v1, input-method-v2). Sources read on 08/12/2026 (upstream main): README
// (« force panel visibility … `SetVisible b true` on sm.puri.OSK0 … or the environment variable
// SQUEEKBOARD_DEBUG=force_show »), src/server-main.c (debug key `force-show` = `squeek_state_send_force_visible` once
// at start, exactly what SetVisible(true) does), src/panel.c (layer namespace `osk`).
// 🛑 Started ONLY when opened, never at rest: the environment variable shows it at its start, so no D-Bus call has
//    to wait for its name (no delay, no race). Closed ⇒ `pkill -TERM -x squeekboard` (the process ends: 0 at rest).
// ⚠️ NEVER keep it running hidden « to open faster »: a GTK 3 process of ~30 MiB at rest, against the performance law.
// ---------------------------------------------------------------------------------------------------------------

/// Process name of the on-screen keyboard (`/proc/<pid>/stat`, `pkill -x`).
pub const KEYBOARD_PROGRAM: &str = "squeekboard";
/// Toggle index of the on-screen keyboard (`AccToggle`, ui.slint COMFORT list, `Key::Access(3)`).
pub const TOGGLE_KEYBOARD: i32 = 3;
/// Toggle index of the live captions (`AccToggle`, ui.slint COMFORT list, `Key::Switch(Switch::LiveCaptions)`).
pub const TOGGLE_CAPTIONS: i32 = 4;
/// Toggle index of the sticky keys (`AccToggle`, ui.slint COMFORT list, `Key::Access(5)`): kept with the keyboard's own
/// settings (`input::Input::sticky`), one writer of the XKB options.
pub const TOGGLE_STICKY: i32 = 5;

/// On-screen keyboard command: on ⇒ shown at its start (`env SQUEEKBOARD_DEBUG=force-show squeekboard`); off ⇒ ended.
pub fn command_keyboard(on: bool) -> Vec<String> {
    let c: &[&str] = if on { &["env", "SQUEEKBOARD_DEBUG=force-show", KEYBOARD_PROGRAM] } else { &["pkill", "-TERM", "-x", KEYBOARD_PROGRAM] };
    c.iter().map(|s| s.to_string()).collect()
}

/// Is the on-screen keyboard running? `names` = process names read in /proc (a keyboard started elsewhere counts:
/// the switch shows the truth, and turning it off ends it).
pub fn keyboard_running<'a>(mut names: impl Iterator<Item = &'a str>) -> bool {
    names.any(|n| n == KEYBOARD_PROGRAM)
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Access {
    pub text: usize,
    pub pointer: usize,
    pub magnifier: usize,
    pub without_animations: bool,
    pub contrast: bool,
    pub reader: bool,
    /// Colour filter, index of `FILTERS` (0 = none).
    pub filter: usize,
    /// On-screen keyboard running (read in /proc at the entry and at the shortcut).
    pub keyboard: bool,
    /// Live captions switch (`Switch::LiveCaptions`, read again at the entry).
    pub captions: bool,
}

/// Gesture coming from a shortcut (`Ouvrir reglages acces:<gesture>`): CLOSED list.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Gesture {
    MagnifierPlus,
    MagnifierLess,
    Reader,
    /// Ctrl+Super+O (Windows: Ctrl+Win+O): on-screen keyboard opened or closed.
    Keyboard,
}

pub fn gesture(argument: &str) -> Option<Gesture> {
    match argument.strip_prefix("acces:")? {
        "loupe+" => Some(Gesture::MagnifierPlus),
        "loupe-" => Some(Gesture::MagnifierLess),
        "lecteur" => Some(Gesture::Reader),
        "clavier" => Some(Gesture::Keyboard),
        _ => None,
    }
}

/// Index of the closest value (a value set by hand between two notches falls back on the closest).
pub fn plus_near(list: &[f64], v: f64) -> usize {
    list.iter().enumerate().min_by(|a, b| (a.1 - v).abs().total_cmp(&(b.1 - v).abs())).map_or(0, |(i, _)| i)
}

/// Bounded neighbouring notch.
pub fn neighbor(i: usize, direction: i32, n: usize) -> usize {
    (i as i64 + i64::from(direction)).clamp(0, n as i64 - 1) as usize
}

/// `gsettings list-recursively <schema>`: lines « schema key value » (integer: « 48 » or « int32 48 »).
pub fn read_gsettings(a: &mut Access, t: &str) {
    let pointers: Vec<f64> = POINTERS.iter().map(|&p| f64::from(p)).collect();
    for l in t.lines() {
        let mut m = l.splitn(3, ' ');
        let (Some(s), Some(k), Some(v)) = (m.next(), m.next(), m.next()) else { continue };
        let number = || v.rsplit(' ').next().and_then(|n| n.parse::<f64>().ok());
        match (s, k) {
            (GNOME_INTERFACE, "text-scaling-factor") => a.text = plus_near(&TEXTS, number().unwrap_or(1.0)),
            (GNOME_INTERFACE, "cursor-size") => a.pointer = plus_near(&pointers, number().unwrap_or(24.0)),
            ("org.gnome.desktop.a11y.interface", "high-contrast") => a.contrast = v == "true",
            _ => {}
        }
    }
}

/// TYPED value of a Hyprland option (`bus::hypr::ValueHypr`, never a name here).
pub fn read_option(a: &mut Access, o: crate::bus::hypr::OptionHypr, v: &crate::bus::hypr::ValueHypr) {
    use crate::bus::hypr::OptionHypr;
    match o {
        OptionHypr::ZoomCursor => {
            if let Some(f) = v.number() {
                a.magnifier = plus_near(&MAGNIFIER, f);
            }
        }
        OptionHypr::Animations => {
            if let Some(b) = v.yes() {
                a.without_animations = !b;
            }
        }
        OptionHypr::ScreenShader => a.filter = v.text().map_or(0, filter_from_shader),
        _ => {}
    }
}

pub fn gsettings(schema: &str, key: &str, value: &str) -> Vec<String> {
    ["gsettings", "set", schema, key, value].map(String::from).to_vec()
}
// Lua written by `bus::hypr` (Hyprland's dialect isolated, 02/12/2026): `expect` = FIXED options and values.
pub fn lua_magnifier(i: usize) -> Lua {
    hypr::config(&[("cursor.zoom_factor", Value::Decimal(MAGNIFIER[i.min(MAGNIFIER.len() - 1)], 2))]).expect("option fixe")
}
pub fn lua_animations(without: bool) -> Lua {
    hypr::config(&[("animations.enabled", Value::Yes(!without))]).expect("fixed option")
}
/// Kept: pointer size for Hyprland AND the applications started afterwards (import-environment passes it on).
pub fn lua_pointer(i: usize) -> Lua {
    hypr::env(hypr::Env::SizePointer, POINTERS[i.min(POINTERS.len() - 1)])
}
pub fn text_percent(f: f64) -> String {
    coquille_foundation::sizes::percent(f as f32)
}
pub fn text_magnifier(i: usize) -> String {
    if i == 0 { tr!("No zoom").into() } else { text_percent(MAGNIFIER[i.min(MAGNIFIER.len() - 1)]) }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gestures_and_notches() {
        assert_eq!(gesture("acces:loupe+"), Some(Gesture::MagnifierPlus));
        assert_eq!(gesture("acces:lecteur"), Some(Gesture::Reader));
        assert_eq!(gesture("acces:autre"), None);
        assert_eq!(gesture("son"), None);
        assert_eq!(neighbor(0, -1, 5), 0);
        assert_eq!(neighbor(4, 1, 5), 4);
        assert_eq!(neighbor(1, 1, 5), 2);
        assert_eq!(plus_near(&TEXTS, 1.3), 1);
        assert_eq!(plus_near(&MAGNIFIER, 2.6), 3);
    }

    /// On-screen keyboard: shown AT ITS START by the variable upstream reads (never a D-Bus call racing its name),
    /// ended by pkill; through `env` (declared in PROGRAMS), squeekboard declared too (09-paquets.sh sees the list).
    #[test]
    fn on_screen_keyboard_commands_and_reading() {
        assert_eq!(gesture("acces:clavier"), Some(Gesture::Keyboard));
        assert_eq!(command_keyboard(true), ["env", "SQUEEKBOARD_DEBUG=force-show", "squeekboard"]);
        assert_eq!(command_keyboard(false), ["pkill", "-TERM", "-x", "squeekboard"]);
        for argv in [command_keyboard(true), command_keyboard(false)] {
            assert_eq!(crate::programs::allowed(&argv[0]), Ok(()), "{argv:?}");
        }
        assert_eq!(crate::programs::allowed(KEYBOARD_PROGRAM), Ok(()), "started inside env: MUST be declared");
        assert!(keyboard_running(["bash", "squeekboard"].into_iter()));
        assert!(!keyboard_running(["bash", "squeekboard-entry"].into_iter()), "exact name only");
        assert!(!keyboard_running(std::iter::empty()));
        assert_ne!(TOGGLE_KEYBOARD, TOGGLE_CAPTIONS);
    }

    #[test]
    fn state_read() {
        let mut a = Access::default();
        read_gsettings(&mut a, "org.gnome.desktop.interface text-scaling-factor 1.5\norg.gnome.desktop.interface cursor-size 48\norg.gnome.desktop.a11y.interface high-contrast true\n");
        assert_eq!((a.text, a.pointer, a.contrast), (2, 2, true));
        read_gsettings(&mut a, "org.gnome.desktop.interface cursor-size int32 96\n");
        assert_eq!(a.pointer, 4);
        let v = |j: &str| crate::bus::hypr::value_option(j).expect("readable answer");
        read_option(&mut a, crate::bus::hypr::OptionHypr::ZoomCursor, &v(r#"{"option":"cursor:zoom_factor","float":2.000000,"set":true}"#));
        read_option(&mut a, crate::bus::hypr::OptionHypr::Animations, &v(r#"{"option":"animations:enabled","int":0,"set":true}"#));
        assert_eq!((a.magnifier, a.without_animations), (2, true));
    }

    #[test]
    fn colour_filters_shader_file_and_reading() {
        assert_eq!(shader(0), None, "none = no file");
        assert_eq!(shader(FILTERS.len()), None);
        for (i, (code, _)) in FILTERS.iter().enumerate().skip(1) {
            let s = shader(i).expect("a shader per filter");
            assert!(s.starts_with("#version 300 es\n"), "{code}: GLSL ES 3.00 first line");
            for part in ["in vec2 v_texcoord;", "uniform sampler2D tex;", "out vec4 fragColor;", "texture(tex, v_texcoord)", "fragColor = vec4("] {
                assert!(s.contains(part), "{code}: {part} missing");
            }
            assert_eq!(s.matches('{').count(), s.matches('}').count(), "{code}: braces balanced");
            assert_eq!(filter_from_shader(&format!("/home/a/.config/coquille/{}", shader_file(code))), i, "{code} read back");
        }
        // Each deficiency rebuilds ITS missing cone only.
        assert!(shader(2).unwrap_or_default().contains("lms.y = 0.494207"), "deuteranopia: M cone");
        assert!(shader(3).unwrap_or_default().contains("lms.x = 2.02344"), "protanopia: L cone");
        assert!(shader(4).unwrap_or_default().contains("lms.z = -0.395913"), "tritanopia: S cone");
        assert!(shader(1).unwrap_or_default().contains("0.2126, 0.7152, 0.0722") && !shader(1).unwrap_or_default().contains("lms"));
        assert_eq!(filter_from_shader(""), 0);
        assert_eq!(filter_from_shader("/home/a/mine.frag"), 0, "a shader set by hand is not ours");
        assert_eq!(filter_from_shader("/x/filtre-none.frag"), 0);
        let mut a = Access::default();
        let v = crate::bus::hypr::value_option(r#"{"str":"/h/.config/coquille/filtre-tritanopia.frag"}"#).expect("readable");
        read_option(&mut a, crate::bus::hypr::OptionHypr::ScreenShader, &v);
        assert_eq!(a.filter, 4);
        assert_eq!(lua_filter("/h/f.frag").map(|l| l.text().to_string()).as_deref(), Some("hl.config({ decoration = { screen_shader = \"/h/f.frag\" } })"));
        assert_eq!(lua_filter("").map(|l| l.text().to_string()).as_deref(), Some("hl.config({ decoration = { screen_shader = \"\" } })"));
        assert!(lua_filter("/h/a\"b.frag").is_none(), "quote refused");
    }

    #[test]
    fn commands_and_lua() {
        assert_eq!(lua_magnifier(2).text(), "hl.config({ cursor = { zoom_factor = 2.00 } })");
        assert_eq!(lua_animations(true).text(), "hl.config({ animations = { enabled = false } })");
        assert_eq!(lua_pointer(2).text(), "hl.env(\"XCURSOR_SIZE\", \"48\")");
        assert_eq!(gsettings(SCHEMAS[1], "high-contrast", "true")[3], "high-contrast");
        assert_eq!(text_magnifier(0), "No zoom");
        assert_eq!(text_magnifier(2), "200%");
        assert_eq!(text_percent(1.25), "125%");
    }
}
