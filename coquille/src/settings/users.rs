//! Settings > Accounts (PURE, tested): the computer's human accounts read in `/etc/passwd` and `/etc/group`
//! (passwd(5), group(5): readable by all), rules for names and passwords, commands of the root scripts
//! `password.sh` (auth_self) and `accounts.sh` (auth_admin); automatic login read in greetd's config (gap 15/21).
//! 🛑 A password NEVER goes as an argument (visible in `ps`): it goes to the script's standard input, through a
//!    file in MEMORY (memfd, piece). Administrator = member of `wheel` (Arch's sudo and polkit).

use coquille_foundation::tr;
pub const PASSWORD: [&str; 2] = ["pkexec", "/usr/lib/coquille/motdepasse.sh"];
pub const ACCOUNTS: [&str; 2] = ["pkexec", "/usr/lib/coquille/comptes.sh"];
/// Minimum length of a password chosen in the shell.
pub const PWD_MIN: usize = 8;
/// Automatic login (gap 15/21), written by `accounts.sh connexion-auto` (root) and readable by all: greetd's config
/// with `[initial_session]`, and the drop-in that gives it to greetd. ⚠️ SAME paths as the script (test).
pub const AUTOLOGIN_CONFIG: &str = "/etc/coquille/greetd-auto.toml";
pub const AUTOLOGIN_DROPIN: &str = "/etc/systemd/system/greetd.service.d/zz-connexion-auto.conf";

/// Human accounts: reading in the CORE (`accounts::humans`), shared with the login screen.
pub use crate::accounts::{Count, humans as read_accounts};

/// Account name (useradd: lower case or `_` first, then lower case, digits, `_`, `-`; 32 at most).
pub fn login_valid(l: &str) -> bool {
    let b = l.as_bytes();
    !b.is_empty() && b.len() <= 32 && (b[0].is_ascii_lowercase() || b[0] == b'_') && b.iter().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || *c == b'_' || *c == b'-')
}

/// Account name suggested from the full name: « Élise Martin » ⇒ « elise ».
pub fn login_proposed(name: &str) -> String {
    let first = name.split_whitespace().next().unwrap_or("");
    let l: String = first
        .chars()
        .filter_map(|c| {
            let c = match c {
                'à' | 'â' | 'ä' | 'À' | 'Â' | 'Ä' => 'a',
                'é' | 'è' | 'ê' | 'ë' | 'É' | 'È' | 'Ê' | 'Ë' => 'e',
                'î' | 'ï' | 'Î' | 'Ï' => 'i',
                'ô' | 'ö' | 'Ô' | 'Ö' => 'o',
                'ù' | 'û' | 'ü' | 'Ù' | 'Û' | 'Ü' => 'u',
                'ç' | 'Ç' => 'c',
                c => c.to_ascii_lowercase(),
            };
            (c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-').then_some(c)
        })
        .take(32)
        .collect();
    if login_valid(&l) { l } else { String::new() }
}

/// Refusal of a new password (sentence shown); `None` = accepted.
pub fn refusal_pwd(pwd: &str, confirmation: &str) -> Option<&'static str> {
    if pwd.chars().count() < PWD_MIN {
        Some(tr!("At least 8 characters."))
    } else if pwd.contains(':') || pwd.contains('\n') {
        Some(tr!("The characters “:” and line break are refused."))
    } else if pwd != confirmation {
        Some(tr!("The two passwords differ."))
    } else {
        None
    }
}

/// Full name accepted by useradd (`-c`): no `:`, no `,`, no newline, 1 to 64 characters.
pub fn name_valid(n: &str) -> bool {
    let n = n.trim();
    !n.is_empty() && n.chars().count() <= 64 && !n.contains([':', ',', '\n'])
}

/// Sentence for an exit code of `accounts.sh` / `password.sh` (126 = password cancelled, pkexec).
pub fn phrase_code(code: Option<i32>) -> &'static str {
    match code {
        Some(0) => tr!("Done."),
        Some(126) | Some(127) => tr!("Cancelled."),
        Some(3) => tr!("Forbidden: this account cannot be changed this way."),
        Some(4) => tr!("This account name already exists."),
        Some(5) => tr!("No desktop session to open automatically."),
        _ => tr!("Failed."),
    }
}

/// `user` of the `[initial_session]` table of a greetd config (greetd(5)); `None` = no automatic login.
pub fn autologin_user(toml: &str) -> Option<String> {
    let mut inside = false;
    for l in toml.lines().map(str::trim) {
        if l.starts_with('[') {
            inside = l == "[initial_session]";
            continue;
        }
        let Some((k, v)) = l.split_once('=') else { continue };
        let v = v.trim().trim_matches('"');
        if inside && k.trim() == "user" && login_valid(v) {
            return Some(v.to_string());
        }
    }
    None
}

