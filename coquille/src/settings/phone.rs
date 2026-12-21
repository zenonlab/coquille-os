//! PHONE section of Settings: phone linked by KDE Connect (only official package, `kdeconnect` from extra; the
//! phone has the KDE Connect app, same Wi-Fi). D-Bus contract read in the sources (core/daemon.h, core/device.h,
//! plugins/battery/batteryplugin.h, 29/11/2026) and MEASURED in the VM (introspection, simulated peer).
//! - 🛑 NOTHING AT REST: kdeconnectd (41 MiB of PSS measured) is only started if the user TURNED IT ON here
//!   (core door `switches`, `Switch::Phone`), then at each session opening as long as it stays on.
//!   🛑 NEVER call `org.kde.kdeconnect` when it is off: the service is ACTIVATABLE through D-Bus, the slightest
//!   call would start it (`/usr/share/dbus-1/services/org.kde.kdeconnect.service`).
//! - Start = `StartServiceByName`: the reply arrives when the name is taken AND the objects published (measured: a
//!   direct call to the stopped service fails « No such object path »). Stop = pid of the name
//!   (`GetConnectionUnixProcessID`, exact observation) then SIGTERM: the daemon exposes no « quit » method.
//! - SESSION bus, separate call numbers (those of the Settings' system bus would be mixed up with them).
//! - Devices read again when the section opens and at each daemon signal while it is open;
//!   RELEASED when the panel closes.

use std::time::{Duration, Instant};

use coquille_foundation::{n_, tr, trf};

use crate::bus::values;
use crate::bus::{Message, WhichBus, Value};
use crate::switches::Switch;
use crate::piece::Context;

pub const SERVICE: &str = "org.kde.kdeconnect";
pub const ROOT: &str = "/modules/kdeconnect";
pub const IFACE_DAEMON: &str = "org.kde.kdeconnect.daemon";
pub const IFACE_DEVICE: &str = "org.kde.kdeconnect.device";
pub const IFACE_BATTERY: &str = "org.kde.kdeconnect.device.battery";
/// Sending and receiving files (`share` plugin, on by default: `kdeconnect_share.json`, read on 04/12/2026):
/// `shareUrls(as)` to the device, signal `shareReceived(s)` (`file://` address) when a file has ARRIVED; stored
/// by KDE Connect in the Downloads folder (`incoming_path`, default `DownloadLocation`). Outside Plasma, KDE
/// Connect shows NOTHING for a received file (KJobTracker job tracking without server): the notification is OURS.
pub const IFACE_SHARE: &str = "org.kde.kdeconnect.device.share";
/// Choice of the files to send = portal `FileChooser.OpenFile` (xdg-desktop-portal-gtk, paquets.txt; official
/// « Desktop portals » spec, read again on 04/12/2026): reply = path of a request, result = signal
/// `Request.Response(u code, a{sv} results)`, `uris` (`as`) if code 0. `handle_token` set: the path of the
/// request ENDS with it (spec), the reply is recognised without knowing our unique name.
pub const PORTAL: &str = "org.freedesktop.portal.Desktop";
pub const PORTAL_PATH: &str = "/org/freedesktop/portal/desktop";
pub const IFACE_CHOICE: &str = "org.freedesktop.portal.FileChooser";
pub const IFACE_REQUEST: &str = "org.freedesktop.portal.Request";
/// Files sent at once at most (bounded multiple selection).
pub const CAP_SEND: usize = 32;
/// Label of the chooser's confirm button (`accept_label`).
pub const BUTTON_SEND: &str = n_!("Send");
const PROPS: &str = "org.freedesktop.DBus.Properties";
const DBUS: &str = "org.freedesktop.DBus";
/// Devices shown at most (bounded memory; a network has 1 or 2).
pub const CAP_DEVICES: usize = 16;
const CAP_WAITS: usize = 64;

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Device {
    pub id: String,
    pub name: String,
    pub reachable: bool,
    pub paired: bool,
    pub request_received: bool,
    pub request_sent: bool,
    /// Charge in %, if the phone sends it (paired, battery extension active).
    pub load: Option<i32>,
    pub charging: bool,
}

