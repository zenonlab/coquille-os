//! CORE of the shell (crate `coquille-foundation`): contract of the pieces, loop, Wayland bridge, bus, PipeWire, common
//! bricks; each LEAF brick (json, png, applis, icones, fichiers, memoire, programmes, partage, pw) is ITS OWN
//! crate (crates/<brick>), re-exported here under its name. Each piece is ITS OWN crate (`crates/<piece>`, files in `src/<piece>/`) and depends ONLY on the core:
//! a change in a piece recompiles only it and the binary (29/11/2026, operator's request: compile fast).
//! 🛑 A piece NEVER imports another piece (guard `pieces::single_copy_in_foundation` + Cargo.toml of the pieces).

// `allow(dead_code)` ONLY on the published CONTRACTS (bus, piece, spec) and the .desktop core.
pub mod appearance;
pub use coquille_apps as apps;
pub mod atspi;
pub mod remote_desktop;
pub use coquille_bus as bus;
pub mod targets;
pub mod accounts;
pub use coquille_files as files;
pub mod cliphist;
pub mod brightness;
pub mod encoding;
pub mod hour;
pub mod dnd_schedule;
pub mod hot_corners;
pub mod boot_choice;
pub mod switches;
pub use coquille_icons as icons;
pub mod image_file;
pub use coquille_json as json;
pub use coquille_hardware as hardware;
pub use coquille_settings_hypr as settings_hypr;
pub use coquille_memory as memory;
pub mod cleanup;
pub mod launching;
pub mod lock_screen;
pub mod short;
pub use coquille_share as share;
pub use coquille_piece as piece;
pub mod credentials;
pub mod pending;
pub mod capped;
pub mod disk_space;
pub mod folder_watch;
pub mod scopes;
pub use coquille_png_written as png_written;
pub use coquille_png_read as png_read;
pub use coquille_bridge as bridge;
pub mod pacman;
pub mod process;
pub mod sounds;
pub mod output;
pub use coquille_sizes as sizes;
pub mod tor;
pub use coquille_xdg as xdg;
pub use coquille_i18n as i18n;
pub use coquille_i18n::{failure, n_, tr, trc, trf, trn};
pub use coquille_programs as programs;
pub use coquille_pw as pw;

/// Image decoded by `png_read` (non-premultiplied 8-bit RGBA) ⇒ Slint image. SINGLE SOURCE (notifications, quick look):
/// a piece never copies this conversion.
pub fn image_rgba(i: &png_read::Rgba) -> slint::Image {
    let mut t = slint::SharedPixelBuffer::<slint::Rgba8Pixel>::new(i.width, i.height);
    t.make_mut_bytes().copy_from_slice(&i.bytes);
    slint::Image::from_rgba8(t)
}
/// TEST tools of the pieces (render without a compositor, memory, `APERCU` folder): feature `essais`, taken by
/// the pieces' development requirements only, never in the delivered binary.
#[cfg(any(test, feature = "essais"))]
pub mod preview_memory;
