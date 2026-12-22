//! CORE — REMOTE DESKTOP (OS gap 4/21, 04/12/2026; doc `coquille-desktop-distance.md`). Model: Windows' Remote
//! Desktop and macOS' Screen Sharing (the ACCOUNT's login and password, no separate secret), without
//! their exposure to the local network:
//! - 🛑 OFF by default (`Switch::RemoteDesktop`). Enabled, Settings starts `coquille-bureau-distance.service`
//!   (systemd user, WITHOUT `[Install]`) which runs `coquille bureau-distance`: address read, config written, then
//!   `exec` of wayvnc (a single process). Off = service stopped: 0 process. At each session, Settings
//!   restarts it when the shell starts IF the switch is on (after the import of WAYLAND_DISPLAY: never
//!   `WantedBy=` the session target, the lesson of coquille.service).
//! - 🛑 Listens on the IPv4 address of `tailscale0` ALONE, NEVER 0.0.0.0: only the devices of the user's Tailscale
//!   network (already authenticated by Tailscale) reach the port; the firewall (`firewall.sh`) opens 5900 only
//!   on this interface.
//! - 🛑 Authentication: RSA-AES (encrypted stream) + PAM (`enable_pam`, `/etc/pam.d/wayvnc` of the Arch package, built
//!   `-Dpam=enabled`): the account's login and password. NEVER `allow_broken_crypto` (DES), NEVER a password
//!   written in a file. Only the server's RSA key is kept (0600, folder 0700), created once.
//! - Tailscale not connected yet: the address is AWAITED through `ip monitor address` (kernel event), never
//!   polling or a delay.
//! Contract read on 04/12/2026: man wayvnc(1) 0.10 (`address`, `port`, `enable_auth`, `enable_pam`,
//! `rsa_private_key_file`, `use_relative_paths`, option `--config`), PKGBUILD Arch de wayvnc 0.10.2.

use crate::{tr, trf};
use std::path::{Path, PathBuf};

pub const INTERFACE: &str = "tailscale0";
pub const PORT: u16 = 5900;
pub const SERVICE: &str = "coquille-bureau-distance.service";
/// Server's RSA key, relative to the config folder (`use_relative_paths`).
pub const KEY: &str = "rsa_key.pem";
/// Reading of the address (iproute2 JSON output): Settings (`output.rs` door) AND the subcommand.
pub const READ_ADDRESS: [&str; 7] = ["ip", "-j", "-4", "addr", "show", "dev", INTERFACE];

/// Folder of the config and the key (`None` = neither XDG_CONFIG_HOME nor HOME).
pub fn folder() -> Option<PathBuf> {
    Some(crate::xdg::config()?.join("coquille").join("bureau-distance"))
}

/// Output of `ip -j -4 addr show dev tailscale0` ⇒ first IPv4 address. Interface absent (empty output) = `None`. PURE.
pub fn address(json: &str) -> Option<String> {
    let j = crate::json::Json::read(json).ok()?;
    j.list().iter().flat_map(|i| i.field("addr_info").map(|a| a.list()).unwrap_or(&[])).find_map(|a| {
        if a.field("family")?.text()? != "inet" {
            return None;
        }
        a.field("local")?.text().map(str::to_string)
    })
}

/// wayvnc config (key = value, man wayvnc(1)). Rewritten at each start: never edited by hand. PURE.
pub fn config(address: &str) -> String {
    format!("use_relative_paths=true\naddress={address}\nport={PORT}\nenable_auth=true\nenable_pam=true\nrsa_private_key_file={KEY}\n")
}

/// Start or stop the service (Settings: switch, and the shell's start). PURE.
pub fn service(active: bool) -> [&'static str; 4] {
    ["systemctl", "--user", if active { "start" } else { "stop" }, SERVICE]
}

/// Phrase sous l'interrupteur. PURE.
pub fn note(active: bool, address: Option<&str>, login: &str) -> String {
    match (active, address) {
        (false, _) => tr!("Off. When on, your devices linked through Tailscale see and control this screen (VNC), with this account's user name and password.").into(),
        (true, None) => tr!("On, waiting for Tailscale: nothing listens until Tailscale is connected.").into(),
        (true, Some(a)) => trf!("On. Address {}:{}, reserved to your Tailscale network. User name “{}”, this account's password.", a, PORT, login),
    }
}

fn read_address() -> Option<String> {
    let s = crate::launching::signals_renders(&mut std::process::Command::new(READ_ADDRESS[0])).args(&READ_ADDRESS[1..]).output().ok()?;
    address(&String::from_utf8_lossy(&s.stdout))
}