#[derive(Debug)]
enum Wait {
    Startup,
    List,
    Properties(String),
    Battery(String),
    /// Portal chooser open for this device (the rest arrives through the `Response` signal).
    Choice,
    Pid,
    Action(&'static str),
}

/// KDE Connect's own pairing window (`pairingTimeoutMsec`, core/backends/pairinghandler.h, read 17/12/2026): past it
/// both ends drop the request.
pub const PAIR_WINDOW: Duration = Duration::from_secs(30);
/// 🛑 A pairing request is SENT AGAIN this often while the phone has not answered. DECLARED time, `distant`: the
/// phone is another machine, and KDE Connect says nothing when the request is lost. Read in kdeconnect-kde master
/// (17/12/2026): each discovery (UDP broadcast AND mDNS) opens a new connection, and `LanDeviceLink::reset`
/// DELETES the old socket with whatever was in flight on it; the pairing packet sent at that moment never arrives,
/// the PC stays « requested » for 30 s (route 31 flaky since 30/11, 7 fixes on symptoms). Sending again is the
/// protocol's own way: `requestPairing` while `Requested` sends the packet again, and the phone ignores a duplicate
/// (« Ignoring second pairing request »). NEVER remove it to « simplify »: a real phone loses the request too.
pub const RESEND_EVERY: Duration = Duration::from_secs(5);

/// Should the pairing request asked at `asked` be sent again at `now`? Pure. Only while the device still waits for
/// the PHONE (sent, not answered, not paired) and inside KDE Connect's window: past it the request is dead anyway.
pub fn resend_pairing(device: &Device, asked: Instant, now: Instant) -> bool {
    device.request_sent && !device.request_received && !device.paired && now.saturating_duration_since(asked) < PAIR_WINDOW
}

/// Which device the resend timer must ask again at `now`, if any? Pure: the pending pairing's OWN device (never
/// another one of the list), shown page only (`active`), and only while `resend_pairing` says so. `None` = stop.
pub fn pairing_due(pairing: Option<&(String, Instant)>, devices: &[Device], active: bool, now: Instant) -> Option<String> {
    let (id, asked) = pairing.filter(|_| active)?;
    let d = devices.iter().find(|a| &a.id == id)?;
    resend_pairing(d, *asked, now).then(|| id.clone())
}

/// Does the D-Bus method `m` (a button's action) start the pairing resend? Pure: only « Pair »; every other action
/// (accept, cancel, unpair) ends a pending request, so it stops the resend.
pub fn starts_resend(m: &str) -> bool {
    m == "requestPairing"
}

#[derive(Default)]
pub struct Phone {
    pub active: bool,
    /// Section shown: the daemon's signals only read the devices again IN THIS CASE.
    pub open: bool,
    pub devices: Vec<Device>,
    /// State sentence (error said in the session's language; the detail goes to the journal).
    pub status: String,
    /// Search already started again since the daemon's START: ONCE only per daemon, and only on an
    /// EMPTY list. 🛑 DO NOT re-arm it at each opening of the section: `forceOnNetworkChange` cuts then recreates the link
    /// of each device (measured on 29/11); started again at reopening, it made the device disappear at the moment
    /// of the « Pair » click (full bench red). A device that arrives announces itself (seen in 0.5 s without search).
    pub search_launched: bool,
    /// A device was DESTROYED by the daemon (`deviceRemoved`) since the last search. Measured on 07/12/2026 in the VM:
    /// both sides connected in the same millisecond, the second link replaced the first, the first one's end destroyed
    /// the device (« deviceLinkDestroyed », « Destroying device ») and NOBODY announced again: list empty for life,
    /// a real phone included. Only then may the search run again on an empty list (cuts nothing: no device).
    pub lost: bool,
    /// Searches since the daemon's start, bounded by `MAX_SEARCHES`: never a loop of announcements.
    pub searches: u8,
    waits: crate::capped::CappedMap<u32, Wait, CAP_WAITS>,
    /// Sending in progress: (token of the portal request, target device). ONE at a time: a 2nd click replaces the 1st.
    send: Option<(String, String)>,
    /// Counter of the portal tokens (uniqueness within the session).
    tokens: u32,
    /// Pairing asked by the user: (device, moment), sent again every `RESEND_EVERY` by `resend` (see `RESEND_EVERY`).
    pairing: Option<(String, Instant)>,
    resend_timer: Option<slint::Timer>,
}

/// Searches at most per daemon start: the first one, then one per device DESTROYED while the list is empty.
pub const MAX_SEARCHES: u8 = 3;

/// (pure) Search again on an EMPTY list? The first time after the daemon's start; then only if a device was destroyed
/// since (`lost`: the link race of 07/12/2026), never past `MAX_SEARCHES`. Never at a mere reopening (29/11).
pub fn search_again(open: bool, launched: bool, lost: bool, searches: u8) -> bool {
    open && (!launched || (lost && searches < MAX_SEARCHES))
}

/// A file can leave for this device: paired AND reachable.
pub fn can_send(a: &Device) -> bool {
    a.paired && a.reachable
}

/// `handle_token` of the portal (spec: characters `[A-Za-z0-9_]`). PURE.
pub fn token_send(n: u32) -> String {
    format!("coquille_tel_{n}")
}

/// Portal reply ⇒ chosen addresses (code 0 only; 1 = cancelled, 2 = other; capped). PURE.
pub fn uris_chosen(code: u32, results: &Value) -> Vec<String> {
    if code != 0 {
        return vec![];
    }
    let mut v: Vec<String> = values::field(results, "uris").map(values::strings).unwrap_or_default();
    v.retain(|u| u.starts_with("file://"));
    v.truncate(CAP_SEND);
    v
}

/// Readable name of a received file (`file:///…/devis%20%C3%A9t%C3%A9.pdf` ⇒ « devis été.pdf »). PURE.
pub fn name_received(url: &str) -> String {
    crate::encoding::decoder_percent(url.rsplit('/').next().unwrap_or(url))
}

/// State of a device, in the session's language (screen).
pub fn state(a: &Device) -> String {
    state_inside(a, crate::i18n::translate)
}

/// State of a device in ENGLISH: the journal never carries a translated label (routes read it, 05/12/2026).
pub fn state_journal(a: &Device) -> String {
    state_inside(a, |english| english)
}

/// ONE sentence table for the screen and the journal: `langue` = translation (screen) or identity (journal).
fn state_inside(a: &Device, language: fn(&'static str) -> &'static str) -> String {
    let base = language(if a.request_received {
        n_!("Pairing request: check the code on the phone")
    } else if a.request_sent {
        n_!("Pairing requested: accept on the phone")
    } else if a.paired && a.reachable {
        n_!("Linked")
    } else if a.paired {
        n_!("Paired, out of range")
    } else {
        n_!("Found, not paired")
    });
    match a.load {
        Some(c) if a.paired && a.charging => crate::i18n::fill(language(n_!("{} · battery {}% (charging)")), &[&base, &c]),
        Some(c) if a.paired => crate::i18n::fill(language(n_!("{} · battery {}%")), &[&base, &c]),
        _ => base.to_string(),
    }
}

/// Button of a device: (label, action). Actions: `associer`, `accepter`, `annuler`, `dissocier`.
pub fn button(a: &Device) -> (&'static str, &'static str) {
    if a.request_received {
        (tr!("Accept"), "accepter")
    } else if a.request_sent {
        (tr!("Cancel"), "annuler")
    } else if a.paired {
        (tr!("Unpair"), "dissocier")
    } else {
        (tr!("Pair"), "associer")
    }
}

/// Message shown when the daemon does not answer (erased as soon as a list arrives: never a stale message).
pub const NE_ANSWERS_STEP: &str = n_!("The linked phone is not responding.");

/// Sentence to SAY for a D-Bus error (pure). `None` = nothing to say: battery absent (plugin not loaded as long as
/// the device is not paired); list asked while the daemon still publishes its objects (`UnknownObject` right
/// after « KDE Connect started », measured on 29/11: false « does not answer » shown under a list that worked,
/// list shifted by 34 px). Its signals start the list again as soon as it is ready.
fn error_a_say(a: &Wait, name: &str) -> Option<String> {
    Some(match a {
        Wait::Battery(_) => return None,
        Wait::List if name == "org.freedesktop.DBus.Error.UnknownObject" => return None,
        Wait::Startup => tr!("KDE Connect did not start (kdeconnect package installed?).").into(),
        Wait::Choice => tr!("The file chooser does not open (desktop portal missing).").into(),
        Wait::Action("shareUrls") => tr!("The phone did not receive the files.").into(),
        Wait::Action(m) => trf!("The phone refused ({}).", match *m {
            "requestPairing" => "association",
            "acceptPairing" => "acceptation",
            "cancelPairing" => "annulation",
            "forceOnNetworkChange" => "recherche",
            _ => "dissociation",
        }),
        _ => crate::i18n::translate(NE_ANSWERS_STEP).into(),
    })
}

/// D-Bus method of a button action (CLOSED list: an action from the interface outside the list is ignored).
pub fn method(action: &str) -> Option<&'static str> {
    Some(match action {
        "associer" => "requestPairing",
        "accepter" => "acceptPairing",
        "annuler" => "cancelPairing",
        "dissocier" => "unpair",
        _ => return None,
    })
}

pub fn path_device(id: &str) -> String {
    format!("{ROOT}/devices/{id}")
}

/// Properties `org.kde.kdeconnect.device` (`GetAll`, `a{sv}`) carried onto the device.
pub fn read_properties(a: &mut Device, dict: &Value) {
    for (k, v) in values::inputs(dict) {
        match k {
            "name" => a.name = values::text(v).unwrap_or_default().to_string(),
            "isReachable" => a.reachable = values::boolean(v).unwrap_or(false),
            "isPaired" => a.paired = values::boolean(v).unwrap_or(false),
            "isPairRequestedByPeer" => a.request_received = values::boolean(v).unwrap_or(false),
            "isPairRequested" => a.request_sent = values::boolean(v).unwrap_or(false),
            _ => {}
        }
    }
}

pub fn read_battery(a: &mut Device, dict: &Value) {
    for (k, v) in values::inputs(dict) {
        match k {
            "charge" => a.load = values::sign(v).filter(|c| (0..=100).contains(c)),
            "isCharging" => a.charging = values::boolean(v).unwrap_or(false),
            _ => {}
        }
    }
}

impl Phone {
    /// At the shell's start: rule of the daemon's signals (LOCAL D-Bus daemon, blocking allowed), then start
    /// ONLY if it was turned on.
    pub fn start(&mut self, ctx: &mut Context) {
        self.active = Switch::Phone.active();
        match ctx.dbus(WhichBus::Session) {
            Ok(c) => {
                // 2nd rule: reply of the file chooser (emitted by the portal, never by KDE Connect).
                let rules = [format!("type='signal',sender='{SERVICE}'"), format!("type='signal',interface='{IFACE_REQUEST}',member='Response'")];
                for r in rules {
                    if let Err(e) = c.add_rule(&r) {
                        eprintln!("coquille: settings: phone: D-Bus rule: {e}");
                    }
                }
            }
            Err(e) => eprintln!("coquille: settings: phone: session bus: {e}"),
        }
        if self.active {
            self.launch_daemon(ctx);
        }
    }

