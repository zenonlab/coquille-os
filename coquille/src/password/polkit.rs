//! Protocol of the polkit authentication agent (PURE, tested). Replaces hyprpolkitagent (116 MB at rest, rendered by
//! the graphics card, no window in the VM; operator's decision of 29/11/2026).
//! Contract READ in polkit's official source (polkit-org/polkit, main branch, 29/11/2026):
//! - `polkitagentsession.c`: connection to the socket `/run/polkit/agent-helper.socket` (polkit-agent-helper-1 SOCKET
//!   ACTIVATED, without setuid: `polkit-agent-helper.socket` active on Arch, measured), write `<account>\n` then
//!   `<cookie>\n`; each answer = one line ended by `\n`.
//! - `polkitagenthelper-pam.c`: the helper writes `PAM_PROMPT_ECHO_OFF <text>`, `PAM_PROMPT_ECHO_ON <text>`,
//!   `PAM_ERROR_MSG <text>`, `PAM_TEXT_INFO <text>` (text passed through `g_strescape`), then `SUCCESS` or `FAILURE`.
//!   It warns polkitd ITSELF (AuthenticationAgentResponse2): the agent only answers BeginAuthentication.
//! - `polkitbackendinteractiveauthority.c`: administrator groups arrive UNFOLDED as `unix-user`; an agent
//!   started as a service (outside a session) is attached to its uid's GRAPHICAL session (`sd_uid_get_display`, systemd
//!   monitor): it therefore registers for login1's `Display` session.

use coquille_foundation::{tr, trf};
pub const AUTHORITY: &str = "org.freedesktop.PolicyKit1";
pub const PATH_AUTHORITY: &str = "/org/freedesktop/PolicyKit1/Authority";
pub const IFACE_AUTHORITY: &str = "org.freedesktop.PolicyKit1.Authority";
pub const IFACE_AGENT: &str = "org.freedesktop.PolicyKit1.AuthenticationAgent";
pub const PATH_AGENT: &str = "/fr/coquille/motdepasse";
pub const SOCKET_HELPER: &str = "/run/polkit/agent-helper.socket";
pub const ERROR_CANCELLED: &str = "org.freedesktop.PolicyKit1.Error.Cancelled";
pub const ERROR_FAILURE: &str = "org.freedesktop.PolicyKit1.Error.Failed";
/// Cap of a helper line (the source bounds the answer to PAM_MAX_RESP_SIZE = 512): beyond, line dropped.
pub const LINE_MAX: usize = 4096;
/// Locale announced to polkitd (it picks the translation of the action's message: polkit's action pool tries the
/// locale, then without `.encoding`, then without `_TERRITORY`, else the untranslated English). 🛑 The SESSION's
/// language, the one the whole interface speaks (`i18n::current_code`, LANGUAGE/LC_*/LANG in gettext's order), never
/// a fixed one and never the service's raw LANG: the service may run in C.UTF-8 (29/11: English message seen on the
/// capture) while the session is French. English (code "") ⇒ "C": the untranslated message. PURE.
pub fn language_announced(code: &str) -> &str {
    if code.is_empty() { "C" } else { code }
}

/// pkexec's action: its message comes from the `polkit-1` domain, which has NO French translation (measured on
/// 29/11/2026: 85 languages in the polkit package, not French). The other actions (systemd, NetworkManager,
/// UDisks) are translated by their package and pass as they are.
pub const ACTION_PKEXEC: &str = "org.freedesktop.policykit.exec";

/// Sentence shown in the window. For pkexec, a sentence in the session's language with the requested command
/// (`command_pkexec`); otherwise the action's message, unchanged.
/// Command started by pkexec, read in the requester's `/proc/<pid>/cmdline` (arguments separated by a null byte):
/// `pkexec touch /tmp/x` ⇒ `touch /tmp/x`. Another program, or pkexec without a command ⇒ None. Bounded to 200 characters.
pub fn command_pkexec(cmdline: &[u8]) -> Option<String> {
    let mut args = cmdline.split(|&o| o == 0).filter(|a| !a.is_empty()).map(String::from_utf8_lossy);
    let program = args.next()?;
    if program.rsplit('/').next() != Some("pkexec") {
        return None;
    }
    let rest: Vec<String> = args.map(|a| a.into_owned()).collect();
    let c = rest.join(" ");
    (!c.is_empty()).then(|| c.chars().take(200).collect())
}

pub fn message_a_show(action: &str, message: &str, command: Option<&str>) -> String {
    if action != ACTION_PKEXEC {
        return message.to_string();
    }
    match command.map(str::trim).filter(|c| !c.is_empty()) {
        Some(c) => trf!("An application asks to run as administrator: {}", c),
        None => tr!("An application asks to run a program as administrator.").to_string(),
    }
}

