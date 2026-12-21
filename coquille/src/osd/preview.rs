//! Visual proof of the gauge (ignored test): `cargo test apercu_osd -- --ignored`; PPM in `$APERCU`.

use super::*;
use crate::bridge::preview::render;

#[test]
#[ignore]
fn preview_osd() {
    let d = crate::preview_memory::folder().unwrap_or_else(|| "/mnt/r/tmp/apercu".into()).display().to_string();
    std::fs::create_dir_all(&d).unwrap();
    for (name, genre, pc, mute, active) in [("piece-notifs-jauge", 0, 45, false, false), ("piece-notifs-jauge-muet", 0, 45, true, false), ("piece-notifs-jauge-dnd", 1, 0, false, true)] {
        render(
            Gauge::new,
            |j| {
                j.set_genre(genre);
                j.set_percent(pc);
                j.set_mute(mute);
                j.set_active(active);
                (WIDTH, HEIGHT)
            },
            &format!("{d}/{name}.ppm"),
        );
    }
}
