//! `coquille ordi mcp` (01/12/2026): the AT-SPI door of `coquille ordi` offered as an MCP SERVER, so that any AI of the
//! machine (Nekora first, any MCP harness next) uses the machine BY NAME, without taking the user's mouse or
//! keyboard. Specification read on 01/12 (modelcontextprotocol.io, revision 2025-11-25):
//!   - stdio transport: one JSON-RPC 2.0 message per line, NEVER a newline inside; stdout = messages ONLY,
//!     journal on stderr;
//!   - `initialize`: we return the requested version if we know it, otherwise the most recent; `tools` capability only;
//!   - `tools/list`, `tools/call` (result `content` text + `isError`), `ping`; a notification has no answer.
//! This module is PURE (no bus, no I/O): `computer.rs` reads stdin, hands it each line and runs the tools.
//! 🛑 No MCP nor JSON library more: the core's `crate::json` (fleet rule: a feature adds no
//!    library). 🛑 A tool that fails = `isError: true` (the AI reads why), never a JSON-RPC error.

use coquille_foundation::json::{Json, escape};

/// Known versions, the most recent first.
pub const VERSIONS: [&str; 3] = ["2025-11-25", "2025-06-18", "2025-03-26"];

/// What the AI asks: the list of elements, the activation of an element or the writing of a field, by its name.
#[derive(Debug, PartialEq, Eq)]
pub enum Tool {
    List { scope: Option<String> },
    Activate { scope: String, name: String },
    TypeText { scope: String, name: String, text: String },
    See { window: String },
    /// Settings by key (goal step 5): the same door as `coquille reglage` (D-Bus `fr.coquille.Reglages`).
    SettingList,
    /// Every key WITH its value (`ordi_reglage` without key = `coquille reglage` without argument, request `tout`).
    SettingAll,
    SettingGet { key: String },
    SettingSet { key: String, value: String },
}

/// What the tool gives back to the AI: text, or a PNG image (MCP `image` content, base64) with its caption.
#[derive(Debug, PartialEq, Eq)]
pub enum Render {
    Text(String),
    Image { png: Vec<u8>, legend: String },
}

impl From<String> for Render {
    fn from(t: String) -> Render {
        Render::Text(t)
    }
}

const TOOLS: &str = concat!(
    r#"[{"name":"ordi_liste","title":"List what is on screen","#,
    r#""description":"Tree of the applications, windows and elements (buttons, switches, fields) through the AT-SPI accessibility standard: one line per element, role then name in quotes. Optional scope: name of an application or a window (case ignored), for example coquille-reglages.","#,
    r#""inputSchema":{"type":"object","properties":{"portee":{"type":"string","description":"Application or window to list (optional)."}}}},"#,
    r#"{"name":"ordi_activer","title":"Activate an element by its name","#,
    r#""description":"Activates (click without the mouse, AT-SPI action) the first element carrying EXACTLY this name under the given application or window. The user's mouse and keyboard do not move. Read the names with ordi_liste first.","#,
    r#""inputSchema":{"type":"object","properties":{"portee":{"type":"string","description":"Application or window (case ignored)."},"nom":{"type":"string","description":"Exact name of the element, as given by ordi_liste."}},"required":["portee","nom"]}},"#,
    r#"{"name":"ordi_taper","title":"Write into a field by its name","#,
    r#""description":"Replaces the text of the first field (role entry or password text) carrying EXACTLY this name under the given application or window (AT-SPI EditableText). The user's keyboard is not touched. Empty text = field emptied.","#,
    r#""inputSchema":{"type":"object","properties":{"portee":{"type":"string","description":"Application or window (case ignored)."},"nom":{"type":"string","description":"Exact name of the field, as given by ordi_liste."},"texte":{"type":"string","description":"New text of the field."}},"required":["portee","nom","texte"]}},"#,
    r#"{"name":"ordi_voir","title":"See a window","#,
    r#""description":"PNG image of ONE window (class or exact title, the most recent), even on another workspace: nothing is brought to the front, the user's screen does not change.","#,
    r#""inputSchema":{"type":"object","properties":{"fenetre":{"type":"string","description":"Class (case ignored, e.g. thunar, coquille-reglages) or exact title."}},"required":["fenetre"]}},"#,
    r#"{"name":"ordi_reglage","title":"Read or change a setting by its key","#,
    r#""description":"The same door as the command coquille reglage, the Settings window stays closed. Without cle: every setting, one line each: key, current value (? = not known), accepted values. With cle: its current value read from the system. With cle and valeur: the setting changed through the same action as a click in Settings, answered with the value read back once the system followed, or why it did not.","#,
    r#""inputSchema":{"type":"object","properties":{"cle":{"type":"string","description":"Key of the setting, e.g. light-mode, wallpaper-slideshow, tor, text-size, vpn:<name> (optional)."},"valeur":{"type":"string","description":"New value among the accepted ones, e.g. on, off, 1.25, 21:00 (optional, needs cle)."}}}},"#,
    r#"{"name":"settings_list","title":"List the OS settings","#,
    r#""description":"Every setting of the OS an agent can change without opening Settings: one line per setting, key, current value (? = not known yet), accepted values.","#,
    r#""inputSchema":{"type":"object","properties":{}}},"#,
    r#"{"name":"settings_get","title":"Read a setting","#,
    r#""description":"Current value of ONE setting, read from the system (key from settings_list).","#,
    r#""inputSchema":{"type":"object","properties":{"key":{"type":"string","description":"Key, e.g. wifi, tor, power-profile, time-zone."}},"required":["key"]}},"#,
    r#"{"name":"settings_set","title":"Change a setting","#,
    r#""description":"Gives ONE setting a value, through the same action as a click in Settings (the window stays closed). Answers the value read back once the system followed, or why it did not.","#,
    r#""inputSchema":{"type":"object","properties":{"key":{"type":"string","description":"Key from settings_list."},"value":{"type":"string","description":"Value among the accepted ones, e.g. on, off, balanced, Europe/Paris."}},"required":["key","value"]}}]"#
);

