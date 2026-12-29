//! GRAPHICS CARDS per application (29/11/2026, operator's request: hardware acceleration that can be enabled globally AND
//! per service, with the choice of the card, « without raising RAM consumption »).
//!
//! SINGLE SOURCE (core): Settings WRITES the choice, the kernel READS it when starting each application (`launch_app`).
//! - Cards = `/sys/class/drm/card*/device` (PCI address + ids + name from `pci.ids`). 🛑 NO role written in code
//!   (« the AI card » is the AI program's choice, not the system's): we show what the machine has.
//! - Choice = `~/.config/coquille/gpu.conf`: `global = auto|aucune|<PCI address>` then `<app>.desktop = ...`.
//!   Application without a line = the global choice. `auto` = nothing is imposed (Mesa chooses).
//! - Environment (Mesa doc `envvars.html`, read on 29/11): card ⇒ `DRI_PRIME=pci-0000_03_00_0` (OpenGL AND Vulkan:
//!   the card goes first); none ⇒ `LIBGL_ALWAYS_SOFTWARE=true` (software OpenGL rendering; software Vulkan: known,
//!   not done). Cost at rest: ZERO (file read when an application starts, nothing kept).
//! - Cards driving a screen (`cards_with_screen`, connectors `cardN-*/status`): kept after the DESKTOP's card (Settings).
//! - Games (29/12/2026): a shortcut laid by Steam follows Steam's card (`choice_for_launch`); `strongest` = card proposed first.
//! PURE functions (tested): `read`, `write`, `choice_for`, `environnement`, `connector`; card names: brick `materiel` (only reader of pci.ids).

use crate::trf;
use std::path::PathBuf;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Choice {
    Auto,
    None,
    /// Full PCI address (`0000:03:00.0`).
    Card(String),
}

impl Choice {
    pub fn text(&self) -> String {
        match self {
            Choice::Auto => "auto".into(),
            Choice::None => "aucune".into(),
            Choice::Card(a) => a.clone(),
        }
    }

    pub fn from(t: &str) -> Option<Choice> {
        match t.trim() {
            "auto" => Some(Choice::Auto),
            "aucune" => Some(Choice::None),
            a if address_valid(a) => Some(Choice::Card(a.to_string())),
            _ => None,
        }
    }
}

