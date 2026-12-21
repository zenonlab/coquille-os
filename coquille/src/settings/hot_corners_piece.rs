//! Settings > Wallpaper > HOT CORNERS (OS gap, 08/12/2026; macOS « Desktop & Dock > Hot Corners »): one ‹ gesture ›
//! per corner (closed list `hot_corners::Gesture::ALL`, « Nothing » included), written at once by the core door
//! `hot_corners` then the corners piece is ASKED to read it again (`Open { argument: hot_corners::REREAD }`).
//! 🛑 Settings NEVER touches a corner surface: the corners piece owns them (a corner set to « Nothing » has none).
//! 🛑 Nothing kept in memory here: the choice is read on the disk at each display (rule of the door).

use coquille_foundation::{failure, n_};

use super::{PieceSettings, Section};
use crate::hot_corners::{self as h, Angle};
use crate::piece::{Context, NamePiece};

impl PieceSettings {
    /// ‹ / › on a corner's line: `corner` = position in `Angle::ALL`, `direction` = steps (−1 / +1, or a key's whole
    /// jump `to - from`), around the list.
    pub(super) fn corner_neighbor(&mut self, corner: i32, direction: i32, ctx: &mut Context) {
        let Some(a) = usize::try_from(corner).ok().and_then(|i| Angle::ALL.get(i).copied()) else { return };
        let mut c = h::load();
        c.neighbor(a, direction);
        if let Err(e) = h::save(&c) {
            return self.say(failure("settings", n_!("The hot corners setting could not be saved."), &e));
        }
        eprintln!("coquille: settings: hot corner {} = {}", a.word(), c.get(a).word());
        ctx.open(NamePiece::Corners, h::REREAD);
        self.corners_display();
    }

    /// The four lines, from the file (translated labels: redone by `display`, so a language change follows). Read
    /// ONLY while the Wallpaper page is shown: `display` runs on many events (sound, network), never a disk read each.
    pub(super) fn corners_display(&self) {
        let Some(u) = &self.ui else { return };
        if u.get_section() != Section::Background.index() {
            return;
        }
        let c = h::load();
        let t = |a: Angle| -> slint::SharedString { crate::i18n::translate(c.get(a).label()).into() };
        u.set_corner_top_left(t(Angle::TopLeft));
        u.set_corner_top_right(t(Angle::TopRight));
        u.set_corner_bottom_left(t(Angle::BottomLeft));
        u.set_corner_bottom_right(t(Angle::BottomRight));
    }
}
