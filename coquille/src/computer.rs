//! CLIENT `coquille ordi` (29/11/2026): use the WHOLE machine by the NAME of the elements, through the AT-SPI
//! accessibility standard (coquille, GTK, Qt, Firefox). Tool of the AI AND of the tests (tests/vm/commun.sh `cliquer_nom`).
//!   coquille ordi ou <scope> <name>       its box in its window: x y width height
//!   coquille ordi liste [scope]            tree (application › window › element): role « name »
//!   coquille ordi activer <scope> <name>   activates the 1st element named <name> under <scope> (application or
//!                                          window name) by `Action.DoAction(0)`: NO mouse moved.
//!   coquille ordi taper <scope> <name> <text>  REPLACES the text of the 1st field named <name> (AT-SPI
//!                                          `EditableText.SetTextContents`): NO keyboard touched (30/11/2026).
//!   coquille ordi voir <window> <file.png>  image of ONE window (class or exact title; the most recent) by
//!                                          `grim -T <stableId>` (ext-image-copy-capture protocol): nothing is brought
//!                                          to the front, the user's desktop does not move (30/11/2026).
//!   coquille ordi mcp                      the same door as an MCP SERVER on stdio (tools `computer_list`,
//!                                          `computer_activate`; pure protocol in `computer_mcp.rs`): any harness.
//! Codes: 0 done, 1 not found or refused, 2 usage or accessibility bus absent.
//! SEPARATE process: the only place where a blocking D-Bus call is allowed (`BusConnection::call_blocking`, bounded to `DELAY_MS`).
//! Bounded walk: `NODES_MAX` objects, `DEPTH_MAX` levels (a list of 10,000 files freezes nothing).

use coquille_foundation::bus::names::{A11Y_BUS, A11Y_BUS_PATH, COQUILLE, PROPERTIES, SETTINGS_PATH};
use coquille_foundation::atspi::{ACCESSIBLE, ACTION, ROOT, REGISTRY, TEXT_EDITABLE};
use coquille_foundation::bus::dbus::BusConnection;
use coquille_foundation::bus::{Message, WhichBus, Value};

const DELAY_MS: i32 = 2000;
const NODES_MAX: usize = 20_000;
const DEPTH_MAX: usize = 64;

type Node = (String, String);

pub fn main(args: &[String]) -> i32 {
    let r = match (args.first().map(String::as_str), args.len()) {
        (Some("liste"), 1 | 2) => bus().map(|c| {
            print!("{}", list(&c, args.get(1).map(String::as_str)));
            0
        }),
        (Some("taper"), 4) => bus().map(|c| match type_text(&c, &args[1], &args[2], &args[3]) {
            Ok(_) => 0,
            Err(e) => {
                eprintln!("ordi: {e}");
                1
            }
        }),
        (Some("activer"), 3) => bus().map(|c| match activate(&c, &args[1], &args[2]) {
            Ok(_) => 0,
            Err(e) => {
                eprintln!("ordi: {e}");
                1
            }
        }),
        (Some("ou"), 3) => bus().map(|c| match place(&c, &args[1], &args[2]) {
            Some((x, y, l, h)) => {
                println!("{x} {y} {l} {h}");
                0
            }
            None => 1,
        }),
        (Some("voir"), 3) => match see(&args[1], std::path::Path::new(&args[2])) {
            Ok(t) => {
                println!("{t}");
                Ok(0)
            }
            Err(e) => {
                eprintln!("ordi: {e}");
                Ok(1)
            }
        },
        (Some("mcp"), 1) => return mcp(),
        _ => {
            eprintln!("usage: coquille ordi liste [scope] | coquille ordi activer <scope> <name> | coquille ordi ou <scope> <name> | coquille ordi taper <scope> <name> <text> | coquille ordi voir <window> <file.png> | coquille ordi mcp");
            return 2;
        }
    };
    r.unwrap_or_else(|e| {
        eprintln!("ordi: {e}");
        2
    })
}

