//! greetd's protocol (PURE, tested): greetd-ipc(7) of the official greetd 0.10.3 package, read on 30/11/2026.
//! UNIX socket `$GREETD_SOCK`; each message = 32-bit length in NATIVE ORDER + UTF-8 JSON.
//! Requests: `create_session {username}`, `post_auth_message_response {response?}`, `start_session {cmd, env}`,
//! `cancel_session`. Answers: `success`, `error {error_type, description}`, `auth_message {auth_message_type
//! (visible|secret|info|error), auth_message}`.
//! 🛑 The password is NEVER logged; the buffer that carries it is zeroed by the piece after sending.

use crate::json::{Json, escape};

#[derive(Clone, Debug, PartialEq)]
pub enum Request {
    Create(String),
    Answer(Option<String>),
    Start(Vec<String>),
    Cancel,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Question {
    Visible,
    Secret,
    Info,
    Error,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Reply {
    Success,
    /// `auth_error` = password refused; `error` = other failure.
    Error { refusal: bool, description: String },
    Question(Question, String),
}

fn list(v: &[String]) -> String {
    let e: Vec<String> = v.iter().map(|s| format!("\"{}\"", escape(s))).collect();
    format!("[{}]", e.join(","))
}

/// Whole frame (native length + JSON).
pub fn frame(r: &Request) -> Vec<u8> {
    let json = match r {
        Request::Create(u) => format!("{{\"type\":\"create_session\",\"username\":\"{}\"}}", escape(u)),
        Request::Answer(Some(t)) => format!("{{\"type\":\"post_auth_message_response\",\"response\":\"{}\"}}", escape(t)),
        Request::Answer(None) => "{\"type\":\"post_auth_message_response\"}".into(),
        Request::Start(cmd) => format!("{{\"type\":\"start_session\",\"cmd\":{},\"env\":[]}}", list(cmd)),
        Request::Cancel => "{\"type\":\"cancel_session\"}".into(),
    };
    let mut o = (json.len() as u32).to_ne_bytes().to_vec();
    o.extend_from_slice(json.as_bytes());
    o
}

/// Takes the first COMPLETE answer out of the buffer (otherwise `None`, the buffer waits for the rest).
pub fn extract(buffer: &mut Vec<u8>) -> Option<Result<Reply, String>> {
    let n = u32::from_ne_bytes(buffer.get(..4)?.try_into().ok()?) as usize;
    if buffer.len() < 4 + n {
        return None;
    }
    let body: Vec<u8> = buffer.drain(..4 + n).skip(4).collect();
    Some(read(&String::from_utf8_lossy(&body)))
}

pub fn read(json: &str) -> Result<Reply, String> {
    let v = Json::read(json).map_err(|e| format!("greetd reply unreadable: {e}"))?;
    let t = |c: &str| v.field(c).and_then(Json::text).unwrap_or_default().to_string();
    match t("type").as_str() {
        "success" => Ok(Reply::Success),
        "error" => Ok(Reply::Error { refusal: t("error_type") == "auth_error", description: t("description") }),
        "auth_message" => {
            let q = match t("auth_message_type").as_str() {
                "visible" => Question::Visible,
                "secret" => Question::Secret,
                "info" => Question::Info,
                _ => Question::Error,
            };
            Ok(Reply::Question(q, t("auth_message")))
        }
        other => Err(format!("unknown greetd reply '{other}'")),
    }
}

/// Session command: `Exec=` of the first `.desktop` of `/usr/share/wayland-sessions` (Hyprland first), words
/// split on spaces (Desktop Entry spec, `%` fields removed). Nothing hard-coded: the installed session decides.
/// 🛑 A session whose program is ABSENT (`TryExec`, or the first word of `Exec`, not found by `exists`) is SKIPPED:
/// 11/12/2026, real PC: Hyprland's package ships `hyprland-uwsm.desktop` while uwsm is only an optional
/// dependency, so the greeter started `uwsm` (missing), the session died in 150 ms and the greeter came back.
/// 🛑 BACKUP (13/12/2026): `backup` = the last desktop died before its shell (`previous_died`) ⇒ Hyprland's sessions
/// are skipped so the user gets a working desktop (Plasma) instead of a login loop; no other session ⇒ Hyprland
/// anyway (better than nothing).
pub fn session(files: &[(String, String)], exists: &dyn Fn(&str) -> bool, backup: bool) -> Option<Vec<String>> {
    let hyprland = |name: &str| name.to_lowercase().contains("hyprland");
    if backup {
        let others: Vec<(String, String)> = files.iter().filter(|(n, _)| !hyprland(n)).cloned().collect();
        if let Some(s) = session(&others, exists, false) {
            return Some(s);
        }
    }
    let mut f: Vec<&(String, String)> = files.iter().collect();
    f.sort_by_key(|(name, _)| (!name.to_lowercase().contains("hyprland"), name.clone()));
    f.into_iter().find_map(|(_, t)| {
        let key = |k: &str| t.lines().find_map(|l| l.trim().strip_prefix(k).map(str::trim));
        if key("TryExec=").is_some_and(|p| !exists(p)) {
            return None;
        }
        let words: Vec<String> = key("Exec=")?.split_whitespace().filter(|m| !m.starts_with('%')).map(String::from).collect();
        words.first().is_some_and(|p| exists(p)).then_some(words)
    })
}

/// Did the previous desktop session die before its shell? The greeter wrote ATTEMPT just before starting it, the
/// shell's `coquille sante` writes REACHED (share::session_marks): ATTEMPT newer, or REACHED absent ⇒ died. No
/// ATTEMPT (first login of this boot) ⇒ no. PURE.
pub fn previous_died(attempt: Option<std::time::SystemTime>, reached: Option<std::time::SystemTime>) -> bool {
    match (attempt, reached) {
        (Some(a), Some(r)) => a > r,
        (Some(_), None) => true,
        (None, _) => false,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn backup_session_after_a_desktop_that_died() {
        use std::time::{Duration, SystemTime};
        let t = SystemTime::UNIX_EPOCH + Duration::from_secs(1000);
        let later = t + Duration::from_secs(5);
        assert!(!previous_died(None, None), "first login of the boot");
        assert!(previous_died(Some(t), None), "started, never reached its shell");
        assert!(previous_died(Some(later), Some(t)), "reached once, then a new attempt died");
        assert!(!previous_died(Some(t), Some(later)), "reached its shell: healthy, then logged out");
        let f = vec![
            ("hyprland.desktop".to_string(), "[Desktop Entry]\nExec=Hyprland\n".to_string()),
            ("plasma.desktop".to_string(), "[Desktop Entry]\nExec=startplasma-wayland\n".to_string()),
        ];
        let all = |_: &str| true;
        assert_eq!(session(&f, &all, false), Some(vec!["Hyprland".to_string()]));
        assert_eq!(session(&f, &all, true), Some(vec!["startplasma-wayland".to_string()]), "backup: Plasma");
        let only_hyprland = |p: &str| p == "Hyprland";
        assert_eq!(session(&f, &only_hyprland, true), Some(vec!["Hyprland".to_string()]), "no backup installed: Hyprland anyway");
    }

    #[test]
    fn frames_of_manual() {
        // Example from the manual: 0x2c bytes then {"type": "create_session", ...} (here without spaces: same JSON).
        let t = frame(&Request::Create("me".into()));
        let n = u32::from_ne_bytes(t[..4].try_into().unwrap()) as usize;
        assert_eq!(n, t.len() - 4);
        assert_eq!(&t[4..], br#"{"type":"create_session","username":"me"}"#);
        let d = frame(&Request::Start(vec!["start-hyprland".into()]));
        assert!(String::from_utf8_lossy(&d[4..]).contains(r#""cmd":["start-hyprland"],"env":[]"#));
        assert!(String::from_utf8_lossy(&frame(&Request::Answer(Some("a\"b".into())))[4..]).contains(r#""response":"a\"b""#));
    }

    #[test]
    fn replies_read_in_chunks() {
        let json = br#"{"type":"auth_message","auth_message_type":"secret","auth_message":"Password: "}"#;
        let mut buffer = (json.len() as u32).to_ne_bytes().to_vec();
        buffer.extend_from_slice(&json[..10]);
        assert_eq!(extract(&mut buffer), None, "incomplete frame: we wait");
        buffer.extend_from_slice(&json[10..]);
        assert_eq!(extract(&mut buffer), Some(Ok(Reply::Question(Question::Secret, "Password: ".into()))));
        assert!(buffer.is_empty());
        assert_eq!(read(r#"{"type":"error","error_type":"auth_error","description":"pam"}"#), Ok(Reply::Error { refusal: true, description: "pam".into() }));
        assert_eq!(read(r#"{"type":"success"}"#), Ok(Reply::Success));
        assert!(read(r#"{"type":"bizarre"}"#).is_err());
    }

    #[test]
    fn session_installed() {
        let f = vec![
            ("plasma.desktop".to_string(), "[Desktop Entry]\nExec=startplasma-wayland\n".to_string()),
            ("hyprland.desktop".to_string(), "[Desktop Entry]\nName=Hyprland\nExec=start-hyprland %U\n".to_string()),
        ];
        let all = |_: &str| true;
        assert_eq!(session(&f, &all, false), Some(vec!["start-hyprland".to_string()]));
        assert_eq!(session(&[], &all, false), None);
    }

    /// Our session (Hyprland back by itself after a crash) is the one the welcome screen opens, ahead of the two that
    /// Hyprland's package ships; without its script the plain one still opens.
    #[test]
    fn the_session_that_survives_a_crash_is_chosen_first() {
        let f = vec![
            ("hyprland.desktop".to_string(), "[Desktop Entry]\nExec=/usr/bin/start-hyprland\n".to_string()),
            ("hyprland-uwsm.desktop".to_string(), "[Desktop Entry]\nExec=uwsm start hyprland.desktop\n".to_string()),
            ("hyprland-coquille.desktop".to_string(), include_str!("../../hyprland-coquille.desktop").to_string()),
        ];
        let script = "/usr/lib/coquille/hyprland-lancer.sh";
        let ours = vec!["/usr/bin/start-hyprland".to_string(), "--path".to_string(), script.to_string()];
        assert_eq!(session(&f, &|_| true, false), Some(ours));
        let without = |p: &str| p != script && p != "uwsm";
        assert_eq!(session(&f, &without, false), Some(vec!["/usr/bin/start-hyprland".to_string()]));
    }

    #[test]
    fn session_with_absent_program_skipped() {
        // The real PC's sessions (11/12/2026): uwsm absent, sorted first ("-" before ".").
        let f = vec![
            ("hyprland-uwsm.desktop".to_string(), "[Desktop Entry]\nExec=uwsm start -e -D Hyprland hyprland.desktop\n".to_string()),
            ("hyprland.desktop".to_string(), "[Desktop Entry]\nExec=/usr/bin/start-hyprland\n".to_string()),
            ("plasma.desktop".to_string(), "[Desktop Entry]\nTryExec=startplasma-wayland\nExec=/usr/lib/run startplasma-wayland\n".to_string()),
        ];
        let present = |p: &str| p != "uwsm" && p != "startplasma-wayland";
        assert_eq!(session(&f, &present, false), Some(vec!["/usr/bin/start-hyprland".to_string()]));
        let only_plasma_tryexec_missing = |p: &str| p == "/usr/lib/run";
        assert_eq!(session(&f, &only_plasma_tryexec_missing, false), None, "TryExec absent: skipped even if Exec exists");
        assert_eq!(session(&f, &|_| true, false), Some(vec!["uwsm".into(), "start".into(), "-e".into(), "-D".into(), "Hyprland".into(), "hyprland.desktop".into()]));
    }
}
