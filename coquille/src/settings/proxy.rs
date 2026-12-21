//! Settings > Private network > Proxy (OS gap 9/21): PURE model, without process or file.
//! Windows (Network and Internet > Proxy) and macOS (Network > Proxies): configuration script OR manual server, with
//! exceptions. Here both are EXCLUSIVE: GNOME's schema has only one mode (`none`, `manual`, `auto`).
//! 🛑 TWO audiences, two paths (official doc read on 04/12/2026):
//!    - GLib applications (GTK, Firefox): schema `org.gnome.system.proxy` (dconf), followed LIVE by glib-networking;
//!    - all the others (curl, git, Chromium and Electron outside GNOME): variables `http_proxy`… (`env`).
//!    A script (PAC) is NOT written in variables: script mode ⇒ EMPTY variables (declared, like Windows for curl).

use coquille_foundation::{tr, trf};
use crate::bus::hypr::{self, Lua};

pub const SCHEMA: &str = "org.gnome.system.proxy";
/// dconf folder of the schema (`path` of org.gnome.system.proxy.gschema.xml).
pub const PATH_DCONF: &str = "/system/proxy/";
/// Variables set for non-GLib applications. 🛑 Always the SIX, empty with the proxy off: an empty value erases (measured
/// on 04/12: `hl.env(x, "")` ⇒ `x=` seen by the next application; curl, Go, Python ignore an empty value).
pub const NAMES_ENV: [&str; 6] = ["http_proxy", "https_proxy", "no_proxy", "HTTP_PROXY", "HTTPS_PROXY", "NO_PROXY"];
/// Default exceptions of the schema (`ignore-hosts`).
pub const EXCEPTIONS_DEFAULT: [&str; 3] = ["localhost", "127.0.0.0/8", "::1"];
const MAX_EXCEPTIONS: usize = 64;
const MAX_URL: usize = 2048;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Mode {
    #[default]
    None,
    Manual,
    Script,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Proxy {
    pub mode: Mode,
    pub host: String,
    /// 0 = no port kept.
    pub port: u16,
    pub exceptions: Vec<String>,
    pub script: String,
}

impl Default for Proxy {
    fn default() -> Self {
        Proxy { mode: Mode::None, host: String::new(), port: 0, exceptions: EXCEPTIONS_DEFAULT.map(String::from).to_vec(), script: String::new() }
    }
}

/// GVariant value shown by `gsettings`: string between single or double quotes.
fn string(v: &str) -> String {
    let v = v.trim();
    let v = v.strip_prefix('\'').and_then(|s| s.strip_suffix('\'')).or_else(|| v.strip_prefix('"').and_then(|s| s.strip_suffix('"'))).unwrap_or(v);
    v.to_string()
}

fn list(v: &str) -> Vec<String> {
    let v = v.trim().trim_start_matches("@as").trim();
    let v = v.strip_prefix('[').and_then(|s| s.strip_suffix(']')).unwrap_or("");
    v.split(',').map(string).filter(|s| !s.is_empty()).collect()
}

/// State read in the output of `gsettings list-recursively org.gnome.system.proxy` (any order). Unknown mode
/// (value set by another tool) ⇒ `None` shown, nothing rewritten as long as the user touches nothing.
pub fn read(text: &str) -> Proxy {
    let mut p = Proxy { exceptions: Vec::new(), ..Proxy::default() };
    let (mut host_http, mut port_http) = (String::new(), 0u16);
    for line in text.lines() {
        let mut m = line.splitn(3, ' ');
        let (Some(schema), Some(key), Some(v)) = (m.next(), m.next(), m.next()) else { continue };
        match (schema, key) {
            (SCHEMA, "mode") => p.mode = match string(v).as_str() { "manual" => Mode::Manual, "auto" => Mode::Script, _ => Mode::None },
            (SCHEMA, "autoconfig-url") => p.script = string(v),
            (SCHEMA, "ignore-hosts") => p.exceptions = list(v),
            ("org.gnome.system.proxy.http", "host") => host_http = string(v),
            ("org.gnome.system.proxy.http", "port") => port_http = v.trim().parse().unwrap_or(0),
            _ => {}
        }
    }
    if !host_http.is_empty() {
        (p.host, p.port) = (host_http, port_http);
    }
    p
}

fn host_valid(h: &str) -> Result<String, String> {
    let h = h.trim();
    let h = h.strip_prefix("http://").unwrap_or(h).trim_end_matches('/');
    if h.is_empty() {
        return Err(tr!("enter the server address").into());
    }
    if h.len() > 253 || !h.chars().all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | '_' | ':' | '[' | ']')) {
        return Err(trf!("address “{}” invalid (letters, digits, dots and dashes only)", h));
    }
    Ok(h.to_string())
}

fn port_valid(p: &str) -> Result<u16, String> {
    match p.trim().parse::<u16>() {
        Ok(n) if n > 0 => Ok(n),
        _ => Err(trf!("port “{}” invalid (1 to 65535)", p.trim())),
    }
}