    fn call(&mut self, ctx: &mut Context, dest: &str, path: &str, iface: &str, method: &str, args: &[Value], a: Wait) {
        let r = Message::call(dest, path, iface, method).and_then(|mut m| {
            m.add(args)?;
            ctx.dbus(WhichBus::Session)?.send(&m)
        });
        match r {
            Ok(n) => {
                self.waits.insert(n, a);
            }
            Err(e) => {
                eprintln!("coquille: settings: phone: {method}: {e}");
                self.status = crate::i18n::translate(NE_ANSWERS_STEP).into();
            }
        }
    }

    fn launch_daemon(&mut self, ctx: &mut Context) {
        self.search_launched = false;
        self.lost = false;
        self.searches = 0;
        let args = [Value::Str(SERVICE.into()), Value::U32(0)];
        self.call(ctx, DBUS, "/org/freedesktop/DBus", DBUS, "StartServiceByName", &args, Wait::Startup);
    }

    /// On / Off button: writes the choice (atomic), then starts or stops the daemon.
    pub fn activate(&mut self, ctx: &mut Context, yes: bool) {
        if let Err(e) = Switch::Phone.set(yes) {
            eprintln!("coquille: settings: phone: {e}");
            self.status = tr!("Choice not saved.").into();
            return;
        }
        self.active = yes;
        self.devices.clear();
        self.status.clear();
        if yes {
            self.launch_daemon(ctx);
        } else {
            self.stop_daemon(ctx);
        }
        eprintln!("coquille: settings: phone {}", if yes { "on" } else { "off" });
    }

