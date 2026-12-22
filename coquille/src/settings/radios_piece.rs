//! Settings > Wi-Fi and Bluetooth: what the user does to the radios, and the two AGENTS that answer NetworkManager and
//! BlueZ (password, pairing). PURE decisions in `wifi.rs` and `bluetooth.rs`.
//! 🛑 A deferred agent reply MUST leave: the user's answer, or a cancellation (`cancel_agent`, `close` of mod.rs).

use super::*;

impl PieceSettings {
    /// Switches a radio, then reads its property again on the reply (`Wait::Radio`).
    pub(super) fn switch_radio(&mut self, ctx: &mut Context, r: Radio, on: bool) {
        let (dest, path, iface, name) = match &r {
            Radio::Wifi => (NM, NM_PATH.to_string(), NM, "WirelessEnabled"),
            Radio::Bluetooth(p) => (BLUEZ, p.clone(), BLUEZ_ADAPTER, "Powered"),
        };
        let args = vec![Value::Str(iface.into()), Value::Str(name.into()), variant(Value::Boolean(on))];
        self.call(ctx, dest, &path, PROPERTIES, "Set", args, Wait::Radio(r));
    }

    pub(super) fn initialize_nm(&mut self, ctx: &mut Context) {
        self.call(ctx, NM, wifi::PATH_AGENTS, "org.freedesktop.NetworkManager.AgentManager", "Register",
            vec![Value::Str(wifi::NAME_AGENT.into())], Wait::Action(n_!("Wi-Fi agent")));
        self.get_all(ctx, NM, NM_PATH, NM, Wait::NmMain);
        self.call(ctx, NM, NM_PATH, NM, "GetDevices", vec![], Wait::NmDevices);
        self.call(ctx, NM, wifi::PATH_SETTINGS, NM_SETTINGS, "ListConnections", vec![], Wait::NmConnections);
    }

    pub(super) fn initialize_bluez(&mut self, ctx: &mut Context) {
        self.call(ctx, BLUEZ, BLUEZ_PATH, BLUEZ_AGENTS, "RegisterAgent",
            vec![Value::Path(bluetooth::PATH_AGENT.into()), Value::Str("KeyboardDisplay".into())], Wait::BzRecording);
        self.call(ctx, BLUEZ, "/", OBJECT_MANAGER, "GetManagedObjects", vec![], Wait::BzObjects);
    }

    pub(super) fn stop_search(&mut self, ctx: &mut Context) {
        if let Some(a) = self.bt_adapter.clone() {
            self.call(ctx, BLUEZ, &a.path, BLUEZ_ADAPTER, "StopDiscovery", vec![], Wait::Action("__fin_recherche"));
        }
    }

    pub(super) fn bt_act(&mut self, path: &str, ctx: &mut Context) {
        let Some(a) = self.bt_devices.get(path).cloned() else { return };
        let (method, wait) = if a.connected {
            ("Disconnect", Wait::Action(tr!("Bluetooth disconnection")))
        } else if a.paired {
            ("Connect", Wait::Action(n_!("Bluetooth connection")))
        } else {
            ("Pair", Wait::BzPairing(path.to_string()))
        };
        self.call(ctx, BLUEZ, path, BLUEZ_DEVICE, method, vec![], wait);
    }

    pub(super) fn bt_answer(&mut self, choice: i32, ctx: &mut Context) {
        let Some((q, call)) = self.bt_question.take() else { return };
        if choice == 0 {
            self.send(ctx, call.error(bluetooth::ERROR_REFUSED, "refused by the user"));
        } else {
            self.send(ctx, call.reply());
            if choice == 2 {
                let d = q.device().to_string();
                self.set_prop(ctx, BLUEZ, &d, BLUEZ_DEVICE, "Trusted", Value::Boolean(true), n_!("Bluetooth trust"));
            }
        }
        self.display();
    }

    /// NetworkManager gone or (re)started: EVERY path it had given is dead (it then answers `UnknownMethod`).
    /// 🛑 ONLY place that forgets it: a NetworkManager state added to the piece MUST be emptied here. Paid on 04/12:
    /// sharing and active connections of the private network kept ⇒ `GetSecrets`/`Update`/`VpnActive` to dead paths,
    /// « Wi-Fi: the request failed. » (test `nm_forget_clears_all_its_state`).
    pub(super) fn nm_forget(&mut self) {
        self.nm_device = None;
        self.nm_active = None;
        self.points.clear();
        self.known.clear();
        self.ssid_connection.clear();
        self.pc.conn = None;
        self.pn.vpns.clear();
        self.pn.actives.clear();
    }

    pub(super) fn wifi_choose(&mut self, path: &str, ctx: &mut Context) {
        let (points, active) = self.pc_points_seen();
        let Some(r) = wifi::networks(&points, active, self.nm_state, &self.known).into_iter().find(|r| r.path == path) else { return };
        let Some(dev) = self.nm_device.clone() else { return };
        if r.connected || r.in_progress {
            return;
        }
        if let Some(conn) = self.known.get(&r.ssid_bytes).cloned() {
            self.call(ctx, NM, NM_PATH, NM, "ActivateConnection",
                vec![Value::Path(conn), Value::Path(dev), Value::Path(r.path)], Wait::Action(n_!("Wi-Fi connection")));
        } else if wifi::request_pwd(r.security) {
            self.cancel_agent(ctx);
            self.target_pwd = Some(TargetPwd::Network { path: r.path, ssid: r.ssid_bytes, security: r.security });
        } else {
            self.add_and_activate(&r.ssid_bytes, r.security, "", &r.path, ctx);
        }
        self.display();
    }

