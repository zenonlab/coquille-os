//! The lists of the Settings window: one model per list, plugged once per window, replaced line by line.

use super::*;

pub(super) struct Models {
    pub(super) exited: Rc<VecModel<LineSound>>,
    pub(super) inputs: Rc<VecModel<LineSound>>,
    pub(super) apps: Rc<VecModel<LineSound>>,
    pub(super) bt: Rc<VecModel<LineBt>>,
    pub(super) wifi: Rc<VecModel<LineWifi>>,
    /// Saved Wi-Fi profiles (« Known networks »): `path` = connection path, `ssid` = name shown, `known` true.
    pub(super) wifi_known: Rc<VecModel<LineWifi>>,
    pub(super) screens: Rc<VecModel<LineScreen>>,
    pub(super) screens_cases: Rc<VecModel<CaseScreen>>,
    pub(super) backgrounds: Rc<VecModel<Thumbnail>>,
    pub(super) dictation: Rc<VecModel<LineDictation>>,
    pub(super) gpu: Rc<VecModel<LineGpu>>,
    pub(super) phone: Rc<VecModel<LinePhone>>,
    pub(super) peripherals: Rc<VecModel<LinePeripheral>>,
    pub(super) date_results: Rc<VecModel<LineFound>>,
    pub(super) input_results: Rc<VecModel<LineFound>>,
    pub(super) power_profiles: Rc<VecModel<LineProfile>>,
    pub(super) ba_lines: Rc<VecModel<LineBattery>>,
    pub(super) update_packages: Rc<VecModel<LineUpdate>>,
    pub(super) update_snapshots: Rc<VecModel<LineUpdate>>,
    pub(super) update_flaws: Rc<VecModel<LineUpdate>>,
    pub(super) keys_list: Rc<VecModel<LineShortcut>>,
    pub(super) keys_results: Rc<VecModel<LineFound>>,
    pub(super) log_results: Rc<VecModel<LineSoftware>>,
    pub(super) log_installed: Rc<VecModel<LineSoftware>>,
    pub(super) log_defaults: Rc<VecModel<LineDefault>>,
    pub(super) esp_disks: Rc<VecModel<LineDisk>>,
    pub(super) esp_places: Rc<VecModel<LinePlace>>,
    pub(super) save_configs: Rc<VecModel<LineSave>>,
    pub(super) conf_usages: Rc<VecModel<LineUsage>>,
    pub(super) conf_authorizations: Rc<VecModel<LineAuthorization>>,
    pub(super) pn_vpns: Rc<VecModel<LineVpn>>,
    pub(super) imp_lines: Rc<VecModel<LinePrinter>>,
    pub(super) acct_accounts: Rc<VecModel<LineCount>>,
    pub(super) notif_apps: Rc<VecModel<LineNotif>>,
}

impl Models {
    pub(super) fn new() -> Self {
        Models {
            exited: Rc::new(VecModel::default()),
            inputs: Rc::new(VecModel::default()),
            apps: Rc::new(VecModel::default()),
            bt: Rc::new(VecModel::default()),
            wifi: Rc::new(VecModel::default()),
            wifi_known: Rc::new(VecModel::default()),
            screens: Rc::new(VecModel::default()),
            screens_cases: Rc::new(VecModel::default()),
            backgrounds: Rc::new(VecModel::default()),
            dictation: Rc::new(VecModel::default()),
            gpu: Rc::new(VecModel::default()),
            phone: Rc::new(VecModel::default()),
            peripherals: Rc::new(VecModel::default()),
            date_results: Rc::new(VecModel::default()),
            input_results: Rc::new(VecModel::default()),
            power_profiles: Rc::new(VecModel::default()),
            ba_lines: Rc::new(VecModel::default()),
            update_packages: Rc::new(VecModel::default()),
            update_snapshots: Rc::new(VecModel::default()),
            update_flaws: Rc::new(VecModel::default()),
            keys_list: Rc::new(VecModel::default()),
            keys_results: Rc::new(VecModel::default()),
            log_results: Rc::new(VecModel::default()),
            log_installed: Rc::new(VecModel::default()),
            log_defaults: Rc::new(VecModel::default()),
            esp_disks: Rc::new(VecModel::default()),
            esp_places: Rc::new(VecModel::default()),
            save_configs: Rc::new(VecModel::default()),
            conf_usages: Rc::new(VecModel::default()),
            conf_authorizations: Rc::new(VecModel::default()),
            pn_vpns: Rc::new(VecModel::default()),
            imp_lines: Rc::new(VecModel::default()),
            acct_accounts: Rc::new(VecModel::default()),
            notif_apps: Rc::new(VecModel::default()),
        }
    }

