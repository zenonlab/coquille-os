//! INTERFACE of the Settings group « people » (crate `coquille-settings-people-ui`): ONE Slint window of the Settings
//! piece. A page edit recompiles this crate only. 🛑 `slint::slint!` only in a ui.rs (tests/statique/11-crates-ui.sh).

slint::slint! {
    #[edition = "1.19"]
    import { PanelSettings, Theme, Targets, AccountAction, LineAuthorization, LineCount, LineNotif, LinePrinter, LineUsage, PrinterAction } from "ui.slint";
    export { PanelSettings, Theme, Targets, AccountAction, LineAuthorization, LineCount, LineNotif, LinePrinter, LineUsage, PrinterAction }
}