    pub(super) fn add_and_activate(&mut self, ssid: &[u8], s: wifi::Security, pwd: &str, point: &str, ctx: &mut Context) -> bool {
        let Some(dev) = self.nm_device.clone() else { return false };
        match wifi::settings_new(ssid, s, pwd, &login()) {
            Ok(r) => {
                self.call(ctx, NM, NM_PATH, NM, "AddAndActivateConnection",
                    vec![r, Value::Path(dev), Value::Path(point.into())], Wait::Action(n_!("Wi-Fi connection")));
                true
            }
            Err(e) => {
                if let Some(ui) = &self.ui {
                    ui.set_pwd_error(e.as_str().into());
                }
                false
            }
        }
    }

    pub(super) fn wifi_validate(&mut self, ctx: &mut Context) {
        let Some(ui) = self.ui.as_ref() else { return };
        let pwd = ui.get_pwd().to_string();
        match self.target_pwd.take() {
            Some(TargetPwd::Network { path, ssid, security }) => {
                if !self.add_and_activate(&ssid, security, &pwd, &path, ctx) {
                    self.target_pwd = Some(TargetPwd::Network { path, ssid, security });
                    return;
                }
            }
            Some(TargetPwd::Agent { call, ssid }) => {
                if !wifi::pwd_valid(&pwd) {
                    ui.set_pwd_error(tr!("8 to 63 characters").into());
                    self.target_pwd = Some(TargetPwd::Agent { call, ssid });
                    return;
                }
                let r = call.reply().and_then(|mut r| {
                    r.add(&[wifi::reply_secrets(&pwd)])?;
                    Ok(r)
                });
                self.send(ctx, r);
            }
            None => return,
        }
        if let Some(ui) = &self.ui {
            ui.set_pwd("".into());
            ui.set_pwd_error("".into());
            ui.set_pwd_visible(false);
        }
        self.display();
    }

    pub(super) fn cancel_agent(&mut self, ctx: &mut Context) {
        if let Some(TargetPwd::Agent { call, .. }) = self.target_pwd.take() {
            self.send(ctx, call.error(wifi::ERROR_CANCELLED, "cancelled"));
        }
    }

    pub(super) fn call_agent(&mut self, m: &Message, ctx: &mut Context) -> Option<Message> {
        let path = m.path()?;
        let iface = m.interface().unwrap_or_default();
        let member = m.member().unwrap_or_default();
        let args = m.arguments();
        if path == wifi::PATH_AGENT && iface == wifi::IFACE_AGENT {
            return match member.as_str() {
                "GetSecrets" => {
                    let section = args.get(2).and_then(|v| v.string()).unwrap_or("");
                    let flags = args.get(4).and_then(integer).unwrap_or(0);
                    let ssid = args.first().and_then(wifi::ssid_of_settings);
                    match ssid {
                        Some(ssid) if section == "802-11-wireless-security" && wifi::interaction_allowed(flags) => {
                            // One question at a time: the previous one is cancelled (it MUST receive its reply).
                            self.cancel_agent(ctx);
                            self.target_pwd = Some(TargetPwd::Agent { call: m.clone(), ssid: String::from_utf8_lossy(&ssid).into_owned() });
                            ctx.defer_reply();
                            self.open(Section::Wifi, ctx);
                            // Password REFUSED by the network (REQUEST_NEW): said under the field, field emptied. Journal:
                            // trace read by the VM routes (tests/vm) (the screen cannot be read by a script).
                            eprintln!("coquille: settings: Wi-Fi password requested by NetworkManager (flags {flags:#x}): « {} »", wifi::phrase_request(flags));
                            if let Some(ui) = &self.ui {
                                ui.set_pwd("".into());
                                ui.set_pwd_error(wifi::phrase_request(flags).into());
                            }
                            None
                        }
                        _ => m.error(wifi::ERROR_WITHOUT_SECRET, "the shell only provides the Wi-Fi password, on request").ok(),
                    }
                }
                "CancelGetSecrets" => {
                    self.cancel_agent(ctx);
                    self.display();
                    m.reply().ok()
                }
                // Secrets kept by NetworkManager itself (flags 0): nothing to save here.
                "SaveSecrets" | "DeleteSecrets" => m.reply().ok(),
                _ => m.error(ERROR_UNKNOWN_METHOD, "method unknown to the agent").ok(),
            };
        }
        if path == bluetooth::PATH_AGENT && iface == bluetooth::IFACE_AGENT {
            if member == "Cancel" {
                self.bt_question = None;
                self.display();
            }
            return match bluetooth::decide_agent(&member, &args) {
                Ok(Some(q)) => {
                    // Observability (16/12/2026, route 19: Settings reopened after the route closed it): each question
                    // that reopens Settings names itself; the device path is no secret.
                    eprintln!("coquille: settings: bluetooth agent asks {member} ({})", args.first().and_then(|v| v.string()).unwrap_or_default());
                    if let Some((_, old)) = self.bt_question.take() {
                        self.send(ctx, old.error(bluetooth::ERROR_CANCELLED, "replaced"));
                    }
                    self.bt_question = Some((q, m.clone()));
                    ctx.defer_reply();
                    self.open(Section::Bluetooth, ctx);
                    None
                }
                Ok(None) => m.reply().ok(),
                Err(e) => m.error(e, "not handled by the shell").ok(),
            };
        }
        None
    }
}