/// Address of `tailscale0`, awaited if absent. 🛑 The kernel listening is set BEFORE the reading: an address arriving
/// between the two is never lost. `None` = `ip monitor` impossible or finished (said in the journal).
fn wait_address() -> Option<String> {
    use std::io::BufRead;
    let mut m = match crate::launching::signals_renders(&mut std::process::Command::new("ip"))
        .args(["-o", "-4", "monitor", "address"])
        .stdout(std::process::Stdio::piped())
        .spawn()
    {
        Ok(m) => m,
        Err(e) => {
            eprintln!("coquille bureau-distance: ip monitor: {e}");
            return None;
        }
    };
    let mut lines = std::io::BufReader::new(m.stdout.take()?).lines();
    let r = loop {
        if let Some(a) = read_address() {
            break Some(a);
        }
        eprintln!("coquille bureau-distance: {INTERFACE} without an address: waiting for Tailscale");
        let vu = lines.by_ref().map_while(Result::ok).any(|l| l.contains(INTERFACE));
        if !vu {
            eprintln!("coquille bureau-distance: ip monitor stopped");
            break None;
        }
    };
    let _ = m.kill();
    let _ = m.wait();
    r
}

/// Server's RSA key, created ONCE (PKCS#1, form expected by wayvnc), readable by the user alone.
fn key(d: &Path) -> Result<(), String> {
    use std::os::unix::fs::PermissionsExt;
    std::fs::create_dir_all(d).map_err(|e| format!("{} : {e}", d.display()))?;
    std::fs::set_permissions(d, std::fs::Permissions::from_mode(0o700)).map_err(|e| format!("{} : {e}", d.display()))?;
    let c = d.join(KEY);
    if c.exists() {
        return Ok(());
    }
    let t = d.join(format!("{KEY}.tmp"));
    let s = crate::launching::signals_renders(&mut std::process::Command::new("openssl"))
        .args(["genrsa", "-traditional", "-out"])
        .arg(&t)
        .arg("3072")
        .output()
        .map_err(|e| format!("openssl: {e}"))?;
    if !s.status.success() {
        let _ = std::fs::remove_file(&t);
        return Err(format!("openssl: {}", String::from_utf8_lossy(&s.stderr).trim()));
    }
    std::fs::set_permissions(&t, std::fs::Permissions::from_mode(0o600)).map_err(|e| format!("{} : {e}", t.display()))?;
    std::fs::rename(&t, &c).map_err(|e| format!("{} : {e}", c.display()))
}

/// `coquille bureau-distance` (started by the service alone). Only returns on failure: otherwise becomes wayvnc.
pub fn main() -> i32 {
    use crate::switches::Switch;
    use std::os::unix::process::CommandExt;
    if !Switch::RemoteDesktop.active() {
        eprintln!("coquille bureau-distance: off in Settings, nothing started");
        return 0;
    }
    let Some(d) = folder() else {
        eprintln!("coquille bureau-distance: neither XDG_CONFIG_HOME nor HOME");
        return 1;
    };
    if let Err(e) = key(&d) {
        eprintln!("coquille bureau-distance: server key: {e}");
        return 1;
    }
    let Some(a) = wait_address() else { return 1 };
    let conf = d.join("config");
    if let Err(e) = crate::files::write_atomic(&conf, config(&a).as_bytes()) {
        eprintln!("coquille bureau-distance: config: {e}");
        return 1;
    }
    eprintln!("coquille bureau-distance: listening on {a}:{PORT} (Tailscale only)");
    let e = crate::launching::signals_renders(&mut std::process::Command::new("wayvnc")).arg(format!("--config={}", conf.display())).exec();
    eprintln!("coquille bureau-distance: wayvnc: {e}");
    1
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn address_of_tailscale() {
        // Form taken from iproute2 6.x (`ip -j -4 addr show dev X`).
        let s = r#"[{"ifindex":5,"ifname":"tailscale0","flags":["POINTOPOINT","UP"],"mtu":1280,"addr_info":[{"family":"inet","local":"100.101.102.103","prefixlen":32,"scope":"global","label":"tailscale0","valid_life_time":4294967295,"preferred_life_time":4294967295}]}]"#;
        assert_eq!(address(s).as_deref(), Some("100.101.102.103"));
        assert_eq!(address(""), None, "interface absent: ip writes nothing");
        assert_eq!(address(r#"[{"ifname":"tailscale0","addr_info":[]}]"#), None, "interface without an address");
        assert_eq!(address(r#"[{"addr_info":[{"family":"inet6","local":"fd7a::1"}]}]"#), None, "IPv6 alone: not kept");
    }

    #[test]
    fn config_and_phrases() {
        let c = config("100.64.0.1");
        assert!(c.contains("\naddress=100.64.0.1\n") && c.contains("enable_pam=true") && c.contains("rsa_private_key_file=rsa_key.pem"));
        assert!(!c.contains("0.0.0.0") && !c.contains("password") && !c.contains("allow_broken_crypto"), "{c}");
        assert_eq!(service(true), ["systemctl", "--user", "start", SERVICE]);
        assert_eq!(service(false)[2], "stop");
        assert!(note(false, Some("1.2.3.4"), "zoe").starts_with("Off."));
        assert!(note(true, None, "zoe").contains("waiting for Tailscale"));
        assert!(note(true, Some("100.64.0.1"), "zoe").contains("100.64.0.1:5900") && note(true, Some("100.64.0.1"), "zoe").contains("“zoe”"));
        assert_eq!(crate::programs::allowed(READ_ADDRESS[0]), Ok(()));
        assert_eq!(crate::programs::allowed(service(true)[0]), Ok(()));
    }
}
