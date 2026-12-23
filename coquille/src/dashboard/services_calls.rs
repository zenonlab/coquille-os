//! Services section: the calls to systemd's managers (both buses) and what their replies change.
use super::*;

impl PieceDashboard {
    /// ASYNCHRONOUS call to the systemd manager of a bus; the reply arrives as `MessageDBus`.
    pub(super) fn call_systemd(&mut self, ctx: &mut Context, place: services::Place, method: &str, args: Vec<crate::bus::Value>, a: WaitService) {
        let bus = bus_of(place);
        let r = crate::bus::Message::call(SYSTEMD, SYSTEMD_PATH, SYSTEMD_MANAGER, method).and_then(|mut m| {
            m.add(&args)?;
            ctx.dbus(bus)?.send(&m)
        });
        match r {
            Ok(n) => {
                if self.services_waits.len() >= CAP_WAITS_SERVICES {
                    self.services_waits.clear();
                }
                self.services_waits.insert((bus, n), a);
            }
            Err(e) => {
                eprintln!("coquille: task manager: services {method}: {e}");
                self.services_message = tr!("The service manager is not responding").into();
            }
        }
    }

    /// (Re)reads the services of BOTH buses (4 calls).
    pub(super) fn load_services(&mut self, ctx: &mut Context) {
        for place in [services::Place::System, services::Place::Session] {
            self.services_received.insert(place, (None, None));
            self.call_systemd(ctx, place, "ListUnits", vec![], WaitService::Units(place));
            self.call_systemd(ctx, place, "ListUnitFiles", vec![], WaitService::Files(place));
        }
    }

    pub(super) fn reply_systemd(&mut self, a: WaitService, message: &crate::bus::Message, ctx: &mut Context) {
        match a {
            WaitService::Units(l) | WaitService::Files(l) => {
                let args = message.arguments();
                let e = self.services_received.entry(l).or_default();
                match a {
                    WaitService::Units(_) => e.0 = Some(services::from_list_units(l, &args)),
                    _ => e.1 = Some(services::from_list_unit_files(&args)),
                }
                if let (Some(u), Some(f)) = (&e.0, &e.1) {
                    let fusion = services::merge(l, u.clone(), f);
                    self.services.retain(|s| s.place != l);
                    self.services.extend(fusion);
                    services::sort_by(&mut self.services);
                    self.services_received.remove(&l);
                }
            }
            WaitService::Action(l, unit, act) => {
                if matches!(act, services::Action::Activate | services::Action::Disable) {
                    self.call_systemd(ctx, l, "Reload", vec![], WaitService::Reload);
                } else {
                    self.load_services(ctx);
                }
                self.services_message = match act {
                    services::Action::Start => trf!("“{}” started", unit),
                    services::Action::Stop => trf!("“{}” stopped", unit),
                    services::Action::Restart => trf!("“{}” restarted", unit),
                    services::Action::Activate => trf!("“{}” will start with the machine", unit),
                    services::Action::Disable => trf!("“{}” will no longer start with the machine", unit),
                };
            }
            WaitService::Reload => self.load_services(ctx),
        }
    }

    pub(super) fn act_service(&mut self, ctx: &mut Context, act: services::Action) {
        let Some((place, unit)) = self.service_chosen.clone() else { return };
        let (method, args) = services::call(act, &unit);
        self.call_systemd(ctx, place, method, args, WaitService::Action(place, unit, act));
    }
}
