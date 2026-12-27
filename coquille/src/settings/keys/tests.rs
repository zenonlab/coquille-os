use super::*;

fn now<'a>(value: Option<&'a str>, offered: &'a [String], target: Option<i32>) -> Now<'a> {
    Now { value, offered, target }
}

#[test]
fn names_unique_and_every_switch_has_a_key() {
    let mut n: Vec<&str> = Key::ALL.iter().chain(Key::FAMILIES.iter()).map(|k| k.name()).collect();
    n.sort_unstable();
    n.dedup();
    assert_eq!(n.len(), Key::ALL.len() + Key::FAMILIES.len(), "two keys share a name");
    for s in Switch::ALL {
        assert!(Key::ALL.contains(&Key::Switch(s)), "switch {s:?} has no key: an agent could not set it");
    }
    for k in Key::ALL.into_iter().chain(Key::FAMILIES) {
        assert_eq!(Key::from_name(k.name()), Some(k));
    }
}

/// On-screen keyboard and live captions are set by key like a click on their switch (AccToggle 3 and 4).
#[test]
fn keyboard_and_captions_keys() {
    let none: Vec<String> = Vec::new();
    assert_eq!(Key::from_name("on-screen-keyboard"), Some(Key::Access(3)));
    assert_eq!(Key::from_name("sticky-keys"), Some(Key::Access(5)));
    assert!(matches!(to_actions(Key::Access(5), "on", &now(Some("off"), &none, None)), Ok((ref a, _)) if matches!(a[..], [Action::AccToggle(super::super::access::TOGGLE_STICKY)])));
    assert_eq!(Key::from_name("live-captions"), Some(Key::Switch(Switch::LiveCaptions)));
    assert!(matches!(to_actions(Key::Access(3), "on", &now(Some("off"), &none, None)), Ok((ref a, _)) if matches!(a[..], [Action::AccToggle(super::super::access::TOGGLE_KEYBOARD)])));
    assert!(matches!(to_actions(Key::Switch(Switch::LiveCaptions), "on", &now(Some("off"), &none, None)), Ok((ref a, _)) if matches!(a[..], [Action::AccToggle(super::super::access::TOGGLE_CAPTIONS)])));
    assert!(matches!(to_actions(Key::Switch(Switch::LiveCaptions), "off", &now(Some("off"), &none, None)), Ok((ref a, _)) if a.is_empty()), "already off: nothing played");
}

#[test]
fn requests_and_refusals() {
    let a = |v: &[&str]| request(&v.iter().map(|s| s.to_string()).collect::<Vec<_>>());
    assert_eq!(a(&["liste"]), Ok(Request::List));
    assert_eq!(a(&["tout"]), Ok(Request::All));
    assert!(a(&["tout", "x"]).err().unwrap_or_default().starts_with("usage"));
    assert_eq!(a(&["lire", "tor"]), Ok(Request::Read(Key::Switch(Switch::Tor), None)));
    assert_eq!(a(&["regler", "wifi", "off"]), Ok(Request::Set(Key::Wifi, None, "off".into())));
    assert_eq!(a(&["regler", "vpn:Office", "on"]), Ok(Request::Set(Key::Vpn, Some("Office".into()), "on".into())));
    assert_eq!(a(&["lire", "vpn"]), Ok(Request::Read(Key::Vpn, None)));
    assert!(a(&["regler", "vpn", "on"]).err().unwrap_or_default().contains("needs a member"));
    assert!(a(&["regler", "wifi:x", "on"]).err().unwrap_or_default().contains("has no member"));
    assert!(a(&["regler", "nope", "on"]).err().unwrap_or_default().contains("unknown setting 'nope'"));
    assert!(a(&["regler", "wifi"]).err().unwrap_or_default().starts_with("usage"));
}