/// `0000:03:00.0`: only accepted form (it ends in an environment variable).
pub fn address_valid(a: &str) -> bool {
    let o = a.as_bytes();
    o.len() == 12 && o[4] == b':' && o[7] == b':' && o[10] == b'.' && o.iter().enumerate().all(|(i, c)| matches!(i, 4 | 7 | 10) || c.is_ascii_hexdigit())
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Settings {
    pub global: Option<Choice>,
    /// (`.desktop` id, choice), file order.
    pub apps: Vec<(String, Choice)>,
}

/// Invalid lines IGNORED (a damaged file never breaks a start).
pub fn read(text: &str) -> Settings {
    let mut r = Settings::default();
    for l in text.lines().map(str::trim).filter(|l| !l.is_empty() && !l.starts_with('#')) {
        let Some((key, value)) = l.split_once('=') else { continue };
        let Some(c) = Choice::from(value) else { continue };
        match key.trim() {
            "global" => r.global = Some(c),
            id if id.ends_with(".desktop") && !id.contains(char::is_whitespace) => {
                r.apps.retain(|(i, _)| i != id);
                r.apps.push((id.to_string(), c));
            }
            _ => {}
        }
    }
    r
}

pub fn write(r: &Settings) -> String {
    let mut t = String::from("# Graphics card per app (Settings > Graphics cards). auto | aucune | PCI address.\n");
    if let Some(g) = &r.global {
        t.push_str(&format!("global = {}\n", g.text()));
    }
    for (id, c) in &r.apps {
        t.push_str(&format!("{id} = {}\n", c.text()));
    }
    t
}

/// Effective choice of an application: its own, otherwise the global one, otherwise auto.
pub fn choice_for(r: &Settings, id: &str) -> Choice {
    // Default = SOFTWARE (operator's decision, 29/11): a card is CHOSEN, it is never taken by default.
    r.apps.iter().find(|(i, _)| i == id).map(|(_, c)| c.clone()).or_else(|| r.global.clone()).unwrap_or(Choice::None)
}

/// Environment variables to set at start.
pub fn environment(c: &Choice) -> Vec<(String, String)> {
    match c {
        Choice::Auto => Vec::new(),
        Choice::None => vec![("LIBGL_ALWAYS_SOFTWARE".into(), "true".into())],
        // GTK 4 is forced to processor drawing for the whole desktop (`hl.env("GSK_RENDERER", "cairo")`): an application
        // sent to a card takes GTK's OpenGL rendering (`ngl`) back, otherwise the choice would be useless for it.
        Choice::Card(a) => vec![("DRI_PRIME".into(), format!("pci-{}", a.replace([':', '.'], "_"))), ("GSK_RENDERER".into(), "ngl".into())],
    }
}

pub fn path() -> Option<PathBuf> {
    Some(crate::xdg::config()?.join("coquille").join("gpu.conf"))
}

/// Saved settings (file absent ⇒ everything on auto).
pub fn load() -> Settings {
    path().and_then(|p| std::fs::read_to_string(p).ok()).map(|t| read(&t)).unwrap_or_default()
}

/// ATOMIC write (temporary file then rename): a start never reads a half-written file.
pub fn save(r: &Settings) -> Result<(), String> {
    let p = path().ok_or("HOME missing")?;
    if let Some(d) = p.parent() {
        std::fs::create_dir_all(d).map_err(|e| format!("{} : {e}", d.display()))?;
    }
    let t = p.with_extension("conf.part");
    std::fs::write(&t, write(r)).and_then(|_| std::fs::rename(&t, &p)).map_err(|e| format!("{} : {e}", p.display()))
}

/// The kernel's list of graphics cards and their connectors. ONE reader of its form: this file (dashboard, startup
/// health and Settings each parsed it, 22/12/2026).
pub const DRM: &str = "/sys/class/drm";

/// The machine's cards as the kernel lists them: (`device` folder, its bus address), one per device, in `cardN` order.
pub fn devices() -> Vec<(PathBuf, String)> {
    let mut v: Vec<(u32, PathBuf, String)> = Vec::new();
    for e in std::fs::read_dir(DRM).into_iter().flatten().flatten() {
        let Some(n) = e.file_name().to_str().and_then(|n| n.strip_prefix("card")).and_then(|n| n.parse().ok()) else { continue };
        let dev = e.path().join("device");
        let Some(a) = std::fs::canonicalize(&dev).ok().and_then(|p| p.file_name().map(|f| f.to_string_lossy().into_owned())) else { continue };
        v.push((n, dev, a));
    }
    v.sort_by_key(|(n, _, _)| *n);
    let mut seen = std::collections::HashSet::new();
    v.into_iter().filter(|(_, _, a)| seen.insert(a.clone())).map(|(_, d, a)| (d, a)).collect()
}

/// The connectors with a screen plugged in NOW: (`card1`, `DP-2`), sorted.
pub fn connected() -> Vec<(String, String)> {
    let mut v: Vec<(String, String)> = std::fs::read_dir(DRM)
        .into_iter()
        .flatten()
        .flatten()
        .filter(|e| std::fs::read_to_string(e.path().join("status")).is_ok_and(|s| s.trim() == "connected"))
        .filter_map(|e| connector(&e.file_name().to_string_lossy()).map(|(c, n)| (c.to_string(), n.to_string())))
        .collect();
    v.sort();
    v
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Card {
    pub address: String,
    pub name: String,
}

/// The machine's cards (one per PCI address, in `cardN` order).
pub fn cards() -> Vec<Card> {
    let (ids, _) = crate::hardware::bases(std::path::Path::new("/"));
    devices()
        .into_iter()
        .filter(|(_, address)| address_valid(address))
        .map(|(dev, address)| {
            let read_id = |f: &str| std::fs::read_to_string(dev.join(f)).ok().map(|s| s.trim().trim_start_matches("0x").to_string()).unwrap_or_default();
            let (ve, ap) = (read_id("vendor"), read_id("device"));
            let name = crate::hardware::input(&ids, &ve, &ap).map(|e| crate::hardware::name_full(&e)).unwrap_or_else(|| trf!("Card {}:{}", ve, ap));
            Card { address, name }
        })
        .collect()
}

/// PCI address of a card's `device` link (`/sys/class/drm/cardN/device`), followed to the end; None if not a PCI address.
fn address_of(dev: &std::path::Path) -> Option<String> {
    std::fs::canonicalize(dev).ok().and_then(|p| p.file_name().map(|f| f.to_string_lossy().into_owned())).filter(|a| address_valid(a))
}

/// `card1-DP-2` ⇒ (`card1`, `DP-2`); `card1`, `renderD128`, `version` ⇒ None (Hyprland gives a connector the
/// same name). PURE.
pub fn connector(entry: &str) -> Option<(&str, &str)> {
    let (card, name) = entry.split_once('-')?;
    (card.len() > 4 && card.starts_with("card") && card[4..].bytes().all(|b| b.is_ascii_digit()) && !name.is_empty()).then_some((card, name))
}

/// PCI addresses of the cards that drive a CONNECTED screen NOW (`/sys/class/drm/cardN-<connector>/status` = `connected`),
/// read when Settings > Graphics cards opens, never at rest. Desktop's card (08/12/2026): each of them stays in
/// `AQ_DRM_DEVICES` after the chosen card, otherwise its screens stay black (Hyprland wiki « Multi-GPU », read on 08/12/2026).
pub fn cards_with_screen() -> Vec<String> {
    let mut v: Vec<String> = Vec::new();
    for (card, _) in connected() {
        if let Some(a) = address_of(&std::path::Path::new(DRM).join(card).join("device")).filter(|a| !v.contains(a)) {
            v.push(a);
        }
    }
    v
}

/// Line of `gpu.conf` that ALL the games share (Settings > Games): Steam's.
pub const GAMES: &str = "steam.desktop";
/// Programs that start games (installed by `jeux.sh`): one card for all of them, never one line each.
pub const GAME_STARTERS: [&str; 2] = ["steam", "lutris"];

/// Choice of an application AT ITS START: its own line, otherwise the games' line for what starts games (a game's
/// shortcut runs `steam steam://rungameid/570` or `env LUTRIS_SKIP_INIT=1 lutris lutris:rungameid/12` under its own id,
/// « Dota 2.desktop »), otherwise the line of the program it starts, otherwise the global one. PURE.
pub fn choice_for_launch(r: &Settings, id: &str, argv: &[&str]) -> Choice {
    let own = |id: &str| r.apps.iter().any(|(i, _)| i == id);
    let program = argv.iter().map(|p| p.rsplit('/').next().unwrap_or(p)).find(|p| *p != "env" && !p.contains('='));
    let line = program.map(|p| if GAME_STARTERS.contains(&p) { GAMES.to_string() } else { format!("{p}.desktop") });
    match line {
        Some(p) if !own(id) && own(&p) => choice_for(r, &p),
        _ => choice_for(r, id),
    }
}

/// `.desktop` id of an application command? The kernel does not know it: the caller gives it (`launch_app`).
pub fn env_for(id: &str, argv: &[&str]) -> Vec<(String, String)> {
    environment(&choice_for_launch(&load(), id, argv))
}

/// What the kernel says of a card's strength, read for `strongest`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Measured {
    pub address: String,
    /// Its own memory (`mem_info_vram_total`), when its driver says it.
    pub memory: Option<u64>,
    /// Largest memory zone it shows on the bus (`resource`): every card has one.
    pub window: u64,
    /// The firmware started the screen on it (`boot_vga`): on a laptop, the card built into the processor.
    pub boot: bool,
}

/// Largest zone of a PCI `resource` file (`start end flags` per line, hexadecimal; an unused line is all zeros). PURE.
pub fn largest_zone(resource: &str) -> u64 {
    let hex = |t: Option<&str>| u64::from_str_radix(t?.trim_start_matches("0x"), 16).ok();
    let size = |l: &str| {
        let mut m = l.split_whitespace();
        let (start, end) = (hex(m.next())?, hex(m.next())?);
        end.checked_sub(start).filter(|s| *s > 0).map(|s| s + 1)
    };
    resource.lines().filter_map(size).max().unwrap_or(0)
}

/// The strongest card: most memory, then the one the firmware did NOT start on, then the first listed. PURE.
/// 🛑 ONE measure for all: a driver that says its memory is never compared with a bus zone (a processor's built-in card
/// announcing 512 MB would beat a real card showing a 256 MB zone).
pub fn strongest_of(cards: &[Measured]) -> Option<String> {
    let all_say = cards.iter().all(|c| c.memory.is_some());
    let size = |c: &Measured| c.memory.filter(|_| all_say).unwrap_or(c.window);
    cards.iter().rev().max_by_key(|c| (size(c), !c.boot)).map(|c| c.address.clone())
}

/// The machine's strongest card NOW (Settings > Games, once Steam is installed). None = no PCI card.
pub fn strongest() -> Option<String> {
    let read = |d: &std::path::Path, f: &str| std::fs::read_to_string(d.join(f)).ok();
    let cards: Vec<Measured> = devices()
        .into_iter()
        .filter(|(_, a)| address_valid(a))
        .map(|(d, address)| Measured {
            address,
            memory: read(&d, "mem_info_vram_total").and_then(|t| t.trim().parse().ok()),
            window: read(&d, "resource").map_or(0, |t| largest_zone(&t)),
            boot: read(&d, "boot_vga").is_some_and(|t| t.trim() == "1"),
        })
        .collect();
    strongest_of(&cards)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn choice_per_app_and_mesa_environment() {
        let r = read("# x\nglobal = aucune\nfirefox.desktop = 0000:03:00.0\nmpv.desktop = auto\nmauvais = 1\nfoot.desktop = 0000:zz:00.0\nfirefox.desktop = 0000:0c:00.0\n");
        assert_eq!(r.global, Some(Choice::None));
        assert_eq!(choice_for(&r, "firefox.desktop"), Choice::Card("0000:0c:00.0".into()), "the last line wins");
        assert_eq!(choice_for(&r, "mpv.desktop"), Choice::Auto);
        assert_eq!(choice_for(&r, "thunar.desktop"), Choice::None, "without a line: the global one");
        assert_eq!(choice_for(&read(""), "x.desktop"), Choice::None, "default = SOFTWARE (operator, 29/11)");
        assert_eq!(
            environment(&Choice::Card("0000:0c:00.0".into())),
            vec![("DRI_PRIME".into(), "pci-0000_0c_00_0".into()), ("GSK_RENDERER".into(), "ngl".into())]
        );
        assert_eq!(environment(&Choice::None), vec![("LIBGL_ALWAYS_SOFTWARE".into(), "true".into())]);
        assert!(environment(&Choice::Auto).is_empty());
        assert_eq!(read(&write(&r)), r, "aller-retour");
        assert!(!address_valid("0000:03:00.0; rm") && address_valid("0000:03:00.0"));
    }

    #[test]
    fn everything_that_starts_games_follows_one_card() {
        let r = read("steam.desktop = 0000:0c:00.0\nDota.desktop = auto\n");
        let game = ["/usr/bin/steam", "steam://rungameid/570"];
        assert_eq!(choice_for_launch(&r, "Counter Strike 2.desktop", &game), Choice::Card("0000:0c:00.0".into()));
        assert_eq!(choice_for_launch(&r, "Dota.desktop", &game), Choice::Auto, "its own line wins");
        assert_eq!(choice_for_launch(&r, "steam.desktop", &["steam"]), Choice::Card("0000:0c:00.0".into()));
        assert_eq!(choice_for_launch(&r, "foot.desktop", &["foot"]), Choice::None, "another program keeps the global choice");
        assert_eq!(choice_for_launch(&r, "foot.desktop", &[]), Choice::None);
        let big = Choice::Card("0000:0c:00.0".into());
        assert_eq!(choice_for_launch(&r, "net.lutris.Lutris.desktop", &["lutris"]), big, "the other stores: same card");
        let gog = ["env", "LUTRIS_SKIP_INIT=1", "/usr/bin/lutris", "lutris:rungameid/12"];
        assert_eq!(choice_for_launch(&r, "cyberpunk.desktop", &gog), big);
        assert_eq!(choice_for_launch(&r, "x.desktop", &["env", "A=steam", "foot"]), Choice::None, "a variable is not a program");
        assert_eq!(choice_for_launch(&read("foot.desktop = auto\n"), "x.desktop", &["/usr/bin/env", "foot"]), Choice::Auto);
        assert_eq!(choice_for_launch(&read(""), "net.lutris.Lutris.desktop", &["lutris"]), Choice::None);
    }

    #[test]
    fn strongest_card_by_one_measure_for_all() {
        let c = |a: &str, memory: Option<u64>, window: u64, boot: bool| Measured { address: a.into(), memory, window, boot };
        let gb = 1u64 << 30;
        assert_eq!(strongest_of(&[c("screens", Some(16 * gb), gb, true), c("big", Some(20 * gb), gb, false)]).as_deref(), Some("big"));
        assert_eq!(strongest_of(&[c("big", Some(20 * gb), gb, true), c("small", Some(16 * gb), 2 * gb, false)]).as_deref(), Some("big"), "memory before the rest");
        let quarter = gb / 4;
        assert_eq!(strongest_of(&[c("built-in", Some(gb / 2), quarter, true), c("real", None, quarter, false)]).as_deref(), Some("real"), "never two measures compared");
        assert_eq!(strongest_of(&[c("a", None, 8 * gb, true), c("b", None, quarter, false)]).as_deref(), Some("a"));
        assert_eq!(strongest_of(&[c("a", None, 1, false), c("b", None, 1, false)]).as_deref(), Some("a"), "equal: the first");
        assert_eq!(strongest_of(&[]), None);
        assert_eq!(largest_zone("0x00000000e0000000 0x00000000efffffff 0x000000000014220c\n0x0 0x0 0x0\n0x00000000fe900000 0x00000000fe9fffff 0x40200\n"), quarter);
        assert_eq!(largest_zone("unreadable\n0x5 0x1 0x0\n"), 0);
    }

    #[test]
    fn connector_names_its_card() {
        assert_eq!(connector("card1-DP-2"), Some(("card1", "DP-2")));
        assert_eq!(connector("card12-HDMI-A-1"), Some(("card12", "HDMI-A-1")));
        assert_eq!(connector("card1"), None, "the card itself is no connector");
        assert_eq!(connector("renderD128"), None);
        assert_eq!(connector("card-x"), None);
        assert_eq!(connector("cardx-DP-1"), None);
        assert_eq!(connector("card1-"), None);
        assert_eq!(connector("card1-Virtual-1"), Some(("card1", "Virtual-1")));
        assert_eq!(connector("version"), None);
    }
}