    /// ONLY stop door of the daemon: asks the bus for the process that holds its name, then SIGTERM (reply `Pid`).
    fn stop_daemon(&mut self, ctx: &mut Context) {
        let args = [Value::Str(SERVICE.into())];
        self.call(ctx, DBUS, "/org/freedesktop/DBus", DBUS, "GetConnectionUnixProcessID", &args, Wait::Pid);
    }

    /// Starts the SEARCH again (`forceOnNetworkChange`: the daemon announces itself again on the network; measured in the VM: a
    /// device started after it is only seen this way), then reads the list again at the reply. Daemon on only.
    /// Called only on an empty list (see `search_launched`).
    pub fn run_search(&mut self, ctx: &mut Context) {
        if self.active {
            self.call(ctx, SERVICE, ROOT, IFACE_DAEMON, "forceOnNetworkChange", &[], Wait::Action("forceOnNetworkChange"));
        }
    }

    /// Reads the list of devices again (daemon on only).
    pub fn refresh(&mut self, ctx: &mut Context) {
        if self.active {
            let args = [Value::Boolean(false), Value::Boolean(false)];
            self.call(ctx, SERVICE, ROOT, IFACE_DAEMON, "devices", &args, Wait::List);
        }
    }

    /// Button of a device (action from the CLOSED list of `method`).
    pub fn act(&mut self, ctx: &mut Context, id: &str, action: &str) {
        // 🛑 A refused click is NOTED: without a trace, a button that does nothing cannot be told from a click that never arrived.
        let (Some(m), true) = (method(action), self.active && self.devices.iter().any(|a| a.id == id)) else {
            eprintln!("coquille: settings: phone: {action} {id} refused (on {}, {} device(s) known)", self.active, self.devices.len());
            return;
        };
        self.call(ctx, SERVICE, &path_device(id), IFACE_DEVICE, m, &[], Wait::Action(m));
        eprintln!("coquille: settings: phone: {action} {id}");
        if starts_resend(m) {
            self.pairing = Some((id.to_string(), Instant::now()));
            let t = slint::Timer::default();
            let e = ctx.sender();
            t.start(slint::TimerMode::Repeated, RESEND_EVERY, move || e.send(super::Action::PhoneResend));
            self.resend_timer = Some(t);
        } else {
            self.stop_resend();
        }
    }

