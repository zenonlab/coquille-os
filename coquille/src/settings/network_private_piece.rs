//! Settings > Private network and firewall: WireGuard and OpenVPN VPN (NetworkManager, SYSTEM bus through `PieceSettings::call`) and firewall
//! (`firewall.sh` as root through pkexec, state through systemctl, `output.rs` door). PURE decisions in `network_private.rs`.
//! 🛑 Nothing at rest: firewall state, active connections and files to import read on ENTERING the section;
//! NetworkManager's changes followed ONLY with the window open; lists emptied on closing. The known VPNs
//! (path, name, « always ») are held with the Wi-Fi connections, already read at startup (`Wait::NmConnection`).

use coquille_foundation::{failure, n_, tr, trf};
use std::collections::{BTreeMap, VecDeque};
use std::path::PathBuf;

use super::{Wait, LineVpn, PieceSettings, network_private as pn, wifi};
use crate::remote_desktop as rd;
use crate::tor;
use crate::bus::Value;
use crate::piece::Context;
use crate::output::Launch;

pub const TOKEN_NETWORK_PRIVATE: u64 = 9;
const CAP_OUTPUT: usize = 16 * 1024;
/// Files to import shown at most (Downloads), and size read of each.
const CAP_FILES: usize = 20;
const CAP_READ: usize = 16 * 1024;

#[derive(Clone, Debug, PartialEq)]
enum Task {
    StateFirewall,
    Firewall(bool),
    /// uuid, « always on » wanted.
    Always(String, bool),
    /// Remote desktop (gap 4/21): address of tailscale0 (`ip -j`), service started or stopped.
    Address,
    Desktop(bool),
    /// Tor (goal 2026-12-05): user service started or stopped.
    Tor(bool),
    /// OpenVPN (gap 10/21): `nmcli connection import` of the file (official plugin).
    ImportOvpn(PathBuf),
}

#[derive(Default)]
pub struct NetworkPrivate {
    pub vpns: BTreeMap<String, pn::Vpn>,
    /// Active connection (path) ⇒ (uuid, state).
    pub(super) actives: BTreeMap<String, (String, u32)>,
    files: Vec<PathBuf>,
    pub firewall: Option<bool>,
    /// Tailscale address read on entering (`None` = Tailscale not connected or not read yet).
    address: Option<String>,
    pub message: String,
    in_progress: Option<Launch<Task>>,
    file: VecDeque<Task>,
    /// OpenVPN whose login is asked (path of the connection): form shown under the list.
    input: Option<String>,
    /// Login and password taken from the form, the time to read then rewrite the connection.
    /// 🛑 Never logged (no `Debug`), erased as soon as sent (`erase_username`).
    username: Option<(String, String)>,
}

impl NetworkPrivate {
    /// A file already imported (VPN of the same name) is no longer offered.
    pub fn tidy(&mut self) {
        let vpns = &self.vpns;
        self.files.retain(|f| !vpns.values().any(|v| v.name == pn::name_imported(f)));
    }

    /// 🛑 Password zeroed before being released (like the motdepasse piece): it does not linger in memory.
    fn erase_username(&mut self) {
        if let Some((_, pwd)) = self.username.take() {
            let mut o = pwd.into_bytes();
            o.iter_mut().for_each(|b| *b = 0);
            std::hint::black_box(&o);
        }
    }

    fn state_of(&self, uuid: &str) -> Option<u32> {
        self.actives.values().find(|(u, _)| u == uuid).map(|(_, e)| *e)
    }

    /// A task running or queued (a setting asked by key is answered only after it: `keys_piece.rs`).
    pub(super) fn busy(&self) -> bool {
        self.in_progress.is_some() || !self.file.is_empty()
    }
}

impl PieceSettings {
    pub(super) fn pn_enter(&mut self, ctx: &mut Context) {
        self.pn.message.clear();
        self.pn_launch(Task::StateFirewall, ctx);
        self.pn_launch(Task::Address, ctx);
        self.pn_reread_actives(ctx);
        self.pn.files = files_a_import();
        self.pn.tidy();
    }

    pub(super) fn pn_empty(&mut self) {
        let r = &mut self.pn;
        r.actives.clear();
        r.files = Vec::new();
        r.firewall = None;
        r.address = None;
        r.message.clear();
        r.file.clear();
        r.input = None;
        r.erase_username();
        self.models.pn_vpns.set_vec(Vec::new());
    }

    pub(super) fn pn_reread_actives(&mut self, ctx: &mut Context) {
        self.get_all(ctx, wifi::NM, wifi::PATH_NM, wifi::NM, Wait::VpnActives);
    }

