//! INTERFACE of the dashboard (crate `coquille-dashboard-ui`, 29/11/2026): the code Slint generates from `ui.slint` lives
//! in ITS crate. Changing the logic (`mod.rs`, `system.rs`...) no longer recompiles it; only a change to
//! `ui.slint` rebuilds it. 🛑 DO NOT put `slint::slint!` back in `mod.rs`: every change to the logic paid for the
//! whole generation again (measured: 26 s for the dashboard crate alone).

slint::slint! {
    #[edition = "1.19"]
    import { Dashboard, Track, Proc, DeviceUi, Stat, StartupUi, ServiceUi, Targets } from "ui.slint";
    export { Dashboard, Track, Proc, DeviceUi, Stat, StartupUi, ServiceUi, Targets }
}