#[test]
fn toggles_never_played_twice_and_choices_checked() {
    let none: [String; 0] = [];
    assert!(matches!(to_actions(Key::Switch(Switch::Tor), "on", &now(Some("off"), &none, None)), Ok((ref a, _)) if matches!(a[..], [Action::TorToggle])));
    assert!(matches!(to_actions(Key::Switch(Switch::Tor), "on", &now(Some("on"), &none, None)), Ok((ref a, _)) if a.is_empty()), "a toggle already on is never played");
    assert!(matches!(to_actions(Key::Wifi, "off", &now(None, &none, None)), Ok((ref a, _)) if matches!(a[..], [Action::WifiTurnOn(false)])));
    // Dock hiding: « on » = always shown (hiding off), the click's toggle; already on ⇒ nothing played.
    let dock = Key::from_name("dock-always-visible");
    assert_eq!(dock, Some(Key::Switch(Switch::DockAlwaysShown)));
    assert!(matches!(to_actions(Key::Switch(Switch::DockAlwaysShown), "on", &now(Some("off"), &none, None)), Ok((ref a, ref e)) if e == "on" && matches!(a[..], [Action::DockAlwaysToggle])));
    assert!(matches!(to_actions(Key::Switch(Switch::DockAlwaysShown), "off", &now(Some("off"), &none, None)), Ok((ref a, _)) if a.is_empty()));
    assert!(matches!(to_actions(Key::AutoLogin, "on", &now(Some("off"), &none, None)), Ok((ref a, ref e)) if e == "on" && matches!(a[..], [Action::AcctAutologin(true)])));
    assert!(matches!(to_actions(Key::AutoLogin, "off", &now(Some("off"), &none, None)), Ok((ref a, _)) if a.is_empty()), "already off: nothing played");
    assert!(to_actions(Key::Wifi, "maybe", &Now::default()).err().unwrap_or_default().contains("expected on or off"));
    let p = ["balanced".to_string(), "power-saver".to_string()];
    // The VALUE carried, not only the action's kind (07/12: a key sending « balanced » whatever was asked passed here).
    assert!(matches!(to_actions(Key::PowerProfile, "power-saver", &now(Some("balanced"), &p, None)), Ok((ref a, ref e)) if matches!(&a[..], [Action::PowerProfile(v)] if v == "power-saver") && e == "power-saver"));
    let z = ["Europe/Paris".to_string(), "America/New_York".to_string()];
    assert!(matches!(to_actions(Key::TimeZone, "America/New_York", &now(Some("Europe/Paris"), &z, None)), Ok((ref a, ref e)) if matches!(&a[..], [Action::DateTimezone(v)] if v == "America/New_York") && e == "America/New_York"));
    assert!(to_actions(Key::PowerProfile, "turbo", &now(Some("balanced"), &p, None)).err().unwrap_or_default().contains("not offered"));
}

