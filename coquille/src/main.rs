//! The Hyprland desktop's SHELL: bar, dock, launcher, notifications, gauge, settings, game mode — ONE program,
//! ONE thread, ONE loop, ZERO graphics memory (Slint in software rendering, wl_shm buffers).
//! Map: `piece.rs` (contract of the pieces) · `pieces.rs` (registry) · `bus/` (events, Hyprland, D-Bus) ·
//! `bridge/` (Wayland surfaces, keyboard) · `core.rs` (loop) · one folder per piece. Skill: /arch-coquille.

// One crate per piece + the core (crates/, the repository's Cargo.toml): this binary only assembles them.
mod computer;
mod computer_mcp;
mod pieces;

fn main() {
    // 🛑 FIRST instruction, before ANY return: a process exiting before it keeps the engine's default name and
    // writes `default_<sig>_0_<pid>.profraw` in its current folder (30/11: 1.2 MB in the VM's /home/arch, exit
    // of `--version` placed before). Guard: tests/statique/23-couverture.sh.
    #[cfg(coverage)]
    coverage::discard();
    // 🛑 SECOND gesture, while ONE thread exists: the allocator without its per-thread cache, for the whole process
    // (re-execution if needed; src/memory.rs, measured 15/12/2026: ~750 KiB kept after Settings closed otherwise).
    coquille_foundation::memory::own_allocator();
    // Every shipped language, compiled into tables by src/i18n_build.rs, given HERE only: a catalogue edit never
    // rebuilds the socle. The session's language is chosen from the locale (src/i18n.rs).
    coquille_foundation::i18n::install(include!(concat!(env!("OUT_DIR"), "/languages.rs")));
    coquille_foundation::i18n::set_thousands(&coquille_foundation::sizes::formats().thousands);
    #[cfg(coverage)]
    let c: Option<coquille_core::Coverage> = Some(coverage::act);
    #[cfg(not(coverage))]
    let c = None;
    // EVERY word of the binary is ONE line of `WORDS`, resolved by `coquille_foundation::short::route` (tested):
    // an unknown word is REFUSED, the desktop starts only without an argument. ⚠️ NEVER an `if` on an argument here
    // (guard tests/statique/148-mots-coquille.sh, which also checks every shipped `coquille <word>` against this table).
    use coquille_foundation::short::{Entry, Route};
    const WORDS: &[coquille_foundation::short::Word] = &[
        ("--version", Entry::Exit(version)),
        // AT-SPI client (AI, tests): separate process, never the shell itself (src/computer.rs).
        ("ordi", Entry::Args(computer::main)),
        // Every setting by its key (`coquille reglage [<key> [<value>]]`): client of the RUNNING shell.
        ("reglage", Entry::Args(computer::setting_main)),
        // Automatic cleanup (gap 3/21): the systemd timer.
        ("nettoyer", Entry::Exit(coquille_foundation::cleanup::main)),
        // Wallpaper slideshow (gap 11/21): coquille-diaporama.timer alone (next image, end).
        ("diaporama", Entry::Exit(coquille_settings::background::main)),
        // Automatic update (gap 17/21): coquille-maj-auto.timer alone (news read, then the root script).
        ("maj-auto", Entry::Exit(coquille_settings::updates_auto::main)),
        // Health of the real hardware (13/12/2026): coquille-sante.service at every session start; `--rapport` = hardware ids.
        ("sante", Entry::Args(coquille_settings::boot_health::main_args)),
        // Is the desktop frozen? Asked at once, by hand (the shell asks each minute): src/core_frozen.rs.
        ("bureau-fige", Entry::Exit(coquille_core::core_frozen::main)),
        // Light mode (gap 12/21): poser-bureau.sh, applies the kept choice again to the applications.
        ("apparence", Entry::Exit(coquille_foundation::appearance::main)),
        // Remote desktop (gap 4/21): coquille-bureau-distance.service alone; becomes wayvnc (exec).
        ("bureau-distance", Entry::Exit(coquille_foundation::remote_desktop::main)),
        // Texts of fond.sh's video notifications, translated (fond.sh carries no shown text).
        ("textes-fond", Entry::Exit(texts_background)),
        // Login screen (greetd, greeter account, accueil.lua): the « accueil » piece ALONE, never the desktop.
        ("accueil", Entry::Home),
    ];
    let args: Vec<String> = std::env::args().collect();
    match coquille_foundation::short::route(WORDS, args.get(1).map(String::as_str)) {
        Route::Exit(f) => std::process::exit(f()),
        Route::Args(f) => std::process::exit(f(&args[2..])),
        Route::Unknown => {
            eprintln!("coquille: unknown word {:?}: refused (the desktop starts only without an argument)", args[1]);
            std::process::exit(coquille_foundation::short::CODE_UNKNOWN_WORD)
        }
        Route::Home => coquille_core::start(vec![Box::new(coquille_home::PieceHome::default())], c),
        Route::Desktop => coquille_core::start(pieces::all(), c),
    }
}