/// Reads the `tools/call` tool call (name + arguments); named refusal.
pub fn tool(params: Option<&Json>) -> Result<Tool, String> {
    let p = params.ok_or("parameters missing")?;
    let args = p.field("arguments");
    let text = |c: &str| args.and_then(|a| a.field(c)).and_then(Json::text).map(str::to_string);
    match p.field("name").and_then(Json::text) {
        Some("ordi_liste") => Ok(Tool::List { scope: text("portee").filter(|s| !s.is_empty()) }),
        Some("ordi_activer") => match (text("portee"), text("nom")) {
            (Some(scope), Some(name)) if !scope.is_empty() && !name.is_empty() => Ok(Tool::Activate { scope, name }),
            _ => Err("ordi_activer needs 'portee' and 'nom'".into()),
        },
        Some("ordi_taper") => match (text("portee"), text("nom"), text("texte")) {
            (Some(scope), Some(name), Some(text)) if !scope.is_empty() && !name.is_empty() => Ok(Tool::TypeText { scope, name, text }),
            _ => Err("ordi_taper needs 'portee', 'nom' and 'texte'".into()),
        },
        Some("ordi_voir") => match text("fenetre") {
            Some(window) if !window.is_empty() => Ok(Tool::See { window }),
            _ => Err("ordi_voir needs 'fenetre'".into()),
        },
        Some("ordi_reglage") => match (text("cle").filter(|s| !s.is_empty()), text("valeur").filter(|s| !s.is_empty())) {
            (None, None) => Ok(Tool::SettingAll),
            (Some(key), None) => Ok(Tool::SettingGet { key }),
            (Some(key), Some(value)) => Ok(Tool::SettingSet { key, value }),
            (None, Some(_)) => Err("ordi_reglage: 'valeur' needs 'cle'".into()),
        },
        Some("settings_list") => Ok(Tool::SettingList),
        Some("settings_get") => match text("key") {
            Some(key) if !key.is_empty() => Ok(Tool::SettingGet { key }),
            _ => Err("settings_get needs 'key'".into()),
        },
        Some("settings_set") => match (text("key"), text("value")) {
            (Some(key), Some(value)) if !key.is_empty() && !value.is_empty() => Ok(Tool::SettingSet { key, value }),
            _ => Err("settings_set needs 'key' and 'value'".into()),
        },
        Some(n) => Err(format!("unknown tool: {n}")),
        None => Err("tool name missing".into()),
    }
}

/// JSON-RPC id copied as is (number or text), `null` if unreadable.
fn id_json(id: Option<&Json>) -> String {
    match id {
        Some(Json::Number(n)) if n.fract() == 0.0 => format!("{}", *n as i64),
        Some(Json::Number(n)) => format!("{n}"),
        Some(Json::Text(t)) => format!("\"{}\"", escape(t)),
        _ => "null".into(),
    }
}

