//! Settings > Accounts: the COMPUTER NAME (OS gap, 07/12/2026; Windows « Rename this PC », macOS « Computer Name »),
//! PURE model (tested) above systemd-hostnamed (system D-Bus, documented API `org.freedesktop.hostname1`:
//! property `StaticHostname`, method `SetStaticHostname(s name, b interactive)`).
//! - 🛑 Written ONLY through hostname1 (it writes `/etc/hostname` and tells the kernel): never the file by hand, never
//!   `hostnamectl` launched. Polkit `org.freedesktop.hostname1.set-static-hostname` asks the administrator password
//!   (`interactive = true`: our polkit agent, the password piece, shows it).
//! - 🛑 The name is CHECKED here before the call (`check`): hostnamed refuses an invalid name with a raw D-Bus error;
//!   the window says WHY in the user's language instead. Rule kept = RFC 1123 labels (letters, digits, hyphen;
//!   a label 1-63 long, never starting or ending with a hyphen; dots between labels), 64 characters at most
//!   (HOST_NAME_MAX), stricter than systemd's `hostname_is_valid` so the name also works on the network (mDNS, DHCP).
//! - Read at each entry of Accounts (`GetAll`), read again after a change; the call and its `Wait`s live in `mod.rs`.

use coquille_foundation::tr;

pub const HOSTNAME1: &str = "org.freedesktop.hostname1";
pub const PATH_HOSTNAME1: &str = "/org/freedesktop/hostname1";
/// HOST_NAME_MAX of Linux.
pub const MAX: usize = 64;

/// Why a name is refused.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Refusal {
    Empty,
    TooLong,
    /// A character other than a letter, a digit, a hyphen or a dot (space, accent, underscore…).
    Character,
    /// A label (part between dots) empty, longer than 63, or starting or ending with a hyphen.
    Label,
}

impl Refusal {
    /// Sentence shown in the window (translated).
    pub fn text(self) -> &'static str {
        match self {
            Refusal::Empty => tr!("The computer name cannot be empty."),
            Refusal::TooLong => tr!("The computer name is limited to 64 characters."),
            Refusal::Character => tr!("The computer name takes only letters without accents, digits and hyphens."),
            Refusal::Label => tr!("The computer name cannot start or end with a hyphen or a dot."),
        }
    }

    /// Same reason for an agent (`coquille reglage`, English like every key error).
    pub fn why(self) -> &'static str {
        match self {
            Refusal::Empty => "empty name",
            Refusal::TooLong => "more than 64 characters",
            Refusal::Character => "only ASCII letters, digits, hyphens and dots",
            Refusal::Label => "a part starts or ends with a hyphen or a dot, or is longer than 63",
        }
    }
}

/// The name hostname1 will receive (surrounding blanks removed), or why it is refused.
pub fn check(name: &str) -> Result<String, Refusal> {
    let n = name.trim();
    if n.is_empty() {
        return Err(Refusal::Empty);
    }
    if n.len() > MAX {
        return Err(Refusal::TooLong);
    }
    if !n.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '.') {
        return Err(Refusal::Character);
    }
    if n.split('.').any(|l| l.is_empty() || l.len() > 63 || l.starts_with('-') || l.ends_with('-')) {
        return Err(Refusal::Label);
    }
    Ok(n.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_checked() {
        assert_eq!(check("  theo-pc "), Ok("theo-pc".into()), "blanks around removed");
        assert_eq!(check("PC2.maison"), Ok("PC2.maison".into()));
        assert_eq!(check(""), Err(Refusal::Empty));
        assert_eq!(check("   "), Err(Refusal::Empty));
        let longest = format!("{}.{}", "a".repeat(31), "b".repeat(32));
        assert_eq!(check(&longest).map(|s| s.len()), Ok(64), "64 characters allowed");
        assert_eq!(check(&format!("{longest}c")), Err(Refusal::TooLong));
        assert_eq!(check(&"a".repeat(63)).map(|s| s.len()), Ok(63), "a part of 63 is allowed");
        assert_eq!(check(&"a".repeat(64)), Err(Refusal::Label), "a part of 64 is not");
        assert_eq!(check("mon pc"), Err(Refusal::Character), "space");
        assert_eq!(check("théo"), Err(Refusal::Character), "accent");
        assert_eq!(check("my_pc"), Err(Refusal::Character), "underscore");
        assert_eq!(check("-pc"), Err(Refusal::Label));
        assert_eq!(check("pc-"), Err(Refusal::Label));
        assert_eq!(check("pc..home"), Err(Refusal::Label));
        assert_eq!(check(".pc"), Err(Refusal::Label));
        assert_eq!(Refusal::Character.text(), "The computer name takes only letters without accents, digits and hyphens.");
    }
}