    /// NetworkManager's `GetAll` answer: active connections ⇒ each read.
    pub(super) fn pn_actives(&mut self, paths: Vec<String>, ctx: &mut Context) {
        self.pn.actives.retain(|c, _| paths.contains(c));
        for c in paths {
            self.get_all(ctx, wifi::NM, &c, pn::IFACE_ACTIVE, Wait::VpnActive(c.clone()));
        }
    }

    pub(super) fn pn_active(&mut self, path: String, uuid: Option<String>, state: Option<u32>) {
        match (uuid, state) {
            (Some(u), Some(e)) => {
                self.pn.actives.insert(path, (u, e));
            }
            (None, Some(e)) => {
                if let Some(a) = self.pn.actives.get_mut(&path) {
                    a.1 = e;
                }
            }
            _ => {}
        }
    }

    pub(super) fn pn_connect(&mut self, i: i32, ctx: &mut Context) {
        let Some(v) = self.pn_vpn(i) else { return };
        match self.pn.actives.iter().find(|(_, (u, _))| *u == v.uuid).map(|(c, _)| c.clone()) {
            Some(active) => self.call(ctx, wifi::NM, wifi::PATH_NM, wifi::NM, "DeactivateConnection", vec![Value::Path(active)], Wait::Action(tr!("VPN disconnection"))),
            // OpenVPN without a kept login: the form first (Windows: « Connect » asks for name and
            // password, « Remember » box; here remembered by default by NetworkManager, only root reads it).
            None if v.username_required => {
                self.pn.input = Some(v.path);
                self.pn.message.clear();
                if let Some(u) = &self.ui {
                    u.set_pn_id_name("".into());
                    u.set_pn_id_pwd("".into());
                }
                self.display();
            }
            None => self.pn_activate(v.path, ctx),
        }
    }

    fn pn_activate(&mut self, path: String, ctx: &mut Context) {
        self.call(ctx, wifi::NM, wifi::PATH_NM, wifi::NM, "ActivateConnection",
            vec![Value::Path(path), Value::Path("/".into()), Value::Path("/".into())], Wait::Action(tr!("VPN connection")));
    }

    /// The form's « Connect »: login taken, password field emptied AT ONCE, connection read again
    /// (`GetSettings`) then rewritten with the login (`pn_ovpn_settings`), then activated.
    pub(super) fn pn_id_validate(&mut self, ctx: &mut Context) {
        let (Some(path), Some(u)) = (self.pn.input.clone(), &self.ui) else { return };
        let (name, pwd) = (u.get_pn_id_name().to_string(), u.get_pn_id_pwd().to_string());
        u.set_pn_id_pwd("".into());
        if name.trim().is_empty() || pwd.is_empty() {
            self.pn.message = tr!("VPN user name and password required.").into();
            return self.display();
        }
        self.pn.erase_username();
        self.pn.username = Some((name, pwd));
        self.pn.input = None;
        self.call(ctx, wifi::NM, &path, pn::IFACE_CONNECTION, "GetSettings", vec![], Wait::OvpnSettings(path.clone(), true));
        self.display();
    }

    pub(super) fn pn_id_cancel(&mut self) {
        self.pn.input = None;
        if let Some(u) = &self.ui {
            u.set_pn_id_pwd("".into());
        }
        self.display();
    }

    /// Uuid read in nmcli's output ⇒ path of the connection (`GetConnectionByUuid`).
    pub(super) fn pn_ovpn_imported(&mut self, path: Option<String>, ctx: &mut Context) {
        match path {
            Some(c) => self.call(ctx, wifi::NM, &c, pn::IFACE_CONNECTION, "GetSettings", vec![], Wait::OvpnSettings(c.clone(), false)),
            None => self.pn.message = tr!("VPN imported, but not found: reopen Private network.").into(),
        }
    }

    /// Settings read again ⇒ rewritten (`Update2`, kept on disk): after the import, made private and never activated
    /// on their own; after the form, with the login (then activated). Refusal ⇒ said, never silently.
    pub(super) fn pn_ovpn_settings(&mut self, path: String, username: bool, settings: Option<&Value>, ctx: &mut Context) {
        let Some(r) = settings else { return };
        let mut r = r.clone();
        let done = if username {
            let res = match &self.pn.username {
                Some((name, pwd)) => pn::with_username(&mut r, name, pwd),
                None => Err(tr!("the VPN username was lost: type it again").into()),
            };
            self.pn.erase_username();
            res
        } else {
            pn::after_import(&mut r, &super::login())
        };
        match done {
            Ok(()) => {
                // Flag 0x1 = `NM_SETTINGS_UPDATE2_FLAG_TO_DISK` (nm-dbus-interface.h): kept across reboots.
                let args = vec![r, Value::U32(1), crate::bus::values::dict_sv(vec![])];
                self.call(ctx, wifi::NM, &path, pn::IFACE_CONNECTION, "Update2", args, Wait::OvpnWritten(path.clone(), username));
            }
            Err(e) => {
                eprintln!("coquille: settings: vpn: {path}: {e}");
                self.pn.message = trf!("VPN not set: {}.", e);
                self.display();
            }
        }
    }