#[test]
fn numbers_steps_and_targets() {
    let none: [String; 0] = [];
    // Volume 40 on node 52: slider position 0.40, expected text « 40 ».
    let r = to_actions(Key::Volume(Io::Output), "40", &now(Some("75"), &none, Some(52)));
    assert!(matches!(r, Ok((ref a, ref e)) if e == "40" && matches!(a[..], [Action::Volume(0, 52, v)] if (v - 0.4).abs() < 1e-6)));
    assert!(to_actions(Key::Volume(Io::Output), "101", &now(None, &none, Some(52))).is_err());
    assert!(to_actions(Key::Volume(Io::Output), "40", &now(None, &none, None)).err().unwrap_or_default().contains("not known yet"));
    // Speed on its 0.05 step, written back with two decimals.
    assert!(matches!(to_actions(Key::Input(InputKey::Speed), "0.5", &Now::default()), Ok((_, ref e)) if e == "0.50"));
    assert!(to_actions(Key::Input(InputKey::Speed), "0.51", &Now::default()).is_err());
    assert!(to_actions(Key::Input(InputKey::RepeatDelay), "175", &Now::default()).is_err());
    // Scroll speed on its 0.1 step; window look in whole pixels within its bounds.
    assert!(matches!(to_actions(Key::Input(InputKey::ScrollSpeed), "1.5", &now(Some("1.0"), &none, None)), Ok((ref a, ref e)) if e == "1.5" && matches!(a[..], [Action::InputCursor(3, v)] if (v - 1.3 / 2.8).abs() < 1e-4)));
    assert!(to_actions(Key::Input(InputKey::ScrollSpeed), "3.5", &Now::default()).is_err());
    assert!(matches!(to_actions(Key::Look(2), "20", &now(Some("14"), &none, None)), Ok((ref a, ref e)) if e == "20" && matches!(a[..], [Action::LookCursor(2, v)] if (v - 0.5).abs() < 1e-6)));
    assert!(to_actions(Key::Look(3), "5", &Now::default()).is_err(), "border above 4 refused");
    assert!(matches!(to_actions(Key::Look(0), "8", &now(Some("8"), &none, None)), Ok((ref a, _)) if a.is_empty()), "same value: nothing played");
    assert!(matches!(to_actions(Key::Input(InputKey::FollowMouse), "off", &now(Some("on"), &none, None)), Ok((ref a, _)) if matches!(a[..], [Action::InputToggle(3)])));
    // Delay: the step between the offered positions, never a guess.
    let d: Vec<String> = ["0", "60", "120", "300", "600"].map(String::from).to_vec();
    assert!(matches!(to_actions(Key::Delay(1), "600", &now(Some("60"), &d, None)), Ok((ref a, _)) if matches!(a[..], [Action::PowerDelay(1, 3)])));
    // Layout: named whole. Language: steps from the position now, then applied.
    let l: Vec<String> = ["fr", "fr(bepo)", "ch"].map(String::from).to_vec();
    assert!(matches!(to_actions(Key::Input(InputKey::Layout), "fr(bepo)", &now(Some("ch"), &l, None)), Ok((ref a, _)) if matches!(&a[..], [Action::InputLayout(c)] if c == "fr(bepo)")));
    assert!(to_actions(Key::Input(InputKey::Layout), "zz", &now(Some("ch"), &l, None)).is_err(), "a layout the system lacks");
    let g: Vec<String> = ["en_US.UTF-8", "fr_FR.UTF-8"].map(String::from).to_vec();
    assert!(matches!(to_actions(Key::Language, "fr_FR.UTF-8", &now(Some("en_US.UTF-8"), &g, Some(0))), Ok((ref a, _)) if matches!(a[..], [Action::DateLanguageNeighbor(1), Action::DateLanguageApply])));
    // Computer name: checked like the window, blanks removed; a refused name never plays an action.
    assert!(matches!(to_actions(Key::ComputerName, " theo-pc ", &now(Some("archlinux"), &none, None)), Ok((ref a, ref e)) if e == "theo-pc" && matches!(&a[..], [Action::ComputerName(n)] if n == "theo-pc")));
    assert!(matches!(to_actions(Key::ComputerName, "theo-pc", &now(Some("theo-pc"), &none, None)), Ok((ref a, _)) if a.is_empty()), "already that name");
    assert!(to_actions(Key::ComputerName, "mon pc", &Now::default()).err().unwrap_or_default().contains("only ASCII letters"));
    // Regional format: the same steps from ITS position, then applied; already there = nothing played.
    assert!(matches!(to_actions(Key::Format, "en_US.UTF-8", &now(Some("fr_FR.UTF-8"), &g, Some(1))), Ok((ref a, ref e)) if e == "en_US.UTF-8" && matches!(a[..], [Action::DateFormatNeighbor(-1), Action::DateFormatApply])));
    assert!(matches!(to_actions(Key::Format, "fr_FR.UTF-8", &now(Some("fr_FR.UTF-8"), &g, Some(1))), Ok((ref a, _)) if a.is_empty()));
    assert!(to_actions(Key::Format, "xx_YY.UTF-8", &now(Some("fr_FR.UTF-8"), &g, Some(1))).err().unwrap_or_default().contains("not offered"));
    // Font: the jump from the family in place; a family absent from the list starts before the first.
    let f: Vec<String> = ["DejaVu Sans", "Inter", "Noto Sans"].map(String::from).to_vec();
    assert!(matches!(to_actions(Key::Font(0), "DejaVu Sans", &now(Some("Noto Sans"), &f, None)), Ok((ref a, ref e)) if e == "DejaVu Sans" && matches!(a[..], [Action::FontNeighbor(0, -2)])));
    assert!(matches!(to_actions(Key::Font(1), "Inter", &now(Some("Gone"), &f, None)), Ok((ref a, _)) if matches!(a[..], [Action::FontNeighbor(1, 2)])));
    assert!(matches!(to_actions(Key::Font(0), "Inter", &now(Some("Inter"), &f, None)), Ok((ref a, _)) if a.is_empty()));
    assert!(to_actions(Key::Font(1), "Comic", &now(Some("Inter"), &f, None)).err().unwrap_or_default().contains("not offered"));
    // Update pause (gap 16/21): a length of the list or 0; anything else refused, the same length never replayed.
    assert!(matches!(to_actions(Key::UpdatePause, "14", &now(Some("0"), &none, None)), Ok((ref a, ref e)) if e == "14" && matches!(a[..], [Action::UpdatePause(14)])));
    assert!(matches!(to_actions(Key::UpdatePause, "0", &now(Some("7"), &none, None)), Ok((ref a, _)) if matches!(a[..], [Action::UpdatePause(0)])));
    assert!(matches!(to_actions(Key::UpdatePause, "7", &now(Some("7"), &none, None)), Ok((ref a, _)) if a.is_empty()));
    assert!(to_actions(Key::UpdatePause, "10", &Now::default()).is_err());
    assert!(to_actions(Key::UpdatePause, "-7", &Now::default()).is_err());
    // Colour filter (gap 18/21): the code's position in the list; an unknown code refused.
    assert!(matches!(to_actions(Key::ColourFilter, "tritanopia", &now(Some("none"), &none, None)), Ok((ref a, ref e)) if e == "tritanopia" && matches!(a[..], [Action::AccFilter(4)])));
    assert!(matches!(to_actions(Key::ColourFilter, "none", &now(Some("none"), &none, None)), Ok((ref a, _)) if a.is_empty()));
    assert!(to_actions(Key::ColourFilter, "sepia", &Now::default()).is_err());
    // A member of a family: its position.
    assert!(matches!(to_actions(Key::Vpn, "on", &now(Some("off"), &none, Some(3))), Ok((ref a, _)) if matches!(a[..], [Action::PnConnect(3)])));
}

