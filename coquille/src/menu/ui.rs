//! INTERFACE of the floating menu (crate `coquille-menu-ui`, 30/12/2026): the code Slint generates from `ui.slint`
//! lives in ITS crate (tests/statique/11-crates-ui.sh).

slint::slint! {
    #[edition = "1.19"]
    import { MenuWindow, LineMenu, Targets } from "ui.slint";
    export { MenuWindow, LineMenu, Targets }
}
