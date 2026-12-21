//! « Graphics cards » section of Settings: GLOBAL choice then a choice PER APPLICATION (« Default » = follows the global one),
//! written into `bus::gpu` (core, SINGLE SOURCE read when each application starts). PURE functions (tested).
//! DESKTOP's card (08/12/2026): the card Hyprland draws on (`AQ_DRM_DEVICES`), kept by `Context::keep_hypr` in the
//! settings file hyprland.lua reads (`bus::hypr::desktop_cards`), taken at the NEXT session. 🛑 Hyprland is NEVER offered
//! on the processor (software rendering = 157 % of a processor measured in the VM, 01/12/2026).
//! The coquille's OWN rendering is the processor ONLY: our build compiles `renderer-software` alone (Cargo.toml, no
//! OpenGL feature), so no GPU choice is offered for it (known, not done: doc coquille-cartes-graphiques.md).

use coquille_foundation::{tr, trf};
use crate::bus::gpu::{Card, Choice, Settings};

/// Key of the global choice's row (never a `.desktop` id).
pub const GLOBAL: &str = "global";

/// Possible choices, in the button's order: application ⇒ `None` (= default) first.
pub fn options(cards: &[Card], global: bool) -> Vec<Option<Choice>> {
    let mut v: Vec<Option<Choice>> = if global { Vec::new() } else { vec![None] };
    v.push(Some(Choice::Auto));
    v.push(Some(Choice::None));
    v.extend(cards.iter().map(|c| Some(Choice::Card(c.address.clone()))));
    v
}

/// Short name of a card: the commercial name in brackets of `pci.ids` (« Radeon RX 7900 XT/7900 XTX »), otherwise all of it.
pub fn name_short(name: &str) -> String {
    match (name.rfind('['), name.rfind(']')) {
        (Some(a), Some(b)) if b > a + 1 => name[a + 1..b].to_string(),
        _ => name.to_string(),
    }
}

pub fn label(o: &Option<Choice>, cards: &[Card]) -> String {
    match o {
        None => tr!("Default").into(),
        Some(Choice::Auto) => tr!("Automatic").into(),
        Some(Choice::None) => tr!("None (processor)").into(),
        Some(Choice::Card(a)) => cards.iter().find(|c| &c.address == a).map(|c| name_short(&c.name)).unwrap_or_else(|| trf!("{} (missing)", a)),
    }
}

/// Current choice of a row (`GLOBAL` or `.desktop` id).
pub fn current(r: &Settings, id: &str) -> Option<Choice> {
    if id == GLOBAL {
        Some(r.global.clone().unwrap_or(Choice::None))
    } else {
        r.apps.iter().find(|(i, _)| i == id).map(|(_, c)| c.clone())
    }
}

/// ‹ › button: next choice (sens +1) or previous (-1), wrapping. A choice missing from the list (card removed)
/// starts again from the beginning.
pub fn next(r: &Settings, id: &str, cards: &[Card], direction: i32) -> Option<Choice> {
    let o = options(cards, id == GLOBAL);
    let i = o.iter().position(|x| *x == current(r, id)).map_or(0, |i| (i as i32 + direction).rem_euclid(o.len() as i32) as usize);
    o[i].clone()
}

/// Writes a choice: `None` on an application = remove its row (it follows the global one).
pub fn apply(r: &mut Settings, id: &str, c: Option<Choice>) {
    if id == GLOBAL {
        r.global = c.filter(|c| *c != Choice::None);
        return;
    }
    r.apps.retain(|(i, _)| i != id);
    if let Some(c) = c {
        r.apps.push((id.to_string(), c));
    }
}

/// Key of the DESKTOP's card block in the kept Hyprland settings (`settings_hypr`). Data: never renamed.
pub const KEY_DESKTOP: &str = "bureau-carte";

/// Desktop's choices, in the button's order: `None` = Automatic (Hyprland takes every card), then each card of the
/// machine (none written in code). 🛑 NEVER the processor.
pub fn desktop_options(cards: &[Card]) -> Vec<Option<String>> {
    std::iter::once(None).chain(cards.iter().map(|c| Some(c.address.clone()))).collect()
}

pub fn desktop_label(o: &Option<String>, cards: &[Card]) -> String {
    match o {
        None => tr!("Automatic").into(),
        Some(a) => label(&Some(Choice::Card(a.clone())), cards),
    }
}

/// A desktop choice as its key's value (`desktop-card`): `auto`, or the card's PCI address.
pub fn desktop_value(o: &Option<String>) -> String {
    o.clone().unwrap_or_else(|| "auto".into())
}

/// ‹ › of the desktop's line, wrapping; a kept card missing from the machine starts again from the beginning.
pub fn desktop_next(current: &Option<String>, cards: &[Card], direction: i32) -> Option<String> {
    let o = desktop_options(cards);
    let i = o.iter().position(|x| x == current).map_or(0, |i| (i as i32 + direction).rem_euclid(o.len() as i32) as usize);
    o[i].clone()
}

