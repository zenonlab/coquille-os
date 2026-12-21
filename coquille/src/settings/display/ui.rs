//! INTERFACE of the Settings group « display » (crate `coquille-settings-display-ui`): ONE Slint window of the Settings
//! piece. A page edit recompiles this crate only. 🛑 `slint::slint!` only in a ui.rs (tests/statique/11-crates-ui.sh).

slint::slint! {
    #[edition = "1.19"]
    import { PanelSettings, Theme, Targets, CaseScreen, LineGpu, LineScreen, Thumbnail, NumberScreen } from "ui.slint";
    export { PanelSettings, Theme, Targets, CaseScreen, LineGpu, LineScreen, Thumbnail, NumberScreen }
}