    /// Timer tick: the pairing request is sent again while `pairing_due` names a device, otherwise the timer stops.
    /// ⚠️ The decision stays in `pairing_due` (pure, tested): this I/O shell only acts on it.
    pub fn resend(&mut self, ctx: &mut Context) {
        match pairing_due(self.pairing.as_ref(), &self.devices, self.active, Instant::now()) {
            Some(id) => {
                self.call(ctx, SERVICE, &path_device(&id), IFACE_DEVICE, "requestPairing", &[], Wait::Action("requestPairing"));
                eprintln!("coquille: settings: phone: pairing request sent again to {id} (no answer from the phone yet)");
            }
            _ => self.stop_resend(),
        }
    }

    fn stop_resend(&mut self) {
        self.pairing = None;
        self.resend_timer = None;
    }

    /// « Send a file »: opens the PORTAL's chooser (never a home-made chooser); the rest arrives through the
    /// `Response` signal (`message`). Refused (and said in the journal) if the device is not linked.
    pub fn choose_files(&mut self, ctx: &mut Context, id: &str) {
        let Some(name) = self.devices.iter().find(|a| a.id == id && can_send(a)).map(|a| a.name.clone()) else {
            eprintln!("coquille: settings: phone: send {id} refused (device not linked)");
            return;
        };
        self.tokens = self.tokens.wrapping_add(1);
        let token = token_send(self.tokens);
        // `accept_label` (FileChooser portal spec): the button says what is going to happen, « Send », never
        // GTK's generic « Open » (misleading: nothing opens). Also read by route 31 (click by name).
        let options = values::dict_sv(vec![
            ("handle_token", Value::Str(token.clone())),
            ("accept_label", Value::Str(crate::i18n::translate(BUTTON_SEND).into())),
            ("multiple", Value::Boolean(true)),
        ]);
        let args = [Value::Str(String::new()), Value::Str(trf!("Send to {}", name)), options];
        self.send = Some((token, id.to_string()));
        self.call(ctx, PORTAL, PORTAL_PATH, IFACE_CHOICE, "OpenFile", &args, Wait::Choice);
        eprintln!("coquille: settings: phone: choosing the files for {name}");
    }

    /// `Response` signal of the portal: chosen files ⇒ `shareUrls` to the retained device. `false` = not for us.
    fn reply_portal(&mut self, m: &Message, ctx: &mut Context) -> bool {
        let path = m.path().unwrap_or_default();
        let Some((_, id)) = self.send.take_if(|(j, _)| path.ends_with(&format!("/{j}"))) else {
            return false;
        };
        let args = m.arguments();
        let code = args.first().and_then(values::integer).unwrap_or(2);
        let uris = args.get(1).map(|r| uris_chosen(code, r)).unwrap_or_default();
        if uris.is_empty() {
            eprintln!("coquille: settings: phone: sending cancelled (code {code})");
            return true;
        }
        let n = uris.len();
        let a = [Value::Array("s".into(), uris.into_iter().map(Value::Str).collect())];
        self.call(ctx, SERVICE, &format!("{}/share", path_device(&id)), IFACE_SHARE, "shareUrls", &a, Wait::Action("shareUrls"));
        eprintln!("coquille: settings: phone: {n} file(s) sent to {id}");
        true
    }