/// `AQ_DRM_DEVICES` order: the chosen card FIRST (Hyprland's primary GPU), then every OTHER card that drives a screen
/// (otherwise its screens stay black, wiki « Multi-GPU »). A card WITHOUT a screen stays out: Hyprland takes nothing on
/// it. Automatic ⇒ empty list.
pub fn desktop_devices(chosen: &Option<String>, with_screen: &[String]) -> Vec<String> {
    let Some(c) = chosen else { return Vec::new() };
    let mut v = vec![c.clone()];
    for a in with_screen {
        if !v.contains(a) {
            v.push(a.clone());
        }
    }
    v
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn global_then_per_app() {
        let cards = vec![
            Card { address: "0000:03:00.0".into(), name: "Navi 44 [Radeon RX 9060 XT]".into() },
            Card { address: "0000:0c:00.0".into(), name: "Navi 31 [Radeon RX 7900 XT/7900 XTX]".into() },
        ];
        let mut r = Settings::default();
        assert_eq!(label(&current(&r, GLOBAL), &cards), "None (processor)", "default = software");
        assert_eq!(label(&current(&r, "firefox.desktop"), &cards), "Default");
        // Firefox: Default → Automatic → None → 9060 → 7900 → Default.
        let mut seen = Vec::new();
        for _ in 0..5 {
            let c = next(&r, "firefox.desktop", &cards, 1);
            apply(&mut r, "firefox.desktop", c);
            seen.push(label(&current(&r, "firefox.desktop"), &cards));
        }
        assert_eq!(seen, ["Automatic", "None (processor)", "Radeon RX 9060 XT", "Radeon RX 7900 XT/7900 XTX", "Default"]);
        assert!(r.apps.is_empty(), "« Default » removes the row");
        let c = next(&r, GLOBAL, &cards, -1);
        apply(&mut r, GLOBAL, c);
        assert_eq!(label(&current(&r, GLOBAL), &cards), "Automatic");
        assert_eq!(r.global, Some(Choice::Auto), "« automatic » is written: it is no longer the default");
        let c = next(&r, GLOBAL, &cards, -1);
        apply(&mut r, GLOBAL, c);
        assert_eq!(label(&current(&r, GLOBAL), &cards), "Radeon RX 7900 XT/7900 XTX", "the global one wraps backwards, without « Default »");
        apply(&mut r, GLOBAL, Some(Choice::None));
        assert_eq!(r.global, None, "« none » = the default: nothing written");
        apply(&mut r, "mpv.desktop", Some(Choice::Card("0000:99:00.0".into())));
        assert_eq!(label(&current(&r, "mpv.desktop"), &cards), "0000:99:00.0 (missing)");
        assert_eq!(next(&r, "mpv.desktop", &cards, 1), None, "card removed: starts again from the beginning");
    }

    #[test]
    fn desktop_card_never_processor() {
        let cards = vec![
            Card { address: "0000:03:00.0".into(), name: "Navi 44 [Radeon RX 9060 XT]".into() },
            Card { address: "0000:0c:00.0".into(), name: "Navi 31 [Radeon RX 7900 XT/7900 XTX]".into() },
        ];
        assert_eq!(desktop_options(&cards), vec![None, Some("0000:03:00.0".into()), Some("0000:0c:00.0".into())], "automatic then the machine's cards, never « None (processor) »");
        assert_eq!(desktop_label(&None, &cards), "Automatic");
        let mut c = None;
        let mut seen = Vec::new();
        for _ in 0..3 {
            c = desktop_next(&c, &cards, 1);
            seen.push(desktop_label(&c, &cards));
        }
        assert_eq!(seen, ["Radeon RX 9060 XT", "Radeon RX 7900 XT/7900 XTX", "Automatic"]);
        assert_eq!(desktop_next(&None, &cards, -1), Some("0000:0c:00.0".into()), "wraps backwards");
        assert_eq!(desktop_next(&Some("0000:99:00.0".into()), &cards, 1), None, "kept card gone: starts again from the beginning");
        assert_eq!(desktop_label(&Some("0000:99:00.0".into()), &cards), "0000:99:00.0 (missing)");
        assert_eq!(desktop_next(&None, &[], 1), None, "no card read: automatic only");
        let screens = vec!["0000:0c:00.0".to_string(), "0000:03:00.0".to_string()];
        assert_eq!(desktop_devices(&Some("0000:03:00.0".into()), &screens), vec!["0000:03:00.0".to_string(), "0000:0c:00.0".to_string()], "chosen first, the other screen card after it");
        assert_eq!(desktop_devices(&Some("0000:03:00.0".into()), &["0000:03:00.0".to_string()]), vec!["0000:03:00.0".to_string()], "card without a screen left out");
        assert!(desktop_devices(&None, &screens).is_empty(), "automatic = no list");
    }
}