fn result(id: &str, r: &str) -> String {
    format!(r#"{{"jsonrpc":"2.0","id":{id},"result":{r}}}"#)
}

fn error(id: &str, code: i32, message: &str) -> String {
    format!(r#"{{"jsonrpc":"2.0","id":{id},"error":{{"code":{code},"message":"{}"}}}}"#, escape(message))
}

/// Answer to ONE received line; `None` for a notification (no answer due). `execute` does the real work
/// (AT-SPI in `computer.rs`, fake in the tests) and returns the text for the AI or the reason of the failure.
pub fn answer(line: &str, version: &str, execute: &mut dyn FnMut(Tool) -> Result<Render, String>) -> Option<String> {
    let m = match Json::read(line) {
        Ok(m) => m,
        Err(e) => return Some(error("null", -32700, &format!("unreadable message: {e}"))),
    };
    let id = m.field("id");
    let method = m.field("method").and_then(Json::text);
    let id = match (id, method) {
        (None, _) => return None,          // notification (`notifications/initialized`…): nothing to answer
        (Some(_), None) => return None,    // the client's answer to a request: we send none
        (Some(i), Some(_)) => id_json(Some(i)),
    };
    Some(match method.unwrap_or_default() {
        "initialize" => {
            let requested = m.field("params").and_then(|p| p.field("protocolVersion")).and_then(Json::text);
            let v = requested.filter(|d| VERSIONS.contains(d)).unwrap_or(VERSIONS[0]);
            result(&id, &format!(
                r#"{{"protocolVersion":"{v}","capabilities":{{"tools":{{}}}},"serverInfo":{{"name":"coquille-ordi","title":"Coquille: the computer by name","version":"{}"}},"instructions":"Read ordi_liste first, then activate an element by its exact name with ordi_activer, write into a field with ordi_taper, see a window with ordi_voir, read or change a setting by its key with ordi_reglage."}}"#,
                escape(version)
            ))
        }
        "ping" => result(&id, "{}"),
        "tools/list" => result(&id, &format!(r#"{{"tools":{TOOLS}}}"#)),
        "tools/call" => {
            let text = |t: &str| format!(r#"{{"type":"text","text":"{}"}}"#, escape(t));
            let (content, failure) = match tool(m.field("params")).and_then(|o| execute(o)) {
                Ok(Render::Text(t)) => (text(&t), false),
                Ok(Render::Image { png, legend }) => {
                    (format!(r#"{},{{"type":"image","data":"{}","mimeType":"image/png"}}"#, text(&legend), coquille_foundation::encoding::base64(&png)), false)
                }
                Err(e) => (text(&e), true),
            };
            result(&id, &format!(r#"{{"content":[{content}],"isError":{failure}}}"#))
        }
        other => error(&id, -32601, &format!("unknown method: {other}")),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn rep(l: &str) -> Option<Json> {
        let mut fake = |o: Tool| match o {
            Tool::List { scope } => Ok(format!("liste {}", scope.unwrap_or_default()).into()),
            Tool::Activate { name, .. } if name == "Absent" => Err("« Absent » not found".into()),
            Tool::Activate { scope, name } => Ok(format!("{name} activated in {scope}").into()),
            Tool::TypeText { name, text, .. } => Ok(format!("{name} = {text}").into()),
            Tool::See { window } => Ok(Render::Image { png: b"foo".to_vec(), legend: format!("{window} vue") }),
            Tool::SettingList => Ok("tor off".to_string().into()),
            Tool::SettingAll => Ok("tor off on|off".to_string().into()),
            Tool::SettingGet { key } => Ok(format!("{key} off").into()),
            Tool::SettingSet { key, value } => Ok(format!("{key} {value}").into()),
        };
        answer(l, "0.1.0", &mut fake).map(|r| {
            assert!(!r.contains('\n'), "a stdio message NEVER contains a newline: {r}");
            Json::read(&r).expect("valid JSON answer")
        })
    }

    #[test]
    fn initialization_and_negotiated_version() {
        let r = rep(r#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{}}}"#).unwrap();
        let res = r.field("result").unwrap();
        assert_eq!(res.field("protocolVersion").and_then(Json::text), Some("2025-06-18"));
        assert!(res.field("capabilities").and_then(|c| c.field("tools")).is_some());
        let r = rep(r#"{"jsonrpc":"2.0","id":2,"method":"initialize","params":{"protocolVersion":"2099-01-01"}}"#).unwrap();
        assert_eq!(r.field("result").and_then(|x| x.field("protocolVersion")).and_then(Json::text), Some(VERSIONS[0]));
    }

    #[test]
    fn notification_without_reply_and_id_copied() {
        assert_eq!(rep(r#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#), None);
        let r = rep(r#"{"jsonrpc":"2.0","id":"a\"b","method":"ping"}"#).unwrap();
        assert_eq!(r.field("id").and_then(Json::text), Some("a\"b"));
    }

    #[test]
    fn tools_listed_with_their_schema() {
        let r = rep(r#"{"jsonrpc":"2.0","id":3,"method":"tools/list"}"#).unwrap();
        let t = r.field("result").and_then(|x| x.field("tools")).unwrap().list();
        let names: Vec<_> = t.iter().filter_map(|o| o.field("name").and_then(Json::text)).collect();
        assert_eq!(names, ["ordi_liste", "ordi_activer", "ordi_taper", "ordi_voir", "ordi_reglage", "settings_list", "settings_get", "settings_set"]);
        assert!(t.iter().all(|o| o.field("inputSchema").and_then(|s| s.field("type")).and_then(Json::text) == Some("object")));
    }

    #[test]
    fn call_success_failure_and_refusal_as_is_error() {
        let call = |a: &str| rep(&format!(r#"{{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{a}}}"#)).unwrap();
        let read = |r: &Json| {
            let res = r.field("result").unwrap();
            let t = res.field("content").unwrap().list()[0].field("text").and_then(Json::text).unwrap().to_string();
            (t, res.field("isError").and_then(Json::boolean).unwrap())
        };
        assert_eq!(read(&call(r#"{"name":"ordi_activer","arguments":{"portee":"coquille-reglages","nom":"Wi-Fi"}}"#)), ("Wi-Fi activated in coquille-reglages".into(), false));
        assert_eq!(read(&call(r#"{"name":"ordi_activer","arguments":{"portee":"x","nom":"Absent"}}"#)).1, true);
        assert_eq!(read(&call(r#"{"name":"ordi_activer","arguments":{"portee":"x"}}"#)).1, true);
        assert_eq!(read(&call(r#"{"name":"rm","arguments":{}}"#)), ("unknown tool: rm".into(), true));
        assert_eq!(read(&call(r#"{"name":"ordi_liste","arguments":{}}"#)), ("liste ".into(), false));
        assert_eq!(read(&call(r#"{"name":"ordi_taper","arguments":{"portee":"coquille-lanceur","nom":"Recherche","texte":""}}"#)), ("Recherche = ".into(), false));
        assert_eq!(read(&call(r#"{"name":"ordi_taper","arguments":{"portee":"coquille-lanceur","nom":"Recherche"}}"#)).1, true);
        // Image: caption as text THEN the image (image type, base64, MIME type), never an error.
        let r = call(r#"{"name":"ordi_voir","arguments":{"fenetre":"thunar"}}"#);
        let c = r.field("result").unwrap().field("content").unwrap().list();
        assert_eq!(c[0].field("text").and_then(Json::text), Some("thunar vue"));
        assert_eq!(c[1].field("type").and_then(Json::text), Some("image"));
        assert_eq!(c[1].field("data").and_then(Json::text), Some("Zm9v"));
        assert_eq!(c[1].field("mimeType").and_then(Json::text), Some("image/png"));
        assert_eq!(read(&call(r#"{"name":"ordi_voir","arguments":{}}"#)).1, true);
    }

    #[test]
    fn unreadable_message_and_unknown_method() {
        let r = rep("not json").unwrap();
        assert_eq!(r.field("error").and_then(|e| e.field("code")).and_then(Json::integer), Some(-32700));
        let r = rep(r#"{"jsonrpc":"2.0","id":5,"method":"resources/list"}"#).unwrap();
        assert_eq!(r.field("error").and_then(|e| e.field("code")).and_then(Json::integer), Some(-32601));
    }

    #[test]
    fn settings_tools_read_and_refused() {
        let t = |a: &str| tool(Json::read(a).ok().as_ref());
        assert_eq!(t(r#"{"name":"settings_list"}"#), Ok(Tool::SettingList));
        assert_eq!(t(r#"{"name":"settings_get","arguments":{"key":"tor"}}"#), Ok(Tool::SettingGet { key: "tor".into() }));
        assert_eq!(
            t(r#"{"name":"settings_set","arguments":{"key":"wifi","value":"off"}}"#),
            Ok(Tool::SettingSet { key: "wifi".into(), value: "off".into() })
        );
        assert!(t(r#"{"name":"settings_get","arguments":{"key":""}}"#).is_err());
        assert!(t(r#"{"name":"settings_set","arguments":{"key":"wifi"}}"#).is_err());
        // ordi_reglage: no key = every key with its value; a key = read; key + value = set; a value alone refused.
        assert_eq!(t(r#"{"name":"ordi_reglage","arguments":{}}"#), Ok(Tool::SettingAll));
        assert_eq!(t(r#"{"name":"ordi_reglage"}"#), Ok(Tool::SettingAll));
        assert_eq!(t(r#"{"name":"ordi_reglage","arguments":{"cle":"tor"}}"#), Ok(Tool::SettingGet { key: "tor".into() }));
        assert_eq!(
            t(r#"{"name":"ordi_reglage","arguments":{"cle":"text-size","valeur":"1.25"}}"#),
            Ok(Tool::SettingSet { key: "text-size".into(), value: "1.25".into() })
        );
        assert_eq!(t(r#"{"name":"ordi_reglage","arguments":{"cle":"tor","valeur":""}}"#), Ok(Tool::SettingGet { key: "tor".into() }));
        assert!(t(r#"{"name":"ordi_reglage","arguments":{"valeur":"on"}}"#).is_err());
    }
}
