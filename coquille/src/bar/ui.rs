//! INTERFACE of the « barre » piece (crate `coquille-bar-ui`, 29/11/2026): the code Slint generates from `ui.slint`
//! lives in ITS crate. Changing the logic (`mod.rs`) no longer recompiles it; only a change to `ui.slint`
//! rebuilds it. 🛑 DO NOT put `slint::slint!` back anywhere but a `ui.rs` (tests/statique/11-crates-ui.sh).

slint::slint! {
    #[edition = "1.19"]
    import { Bar, MenuTray, IconTray, LineMenu, Targets } from "ui.slint";
    export { Bar, MenuTray, IconTray, LineMenu, Targets }
}
