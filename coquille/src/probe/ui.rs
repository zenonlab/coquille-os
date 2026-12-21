//! INTERFACE of the layout judge's PROBE (crate `coquille-probe-ui`, 18/12/2026): a test-only window, never shipped,
//! that lets `preview_memory` see its ancestor-clip rule red on a real Slint tree. 🛑 DO NOT put `slint::slint!`
//! anywhere but a `ui.rs` (tests/statique/11-crates-ui.sh).

slint::slint! {
    #[edition = "1.19"]
    import { ClipProbe } from "ui.slint";
    export { ClipProbe }
}
