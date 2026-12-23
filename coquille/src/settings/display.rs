//! State of Settings put on its window.
use super::*;

impl PieceSettings {
    pub(super) fn display(&self) {
        let Some(ui) = &self.ui else { return };
        let m = &self.models;
        ui.set_sound_present(self.sound_connected);
        ui.set_sound_message(self.sound_message.as_str().into());
        view::sync(&m.exited, view::lines_sound(&self.sound, sound::Genre::Output));
        view::sync(&m.inputs, view::lines_sound(&self.sound, sound::Genre::Input));
        view::sync(&m.apps, view::lines_sound(&self.sound, sound::Genre::App));
        ui.set_bt_present(self.bt_adapter.is_some());
        ui.set_bt_on(self.bt_adapter.as_ref().is_some_and(|a| a.on));
        ui.set_bt_search(self.bt_adapter.as_ref().is_some_and(|a| a.search));
        view::sync(&m.bt, view::lines_bt(&self.bt_devices, self.bt_adapter.as_ref().map(|a| a.path.as_str())));
        let question = self.bt_question.as_ref().map(|(q, _)| {
            let name = self.bt_devices.get(q.device()).map_or(tr!("A device"), |a| a.name.as_str());
            bluetooth::text_question(q, name)
        });
        ui.set_bt_question(question.unwrap_or_default().into());
        ui.set_wifi_present(self.nm_device.is_some());
        ui.set_wifi_on(self.nm_on);
        ui.set_ethernet(self.ethernet.as_ref().map_or_else(|| tr!("Reading…").to_string(), ethernet::text_all).into());
        let (points, active) = self.pc_points_seen();
        view::sync(&m.wifi, view::lines_wifi(&points, active, self.nm_state, &self.known));
        view::sync(&m.wifi_known, view::lines_wifi_known(&self.known));
        let (target, request) = match &self.target_pwd {
            Some(TargetPwd::Network { path, .. }) => (path.clone(), String::new()),
            Some(TargetPwd::Agent { ssid, .. }) => {
                // Network visible in the list ⇒ field under its line, otherwise card at the top of the section.
                let path = m.wifi.iter().find(|l| l.ssid.as_str() == ssid).map(|l| l.path.to_string()).unwrap_or_default();
                (path, ssid.clone())
            }
            None => (String::new(), String::new()),
        };
        ui.set_wifi_target(target.into());
        ui.set_wifi_request(request.into());
        let state = self.pc_state();
        ui.set_share_active(state.is_some_and(|e| e == network_private::ACTIVE || e == 1));
        ui.set_share_state(share_connection::phrase(state, &self.pc.name).into());
        view::sync(&m.screens, view::lines_screens(&self.screens, self.screen_main.as_deref(), &self.brightness));
        let cases = view::cases_screens(&self.screens).0.into_iter().map(|c| CaseScreen { name: c.name.into(), number: c.number.to_string().into(), x: c.x, y: c.y, l: c.l, h: c.h });
        view::sync(&m.screens_cases, cases.collect());
        ui.set_screens_container_l(view::PREVIEW_L);
        ui.set_screens_container_h(view::PREVIEW_H);
        ui.set_screen_trial(self.trial_screen.as_ref().map_or("".into(), |e| e.name.as_str().into()));
        ui.set_screen_count(self.trial_screen.as_ref().map_or(0, |e| e.rest as i32));
        ui.set_backgrounds_folder(self.backgrounds_folder.as_str().into());
        let line = |id: &str, name: &str| LineGpu {
            id: id.into(),
            name: name.into(),
            choice: cards::label(&cards::current(&self.gpu, id), &self.cards).into(),
            own: id == cards::GLOBAL || cards::current(&self.gpu, id).is_some(),
        };
        let mut g = vec![line(cards::GLOBAL, tr!("All apps (default)"))];
        g.extend(self.gpu_apps.iter().map(|(id, name)| line(id, name)));
        if self.gpu_apps.is_empty() && self.cards.is_empty() {
            g.clear();
        }
        view::sync(&m.gpu, g);
        ui.set_gpu_desktop(cards::desktop_label(&self.gpu_desktop, &self.cards).into());
        ui.set_gpu_desktop_changed(self.gpu_desktop_changed);
        let t = &self.phone;
        ui.set_phone_active(t.active);
        ui.set_phone_status(t.status.as_str().into());
        view::sync(
            &m.phone,
            t.devices
                .iter()
                .filter(|a| !a.name.is_empty())
                .map(|a| {
                    let (b, action) = phone::button(a);
                    LinePhone { id: a.id.as_str().into(), name: a.name.as_str().into(), state: phone::state(a).into(), button: b.into(), action: action.into(), send: phone::can_send(a) }
                })
                .collect(),
        );
        ui.set_gpu_cards(self.cards.iter().map(|c| format!("{}  ·  {}", cards::name_short(&c.name), c.address)).collect::<Vec<_>>().join("\n").into());
        let z = &self.input;
        ui.set_input_speed((z.speed + 1.0) / 2.0);
        ui.set_input_speed_text(input::text_speed(z.speed).into());
        ui.set_input_repetition((z.repetition - input::REPETITION.0) as f32 / (input::REPETITION.1 - input::REPETITION.0) as f32);
        ui.set_input_repetition_text(format!("{} / s", z.repetition).into());
        ui.set_input_delay((z.delay - input::DELAY.0) as f32 / (input::DELAY.1 - input::DELAY.0) as f32);
        ui.set_input_delay_text(format!("{} ms", z.delay).into());
        ui.set_input_mouse_natural(z.mouse_natural);
        ui.set_input_block_natural(z.block_natural);
        ui.set_input_touch_click(z.touch_click);
        ui.set_input_follow_mouse(z.follow_mouse);
        ui.set_input_scroll(input::scroll_position(z.scroll));
        // Percent (1.5 ⇒ « 150% »): the regional door of sizes, never a decimal separator written here.
        ui.set_input_scroll_text(coquille_foundation::sizes::percent(z.scroll).into());
        let a = &self.look;
        ui.set_look_corners(window_look::position(0, a.values[0]));
        ui.set_look_gaps_in(window_look::position(1, a.values[1]));
        ui.set_look_gaps_out(window_look::position(2, a.values[2]));
        ui.set_look_border(window_look::position(3, a.values[3]));
        ui.set_look_corners_text(format!("{} px", a.values[0]).into());
        ui.set_look_gaps_in_text(format!("{} px", a.values[1]).into());
        ui.set_look_gaps_out_text(format!("{} px", a.values[2]).into());
        ui.set_look_border_text(format!("{} px", a.values[3]).into());
        let layout = input::layout_shown(z);
        ui.set_input_layout(layouts::name(&self.layouts, layout).into());
        ui.set_input_search(self.layout_search.as_str().into());
        ui.set_input_login_differs(!self.login.layout.is_empty() && !layout.is_empty() && self.login.layout != layout);
        self.models.input_results.set_vec(
            layouts::find(&self.layouts, &self.layout_search)
                .into_iter()
                .map(|l| LineFound { code: l.id.as_str().into(), name: l.name.as_str().into(), current: l.id == layout })
                .collect::<Vec<_>>(),
        );
        let d = &self.date;
        let (h, j) = hour::now();
        ui.set_date_hour(h.into());
        ui.set_date_day(j.into());
        ui.set_date_timezone(if d.timezone.is_empty() { tr!("Reading…").into() } else { date::name_timezone(&d.timezone).into() });
        ui.set_date_ntp(d.ntp);
        ui.set_date_ntp_possible(d.ntp_possible);
        ui.set_date_synchro(
            if !d.ntp_possible { tr!("No time service on this machine.") } else if !d.ntp { tr!("Set by hand.") } else if d.synced { tr!("Synchronised through the Internet.") } else { tr!("Waiting for synchronisation.") }.into(),
        );
        self.models.date_results.set_vec(
            date::find_timezones(&d.timezones, &d.search)
                .into_iter()
                .map(|z| LineFound { code: z.into(), name: date::name_timezone(z).into(), current: z == d.timezone })
                .collect::<Vec<_>>(),
        );
        let chosen = d.languages.get(d.choice_language).cloned().unwrap_or_default();
        ui.set_date_language(if chosen.is_empty() { tr!("No generated language read.").into() } else { date::name_language(&chosen).into() });
        ui.set_date_language_modified(!chosen.is_empty() && chosen != d.language);
        ui.set_date_language_current(if d.language.is_empty() { "".into() } else { trf!("Current: {}", date::name_language(&d.language)).into() });
        let chosen = d.languages.get(d.choice_format).cloned().unwrap_or_default();
        ui.set_date_format(if chosen.is_empty() { tr!("No generated language read.").into() } else { date::name_language(&chosen).into() });
        ui.set_date_format_modified(!chosen.is_empty() && chosen != d.format);
        ui.set_date_format_current(if d.format.is_empty() { "".into() } else { trf!("Current: {}", date::name_language(&d.format)).into() });
        let a = &self.power;
        self.models.power_profiles.set_vec(
            a.shown().into_iter().map(|p| LineProfile { name: power::name_profile(&p).into(), current: p == a.profile, code: p.into() }).collect::<Vec<_>>(),
        );
        ui.set_power_lock(power::text_delay(a.sleep.lock).into());
        ui.set_power_screen(power::text_delay(a.sleep.screen).into());
        ui.set_power_sleep(power::text_delay(a.sleep.sleep).into());
        ui.set_power_battery(if a.battery.is_empty() { tr!("Reading…").into() } else { a.battery.as_str().into() });
        ui.set_power_health(power::text_health(a.health).into());
        ui.set_power_windows(a.boot.windows);
        ui.set_power_boot(power::boot_name(&a.boot).into());
        ui.set_power_boot_message(a.boot_message.as_str().into());
        let ba_active = crate::switches::Switch::BatteryApps.active();
        ui.set_ba_active(ba_active);
        ui.set_ba_note(battery_apps::note(ba_active, self.ba.on_battery, self.ba.lines.len()).into());
        self.models.ba_lines.set_vec(
            self.ba.lines.iter().map(|(n, p)| LineBattery { name: n.as_str().into(), part: crate::sizes::percent(*p as f32).into() }).collect::<Vec<_>>(),
        );
        self.updates_display();
        self.software_display();
        self.space_display();
        self.save_display();
        self.conf_display();
        self.pn_display();
        self.px_display();
        self.imp_display();
        self.acct_display();
        self.fp_display();
        self.acc_display();
        self.font_display();
        self.corners_display();
        self.vei_display();
        self.dnd_display();
    }

    // ------------------------------------------------------------------ ouverture, sections, fermeture
}