/// 08/12: the window's stepped settings (text, pointer, magnifier, night light, do-not-disturb hours, slideshow
/// interval) by key: ONE action carrying the whole jump from the value in place; the same value plays nothing.
#[test]
fn steps_jump_from_the_value_in_place() {
    let none: [String; 0] = [];
    let t = Key::AccessStep(0).fixed_offered().unwrap_or_default();
    assert!(matches!(to_actions(Key::AccessStep(0), "1.5", &now(Some("1"), &t, None)), Ok((ref a, ref e)) if e == "1.5" && matches!(a[..], [Action::AccNeighbor(0, 2)])));
    assert!(matches!(to_actions(Key::AccessStep(0), "1", &now(Some("1"), &t, None)), Ok((ref a, _)) if a.is_empty()), "same value: nothing played");
    assert!(to_actions(Key::AccessStep(0), "1.3", &now(Some("1"), &t, None)).err().unwrap_or_default().contains("not offered"));
    let p = Key::AccessStep(1).fixed_offered().unwrap_or_default();
    assert!(matches!(to_actions(Key::AccessStep(1), "96", &now(Some("24"), &p, None)), Ok((ref a, _)) if matches!(a[..], [Action::AccNeighbor(1, 4)])));
    let m = Key::AccessStep(2).fixed_offered().unwrap_or_default();
    assert!(matches!(to_actions(Key::AccessStep(2), "1", &now(Some("2"), &m, None)), Ok((ref a, _)) if matches!(a[..], [Action::AccNeighbor(2, -2)])));
    let w = Key::NightLightStep(2).fixed_offered().unwrap_or_default();
    assert!(matches!(to_actions(Key::NightLightStep(2), "3500", &now(Some("4500"), &w, None)), Ok((ref a, ref e)) if e == "3500" && matches!(a[..], [Action::VeiNeighbor(2, -2)])));
    let s = Key::SlideshowInterval.fixed_offered().unwrap_or_default();
    assert!(matches!(to_actions(Key::SlideshowInterval, "1440", &now(Some("30"), &s, None)), Ok((ref a, ref e)) if e == "1440" && matches!(a[..], [Action::BackgroundSlideNeighbor(3)])));
    assert!(to_actions(Key::SlideshowInterval, "10", &now(None, &s, None)).err().unwrap_or_default().contains("not known yet"));
    // Hours: the SHORT way round the clock, written back as HH:MM; a time off the 30-minute grid refused.
    assert!(matches!(to_actions(Key::DndHour(0), "21:00", &now(Some("22:00"), &none, None)), Ok((ref a, ref e)) if e == "21:00" && matches!(a[..], [Action::DndNeighbor(0, -2)])));
    assert!(matches!(to_actions(Key::DndHour(1), "1:30", &now(Some("23:00"), &none, None)), Ok((ref a, ref e)) if e == "01:30" && matches!(a[..], [Action::DndNeighbor(1, 5)])));
    assert!(matches!(to_actions(Key::NightLightStep(0), "20:30", &now(Some("20:30"), &none, None)), Ok((ref a, _)) if a.is_empty()));
    assert!(matches!(to_actions(Key::NightLightStep(1), "06:00", &now(Some("07:00"), &none, None)), Ok((ref a, _)) if matches!(a[..], [Action::VeiNeighbor(1, -2)])));
    assert!(to_actions(Key::DndHour(0), "21:15", &now(Some("22:00"), &none, None)).err().unwrap_or_default().contains("moves by 30 minutes"));
    assert!(to_actions(Key::DndHour(0), "25:00", &now(Some("22:00"), &none, None)).err().unwrap_or_default().contains("takes HH:MM"));
    assert!(to_actions(Key::NightLightStep(0), "20:00", &Now::default()).err().unwrap_or_default().contains("not known yet"));
    assert_eq!(clock_steps(22 * 60, 21 * 60, 30), Some(-2));
    assert_eq!(clock_steps(0, 12 * 60, 30), Some(24), "12 h exactly: forward");
    assert_eq!(clock_steps(0, 15, 30), None);
    assert_eq!(clock_steps(0, 0, 0), None, "a step of 0 never divides");
}