/// MCP server on stdio (`computer_mcp.rs`, pure): one line read, one answer written, until the end of the input. The
/// accessibility bus opens at the FIRST tool called (initialisation answers even without it) and serves afterwards.
fn mcp() -> i32 {
    use std::io::{BufRead, Write};
    let mut bus_open: Option<BusConnection> = None;
    let mut execute = |o: crate::computer_mcp::Tool| -> Result<crate::computer_mcp::Render, String> {
        // Settings by key go to the coquille on the SESSION bus, never through the accessibility bus.
        match &o {
            crate::computer_mcp::Tool::SettingList => return setting(&["liste"]).map(Into::into),
            crate::computer_mcp::Tool::SettingAll => return setting(&["tout"]).map(Into::into),
            crate::computer_mcp::Tool::SettingGet { key } => return setting(&["lire", key]).map(Into::into),
            crate::computer_mcp::Tool::SettingSet { key, value } => return setting(&["regler", key, value]).map(Into::into),
            _ => {}
        }
        // Seeing does not need the accessibility bus: image written in a TRANSIENT file, read then erased.
        if let crate::computer_mcp::Tool::See { window } = &o {
            let f = std::env::temp_dir().join(format!("coquille-ordi-voir-{}.png", std::process::id()));
            let r = see(window, &f).and_then(|legend| std::fs::read(&f).map(|png| crate::computer_mcp::Render::Image { png, legend }).map_err(|e| e.to_string()));
            let _ = std::fs::remove_file(&f);
            return r;
        }
        if bus_open.is_none() {
            bus_open = Some(bus()?);
        }
        let c = bus_open.as_ref().ok_or("accessibility bus missing")?;
        match o {
            crate::computer_mcp::Tool::List { scope } => Ok(list(c, scope.as_deref()).into()),
            crate::computer_mcp::Tool::Activate { scope, name } => activate(c, &scope, &name).map(Into::into),
            crate::computer_mcp::Tool::TypeText { scope, name, text } => type_text(c, &scope, &name, &text).map(Into::into),
            crate::computer_mcp::Tool::See { .. } | crate::computer_mcp::Tool::SettingList | crate::computer_mcp::Tool::SettingAll | crate::computer_mcp::Tool::SettingGet { .. } | crate::computer_mcp::Tool::SettingSet { .. } => {
                Err("handled before the accessibility bus (code order changed?)".into())
            }
        }
    };
    let mut output = std::io::stdout().lock();
    for line in std::io::stdin().lock().lines() {
        let Ok(line) = line else { return 2 };
        if line.trim().is_empty() {
            continue;
        }
        if let Some(r) = crate::computer_mcp::answer(&line, env!("CARGO_PKG_VERSION"), &mut execute)
            && (writeln!(output, "{r}").is_err() || output.flush().is_err())
        {
            return 2;
        }
    }
    0
}

/// `coquille reglage [<key> [<value>]]` (goal step 5): every setting of the OS by its key, through the Settings piece
/// of the RUNNING coquille (D-Bus `fr.coquille.Reglages.Reglage(as) -> s`, session bus). The window stays closed.
/// Codes: 0 done, 1 refused (unknown key or value, system did not follow), 2 usage or coquille absent.
pub fn setting_main(args: &[String]) -> i32 {
    let a: Vec<&str> = args.iter().map(String::as_str).collect();
    let Some(words) = setting_words(&a) else {
        eprintln!("usage: coquille reglage [<key> [<value>]] | coquille reglage liste | coquille reglage lire <key>");
        return 2;
    };
    match setting(&words) {
        Ok(t) => {
            print!("{}", if t.ends_with('\n') { t } else { format!("{t}\n") });
            0
        }
        Err(e) => {
            eprintln!("reglage: {e}");
            if e.starts_with(NO_COQUILLE) { 2 } else { 1 }
        }
    }
}

/// The command's words ⇒ the words of the D-Bus request (`keys::request`). PURE. Nothing = every key WITH its value
/// (`tout`); one key = read it; key + value = set it; `liste` (keys, `?` for the values not read) and `lire <key>` kept
/// (⚠️ DO NOT REMOVE: shipped forms, scripts and route 73 call them). `None` = usage.
pub fn setting_words<'a>(a: &[&'a str]) -> Option<Vec<&'a str>> {
    match a {
        [] => Some(vec!["tout"]),
        ["liste"] => Some(vec!["liste"]),
        ["lire", k] => Some(vec!["lire", *k]),
        [k] if !matches!(*k, "lire" | "tout" | "regler") => Some(vec!["lire", *k]),
        [k, v] if !matches!(*k, "liste" | "lire" | "tout" | "regler") => Some(vec!["regler", *k, *v]),
        _ => None,
    }
}