    /// `shareReceived` signal: file ARRIVED from the phone ⇒ notification (KDE Connect shows none outside Plasma).
    fn file_received(&mut self, m: &Message, ctx: &mut Context) {
        let Some(url) = m.arguments().first().and_then(values::text).map(String::from) else { return };
        let name = name_received(&url);
        eprintln!("coquille: settings: phone: file received « {name} »");
        match ctx.dbus(WhichBus::Session) {
            Ok(c) => {
                if let Err(e) = crate::bus::notifier::notifier(c, tr!("File received from the phone"), &trf!("{} (Downloads folder)", name), None, &[]) {
                    eprintln!("coquille: settings: phone: notification: {e}");
                }
            }
            Err(e) => eprintln!("coquille: settings: phone: session bus: {e}"),
        }
    }

    /// Panel closing: devices released (the daemon itself stays as long as it is on).
    pub fn empty(&mut self) {
        self.open = false;
        self.devices = Vec::new();
        self.waits.clear();
        self.stop_resend();
    }

    /// Message of the session bus. `true` = the display changed.
    pub fn message(&mut self, m: &Message, ctx: &mut Context) -> bool {
        use crate::bus::dbus::Genre;
        match m.genre() {
            Genre::Signal if m.interface().as_deref() == Some(IFACE_REQUEST) => {
                self.reply_portal(m, ctx);
                false
            }
            Genre::Signal if self.active && m.interface().as_deref() == Some(IFACE_SHARE) && m.member().as_deref() == Some("shareReceived") => {
                self.file_received(m, ctx);
                false
            }
            Genre::Signal => {
                let of_kdeconnect = m.interface().is_some_and(|i| i.starts_with(IFACE_DAEMON) || i.starts_with(IFACE_DEVICE));
                if of_kdeconnect && m.member().as_deref() == Some("deviceRemoved") {
                    self.lost = true;
                }
                if of_kdeconnect && self.active && self.open {
                    self.refresh(ctx);
                }
                false
            }
            Genre::Reply => match self.waits.remove(&m.number_answered()) {
                Some(a) => self.reply(a, m, ctx),
                None => false,
            },
            Genre::Error => match self.waits.remove(&m.number_answered()) {
                Some(a) => {
                    let name = m.name_error().unwrap_or_default();
                    eprintln!("coquille: settings: phone: {a:?}: {name}");
                    // Device gone between the list and its reading (measured after a search restart:
                    // `UnknownObject`): removed from the list, it is not a failure to say.
                    if let Wait::Properties(id) = &a {
                        self.devices.retain(|x| &x.id != id);
                        return true;
                    }
                    if let Some(t) = error_a_say(&a, &name) {
                        self.status = t;
                    }
                    true
                }
                None => false,
            },
            _ => false,
        }
    }

