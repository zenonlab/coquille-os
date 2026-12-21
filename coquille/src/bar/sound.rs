//! Sound in the bar (icon, text). 🛑 TRACKING the sound (PipeWire FFI, registry, output node,
//! metadata, microphone/camera lights) = CORE `crate::pw::sound`, ONE connection opened by the core for the bar and
//! the gauge (`Event::Sound`): here only what the bar draws of it.

use super::icons;
pub use crate::pw::sound::StateSound;

pub fn icon_volume(pct: u32, mute: bool) -> &'static str {
    match (mute, pct) {
        (true, _) => icons::MUTE,
        (false, 0..=33) => icons::VOLUME_BOTTOM,
        (false, 34..=66) => icons::VOLUME_AVERAGE,
        _ => icons::VOLUME_TOP,
    }
}

/// What the bar draws of an `StateSound` (a trait: `StateSound` belongs to the core).
pub trait DisplaySound {
    fn icon(&self) -> &'static str;
    /// « 45 % » (narrow no-break space), « muted ».
    fn text(&self) -> String;
}

impl DisplaySound for StateSound {
    fn icon(&self) -> &'static str {
        icon_volume(self.percent, self.mute)
    }
    fn text(&self) -> String {
        match (self.known, self.mute) {
            (false, _) => String::new(),
            (true, true) => coquille_foundation::tr!("muted").into(),
            (true, false) => coquille_foundation::trf!("{}%", self.percent),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn volume_icons_and_text() {
        assert_eq!(icon_volume(50, false), icons::VOLUME_AVERAGE);
        assert_eq!(icon_volume(10, false), icons::VOLUME_BOTTOM);
        assert_eq!(icon_volume(90, false), icons::VOLUME_TOP);
        assert_eq!(icon_volume(90, true), icons::MUTE);
        let e = StateSound { known: true, percent: 45, mute: false, micro: false, camera: false };
        assert_eq!(e.text(), "45%");
        assert_eq!(StateSound { mute: true, ..e.clone() }.text(), "muted");
        assert_eq!(StateSound::default().text(), "");
    }
}
