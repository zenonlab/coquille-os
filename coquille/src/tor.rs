//! SOCLE — TOR (goal 2026-12-05, doc `coquille-tor.md`): the C Tor client, OFF by default.
//! - 🛑 OFF by default (`Switch::Tor`): nothing runs, 0 process. On, Settings starts `coquille-tor.service`
//!   (systemd USER unit, NO `[Install]`, like the remote desktop) which runs `tor` with `/usr/share/coquille/torrc`:
//!   a client only, SOCKS on 127.0.0.1:9050 (loopback ONLY, never another address: any machine of the LAN could
//!   use it). Off = service stopped: tor exits, 0 process. At each session the coquille restarts it IF the switch
//!   is on (Settings `start`).
//! - 🛑 C Tor, not Arti (operator, 2026-12-05). Post-quantum: Tor >= 0.4.8.17 negotiates ML-KEM-768 on its TLS LINKS
//!   when OpenSSL >= 3.5 (ReleaseNotes, ticket 41041); circuit handshakes (ntor) stay classical. Said as is.
//! - Data directory = `%S/coquille-tor` (systemd user state dir), written by tor itself (consensus cache, bounded by
//!   tor), `AvoidDiskWrites 1`.

use crate::trf;

/// systemd user unit (installed by the PKGBUILD in /usr/lib/systemd/user/).
pub const SERVICE: &str = "coquille-tor.service";
/// SOCKS address offered to apps. ⚠️ MUST match `SocksPort` of coquille/torrc (test `torrc_offers_the_announced_socks`).
pub const SOCKS: &str = "127.0.0.1:9050";

/// Start or stop the service (Settings switch, and coquille start). PURE.
pub fn service(active: bool) -> [&'static str; 4] {
    ["systemctl", "--user", if active { "start" } else { "stop" }, SERVICE]
}

/// Sentence under the switch. PURE.
pub fn note(active: bool) -> String {
    if active {
        trf!("On: Tor runs. Apps set to the SOCKS proxy {} go out through the Tor network.", SOCKS)
    } else {
        trf!("Off: nothing runs. On, apps set to the SOCKS proxy {} go out through the Tor network.", SOCKS)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn service_started_and_stopped() {
        assert_eq!(service(true), ["systemctl", "--user", "start", SERVICE]);
        assert_eq!(service(false), ["systemctl", "--user", "stop", SERVICE]);
    }

    #[test]
    fn torrc_offers_the_announced_socks() {
        let torrc = include_str!("../torrc");
        let socks: Vec<&str> = torrc.lines().filter(|l| l.starts_with("SocksPort")).collect();
        assert_eq!(socks.len(), 1, "one SocksPort only");
        assert!(socks[0].split_whitespace().nth(1) == Some(SOCKS), "SocksPort must be {SOCKS}: {}", socks[0]);
        assert!(torrc.lines().any(|l| l.trim() == "SafeSocks 1"), "SafeSocks 1 (no DNS leak by IP-only requests)");
        let unit = include_str!("../coquille-tor.service");
        assert!(!unit.lines().any(|l| l.trim() == "[Install]"), "no [Install] section: started by Settings only");
        assert!(unit.contains("/usr/share/coquille/torrc"));
    }

    #[test]
    fn note_names_the_proxy() {
        assert!(note(false).starts_with("Off") && note(false).contains(SOCKS));
        assert!(note(true).starts_with("On") && note(true).contains(SOCKS));
    }
}