    fn reply(&mut self, a: Wait, m: &Message, ctx: &mut Context) -> bool {
        let args = m.arguments();
        match a {
            Wait::Startup => {
                eprintln!("coquille: settings: phone: KDE Connect started");
                // 🛑 Turned off DURING the start (AI, quick double click): the name had no
                // owner yet, the stop found nothing. Start finished, we stop: never a daemon running
                // against the choice « actif = non » (paid on 29/11, route 33).
                if !self.active {
                    self.stop_daemon(ctx);
                    return false;
                }
                if self.open {
                    self.refresh(ctx);
                }
                false
            }
            Wait::List => {
                // The daemon answers: an earlier « does not answer » is stale.
                if self.status == crate::i18n::translate(NE_ANSWERS_STEP) {
                    self.status.clear();
                }
                let mut ids = args.first().map(values::strings).unwrap_or_default();
                ids.truncate(CAP_DEVICES);
                // Order and data kept for the known devices (no flicker); the others arrive.
                let mut v: Vec<Device> = ids
                    .iter()
                    .map(|id| self.devices.iter().find(|a| &a.id == id).cloned().unwrap_or(Device { id: id.clone(), ..Default::default() }))
                    .collect();
                std::mem::swap(&mut self.devices, &mut v);
                for id in ids {
                    let ch = path_device(&id);
                    let p = [Value::Str(IFACE_DEVICE.into())];
                    self.call(ctx, SERVICE, &ch, PROPS, "GetAll", &p, Wait::Properties(id.clone()));
                    let b = [Value::Str(IFACE_BATTERY.into())];
                    self.call(ctx, SERVICE, &format!("{ch}/battery"), PROPS, "GetAll", &b, Wait::Battery(id));
                }
                if self.devices.is_empty() {
                    eprintln!("coquille: settings: phone: 0 device(s)");
                    if search_again(self.open, self.search_launched, self.lost, self.searches) {
                        self.search_launched = true;
                        self.lost = false;
                        self.searches += 1;
                        self.run_search(ctx);
                    }
                }
                true
            }
            Wait::Properties(id) | Wait::Battery(id) if !self.devices.iter().any(|x| x.id == id) => false,
            Wait::Properties(id) => {
                if let (Some(app), Some(d)) = (self.devices.iter_mut().find(|x| x.id == id), args.first()) {
                    read_properties(app, d);
                }
                let summary: Vec<String> = self.devices.iter().map(|a| format!("{} ({})", a.name, state_journal(a))).collect();
                eprintln!("coquille: settings: phone: {} device(s): {}", self.devices.len(), summary.join(", "));
                true
            }
            Wait::Battery(id) => {
                if let (Some(app), Some(d)) = (self.devices.iter_mut().find(|x| x.id == id), args.first()) {
                    read_battery(app, d);
                }
                true
            }
            Wait::Choice => false,
            Wait::Pid => {
                match args.first().and_then(values::integer) {
                    // SIGTERM to the ONLY process owning the name (exact observation of the bus), never a pkill.
                    Some(pid) if pid > 1 => {
                        unsafe { libc::kill(pid as libc::pid_t, libc::SIGTERM) };
                        eprintln!("coquille: settings: phone: KDE Connect stopped (pid {pid})");
                    }
                    _ => {}
                }
                false
            }
            Wait::Action(_) => {
                self.refresh(ctx);
                false
            }
        }
    }
}

#[cfg(test)]
mod tests {

    #[test]
    fn search_again_only_after_a_destroyed_device_and_bounded() {
        // First empty list after the daemon's start: search; section closed: never.
        assert!(search_again(true, false, false, 0));
        assert!(!search_again(false, false, false, 0));
        // Reopening with nothing lost: never again (29/11: cut the link at the « Pair » click).
        assert!(!search_again(true, true, false, 1));
        // A device destroyed by the link race (07/12): again, up to MAX_SEARCHES, then never.
        assert!(search_again(true, true, true, 1));
        assert!(search_again(true, true, true, MAX_SEARCHES - 1));
        assert!(!search_again(true, true, true, MAX_SEARCHES));
    }

    #[test]
    fn list_during_daemon_publication_says_nothing() {
        let unknown = "org.freedesktop.DBus.Error.UnknownObject";
        assert_eq!(error_a_say(&Wait::List, unknown), None);
        assert_eq!(error_a_say(&Wait::Battery("a".into()), unknown), None);
        assert_eq!(error_a_say(&Wait::List, "org.freedesktop.DBus.Error.NoReply").as_deref(), Some(NE_ANSWERS_STEP));
        assert!(error_a_say(&Wait::Startup, unknown).is_some());
        assert_eq!(error_a_say(&Wait::Action("requestPairing"), "x").as_deref(), Some("The phone refused (association)."));
    }
    use super::*;

    /// Sent again only while the PHONE has not answered, inside KDE Connect's window.
    #[test]
    fn a_lost_pairing_request_is_sent_again_until_the_phone_answers() {
        let t = Instant::now();
        let mut a = Device { id: "x".into(), request_sent: true, ..Default::default() };
        assert!(resend_pairing(&a, t, t + RESEND_EVERY), "no answer yet: sent again");
        assert!(!resend_pairing(&a, t, t + PAIR_WINDOW), "past KDE Connect's window: dead anyway");
        a.request_received = true;
        assert!(!resend_pairing(&a, t, t + RESEND_EVERY), "the phone asks too: nothing to send");
        a.request_received = false;
        a.paired = true;
        assert!(!resend_pairing(&a, t, t + RESEND_EVERY), "paired: done");
        a.paired = false;
        a.request_sent = false;
        assert!(!resend_pairing(&a, t, t + RESEND_EVERY), "cancelled or refused: never sent again");
    }

