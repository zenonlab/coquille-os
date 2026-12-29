//! Settings > Games (29/12/2026): PURE decisions, tested. I/O in `games_piece.rs`.
//! - Installation = ONE root script without argument (`jeux.sh`): Steam, Lutris (every other store: GOG, Epic, Ubisoft,
//!   EA, Battle.net), the 32-bit twins of the drivers already there. Each downloads its own Proton with the first game.
//! - The card games run on = the line of `STEAM` in `bus::gpu` (single source, read at each start): the games Steam
//!   starts inherit it, and so do Lutris and the shortcuts both lay (`gpu::choice_for_launch`).
//!   🛑 Without that line games would be drawn by the PROCESSOR (default of the whole desktop): it is written as soon as
//!   Steam is installed, with the strongest card of the machine (`gpu::strongest`), and never over a choice already made.
//! Nothing at rest: read on entering the page.

use coquille_foundation::{tr, trf};
use crate::bus::gpu::{Card, Choice, Settings};

pub use crate::bus::gpu::{GAMES as STEAM, GAME_STARTERS as PROGRAMS};
/// `.desktop` id of each of `PROGRAMS` (package and program bear the same name).
const IDS: [&str; 2] = [STEAM, "net.lutris.Lutris.desktop"];
pub const INSTALL: [&str; 2] = ["pkexec", "/usr/lib/coquille/jeux.sh"];

/// What the page says once the script has ended. `output` = its standard output.
pub fn message(code: Option<i32>, output: &str) -> String {
    match code {
        Some(0) if output.lines().any(|l| l == "driver none") => {
            tr!("Steam and Lutris are installed, but this PC has no graphics driver: games will be slow.").into()
        }
        Some(0) => tr!("Steam and Lutris are installed. A snapshot was taken before.").into(),
        Some(126 | 127) => tr!("Cancelled: nothing was changed.").into(),
        Some(4) => tr!("No graphics driver for games matches this PC: nothing was installed.").into(),
        _ => tr!("Steam and Lutris could not be installed. Check the Internet connection, then try again.").into(),
    }
}

/// Program and `.desktop` id of the button pressed (its place in `PROGRAMS`).
pub fn opened(button: i32) -> Option<(&'static str, &'static str)> {
    let n = usize::try_from(button).ok()?;
    Some((*PROGRAMS.get(n)?, *IDS.get(n)?))
}

/// Said from the click until the program is on screen: Steam shows nothing for up to a minute the first time.
pub fn starting(program: &str) -> String {
    let name = if program == PROGRAMS[0] { "Steam" } else { "Lutris" };
    trf!("{} is opening… The first time, this can take a minute.", name)
}

/// Everything there? Steam alone (installed by hand) still offers the installation: it adds what is missing.
pub fn complete(installed: impl Fn(&str) -> bool) -> bool {
    PROGRAMS.iter().all(|p| installed(p))
}

/// The card games run on: `None` = automatic. The processor is never offered for games, nor shown as a choice.
pub fn current(r: &Settings) -> Option<String> {
    match crate::bus::gpu::choice_for(r, STEAM) {
        Choice::Card(a) => Some(a),
        Choice::Auto | Choice::None => None,
    }
}

/// ‹ › of the line: automatic, then each card of the machine, wrapping (same list as the desktop's card).
pub fn next(r: &mut Settings, cards: &[Card], direction: i32) {
    let c = super::cards::desktop_next(&current(r), cards, direction);
    super::cards::apply(r, STEAM, Some(c.map_or(Choice::Auto, Choice::Card)));
}

/// Steam just installed: its line, unless the user already chose one. `false` = nothing to write.
pub fn first_choice(r: &mut Settings, strongest: Option<String>) -> bool {
    if super::cards::current(r, STEAM).is_some() {
        return false;
    }
    super::cards::apply(r, STEAM, Some(strongest.map_or(Choice::Auto, Choice::Card)));
    true
}

/// One line under the card, only when the machine has several.
pub fn note(cards: &[Card]) -> &'static str {
    if cards.len() > 1 { tr!("This PC has several graphics cards: the one with the most memory is chosen first.") } else { "" }
}