/// `values()` (what `liste` tells an agent) says the SAME list the key accepts; `tout` enters each section once.
#[test]
fn fixed_lists_said_as_offered_and_sections_once() {
    for k in Key::ALL {
        if let Some(v) = k.fixed_offered() {
            assert!(k.values().starts_with(&v.join("|")), "{}: values() says {} but the list is {v:?}", k.name(), k.values());
        }
    }
    assert_eq!(Key::AccessStep(0).fixed_offered(), Some(["1", "1.25", "1.5", "1.75", "2"].map(String::from).to_vec()));
    assert_eq!(list_line("tor", None, "on|off"), "tor ? on|off\n");
    assert_eq!(list_line("text-size", Some("1.25"), "1|1.25"), "text-size 1.25 1|1.25\n");
    let s = sections();
    assert!(s.iter().enumerate().all(|(i, x)| !s[..i].contains(x)), "a section entered twice: {s:?}");
    assert!(Key::ALL.into_iter().filter_map(Key::section).all(|x| s.contains(&x)), "a key's section not entered by tout");
    assert!(s.contains(&Section::Accessibility) && s.contains(&Section::Screens));
    assert!(!s.contains(&Section::Phone), "tout never enters Phone (its page starts a daemon)");
}

/// Hot corners by key (08/12): the whole jump from the gesture in place, around the list; same gesture = nothing.
#[test]
fn hot_corner_by_key() {
    let none: [String; 0] = [];
    assert_eq!(Key::from_name("hot-corner-top-left"), Some(Key::HotCorner(0)));
    assert_eq!(Key::from_name("hot-corner-bottom-right"), Some(Key::HotCorner(3)));
    assert!(matches!(to_actions(Key::HotCorner(0), "nothing", &now(Some("windows"), &none, None)), Ok((ref a, ref e)) if e == "nothing" && matches!(a[..], [Action::CornerNeighbor(0, 4)])));
    assert!(matches!(to_actions(Key::HotCorner(3), "windows", &now(Some("desktop"), &none, None)), Ok((ref a, _)) if matches!(a[..], [Action::CornerNeighbor(3, -3)])));
    assert!(matches!(to_actions(Key::HotCorner(1), "notifications", &now(Some("notifications"), &none, None)), Ok((ref a, _)) if a.is_empty()));
    assert!(to_actions(Key::HotCorner(2), "fly", &now(Some("launcher"), &none, None)).err().unwrap_or_default().contains("takes windows|"));
    assert!(to_actions(Key::HotCorner(2), "nothing", &Now::default()).err().unwrap_or_default().contains("not known yet"));
    // The jump lands exactly where the key asked, through the SAME door the window's arrows use.
    let mut c = crate::hot_corners::Choices::default();
    c.neighbor(crate::hot_corners::Angle::TopLeft, 4);
    assert_eq!(c.get(crate::hot_corners::Angle::TopLeft), crate::hot_corners::Gesture::Nothing);
}