/// Typed exceptions (separated by commas, semicolons or spaces, like Windows).
pub fn exceptions_valid(t: &str) -> Result<Vec<String>, String> {
    let v: Vec<String> = t.split([',', ';', ' ']).map(str::trim).filter(|s| !s.is_empty()).map(String::from).collect();
    if v.len() > MAX_EXCEPTIONS {
        return Err(trf!("{} exceptions at most", MAX_EXCEPTIONS));
    }
    match v.iter().find(|e| e.len() > 253 || !e.chars().all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | '_' | ':' | '/' | '*' | '[' | ']'))) {
        Some(e) => Err(trf!("exception “{}” invalid", e)),
        None => Ok(v),
    }
}

fn script_valid(u: &str) -> Result<String, String> {
    let u = u.trim();
    if u.is_empty() {
        return Err(tr!("enter the script address").into());
    }
    if !(u.starts_with("http://") || u.starts_with("https://")) || u.len() > MAX_URL || u.chars().any(|c| c.is_whitespace() || matches!(c, '\'' | '"' | '\\')) {
        return Err(trf!("script address “{}” invalid (http:// or https://)", u));
    }
    Ok(u.to_string())
}

/// Toggle of a switch with the typed fields: same mode already active ⇒ off (fields KEPT, like Windows);
/// otherwise this mode, fields validated (named refusal, nothing applied).
pub fn toggle(current: &Proxy, target: Mode, host: &str, port: &str, exceptions: &str, script: &str) -> Result<Proxy, String> {
    let mut n = current.clone();
    if current.mode == target {
        n.mode = Mode::None;
        return Ok(n);
    }
    n.exceptions = exceptions_valid(exceptions)?;
    match target {
        Mode::Manual => (n.host, n.port) = (host_valid(host)?, port_valid(port)?),
        Mode::Script => n.script = script_valid(script)?,
        Mode::None => {}
    }
    n.mode = target;
    Ok(n)
}

/// GVariant string; 🛑 the values are VALIDATED before (no `'` nor `\` possible), the escaping stays for safety.
fn gv(s: &str) -> String {
    format!("'{}'", s.replace('\\', "\\\\").replace('\'', "\\'"))
}

/// Text for `dconf load /system/proxy/`: ALL the managed keys in one write (a single process, atomic).
pub fn dconf(p: &Proxy) -> String {
    let mode = match p.mode { Mode::None => "none", Mode::Manual => "manual", Mode::Script => "auto" };
    let ex = if p.exceptions.is_empty() { "@as []".to_string() } else { format!("[{}]", p.exceptions.iter().map(|e| gv(e)).collect::<Vec<_>>().join(", ")) };
    let (h, port) = (gv(&p.host), p.port);
    format!("[/]\nmode='{mode}'\nautoconfig-url={}\nignore-hosts={ex}\nuse-same-proxy=true\n\n[http]\nhost={h}\nport={port}\n\n[https]\nhost={h}\nport={port}\n", gv(&p.script))
}

/// Variables of non-GLib applications, in the order of `NAMES_ENV`. Only manual mode sets some (PAC not expressible).
pub fn env(p: &Proxy) -> Vec<(&'static str, String)> {
    let (url, except) = match p.mode {
        Mode::Manual => {
            let h = if p.host.contains(':') && !p.host.starts_with('[') { format!("[{}]", p.host) } else { p.host.clone() };
            (format!("http://{h}:{}/", p.port), p.exceptions.join(","))
        }
        _ => (String::new(), String::new()),
    };
    NAMES_ENV.iter().map(|n| (*n, if n.to_ascii_lowercase() == "no_proxy" { except.clone() } else { url.clone() })).collect()
}

/// Same environment for Hyprland (kept by the `set_hypr` door, read at startup, imported into systemd).
pub fn lua(p: &Proxy) -> Result<Lua, String> {
    let e = env(p);
    hypr::envs(&e.iter().map(|(k, v)| (*k, v.as_str())).collect::<Vec<_>>())
}