const NO_COQUILLE: &str = "the coquille does not answer";

/// 🛑 Time declared (`distant`): a change waits for the system (NetworkManager, polkit, a service that starts), so
/// the bound is the session bus's own reply timeout order (25 s), never a guess sized to one measurement.
const SETTING_DELAY_MS: i32 = 25_000;

/// ONE call to the Settings piece; its text answer, or its named refusal.
fn setting(words: &[&str]) -> Result<String, String> {
    let s = BusConnection::open(WhichBus::Session).map_err(|e| format!("{NO_COQUILLE} (session bus: {e})"))?;
    let mut m = Message::call(COQUILLE, SETTINGS_PATH, "fr.coquille.Reglages", "Reglage")?;
    m.add(&[Value::Array("s".into(), words.iter().map(|w| Value::Str((*w).into())).collect())])?;
    let r = s.call_blocking(&m, SETTING_DELAY_MS).map_err(|e| if e.contains("ServiceUnknown") || e.contains("NameHasNoOwner") { format!("{NO_COQUILLE} ({e})") } else { e })?;
    r.arguments().first().and_then(Value::string).map(str::to_string).ok_or_else(|| "empty answer".to_string())
}

fn bus() -> Result<BusConnection, String> {
    let s = BusConnection::open(WhichBus::Session)?;
    let r = s.call_blocking(&Message::call(A11Y_BUS, A11Y_BUS_PATH, A11Y_BUS, "GetAddress")?, DELAY_MS)?;
    let a = r.arguments().first().and_then(Value::string).map(str::to_string).ok_or("accessibility bus address unreadable")?;
    BusConnection::open_address(&a)
}

fn call(c: &BusConnection, n: &Node, iface: &str, member: &str, args: &[Value]) -> Result<Vec<Value>, String> {
    let mut m = Message::call(&n.0, &n.1, iface, member)?;
    m.add(args)?;
    Ok(c.call_blocking(&m, DELAY_MS)?.arguments())
}

fn name(c: &BusConnection, n: &Node) -> String {
    call(c, n, PROPERTIES, "Get", &[Value::Str(ACCESSIBLE.into()), Value::Str("Name".into())])
        .ok()
        .and_then(|v| v.first().and_then(Value::string).map(str::to_string))
        .unwrap_or_default()
}

fn children(c: &BusConnection, n: &Node) -> Vec<Node> {
    let Ok(v) = call(c, n, ACCESSIBLE, "GetChildren", &[]) else { return Vec::new() };
    let Some(Value::Array(_, t)) = v.into_iter().next() else { return Vec::new() };
    t.into_iter()
        .filter_map(|e| match e {
            Value::Struct(p) => match (p.first().and_then(Value::string), p.get(1).and_then(Value::string)) {
                (Some(b), Some(o)) if !b.is_empty() && o != coquille_foundation::atspi::NULL => Some((b.to_string(), o.to_string())),
                _ => None,
            },
            _ => None,
        })
        .collect()
}

/// Depth-first walk from the registry; `visit(node, names of the ancestors + its own, depth)` returns
/// `true` to stop.
fn walk(c: &BusConnection, mut visit: impl FnMut(&Node, &[String], usize) -> bool) {
    let mut battery: Vec<(Node, Vec<String>, usize)> =
        children(c, &(REGISTRY.into(), ROOT.into())).into_iter().rev().map(|n| (n, Vec::new(), 0)).collect();
    let mut seen = 0;
    while let Some((n, mut path, p)) = battery.pop() {
        seen += 1;
        if seen > NODES_MAX {
            eprintln!("ordi: ceiling of {NODES_MAX} objects reached, walk stopped");
            return;
        }
        path.push(name(c, &n));
        if visit(&n, &path, p) {
            return;
        }
        if p < DEPTH_MAX {
            for e in children(c, &n).into_iter().rev() {
                battery.push((e, path.clone(), p + 1));
            }
        }
    }
}

/// Scope = application or window name of an ANCESTOR, case-insensitive (« Thunar » matches « thunar »).
fn inside(scope: Option<&str>, path: &[String]) -> bool {
    scope.is_none_or(|p| path.iter().any(|n| n.eq_ignore_ascii_case(p)))
}