    /// Connection rewritten: after the form, activated.
    pub(super) fn pn_ovpn_written(&mut self, path: String, connect: bool, ctx: &mut Context) {
        eprintln!("coquille: settings: vpn: {path} rewritten{}", if connect { " with its identifier" } else { " (private, never activated on its own)" });
        if connect {
            self.pn_activate(path, ctx);
        }
    }

    pub(super) fn pn_always(&mut self, i: i32, ctx: &mut Context) {
        if let Some(v) = self.pn_vpn(i) {
            self.pn_launch(Task::Always(v.uuid, !v.always), ctx);
        }
    }

    pub(super) fn pn_firewall(&mut self, ctx: &mut Context) {
        if let Some(active) = self.pn.firewall {
            self.pn_launch(Task::Firewall(!active), ctx);
        }
    }

    /// Remote desktop switch (gap 4/21): choice written (`switches` door) THEN service started or
    /// stopped. 🛑 Never the service without the choice: `coquille bureau-distance` reads the switch again.
    pub(super) fn rd_toggle(&mut self, ctx: &mut Context) {
        let i = crate::switches::Switch::RemoteDesktop;
        let yes = !i.active();
        if let Err(e) = i.set(yes) {
            self.pn.message = failure("settings", n_!("The remote desktop setting could not be saved."), &e).into();
            return self.display();
        }
        eprintln!("coquille: settings: remote desktop {}", if yes { "on" } else { "off" });
        self.pn_launch(Task::Desktop(yes), ctx);
        self.display();
    }

    /// Tor switch: choice written (`switches` gate) THEN service started or stopped. 🛑 Never the service without
    /// the choice: the coquille restarts it at the next session from the choice alone.
    pub(super) fn tor_toggle(&mut self, ctx: &mut Context) {
        let i = crate::switches::Switch::Tor;
        let yes = !i.active();
        if let Err(e) = i.set(yes) {
            self.pn.message = failure("settings", n_!("The Tor setting could not be saved."), &e).into();
            return self.display();
        }
        eprintln!("coquille: settings: tor {}", if yes { "on" } else { "off" });
        self.pn_launch(Task::Tor(yes), ctx);
        self.display();
    }

    /// Imports the i-th offered file: read, validated, created in the user's name (`AddConnection`).
    pub(super) fn pn_import(&mut self, i: i32, ctx: &mut Context) {
        let Some(f) = usize::try_from(i).ok().and_then(|i| self.pn.files.get(i)).cloned() else { return };
        if f.extension().is_some_and(|e| e.eq_ignore_ascii_case("ovpn")) {
            eprintln!("coquille: settings: vpn: OpenVPN import {}", f.display());
            self.pn.message.clear();
            return self.pn_launch(Task::ImportOvpn(f), ctx);
        }
        let iface = pn::name_interface(&f);
        let r = std::fs::read_to_string(&f).map_err(|e| failure("settings", n_!("the file cannot be read"), &e).to_string()).and_then(|t| pn::read_conf(&t)).and_then(|c| {
            let settings = pn::settings_wireguard(&iface, &iface, &c, &super::login())?;
            Ok((settings, c.ignored))
        });
        match r {
            Ok((settings, ignored)) => {
                self.pn.message = if ignored.is_empty() { String::new() } else { trf!("Not applied: {}.", ignored.join(", ")) };
                eprintln!("coquille: settings: vpn: import {} ⇒ {iface}", f.display());
                self.call(ctx, wifi::NM, wifi::PATH_SETTINGS, "org.freedesktop.NetworkManager.Settings", "AddConnection", vec![settings], Wait::Action(tr!("VPN import")));
            }
            Err(e) => {
                eprintln!("coquille: settings: vpn: {}: {e}", f.display());
                self.pn.message = trf!("File refused: {}.", e);
            }
        }
    }