    #[test]
    fn the_resend_asks_only_the_pending_device_on_a_shown_page() {
        let t = Instant::now();
        let other = Device { id: "o".into(), ..Default::default() };
        let mine = Device { id: "x".into(), request_sent: true, ..Default::default() };
        let devices = [other, mine];
        let p = ("x".to_string(), t);
        assert_eq!(pairing_due(Some(&p), &devices, true, t + RESEND_EVERY).as_deref(), Some("x"));
        assert_eq!(pairing_due(Some(&p), &devices, false, t + RESEND_EVERY), None, "page closed: stop");
        assert_eq!(pairing_due(None, &devices, true, t + RESEND_EVERY), None, "nothing pending: stop");
        assert_eq!(pairing_due(Some(&p), &devices, true, t + PAIR_WINDOW), None, "window over: stop");
        let gone = ("z".to_string(), t);
        assert_eq!(pairing_due(Some(&gone), &devices, true, t + RESEND_EVERY), None, "device gone: stop");
        let o = ("o".to_string(), t);
        assert_eq!(pairing_due(Some(&o), &devices, true, t + RESEND_EVERY), None, "judged on ITS device, never another");
    }

    #[test]
    fn only_pair_starts_the_resend() {
        assert!(starts_resend("requestPairing"));
        for m in ["acceptPairing", "cancelPairing", "unpair"] {
            assert!(!starts_resend(m), "{m} ends a request: never sent again");
        }
    }

    #[test]
    fn states_and_buttons() {
        let mut a = Device { id: "x".into(), name: "Pixel".into(), ..Default::default() };
        assert_eq!((state(&a).as_str(), button(&a)), ("Found, not paired", (tr!("Pair"), "associer")));
        a.request_sent = true;
        assert_eq!(button(&a), (tr!("Cancel"), "annuler"));
        a.request_sent = false;
        a.request_received = true;
        assert_eq!(button(&a), (tr!("Accept"), "accepter"));
        a.request_received = false;
        a.paired = true;
        a.reachable = true;
        a.load = Some(80);
        a.charging = true;
        assert_eq!(state(&a), "Linked · battery 80% (charging)");
        assert_eq!(button(&a), (tr!("Unpair"), "dissocier"));
        a.reachable = false;
        a.load = None;
        assert_eq!(state(&a), "Paired, out of range");
        for (action, m) in [("associer", "requestPairing"), ("accepter", "acceptPairing"), ("annuler", "cancelPairing"), ("dissocier", "unpair")] {
            assert_eq!(method(action), Some(m));
        }
        assert_eq!(method("sendPing"), None, "CLOSED list");
    }

    #[test]
    fn properties_and_battery_read_from_dictionary() {
        let v = |x: Value| values::variant(x);
        let d = Value::Dict(
            "s".into(),
            "v".into(),
            vec![
                (Value::Str("name".into()), v(Value::Str("Pixel 9".into()))),
                (Value::Str("isReachable".into()), v(Value::Boolean(true))),
                (Value::Str("isPaired".into()), v(Value::Boolean(true))),
                (Value::Str("pairState".into()), v(Value::I32(3))),
            ],
        );
        let mut a = Device::default();
        read_properties(&mut a, &d);
        assert_eq!((a.name.as_str(), a.reachable, a.paired, a.request_received), ("Pixel 9", true, true, false));
        let b = Value::Dict(
            "s".into(),
            "v".into(),
            vec![(Value::Str("charge".into()), v(Value::I32(150))), (Value::Str("isCharging".into()), v(Value::Boolean(true)))],
        );
        read_battery(&mut a, &b);
        assert_eq!((a.load, a.charging), (None, true), "charge outside 0..100 refused");
        assert_eq!(path_device("ab12"), "/modules/kdeconnect/devices/ab12");
    }

    #[test]
    fn sending_and_receiving_files() {
        let mut a = Device { paired: true, reachable: false, ..Default::default() };
        assert!(!can_send(&a), "out of reach: no sending");
        a.reachable = true;
        assert!(can_send(&a));
        assert_eq!(token_send(7), "coquille_tel_7");
        let r = values::dict_sv(vec![(
            "uris",
            Value::Array("s".into(), vec![Value::Str("file:///home/a/x.pdf".into()), Value::Str("https://not-a-file".into())]),
        )]);
        assert_eq!(uris_chosen(0, &r), vec!["file:///home/a/x.pdf".to_string()], "local files only");
        assert!(uris_chosen(1, &r).is_empty(), "cancelled: nothing is sent");
        let many = values::dict_sv(vec![("uris", Value::Array("s".into(), (0..99).map(|i| Value::Str(format!("file:///f{i}"))).collect()))]);
        assert_eq!(uris_chosen(0, &many).len(), CAP_SEND);
        assert_eq!(name_received("file:///home/a/T%C3%A9l%C3%A9chargements/devis%20%C3%A9t%C3%A9.pdf"), "devis été.pdf");
    }
}