/// A helper line, decoded.
#[derive(Debug, PartialEq, Eq)]
pub enum Line {
    /// Question: `visible` = the answer shows in clear (ECHO_ON), otherwise masked (password).
    Question { text: String, visible: bool },
    Error(String),
    Info(String),
    Succeeded,
    Failure,
}

/// Inverse of `g_strescape` (= GLib's `g_strcompress`): `\b \f \n \r \t \v \\ \"` and octal `\NNN` (1 to 3
/// digits); any other escaped character = itself. Non-UTF-8 bytes ⇒ replaced.
pub fn decompress(s: &str) -> String {
    crate::encoding::decoder_bytes(s, |r| {
        if r[0] != b'\\' || r.len() < 2 {
            return None;
        }
        let octal = r[1..].iter().take(3).take_while(|c| (b'0'..=b'7').contains(c)).count();
        if octal > 0 {
            let v = r[1..=octal].iter().fold(0u32, |v, c| v * 8 + (c - b'0') as u32);
            return Some((v as u8, 1 + octal));
        }
        let c = match r[1] {
            b'b' => 8,
            b'f' => 12,
            b'n' => b'\n',
            b'r' => b'\r',
            b't' => b'\t',
            b'v' => 11,
            c => c,
        };
        Some((c, 2))
    })
}

/// Decodes a helper line (without its `\n`); unknown ⇒ `None` (ignored, like polkit).
pub fn read_line(l: &str) -> Option<Line> {
    let l = decompress(l.trim_end_matches(['\n', '\r']));
    let after = |p: &str| l.strip_prefix(p).map(|s| s.to_string());
    if let Some(t) = after("PAM_PROMPT_ECHO_OFF ") {
        return Some(Line::Question { text: t, visible: false });
    }
    if let Some(t) = after("PAM_PROMPT_ECHO_ON ") {
        return Some(Line::Question { text: t, visible: true });
    }
    if let Some(t) = after("PAM_ERROR_MSG ") {
        return Some(Line::Error(t));
    }
    if let Some(t) = after("PAM_TEXT_INFO ") {
        return Some(Line::Info(t));
    }
    if l.starts_with("SUCCESS") {
        return Some(Line::Succeeded);
    }
    if l.starts_with("FAILURE") {
        return Some(Line::Failure);
    }
    None
}

/// Removes the COMPLETE lines from the buffer and returns them; the rest (line in progress) stays in the buffer. A line
/// longer than `LINE_MAX` without an end is dropped (never a buffer without a cap).
pub fn lines_complete(buffer: &mut Vec<u8>) -> Vec<String> {
    let mut v = Vec::new();
    while let Some(i) = buffer.iter().position(|&c| c == b'\n') {
        let l: Vec<u8> = buffer.drain(..=i).collect();
        v.push(String::from_utf8_lossy(&l[..l.len() - 1]).into_owned());
    }
    if buffer.len() > LINE_MAX {
        buffer.clear();
    }
    v
}

/// Account that authenticates, among the uids offered by polkit: ME if I am there (administrator or « self »),
/// otherwise the first offered (root when no user is an administrator). None ⇒ `None`.
pub fn choose_count(proposed: &[u32], me: u32) -> Option<u32> {
    if proposed.contains(&me) { Some(me) } else { proposed.first().copied() }
}

/// Field label: PAM's question translated when we know it (« Password: »), otherwise as is without its
/// deux-points final.
pub fn label_question(q: &str) -> String {
    let t = q.trim().trim_end_matches(':').trim();
    match t.to_lowercase().as_str() {
        "password" | "mot de passe" | "" => tr!("Password").into(),
        _ => t.into(),
    }
}

/// PAM message in the session's language when we know it (the rest is shown as is).
pub fn phrase_pam(m: &str) -> String {
    match m.trim().trim_end_matches('.').to_lowercase().as_str() {
        "authentication failure" => tr!("Incorrect password.").into(),
        _ => m.trim().into(),
    }
}

/// What to do with the graphical session read from login1 (`User.Display`), knowing the one the agent is
/// registered for. 🛑 coquille.service is NOT bound to the session: it survives its restart (same pid, measured on 01/12) and
/// would stay registered for the OLD one ⇒ « InteractiveAuthorizationRequired », no window (route 38 red).
#[derive(Debug, PartialEq, Eq)]
pub enum Registration<'a> {
    /// Same session (or none read): nothing to do.
    Keep,
    /// First registration.
    Register,
    /// Session changed: unregister the old one (error ignored: polkitd may have forgotten it already), register the new one.
    Replace(&'a str),
}