    /// "Add" of the IKEv2 form: fields read, password field cleared AT ONCE, connection created for the user
    /// (`AddConnection`, password kept by NetworkManager). NetworkManager then announces it: the list fills itself.
    /// 🛑 The password goes over D-Bus only and its bytes are zeroed once sent, like the OpenVPN form.
    pub(super) fn ik_add(&mut self, ctx: &mut Context) {
        let Some(u) = &self.ui else { return };
        let (server, user, mut password) = (u.get_ik_server().to_string(), u.get_ik_user().to_string(), u.get_ik_password().to_string());
        let post_quantum = u.get_ik_pq();
        u.set_ik_password("".into());
        let settings = pn::ikev2_settings(&pn::Ikev2 { server: &server, user: &user, password: &password, post_quantum }, &super::login());
        // SAFETY: zeroes are valid UTF-8.
        unsafe { password.as_bytes_mut() }.iter_mut().for_each(|b| *b = 0);
        std::hint::black_box(&password);
        if settings.is_ok() {
            u.set_ik_open(false);
        }
        match settings {
            Ok(s) => {
                eprintln!("coquille: settings: vpn: IKEv2 {} (post-quantum {post_quantum})", server.trim());
                self.pn.message.clear();
                self.call(ctx, wifi::NM, wifi::PATH_SETTINGS, "org.freedesktop.NetworkManager.Settings", "AddConnection", vec![s], Wait::Action(n_!("IKEv2 VPN")));
            }
            Err(e) => self.pn.message = trf!("VPN not created: {}.", e),
        }
        self.display();
    }

    fn pn_vpn(&self, i: i32) -> Option<pn::Vpn> {
        usize::try_from(i).ok().and_then(|i| self.pn.vpns.values().nth(i)).cloned()
    }

    fn pn_launch(&mut self, t: Task, ctx: &mut Context) {
        if self.pn.in_progress.is_some() {
            if !self.pn.file.contains(&t) {
                self.pn.file.push_back(t);
            }
            return;
        }
        let argv: Vec<String> = match &t {
            Task::StateFirewall => pn::STATE_FIREWALL.iter().map(|s| s.to_string()).collect(),
            Task::Firewall(b) => pn::FIREWALL.iter().map(|s| s.to_string()).chain([if *b { "activer" } else { "desactiver" }.to_string()]).collect(),
            Task::Always(u, b) => ["nmcli", "connection", "modify", "uuid", u, "connection.autoconnect", if *b { "yes" } else { "no" }].map(String::from).to_vec(),
            Task::Address => rd::READ_ADDRESS.map(String::from).to_vec(),
            Task::Desktop(b) => rd::service(*b).map(String::from).to_vec(),
            Task::Tor(b) => tor::service(*b).map(String::from).to_vec(),
            Task::ImportOvpn(f) => pn::import_ovpn(f),
        };
        let a: Vec<&str> = argv.iter().map(String::as_str).collect();
        match Launch::launch(ctx, t, &a, TOKEN_NETWORK_PRIVATE, CAP_OUTPUT) {
            Ok(l) => self.pn.in_progress = Some(l),
            Err(e) => {
                eprintln!("coquille: settings: private network: {e}");
                self.pn.message = tr!("The setting cannot be started.").into();
            }
        }
    }

    pub(super) fn pn_fd(&mut self, ctx: &mut Context) {
        if let Some(e) = self.pn.in_progress.as_mut() {
            e.read(ctx);
        }
    }

    /// `false` = not one of ours.
    pub(super) fn pn_finished(&mut self, pid: u32, code: Option<i32>, ctx: &mut Context) -> bool {
        if self.pn.in_progress.as_ref().is_none_or(|e| e.pid != pid) {
            return false;
        }
        let mut e = self.pn.in_progress.take().expect("checked");
        e.finish(code, ctx);
        eprintln!("coquille: settings: private network: {:?} (code {code:?}) {}", e.task, e.text.trim());
        match (&e.task, code) {
            (Task::StateFirewall, _) => self.pn.firewall = Some(e.text.trim() == "active"),
            (Task::Firewall(_), Some(0)) => self.pn_launch(Task::StateFirewall, ctx),
            (Task::Firewall(_), Some(126)) => self.pn.message = tr!("Firewall unchanged (password cancelled).").into(),
            (Task::Firewall(_), _) => self.pn.message = tr!("The firewall could not be changed.").into(),
            (Task::Always(..), Some(0)) => {}
            (Task::Always(..), _) => self.pn.message = tr!("VPN setting refused.").into(),
            // `ip` returns 1 if tailscale0 does not exist (Tailscale absent or stopped): no address, nothing to say.
            (Task::Address, _) => self.pn.address = rd::address(&e.text),
            (Task::Desktop(_), Some(0)) => {}
            (Task::Desktop(b), _) => {
                self.pn.message = if *b { tr!("Remote desktop: the service could not be started.") } else { tr!("Remote desktop: the service could not be stopped.") }.into()
            }
            (Task::Tor(_), Some(0)) => {}
            (Task::Tor(b), _) => self.pn.message = if *b { tr!("Tor: the service could not be started.") } else { tr!("Tor: the service could not be stopped.") }.to_string(),
            (Task::ImportOvpn(_), Some(0)) => match pn::uuid_imported(&e.text) {
                Some(u) => self.call(ctx, wifi::NM, wifi::PATH_SETTINGS, "org.freedesktop.NetworkManager.Settings", "GetConnectionByUuid",
                    vec![Value::Str(u)], Wait::OvpnImported),
                None => self.pn.message = tr!("VPN imported, but its connection is not found: reopen Private network.").into(),
            },
            // nmcli: 4 = refused by NetworkManager (right, file); the detail is in the journal above.
            (Task::ImportOvpn(f), _) => {
                self.pn.message = trf!("File refused: {} could not be imported (OpenVPN).", f.file_name().map(|n| n.to_string_lossy()).unwrap_or_default())
            }
        }
        if let Some(t) = self.pn.file.pop_front() {
            self.pn_launch(t, ctx);
        }
        self.display();
        true
    }