    pub(super) fn plug(&self, ui: &PanelSettings) {
        ui.set_exited(ModelRc::from(self.exited.clone()));
        ui.set_inputs(ModelRc::from(self.inputs.clone()));
        ui.set_apps(ModelRc::from(self.apps.clone()));
        ui.set_bt(ModelRc::from(self.bt.clone()));
        ui.set_wifi(ModelRc::from(self.wifi.clone()));
        ui.set_wifi_known(ModelRc::from(self.wifi_known.clone()));
        ui.set_screens(ModelRc::from(self.screens.clone()));
        ui.set_screens_cases(ModelRc::from(self.screens_cases.clone()));
        ui.set_backgrounds(ModelRc::from(self.backgrounds.clone()));
        ui.set_dictation(ModelRc::from(self.dictation.clone()));
        ui.set_gpu(ModelRc::from(self.gpu.clone()));
        ui.set_phone(ModelRc::from(self.phone.clone()));
        ui.set_peripherals(ModelRc::from(self.peripherals.clone()));
        ui.set_date_results(ModelRc::from(self.date_results.clone()));
        ui.set_input_results(ModelRc::from(self.input_results.clone()));
        ui.set_power_profiles(ModelRc::from(self.power_profiles.clone()));
        ui.set_ba_lines(ModelRc::from(self.ba_lines.clone()));
        ui.set_update_packages(ModelRc::from(self.update_packages.clone()));
        ui.set_update_snapshots(ModelRc::from(self.update_snapshots.clone()));
        ui.set_update_flaws(ModelRc::from(self.update_flaws.clone()));
        ui.set_keys_list(ModelRc::from(self.keys_list.clone()));
        ui.set_keys_results(ModelRc::from(self.keys_results.clone()));
        ui.set_log_results(ModelRc::from(self.log_results.clone()));
        ui.set_log_installed(ModelRc::from(self.log_installed.clone()));
        ui.set_log_defaults(ModelRc::from(self.log_defaults.clone()));
        ui.set_esp_disks(ModelRc::from(self.esp_disks.clone()));
        ui.set_esp_places(ModelRc::from(self.esp_places.clone()));
        ui.set_save_configs(ModelRc::from(self.save_configs.clone()));
        ui.set_conf_usages(ModelRc::from(self.conf_usages.clone()));
        ui.set_conf_authorizations(ModelRc::from(self.conf_authorizations.clone()));
        ui.set_pn_vpns(ModelRc::from(self.pn_vpns.clone()));
        ui.set_imp_lines(ModelRc::from(self.imp_lines.clone()));
        ui.set_acct_accounts(ModelRc::from(self.acct_accounts.clone()));
        ui.set_notif_apps(ModelRc::from(self.notif_apps.clone()));
    }
}

/// List of the screen replaced ONLY if it changes (Slint then repaints nothing): one copy for all the
/// sections (updates, applications, storage; 30/11/2026).
pub(super) fn replace<T: Clone + PartialEq + 'static>(m: &VecModel<T>, v: Vec<T>) {
    if m.row_count() != v.len() || m.iter().zip(v.iter()).any(|(a, b)| a != *b) {
        m.set_vec(v);
    }
}