pub fn registration<'a>(registered: Option<&'a str>, read: &str) -> Registration<'a> {
    match registered {
        _ if read.is_empty() => Registration::Keep,
        Some(s) if s == read => Registration::Keep,
        Some(s) => Registration::Replace(s),
        None => Registration::Register,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The session's language is announced (never a fixed French): English ⇒ "C" (untranslated message).
    #[test]
    fn announced_language_follows_the_session() {
        assert_eq!(language_announced(""), "C");
        assert_eq!(language_announced("fr"), "fr");
        assert_eq!(language_announced("pt_BR"), "pt_BR");
    }

    #[test]
    fn restarted_session_replaces_the_registration() {
        assert_eq!(registration(None, "2"), Registration::Register);
        assert_eq!(registration(Some("2"), "2"), Registration::Keep);
        assert_eq!(registration(Some("2"), "5"), Registration::Replace("2"));
        assert_eq!(registration(Some("2"), ""), Registration::Keep, "no session read: the registration stays");
        assert_eq!(registration(None, ""), Registration::Keep);
    }

    #[test]
    fn pkexec_command_read_from_cmdline() {
        assert_eq!(command_pkexec(b"pkexec\0touch\0/tmp/x\0").as_deref(), Some("touch /tmp/x"));
        assert_eq!(command_pkexec(b"/usr/bin/pkexec\0true\0").as_deref(), Some("true"));
        assert_eq!(command_pkexec(b"pkexec\0"), None);
        assert_eq!(command_pkexec(b"sh\0-c\0pkexec true\0"), None);
        assert_eq!(command_pkexec(b""), None);
        assert_eq!(command_pkexec(&[b"pkexec\0".as_slice(), &[b'a'; 500]].concat()).map(|c| c.chars().count()), Some(200));
    }

    #[test]
    fn pkexec_message_translated_others_unchanged() {
        let m = message_a_show(ACTION_PKEXEC, "Authentication is needed to run `/usr/bin/true' as the super user", Some("/usr/bin/true"));
        assert_eq!(m, "An application asks to run as administrator: /usr/bin/true");
        assert!(!message_a_show(ACTION_PKEXEC, "Authentication is needed", None).contains("Authentication"));
        assert_eq!(message_a_show("org.freedesktop.locale1.set-locale", "Authentification requise", Some("x")), "Authentification requise");
    }

    #[test]
    fn lines_of_helper() {
        assert_eq!(read_line("PAM_PROMPT_ECHO_OFF Password: "), Some(Line::Question { text: "Password: ".into(), visible: false }));
        assert_eq!(read_line("PAM_PROMPT_ECHO_ON Nom :"), Some(Line::Question { text: "Nom :".into(), visible: true }));
        assert_eq!(read_line("PAM_ERROR_MSG Authentication failure"), Some(Line::Error("Authentication failure".into())));
        assert_eq!(read_line("PAM_TEXT_INFO Glissez le doigt"), Some(Line::Info("Glissez le doigt".into())));
        assert_eq!(read_line("SUCCESS"), Some(Line::Succeeded));
        assert_eq!(read_line("FAILURE\n"), Some(Line::Failure));
        assert_eq!(read_line("BAVARDAGE"), None);
    }

    #[test]
    fn inverse_of_g_strescape() {
        assert_eq!(decompress(r#"a\nb\t\"c\"\\"#), "a\nb\t\"c\"\\");
        // g_strescape writes non-ASCII bytes in octal: « é » = \303\251.
        assert_eq!(decompress(r"Mot de passe pour zo\303\251 :"), "Mot de passe pour zoé :");
        assert_eq!(decompress(r"\101\0"), "A\0");
        assert_eq!(decompress("fin\\"), "fin\\", "final backslash kept");
        assert_eq!(decompress(r"\q"), "q");
    }

    #[test]
    fn split_lines_and_bounded_buffer() {
        let mut t = b"PAM_PROMPT_ECHO_OFF Pass".to_vec();
        assert!(lines_complete(&mut t).is_empty());
        t.extend_from_slice(b"word: \nSUCC");
        assert_eq!(lines_complete(&mut t), ["PAM_PROMPT_ECHO_OFF Password: "]);
        t.extend_from_slice(b"ESS\n");
        assert_eq!(lines_complete(&mut t), ["SUCCESS"]);
        assert!(t.is_empty());
        let mut long = vec![b'x'; LINE_MAX + 1];
        assert!(lines_complete(&mut long).is_empty());
        assert!(long.is_empty(), "line without an end beyond the cap: dropped");
    }

    #[test]
    fn count_chosen() {
        assert_eq!(choose_count(&[0, 1000], 1000), Some(1000), "moi d'abord");
        assert_eq!(choose_count(&[1001, 0], 1000), Some(1001));
        assert_eq!(choose_count(&[], 1000), None);
    }

    #[test]
    fn texts_en_french() {
        assert_eq!(label_question("Password: "), "Password");
        assert_eq!(label_question("Code PIN :"), "Code PIN");
        assert_eq!(phrase_pam("Authentication failure"), "Incorrect password.");
        assert_eq!(phrase_pam("Compte expiré"), "Compte expiré");
    }
}