    pub(super) fn pn_display(&self) {
        let r = &self.pn;
        let lines: Vec<LineVpn> = r
            .vpns
            .values()
            .map(|v| {
                let e = r.state_of(&v.uuid);
                let state = if e.is_none() && v.username_required { tr!("User name asked at connection") } else { pn::state(e) };
                LineVpn { name: v.name.as_str().into(), state: state.into(), connected: e.is_some(), always: v.always, file: false }
            })
            .chain(r.files.iter().map(|f| LineVpn {
                name: f.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default().into(),
                state: if f.extension().is_some_and(|e| e.eq_ignore_ascii_case("ovpn")) { tr!("OpenVPN file to import") } else { tr!("WireGuard file to import") }.into(),
                connected: false,
                always: false,
                file: true,
            }))
            .collect();
        super::replace(&self.models.pn_vpns, lines);
        if let Some(u) = &self.ui {
            u.set_pn_firewall_known(r.firewall.is_some());
            u.set_pn_firewall(r.firewall == Some(true));
            u.set_pn_busy(r.in_progress.is_some());
            u.set_pn_message(r.message.as_str().into());
            u.set_pn_nb_vpn(r.vpns.len() as i32);
            let target = r.input.as_ref().and_then(|c| r.vpns.get(c)).map(|v| v.name.as_str()).unwrap_or_default();
            u.set_pn_id_for(target.into());
            let active = crate::switches::Switch::RemoteDesktop.active();
            u.set_rd_active(active);
            u.set_rd_note(rd::note(active, r.address.as_deref(), &super::login()).into());
            let tor_active = crate::switches::Switch::Tor.active();
            u.set_tor_active(tor_active);
            u.set_tor_note(tor::note(tor_active).into());
        }
    }
}

/// WireGuard (.conf) and OpenVPN (.ovpn) files of the Downloads folder (read on entering only, CAPS:
/// number and size read).
fn files_a_import() -> Vec<PathBuf> {
    // The user's Downloads folder (xdg-user-dirs, named in their language); without `user-dirs.dirs` (xdg-user-dirs
    // never run, OR disabled): $HOME, as the spec says (door `crate::xdg`). 🛑 NEVER a named fallback (`Downloads`
    // until 07/12/2026): one language's name on every OS. Listing $HOME is safe: only files whose CONTENT is a
    // WireGuard or OpenVPN profile are kept, number and size read capped.
    let Some(d) = crate::xdg::user_dir_or_home(crate::xdg::UserDir::Download) else {
        return Vec::new();
    };
    let Ok(reading) = std::fs::read_dir(&d) else { return Vec::new() };
    let mut v: Vec<PathBuf> = reading
        .flatten()
        .map(|e| e.path())
        .filter(|p| p.is_file())
        .filter(|p| {
            let name = p.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
            (name.ends_with(".conf") || name.to_ascii_lowercase().ends_with(".ovpn"))
                && std::fs::File::open(p).ok().is_some_and(|f| {
                    use std::io::Read;
                    let mut t = String::new();
                    f.take(CAP_READ as u64).read_to_string(&mut t).is_ok() && (pn::is_conf_wg(&name, &t) || pn::is_ovpn(&name, &t))
                })
        })
        .collect();
    v.sort();
    v.truncate(CAP_FILES);
    v
}