/// Variant names of `enum Action` (mod.rs), read from the SOURCE so a variant added later is seen.
fn variants(source: &str) -> Vec<String> {
    let body = source.split("enum Action {\n").nth(1).and_then(|b| b.split("\n}\n").next()).unwrap_or_default();
    body.lines()
        .map(str::trim)
        .filter(|l| l.chars().next().is_some_and(|c| c.is_ascii_uppercase()))
        .map(|l| l.split(|c: char| !c.is_alphanumeric()).next().unwrap_or_default().to_string())
        .collect()
}

/// Variants a key plays: every `Action::X` written in this file before its tests.
fn keyed(source: &str) -> Vec<String> {
    let code = source.split(concat!("#[cfg", "(test)]")).next().unwrap_or_default();
    code.split("Action::").skip(1).map(|s| s.split(|c: char| !c.is_alphanumeric()).next().unwrap_or_default().to_string()).collect()
}

fn judge(actions: &str, keys: &str) -> Vec<String> {
    let all = variants(actions);
    let with_key = keyed(keys);
    let except: Vec<&str> = NOT_SETTINGS.iter().map(|(n, _)| *n).collect();
    let mut red = Vec::new();
    if all.len() < 50 {
        red.push(format!("enum Action not read ({} variants)", all.len()));
    }
    for v in &all {
        match (with_key.contains(v), except.contains(&v.as_str())) {
            (false, false) => red.push(format!("{v}: no key and no typed exception (keys.rs)")),
            (true, true) => red.push(format!("{v}: keyed AND excepted (dead exception)")),
            _ => {}
        }
    }
    for e in &except {
        if !all.iter().any(|v| v == e) {
            red.push(format!("{e}: exception of a variant that no longer exists"));
        }
    }
    red
}

/// 🛑 Goal step 5: every setting of the OS is reachable by a key; what is not a setting says WHY, typed.
#[test]
fn every_action_has_a_key_or_a_typed_exception() {
    let (actions, keys) = (include_str!("../messages.rs"), include_str!("../keys.rs"));
    assert_eq!(judge(actions, keys), Vec::<String>::new());
    // Sabotages: a variant added without a key; an exception left after its variant is gone.
    let added = actions.replacen("enum Action {\n", "enum Action {\n    NewSetting(bool),\n", 1);
    assert!(judge(&added, keys).iter().any(|r| r.starts_with("NewSetting")), "guard blind to a variant without a key");
    let gone = actions.replacen("    BaTick,\n", "", 1);
    assert!(judge(&gone, keys).iter().any(|r| r.starts_with("BaTick")), "guard blind to a dead exception");
}

/// The desktop's card by its key: the window's ‹ › played as ONE whole jump, a card the machine lacks refused.
#[test]
fn desktop_card_key_jumps_to_the_card_asked() {
    let offered = vec!["auto".to_string(), "0000:03:00.0".to_string(), "0000:0b:00.0".to_string()];
    let now = Now { value: Some("auto"), offered: &offered, target: Some(0) };
    let (a, e) = to_actions(Key::DesktopCard, "0000:0b:00.0", &now).unwrap();
    assert_eq!(e, "0000:0b:00.0");
    assert!(matches!(a.as_slice(), [Action::GpuDesktop(2)]), "two steps right in one action");
    let back = Now { value: Some("0000:0b:00.0"), offered: &offered, target: Some(2) };
    assert!(matches!(to_actions(Key::DesktopCard, "auto", &back).unwrap().0.as_slice(), [Action::GpuDesktop(-2)]));
    assert!(to_actions(Key::DesktopCard, "auto", &now).unwrap().0.is_empty(), "already there: nothing played");
    assert!(to_actions(Key::DesktopCard, "0000:99:00.0", &now).is_err(), "a card the machine lacks");
    assert_eq!(super::super::cards::desktop_value(&None), "auto");
}
