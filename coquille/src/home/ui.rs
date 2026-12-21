//! INTERFACE of the login screen (crate `coquille-home-ui`, 30/11/2026): the code Slint generates from
//! `ui.slint` lives in ITS crate; a change to the logic does not recompile it. 🛑 DO NOT put `slint::slint!` back
//! in `mod.rs`.

slint::slint! {
    #[edition = "1.19"]
    import { Home, Targets } from "ui.slint";
    export { Home, Targets }
}