/// State sentence under the card's title.
pub fn state(p: &Proxy) -> String {
    match p.mode {
        Mode::None => tr!("No proxy: direct connections.").into(),
        Mode::Manual => trf!("Server {}:{}", p.host, p.port),
        Mode::Script => format!("Script {}", p.script),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// REAL output of `gsettings list-recursively org.gnome.system.proxy` (Arch, glib2, 04/12/2026), set by hand.
    const READ: &str = "org.gnome.system.proxy autoconfig-url 'http://wpad.maison/proxy.pac'\n\
org.gnome.system.proxy ignore-hosts ['localhost', '127.0.0.0/8', '*.local']\n\
org.gnome.system.proxy mode 'manual'\n\
org.gnome.system.proxy use-same-proxy true\n\
org.gnome.system.proxy.http host 'proxy.maison'\n\
org.gnome.system.proxy.http port 3128\n\
org.gnome.system.proxy.https host ''\n\
org.gnome.system.proxy.socks port 0\n";

    #[test]
    fn reads_gsettings_output() {
        let p = read(READ);
        assert_eq!(p, Proxy { mode: Mode::Manual, host: "proxy.maison".into(), port: 3128, exceptions: vec!["localhost".into(), "127.0.0.0/8".into(), "*.local".into()], script: "http://wpad.maison/proxy.pac".into() });
        // Schema default: port 8080 WITHOUT host = no server kept.
        let d = read("org.gnome.system.proxy mode 'none'\norg.gnome.system.proxy.http port 8080\norg.gnome.system.proxy ignore-hosts @as []\n");
        assert_eq!((d.mode, d.host.as_str(), d.port, d.exceptions.len()), (Mode::None, "", 0, 0));
        assert_eq!(read("org.gnome.system.proxy mode 'auto'\n").mode, Mode::Script);
    }

    #[test]
    fn exclusive_switches_and_kept_fields() {
        let p = toggle(&Proxy::default(), Mode::Manual, " http://proxy.maison/ ", "3128", "localhost, *.local;10.0.0.0/8", "").unwrap();
        assert_eq!((p.mode, p.host.as_str(), p.port), (Mode::Manual, "proxy.maison", 3128));
        assert_eq!(p.exceptions, ["localhost", "*.local", "10.0.0.0/8"]);
        // The other switch REPLACES (a single mode in the schema).
        let s = toggle(&p, Mode::Script, "", "", "localhost", "https://wpad/p.pac").unwrap();
        assert_eq!((s.mode, s.host.as_str(), s.script.as_str()), (Mode::Script, "proxy.maison", "https://wpad/p.pac"));
        // The same switch TURNS OFF and keeps the fields.
        let c = toggle(&s, Mode::Script, "x", "y", "!!", "z").unwrap();
        assert_eq!((c.mode, c.script.as_str()), (Mode::None, "https://wpad/p.pac"));
    }

    #[test]
    fn refusal_named() {
        let d = Proxy::default();
        for (h, port, ex, s, target, expected) in [
            ("", "3128", "", "", Mode::Manual, "enter the server address"),
            ("pro xy", "3128", "", "", Mode::Manual, "invalid"),
            ("a'b", "3128", "", "", Mode::Manual, "invalid"),
            ("proxy", "0", "", "", Mode::Manual, "port “0”"),
            ("proxy", "70000", "", "", Mode::Manual, "port “70000”"),
            ("proxy", "3128", "a\"b", "", Mode::Manual, "exception"),
            ("", "", "", "ftp://x/p.pac", Mode::Script, "script"),
            ("", "", "", "http://x/a b.pac", Mode::Script, "script"),
            ("", "", "", "", Mode::Script, "enter the script address"),
        ] {
            let e = toggle(&d, target, h, port, ex, s).unwrap_err();
            assert!(e.contains(expected), "{h:?} {port:?} {ex:?} {s:?} : {e}");
        }
        assert!(exceptions_valid(&"a,".repeat(MAX_EXCEPTIONS + 1)).is_err());
    }

    #[test]
    fn dconf_writes_every_key() {
        let p = Proxy { mode: Mode::Manual, host: "proxy.maison".into(), port: 3128, exceptions: vec!["localhost".into()], script: String::new() };
        assert_eq!(dconf(&p), "[/]\nmode='manual'\nautoconfig-url=''\nignore-hosts=['localhost']\nuse-same-proxy=true\n\n[http]\nhost='proxy.maison'\nport=3128\n\n[https]\nhost='proxy.maison'\nport=3128\n");
        let empty = Proxy { exceptions: vec![], ..Proxy::default() };
        assert!(dconf(&empty).contains("mode='none'\n") && dconf(&empty).contains("ignore-hosts=@as []\n"));
        assert_eq!(gv("a'b\\"), "'a\\'b\\\\'");
    }

    #[test]
    fn variables_only_in_manual() {
        let mut p = Proxy { mode: Mode::Manual, host: "proxy.maison".into(), port: 3128, exceptions: vec!["localhost".into(), "*.local".into()], script: "http://w/p.pac".into() };
        let e = env(&p);
        assert_eq!(e.iter().map(|(k, _)| *k).collect::<Vec<_>>(), NAMES_ENV);
        assert_eq!(e[0].1, "http://proxy.maison:3128/");
        assert_eq!((e[1].1.as_str(), e[2].1.as_str(), e[5].1.as_str()), ("http://proxy.maison:3128/", "localhost,*.local", "localhost,*.local"));
        p.host = "fd00::1".into();
        assert_eq!(env(&p)[0].1, "http://[fd00::1]:3128/");
        for m in [Mode::None, Mode::Script] {
            p.mode = m;
            assert!(env(&p).iter().all(|(_, v)| v.is_empty()), "{m:?} : variables vides");
        }
        p.mode = Mode::Manual;
        p.host = "proxy.maison".into();
        assert_eq!(lua(&p).unwrap().text().matches("hl.env(").count(), 6);
    }
}