/// Automatic login is ON for `me` only when greetd is given the config (drop-in present) AND it opens `me`.
pub fn autologin_on(config: Option<&str>, dropin_present: bool, me: &str) -> bool {
    dropin_present && !me.is_empty() && config.and_then(autologin_user).as_deref() == Some(me)
}

/// Why an automatic login change asks NOTHING (no root script, no password), `None` = it runs. Said in the journal:
/// 14/12, route 90 red « no password request » with nothing telling which of the two silent exits was taken.
pub fn autologin_skip(on: bool, current: bool, busy: bool) -> Option<&'static str> {
    if busy {
        Some("another accounts change is still running")
    } else if on == current {
        Some("already in that state")
    } else {
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const PASSWD: &str = "root:x:0:0::/root:/usr/bin/bash\narch:x:1000:1000:Zoé L,,,:/home/arch:/usr/bin/bash\n\
        nobody:x:65534:65534:Nobody:/:/usr/bin/nologin\nelise:x:1001:1001::/home/elise:/usr/bin/zsh\nsvc:x:1002:1002::/:/usr/bin/nologin\n";
    const GROUP: &str = "root:x:0:root\nwheel:x:998:arch,autre\n";

    #[test]
    fn human_accounts_and_admins() {
        let v = read_accounts(PASSWD, GROUP);
        assert_eq!(v.iter().map(|c| c.login.as_str()).collect::<Vec<_>>(), ["arch", "elise"]);
        assert_eq!((v[0].name.as_str(), v[0].admin), ("Zoé L", true));
        assert_eq!((v[1].name.as_str(), v[1].admin), ("elise", false));
        assert!(read_accounts("ligne:courte", "").is_empty());
    }

    #[test]
    fn names_and_passwords() {
        assert!(login_valid("elise") && login_valid("_a-1") && !login_valid("Elise") && !login_valid("1a") && !login_valid(""));
        assert_eq!(login_proposed("Élise Martin"), "elise");
        assert_eq!(login_proposed("  "), "");
        assert_eq!(login_proposed("Ça Va"), "ca");
        assert_eq!(refusal_pwd("court", "court"), Some("At least 8 characters."));
        assert!(refusal_pwd("assez-long", "autre-long").is_some());
        assert!(refusal_pwd("a:b:c:d:e", "a:b:c:d:e").is_some());
        assert_eq!(refusal_pwd("très-bien-choisi", "très-bien-choisi"), None);
        assert!(name_valid("Élise Martin") && !name_valid("a:b") && !name_valid(" "));
        assert_eq!((phrase_code(Some(0)), phrase_code(Some(126))), ("Done.", "Cancelled."));
    }

    #[test]
    fn an_automatic_login_change_that_asks_nothing_says_why() {
        assert_eq!(autologin_skip(true, false, false), None, "off ⇒ on runs");
        assert_eq!(autologin_skip(false, true, false), None, "on ⇒ off runs");
        assert_eq!(autologin_skip(true, true, false), Some("already in that state"));
        assert_eq!(autologin_skip(false, true, true), Some("another accounts change is still running"), "busy wins");
    }

    #[test]
    fn autologin_read_from_greetd_config() {
        let shipped = "[terminal]\nvt = 1\n\n[default_session]\ncommand = \"Hyprland --config /etc/coquille/accueil.lua\"\nuser = \"greeter\"\n";
        assert_eq!(autologin_user(shipped), None, "the greeter account of default_session is not an automatic login");
        let auto = format!("{shipped}\n[initial_session]\ncommand = \"start-hyprland\"\nuser = \"arch\"\n");
        assert_eq!(autologin_user(&auto).as_deref(), Some("arch"));
        assert!(autologin_on(Some(&auto), true, "arch"));
        assert!(!autologin_on(Some(&auto), false, "arch"), "config left without its drop-in: greetd does not read it");
        assert!(!autologin_on(Some(&auto), true, "elise"), "another account's automatic login is not mine");
        assert!(!autologin_on(None, true, "arch") && !autologin_on(Some(&auto), true, ""));
        assert_eq!(autologin_user("[initial_session]\nuser = \"Bad Name\"\n"), None);
        assert_eq!(phrase_code(Some(5)), "No desktop session to open automatically.");
    }

    /// The root script writes the files this module reads: one path written twice, kept equal here.
    #[test]
    fn autologin_paths_same_as_the_script() {
        let script = include_str!("../../comptes.sh");
        let (dir, file) = AUTOLOGIN_DROPIN.rsplit_once('/').unwrap_or_default();
        assert!(script.contains(&format!("auto={AUTOLOGIN_CONFIG}\n")), "comptes.sh writes another greetd config");
        assert!(script.contains(&format!("d={dir}\n")) && script.contains(&format!("\"$d/{file}\"")), "comptes.sh writes another drop-in");
        assert!(script.contains("connexion-auto)") && script.contains("[ \"$l\" = \"$appelant\" ]"), "automatic login no longer limited to one's own account");
    }
}
