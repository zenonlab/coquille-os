//! INTERFACE of the « apercu » piece (crate `coquille-preview-ui`, 29/11/2026): the code Slint generates from
//! `ui.slint` lives in ITS crate. 🛑 DO NOT put `slint::slint!` back anywhere but a `ui.rs` (tests/statique/11-crates-ui.sh).

slint::slint! {
    #[edition = "1.19"]
    import { Preview, PreviewKey } from "ui.slint";
    export { Preview, PreviewKey }
}