/// The element at `path` bears the name `target`, under `scope`.
fn named(target: &str, scope: &str, path: &[String]) -> bool {
    path.split_last().is_some_and(|(name, above)| name == target && inside(Some(scope), above))
}

/// One line per element: role « name », indented by depth.
fn list(c: &BusConnection, scope: Option<&str>) -> String {
    let mut o = String::new();
    walk(c, |n, path, p| {
        if inside(scope, path) {
            let role = call(c, n, ACCESSIBLE, "GetRoleName", &[]).ok().and_then(|v| v.first().and_then(Value::string).map(str::to_string));
            o.push_str(&format!("{}{} « {} »\n", "  ".repeat(p), role.unwrap_or_default(), path.last().map(String::as_str).unwrap_or("")));
        }
        false
    });
    o
}

/// Activates the 1st element named `target` under `portee`; each intermediate refusal stays in the journal (stderr).
fn activate(c: &BusConnection, scope: &str, target: &str) -> Result<String, String> {
    act(c, scope, target, ACTION, "DoAction", &[Value::I32(0)]).map(|_| format!("'{target}' activated under '{scope}'"))
}

/// Box of the 1st element named `target` under `scope`, from the corner of its window (`Component.GetExtents`): where a
/// REAL mouse finds it (route 112, tests/vm/commun.sh `souris`).
fn place(c: &BusConnection, scope: &str, target: &str) -> Option<(i32, i32, i32, i32)> {
    let mut found = None;
    walk(c, |n, path, _| {
        if named(target, scope, path) {
            found = call(c, n, coquille_foundation::atspi::COMPONENT, "GetExtents", &[Value::U32(1)]).ok().and_then(|v| extents(&v));
        }
        found.is_some()
    });
    found
}

/// `(iiii)` answered by `GetExtents`; nothing shown (empty box) = nothing to aim at. PURE.
fn extents(v: &[Value]) -> Option<(i32, i32, i32, i32)> {
    let Some(Value::Struct(p)) = v.first() else { return None };
    match p[..] {
        [Value::I32(x), Value::I32(y), Value::I32(l), Value::I32(h)] if l > 0 && h > 0 => Some((x, y, l, h)),
        _ => None,
    }
}

/// Replaces the text of the 1st field named `target` under `portee` (a button of the same name refuses: interface absent).
fn type_text(c: &BusConnection, scope: &str, target: &str, text: &str) -> Result<String, String> {
    act(c, scope, target, TEXT_EDITABLE, "SetTextContents", &[Value::Str(text.into())])
        .map(|_| format!("'{target}' written under '{scope}'"))
}

/// Calls `iface.member(args)` on the 1st element named `target` under `portee` that answers true.
fn act(c: &BusConnection, scope: &str, target: &str, iface: &str, member: &str, args: &[Value]) -> Result<(), String> {
    let mut done = false;
    walk(c, |n, path, _| {
        if named(target, scope, path) {
            match call(c, n, iface, member, args) {
                Ok(v) if v.first() == Some(&Value::Boolean(true)) => {
                    done = true;
                    return true;
                }
                Ok(_) => eprintln!("ordi: « {target} » ({}) refused the action", n.1),
                Err(e) => eprintln!("ordi: « {target} » ({}): {e}", n.1),
            }
        }
        false
    });
    if done { Ok(()) } else { Err(format!("'{target}' not found or inactive under '{scope}'")) }
}

/// Cap of a rendered image: beyond, named refusal (a 5K screen in PNG fits in a few MiB).
pub const IMAGE_MAX: u64 = 16 * 1024 * 1024;

/// Targeted window: class (case ignored) or EXACT title, the most recent first (`clients` is sorted by recency).
/// PURE (tested). Identifier required in hexadecimal digits: nothing else enters grim's command line.
pub fn window_targeted(clients: &[coquille_foundation::bus::hypr::Client], f: &str) -> Result<String, String> {
    let c = clients
        .iter()
        .find(|c| c.class.eq_ignore_ascii_case(f) || c.title == f)
        .ok_or_else(|| format!("no window '{f}' (class or exact title)"))?;
    if c.stable.is_empty() || c.stable.len() > 16 || !c.stable.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err(format!("window '{f}' without a readable capture identifier ('{}')", c.stable));
    }
    Ok(c.stable.clone())
}