#[cfg(test)]
mod tests {
    use super::*;

    const SMALL: &str = "0000:03:00.0";
    const BIG: &str = "0000:0c:00.0";

    fn cards() -> Vec<Card> {
        [(SMALL, "A"), (BIG, "B")].map(|(a, n)| Card { address: a.into(), name: n.into() }).to_vec()
    }

    #[test]
    fn end_of_the_installation_said_as_it_is() {
        assert!(message(Some(0), "").starts_with("Steam and Lutris are installed. A snapshot"));
        assert!(message(Some(0), "driver none\n").contains("no graphics driver"), "a slow result is never announced as a good one");
        assert!(message(Some(0), "driver nonexistent\n").starts_with("Steam and Lutris are installed. A"), "the whole line, never a part");
        assert_eq!(message(Some(126), ""), "Cancelled: nothing was changed.");
        assert_eq!(message(Some(127), ""), message(Some(126), ""));
        assert!(message(Some(4), "").contains("matches this PC"));
        for failed in [Some(3), Some(5), None] {
            assert!(message(failed, "driver none\n").contains("could not be installed"), "{failed:?}");
        }
    }

    #[test]
    fn each_button_opens_its_program_and_both_are_needed() {
        assert_eq!(opened(0), Some(("steam", "steam.desktop")));
        assert_eq!(opened(1), Some(("lutris", "net.lutris.Lutris.desktop")));
        assert!(opened(2).is_none() && opened(-1).is_none());
        assert!(complete(|_| true) && !complete(|p| p == "steam") && !complete(|p| p == "lutris"));
        let script = include_str!("../../jeux.sh");
        assert!(script.contains(&format!("want=\"{} ", PROGRAMS.join(" "))), "the script installs what the buttons open");
    }

    #[test]
    fn the_opening_is_said_by_name() {
        assert!(starting("steam").starts_with("Steam is opening") && starting("lutris").starts_with("Lutris is opening"));
    }

    #[test]
    fn games_get_the_strongest_card_once() {
        let mut r = Settings::default();
        assert!(first_choice(&mut r, Some(BIG.into())));
        assert_eq!(current(&r).as_deref(), Some(BIG));
        assert!(!first_choice(&mut r, Some(SMALL.into())), "a choice already made is never replaced");
        assert_eq!(current(&r).as_deref(), Some(BIG));
        let mut none = Settings::default();
        assert!(first_choice(&mut none, None));
        assert_eq!(crate::bus::gpu::choice_for(&none, STEAM), Choice::Auto, "no card read: automatic, never the processor");
    }

    #[test]
    fn next_card_goes_round_without_the_processor() {
        let mut r = Settings { global: Some(Choice::None), ..Default::default() };
        let mut seen = Vec::new();
        for _ in 0..3 {
            next(&mut r, &cards(), 1);
            seen.push(crate::bus::gpu::choice_for(&r, STEAM));
        }
        assert_eq!(seen, [Choice::Card(SMALL.into()), Choice::Card(BIG.into()), Choice::Auto]);
        next(&mut r, &cards(), -1);
        assert_eq!(current(&r).as_deref(), Some(BIG), "backwards");
        assert_eq!(r.global, Some(Choice::None), "the other apps keep theirs");
    }

    #[test]
    fn several_cards_are_told() {
        assert_eq!(note(&cards()[..1]), "");
        assert_eq!(note(&[]), "");
        assert!(note(&cards()).starts_with("This PC has several"));
    }

    /// The codes and the fact written by the script are the ones read here; it takes no argument.
    #[test]
    fn script_and_page_speak_the_same_codes() {
        let script = include_str!("../../jeux.sh");
        for code in ["exit 3", "exit 4", "exit 5", "echo \"driver none\"", "export LC_ALL=C"] {
            assert!(script.contains(code), "{code} missing from jeux.sh");
        }
        let policy = include_str!("../../fr.coquille.jeux.policy");
        assert!(policy.contains(&format!(">{}</annotate>", INSTALL[1])), "the polkit action names another program");
    }
}
