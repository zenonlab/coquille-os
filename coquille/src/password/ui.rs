//! INTERFACE of the password window (crate `coquille-password-ui`, 29/11/2026): the code Slint generates
//! from `ui.slint` lives in ITS crate; a change to the logic does not recompile it. 🛑 DO NOT put
//! `slint::slint!` back in `mod.rs`.

slint::slint! {
    #[edition = "1.19"]
    import { Password, Targets } from "ui.slint";
    export { Password, Targets }
}