/// Image of a window into `fichier` (PNG); returns « width × height » read in the header of the written PNG.
fn see(f: &str, file: &std::path::Path) -> Result<String, String> {
    use coquille_foundation::bus::hypr;
    let clients = hypr::windows().ok_or("Hyprland unreachable or windows unreadable (HYPRLAND_INSTANCE_SIGNATURE?)")?;
    let id = window_targeted(&clients, f)?;
    let s = coquille_foundation::launching::signals_renders(&mut std::process::Command::new("grim")).arg("-T").arg(&id).arg(file).output().map_err(|e| format!("grim: {e}"))?;
    if !s.status.success() {
        // The STATUS always said (30/11: empty « grim : » at the bench, unreadable cause: code or signal was missing).
        return Err(format!("grim ({}): {}", s.status, String::from_utf8_lossy(&s.stderr).trim()));
    }
    let size = std::fs::metadata(file).map_err(|e| format!("{} : {e}", file.display()))?.len();
    if size > IMAGE_MAX {
        let _ = std::fs::remove_file(file);
        return Err(format!("image of {size} bytes, ceiling {IMAGE_MAX}"));
    }
    let o = std::fs::read(file).map_err(|e| format!("{} : {e}", file.display()))?;
    let (l, h) = coquille_foundation::encoding::size_png(&o).ok_or("grim did not write a PNG")?;
    Ok(format!("'{f}' seen: {l} × {h}, {}", file.display()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn window_targeted_by_class_or_title_and_safe_id() {
        use coquille_foundation::bus::hypr::Client;
        let c = |class: &str, title: &str, stable: &str| Client { address: "1".into(), class: class.into(), title: title.into(), desktop: "1".into(), recency: 0, stable: stable.into(), ..Default::default() };
        let v = [c("foot", "arch@vm", "18000002"), c("thunar", "Images - Thunar", "18000003"), c("Firefox", "x", "18000004; rm")];
        assert_eq!(super::window_targeted(&v, "Foot"), Ok("18000002".into()));
        assert_eq!(super::window_targeted(&v, "Images - Thunar"), Ok("18000003".into()));
        assert!(super::window_targeted(&v, "images - thunar").is_err(), "title: EXACT equality");
        assert!(super::window_targeted(&v, "firefox").unwrap_err().contains("identifier"), "nothing but hexadecimal goes to grim");
        assert!(super::window_targeted(&v, "absente").is_err());
    }

    #[test]
    fn a_place_is_a_box_that_is_shown() {
        let b = |l, h| vec![Value::Struct(vec![Value::I32(4), Value::I32(-2), Value::I32(l), Value::I32(h)])];
        assert_eq!(extents(&b(30, 24)), Some((4, -2, 30, 24)));
        assert_eq!((extents(&b(0, 24)), extents(&b(30, 0)), extents(&[]), extents(&[Value::I32(1)])), (None, None, None, None));
    }

    #[test]
    fn scope_on_ancestors() {
        let c = ["coquille".to_string(), "coquille-reglages".to_string(), "Associer".to_string()];
        assert!(super::inside(Some("coquille-reglages"), &c));
        assert!(!super::inside(Some("Thunar"), &c));
        assert!(super::inside(Some("Coquille-Reglages"), &c));
        assert!(super::inside(None, &c));
    }

    /// `coquille reglage` without argument lists every key WITH its value; one word reads, two set; old forms kept.
    #[test]
    fn setting_words_of_the_command() {
        let w = |a: &[&'static str]| super::setting_words(a);
        assert_eq!(w(&[]), Some(vec!["tout"]));
        assert_eq!(w(&["tor"]), Some(vec!["lire", "tor"]));
        assert_eq!(w(&["tor", "on"]), Some(vec!["regler", "tor", "on"]));
        assert_eq!(w(&["liste"]), Some(vec!["liste"]));
        assert_eq!(w(&["lire", "vpn"]), Some(vec!["lire", "vpn"]));
        assert_eq!(w(&["lire"]), None);
        assert_eq!(w(&["liste", "x"]), None);
        assert_eq!(w(&["tor", "on", "x"]), None);
    }
}