/// `coquille --version`.
fn version() -> i32 {
    println!("coquille {}", env!("CARGO_PKG_VERSION"));
    0
}

/// `coquille textes-fond`: the translated texts of fond.sh's video notifications.
fn texts_background() -> i32 {
    println!("{}", coquille_settings::background::texts_video());
    0
}

/// Coverage counters of the DEVELOPMENT program (`--cfg coverage` + `-C instrument-coverage`, set by
/// outils/rustc-couverture.sh on the shell's crates only). Serves the bench map (tests/banc/carte.sh):
/// which lines each route runs. Engine = compiler-rt (InstrProfiling.h), linked by rustc itself.
/// ⚠️ NEVER enable it in the package: no counter, no write, nothing measurable at rest.
#[cfg(coverage)]
mod coverage {
    use std::ffi::{c_char, c_int, CString};
    unsafe extern "C" {
        fn __llvm_profile_reset_counters();
        fn __llvm_profile_set_filename(name: *const c_char);
        fn __llvm_profile_write_file() -> c_int;
    }
    /// Exit of every process NOT measured (`coquille ordi` clients, accueil, exit of the shell): `/dev/null`.
    /// 🛑 NEVER a file: 30/11/2026, two leftovers in /tmp (tmpfs = the VM's RAM) weighed 973 MiB, /tmp full at
    /// 100 %, 8 routes red at once (« no memory »). /dev/null is writable by every account (the old per-uid
    /// name solved /tmp's refusal protected for greeter) and keeps NOTHING. Guard: tests/statique/23-couverture.sh.
    fn path_discard() -> String {
        "/dev/null".into()
    }

    fn name(path: &str) -> Result<(), String> {
        let c = CString::new(path).map_err(|_| "invalid path".to_string())?;
        // SAFETY: the engine COPIES the name (parseAndSetFilename, copyStr = 1).
        unsafe { __llvm_profile_set_filename(c.as_ptr()) };
        Ok(())
    }

    pub fn discard() {
        let _ = name(&path_discard());
    }

    /// `zero`: counters reset to zero; otherwise absolute `.profraw` path where to write them.
    pub fn act(what: &str) -> Result<(), String> {
        if what == "zero" {
            // SAFETY: a single thread (the loop) touches the counters during the call.
            unsafe { __llvm_profile_reset_counters() };
            return Ok(());
        }
        if !what.starts_with('/') || !what.ends_with(".profraw") {
            return Err(format!("'zero' or an absolute .profraw path expected, got '{what}'"));
        }
        name(what)?;
        // SAFETY: synchronous write by the profile engine.
        let r = unsafe { __llvm_profile_write_file() };
        discard();
        if r == 0 { Ok(()) } else { Err(format!("counter write refused ({r})")) }
    }
}
