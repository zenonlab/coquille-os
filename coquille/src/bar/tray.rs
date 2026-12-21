//! Icon tray (Discord, Steam...): StatusNotifierItem (freedesktop/KDE) + com.canonical.dbusmenu menus.
//! Replaces waybar's `tray` module, which was both WATCHER (`org.kde.StatusNotifierWatcher`) and HOST.
//! The bar takes over both roles:
//! - Watcher: asks for the name `org.kde.StatusNotifierWatcher`; applications register with it
//!   (`RegisterStatusNotifierItem`); a name that disappears (`NameOwnerChanged`) unregisters its icons.
//!   Name already taken (waybar still there during the transition) ⇒ HOST ONLY mode: we read the list from the other.
//! - Host: `GetAll` of each icon, read again on its `New*` signals; left click `Activate`, middle
//!   `SecondaryActivate`, right = its dbusmenu menu (or `ContextMenu` if it has none); `ItemIsMenu` ⇒ menu on left click.
//! NO polling: everything arrives through received calls and signals. Models `Registry` and `NodeMenu` PURE and tested.

use std::collections::HashMap;

use crate::bus::values::{boolean, strings, integer_large, inputs, nu, bytes, text};
use crate::bus::dbus::{BusConnection, Genre, Message};
use crate::bus::Value;

pub const OBSERVER: &str = "org.kde.StatusNotifierWatcher";
const OBS_PATH: &str = "/StatusNotifierWatcher";
const ITEM: &str = "org.kde.StatusNotifierItem";
const ITEM_PATH: &str = "/StatusNotifierItem";
const MENU: &str = "com.canonical.dbusmenu";
const PROPS: &str = "org.freedesktop.DBus.Properties";
/// Size of the tray icons (waybar: `icon-size: 16`).
pub const SIZE: i32 = 16;

const INTROSPECTION: &str = r#"<!DOCTYPE node PUBLIC "-//freedesktop//DTD D-BUS Object Introspection 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/introspect.dtd">
<node><interface name="org.kde.StatusNotifierWatcher">
<method name="RegisterStatusNotifierItem"><arg name="service" type="s" direction="in"/></method>
<method name="RegisterStatusNotifierHost"><arg name="service" type="s" direction="in"/></method>
<property name="RegisteredStatusNotifierItems" type="as" access="read"/>
<property name="IsStatusNotifierHostRegistered" type="b" access="read"/>
<property name="ProtocolVersion" type="i" access="read"/>
<signal name="StatusNotifierItemRegistered"><arg type="s"/></signal>
<signal name="StatusNotifierItemUnregistered"><arg type="s"/></signal>
<signal name="StatusNotifierHostRegistered"/>
</interface></node>"#;

// ---------------------------------------------------------------- Registre (PUR)

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Item {
    /// Published identifier (`:1.42/org/ayatana/NotificationItem/steam` or `org.kde.StatusNotifierItem-12-1`).
    pub key: String,
    /// Destination of the calls (well-known or unique name).
    pub bus: String,
    pub path: String,
    /// Unique name (`:1.42`): the signals arrive with it.
    pub owner: String,
    pub id: String,
    pub title: String,
    pub status: String,
    pub icon: String,
    pub path_theme: String,
    pub pixmaps: Vec<(i32, i32, Vec<u8>)>,
    pub menu: String,
    pub is_menu: bool,
}

impl Item {
    pub fn visible(&self) -> bool {
        self.status != "Passive" // waybar: `show-passive-items` false by default
    }

    pub fn properties(&mut self, props: &[(&str, &Value)]) {
        for (k, v) in props {
            match *k {
                "Id" => self.id = text(v).unwrap_or_default().to_string(),
                "Title" => self.title = text(v).unwrap_or_default().to_string(),
                "Status" => self.status = text(v).unwrap_or_default().to_string(),
                "IconName" => self.icon = text(v).unwrap_or_default().to_string(),
                "IconThemePath" => self.path_theme = text(v).unwrap_or_default().to_string(),
                "Menu" => self.menu = text(v).unwrap_or_default().to_string(),
                "ItemIsMenu" => self.is_menu = boolean(v).unwrap_or(false),
                "IconPixmap" => self.pixmaps = pixmaps(v),
                _ => {}
            }
        }
    }
}

/// `a(iiay)` ⇒ [(width, height, network ARGB32 bytes)].
pub fn pixmaps(v: &Value) -> Vec<(i32, i32, Vec<u8>)> {
    match nu(v) {
        Value::Array(_, e) => e
            .iter()
            .filter_map(|s| match s {
                Value::Struct(c) if c.len() == 3 => Some((integer_large(&c[0])? as i32, integer_large(&c[1])? as i32, bytes(&c[2]).map(|o| o.into_owned()).unwrap_or_default())),
                _ => None,
            })
            .collect(),
        _ => Vec::new(),
    }
}

/// `service` received by `RegisterStatusNotifierItem` (or published by another watcher) ⇒ (key, bus, path).
/// Path alone (libappindicator, Electron) ⇒ bus = sender; name alone ⇒ standard path; `name/path` ⇒ cut.
pub fn split_service(service: &str, sender: &str) -> Option<(String, String, String)> {
    if service.is_empty() {
        return None;
    }
    if service.starts_with('/') {
        return Some((format!("{sender}{service}"), sender.to_string(), service.to_string()));
    }
    match service.find('/') {
        Some(i) => Some((service.to_string(), service[..i].to_string(), service[i..].to_string())),
        None => Some((service.to_string(), service.to_string(), ITEM_PATH.to_string())),
    }
}

#[derive(Default, Debug)]
pub struct Registry {
    /// Ordre d'inscription = ordre d'affichage.
    pub items: Vec<Item>,
}

impl Registry {
    /// True = new icon.
    pub fn register(&mut self, service: &str, sender: &str) -> Option<String> {
        let (key, bus, path) = split_service(service, sender)?;
        if self.items.iter().any(|i| i.key == key) {
            return None;
        }
        let owner = if bus.starts_with(':') { bus.clone() } else { String::new() };
        self.items.push(Item { key: key.clone(), bus, path, owner, ..Default::default() });
        Some(key)
    }

    /// A name disappeared: its icons leave. Returns their keys (signal `Unregistered` to emit).
    pub fn name_gone(&mut self, name: &str) -> Vec<String> {
        let gone: Vec<String> = self.items.iter().filter(|i| i.bus == name || i.owner == name).map(|i| i.key.clone()).collect();
        self.items.retain(|i| !gone.contains(&i.key));
        gone
    }

    pub fn remove(&mut self, key: &str) {
        self.items.retain(|i| i.key != key);
    }

    pub fn keys(&self) -> Vec<String> {
        self.items.iter().map(|i| i.key.clone()).collect()
    }

    pub fn by_key(&mut self, key: &str) -> Option<&mut Item> {
        self.items.iter_mut().find(|i| i.key == key)
    }

    pub fn visible_items(&self) -> Vec<&Item> {
        self.items.iter().filter(|i| i.visible()).collect()
    }
}

// ---------------------------------------------------------------- dbusmenu (PUR)

#[derive(Clone, Debug, Default, PartialEq)]
pub struct NodeMenu {
    pub id: i32,
    pub text: String,
    pub separator: bool,
    pub visible: bool,
    pub active: bool,
    /// Check box / radio button: `Some(checked)`.
    pub checked: Option<bool>,
    pub children: Vec<NodeMenu>,
}

/// Removes GTK mnemonics: `_Quitter` ⇒ `Quitter`, `__` ⇒ `_`.
pub fn without_mnemonic(s: &str) -> String {
    let mut r = String::with_capacity(s.len());
    let mut it = s.chars().peekable();
    while let Some(c) = it.next() {
        if c == '_' {
            if it.peek() == Some(&'_') {
                it.next();
                r.push('_');
            }
        } else {
            r.push(c);
        }
    }
    r
}

/// Layout `(ia{sv}av)` (answer of `GetLayout`, 2nd argument) ⇒ tree. Depth bounded to 16 (hostile menu).
pub fn read_menu(v: &Value, depth: usize) -> Option<NodeMenu> {
    let Value::Struct(c) = nu(v) else { return None };
    if c.len() != 3 || depth > 16 {
        return None;
    }
    let props = inputs(&c[1]);
    let p = |k: &str| props.iter().find(|(c, _)| *c == k).map(|(_, v)| *v);
    let children = match nu(&c[2]) {
        Value::Array(_, e) => e.iter().filter_map(|x| read_menu(x, depth + 1)).collect(),
        _ => Vec::new(),
    };
    Some(NodeMenu {
        id: integer_large(&c[0])? as i32,
        text: without_mnemonic(&p("label").and_then(text).unwrap_or_default()),
        separator: p("type").and_then(text).as_deref() == Some("separator"),
        visible: p("visible").and_then(boolean).unwrap_or(true),
        active: p("enabled").and_then(boolean).unwrap_or(true),
        checked: match p("toggle-type").and_then(text).as_deref() {
            Some("checkmark") | Some("radio") => Some(p("toggle-state").and_then(integer_large).unwrap_or(0) == 1),
            _ => None,
        },
        children,
    })
}

impl NodeMenu {
    /// The submenu at the end of `battery` (ids), or the root.
    pub fn level(&self, battery: &[i32]) -> &NodeMenu {
        let mut n = self;
        for id in battery {
            match n.children.iter().find(|e| e.id == *id) {
                Some(e) => n = e,
                None => break,
            }
        }
        n
    }

    /// Visible rows of this level (leading/trailing and doubled separators removed).
    pub fn lines(&self) -> Vec<&NodeMenu> {
        let mut l: Vec<&NodeMenu> = Vec::new();
        for e in self.children.iter().filter(|e| e.visible) {
            if e.separator && l.last().is_none_or(|d| d.separator) {
                continue;
            }
            l.push(e);
        }
        while l.last().is_some_and(|d| d.separator) {
            l.pop();
        }
        l
    }
}

// ---------------------------------------------------------------- I/O

#[derive(Clone, Debug, PartialEq)]
enum Wait {
    Properties(String),
    Layout(String),
    ListObserver,
}

/// Open menu: icon, tree, stack of submenus.
pub struct MenuOpen {
    pub key: String,
    pub root: Option<NodeMenu>,
    pub battery: Vec<i32>,
}

#[derive(Default)]
pub struct Tray {
    pub registry: Registry,
    /// True = we hold the watcher's name; false = host only at another watcher's.
    pub observer: bool,
    pub menu: Option<MenuOpen>,
    wait: HashMap<u32, Wait>,
}

fn call(dest: &str, path: &str, iface: &str, method: &str, args: &[Value]) -> Result<Message, String> {
    let mut m = Message::call(dest, path, iface, method)?;
    m.add(args)?;
    Ok(m)
}

impl Tray {
    fn send(&mut self, c: &BusConnection, m: Result<Message, String>, a: Option<Wait>) {
        match m.and_then(|m| c.send(&m)) {
            Ok(n) => {
                if let Some(a) = a {
                    self.wait.insert(n, a);
                }
            }
            Err(e) => eprintln!("coquille: bar: tray: {e}"),
        }
    }

    fn signal(&self, c: &BusConnection, name: &str, args: &[Value]) {
        let r = Message::signal(OBS_PATH, OBSERVER, name).and_then(|mut m| {
            m.add(args)?;
            c.send(&m)
        });
        if let Err(e) = r {
            eprintln!("coquille: bar: signal {name}: {e}");
        }
    }

    pub fn start(&mut self, c: &BusConnection) -> Result<(), String> {
        c.add_rule(&format!("type='signal',interface='{ITEM}'"))?;
        c.add_rule(&format!("type='signal',interface='{MENU}',member='LayoutUpdated'"))?;
        self.observer = c.ask_name(OBSERVER)?;
        if self.observer {
            // Applications started before us wait for this signal to (re)register.
            self.signal(c, "StatusNotifierHostRegistered", &[]);
        } else {
            eprintln!("coquille: bar: {OBSERVER} already held (waybar?): tray as host only");
            let host = format!("org.kde.StatusNotifierHost-{}", std::process::id());
            c.ask_name(&host)?;
            c.add_rule(&format!("type='signal',interface='{OBSERVER}'"))?;
            self.send(c, call(OBSERVER, OBS_PATH, OBSERVER, "RegisterStatusNotifierHost", &[Value::Str(host)]), None);
            let get = call(OBSERVER, OBS_PATH, PROPS, "Get", &[Value::Str(OBSERVER.into()), Value::Str("RegisteredStatusNotifierItems".into())]);
            self.send(c, get, Some(Wait::ListObserver));
        }
        Ok(())
    }

    fn reread(&mut self, c: &BusConnection, key: &str) {
        let Some(i) = self.registry.items.iter().find(|i| i.key == key) else { return };
        let m = call(&i.bus, &i.path, PROPS, "GetAll", &[Value::Str(ITEM.into())]);
        self.send(c, m, Some(Wait::Properties(key.to_string())));
    }

    fn new(&mut self, c: &BusConnection, service: &str, sender: &str) -> bool {
        match self.registry.register(service, sender) {
            Some(key) => {
                if self.observer {
                    self.signal(c, "StatusNotifierItemRegistered", &[Value::Str(key.clone())]);
                }
                self.reread(c, &key);
                true
            }
            None => false,
        }
    }

    /// Call received on the watcher. `None` = not for us.
    pub fn call(&mut self, c: &BusConnection, m: &Message) -> Option<Message> {
        if !self.observer || m.path().as_deref() != Some(OBS_PATH) {
            return None;
        }
        let args = m.arguments();
        let s = |i: usize| args.get(i).and_then(text).unwrap_or_default();
        let rep = |values: &[Value]| {
            m.reply().and_then(|mut r| {
                r.add(values)?;
                Ok(r)
            })
        };
        let property = |name: &str, keys: Vec<String>| -> Option<Value> {
            Some(match name {
                "RegisteredStatusNotifierItems" => Value::Array("s".into(), keys.into_iter().map(Value::Str).collect()),
                "IsStatusNotifierHostRegistered" => Value::Boolean(true),
                "ProtocolVersion" => Value::I32(0),
                _ => return None,
            })
        };
        let r = match (m.interface().as_deref(), m.member().as_deref()) {
            (Some(OBSERVER), Some("RegisterStatusNotifierItem")) => {
                let exp = m.sender().unwrap_or_default();
                self.new(c, &s(0), &exp);
                rep(&[])
            }
            (Some(OBSERVER), Some("RegisterStatusNotifierHost")) => {
                self.signal(c, "StatusNotifierHostRegistered", &[]);
                rep(&[])
            }
            (Some(PROPS), Some("Get")) => match property(&s(1), self.registry.keys()) {
                Some(v) => rep(&[Value::Variant(Box::new(v))]),
                None => m.error("org.freedesktop.DBus.Error.UnknownProperty", "unknown property"),
            },
            (Some(PROPS), Some("GetAll")) => {
                let e = ["RegisteredStatusNotifierItems", "IsStatusNotifierHostRegistered", "ProtocolVersion"]
                    .into_iter()
                    .filter_map(|n| Some((Value::Str(n.into()), Value::Variant(Box::new(property(n, self.registry.keys())?)))))
                    .collect();
                rep(&[Value::Dict("s".into(), "v".into(), e)])
            }
            (Some("org.freedesktop.DBus.Introspectable"), Some("Introspect")) => rep(&[Value::Str(INTROSPECTION.into())]),
            _ => m.error("org.freedesktop.DBus.Error.UnknownMethod", "method unknown to the watcher"),
        };
        r.map_err(|e| eprintln!("coquille: bar: watcher reply: {e}")).ok()
    }

    /// A name changed owner (shared signal read by mod.rs). True = display to redo.
    pub fn name_change(&mut self, c: &BusConnection, name: &str, new: &str) -> bool {
        if !new.is_empty() {
            return false;
        }
        let gone = self.registry.name_gone(name);
        if self.menu.as_ref().is_some_and(|m| gone.contains(&m.key)) {
            self.menu = None;
        }
        if self.observer {
            for key in &gone {
                self.signal(c, "StatusNotifierItemUnregistered", &[Value::Str(key.clone())]);
            }
        }
        !gone.is_empty()
    }

    /// Session message (answer or signal). (icons changed, menu changed).
    pub fn message(&mut self, c: &BusConnection, m: &Message) -> (bool, bool) {
        match m.genre() {
            Genre::Reply | Genre::Error => {
                let Some(a) = self.wait.remove(&m.number_answered()) else { return (false, false) };
                if m.genre() == Genre::Error {
                    if let Wait::Properties(key) = &a {
                        eprintln!("coquille: bar: icon {key} unreadable: {}", m.name_error().unwrap_or_default());
                    }
                    return (false, false);
                }
                let args = m.arguments();
                match a {
                    Wait::Properties(key) => {
                        let exp = m.sender().unwrap_or_default();
                        let Some(i) = self.registry.by_key(&key) else { return (false, false) };
                        i.owner = exp;
                        if let Some(p) = args.first() {
                            i.properties(&inputs(p));
                        }
                        (true, false)
                    }
                    Wait::Layout(key) => {
                        let Some(menu) = self.menu.as_mut().filter(|m| m.key == key) else { return (false, false) };
                        menu.root = args.get(1).and_then(|v| read_menu(v, 0));
                        (false, true)
                    }
                    Wait::ListObserver => {
                        let exp = m.sender().unwrap_or_default();
                        let mut change = false;
                        for s in args.first().map(strings).unwrap_or_default() {
                            change |= self.new(c, &s, &exp);
                        }
                        (change, false)
                    }
                }
            }
            Genre::Signal => {
                let exp = m.sender().unwrap_or_default();
                let iface = m.interface().unwrap_or_default();
                let member = m.member().unwrap_or_default();
                let path = m.path().unwrap_or_default();
                if iface == ITEM && member.starts_with("New") {
                    let keys: Vec<String> =
                        self.registry.items.iter().filter(|i| i.owner == exp && i.path == path).map(|i| i.key.clone()).collect();
                    for key in &keys {
                        self.reread(c, key);
                    }
                    (false, false)
                } else if iface == MENU && member == "LayoutUpdated" {
                    let key = self.menu.as_ref().map(|m| m.key.clone());
                    if let Some(key) = key
                        && self.registry.items.iter().any(|i| i.key == key && i.owner == exp && i.menu == path)
                    {
                        self.ask_menu(c, &key);
                    }
                    (false, false)
                } else if !self.observer && iface == OBSERVER {
                    let s = m.arguments().first().and_then(text).unwrap_or_default().to_string();
                    match member.as_str() {
                        "StatusNotifierItemRegistered" => (self.new(c, &s, &exp), false),
                        "StatusNotifierItemUnregistered" => {
                            self.registry.remove(&s);
                            (true, false)
                        }
                        _ => (false, false),
                    }
                } else {
                    (false, false)
                }
            }
            _ => (false, false),
        }
    }

    fn ask_menu(&mut self, c: &BusConnection, key: &str) {
        let Some(i) = self.registry.items.iter().find(|i| i.key == key) else { return };
        let (bus, menu) = (i.bus.clone(), i.menu.clone());
        // AboutToShow first (Electron fills its menu only afterwards), answer ignored.
        self.send(c, call(&bus, &menu, MENU, "AboutToShow", &[Value::I32(0)]), None);
        let m = call(&bus, &menu, MENU, "GetLayout", &[Value::I32(0), Value::I32(-1), Value::Array("s".into(), vec![])]);
        self.send(c, m, Some(Wait::Layout(key.to_string())));
    }

    /// Click on icon no. `index` of the VISIBLE icons. `bouton`: 0 left, 1 right, 2 middle. True = a menu
    /// opens (the bar shows its surface when the layout arrives).
    pub fn click(&mut self, c: &BusConnection, index: usize, button: i32, x: i32) -> bool {
        let Some(i) = self.registry.visible_items().get(index).map(|i| (*i).clone()) else { return false };
        let a_one_menu = i.menu.len() > 1;
        let wants_menu = (button == 1 || (button == 0 && i.is_menu)) && a_one_menu;
        if wants_menu {
            if self.menu.as_ref().is_some_and(|m| m.key == i.key) {
                self.menu = None; // 2nd click on the same icon: closes
                return false;
            }
            self.menu = Some(MenuOpen { key: i.key.clone(), root: None, battery: Vec::new() });
            self.ask_menu(c, &i.key);
            return true;
        }
        let method = match button {
            0 => "Activate",
            2 => "SecondaryActivate",
            _ => "ContextMenu",
        };
        self.send(c, call(&i.bus, &i.path, ITEM, method, &[Value::I32(x), Value::I32(0)]), None);
        false
    }

    /// Row no. `index` of the menu chosen. True = the menu stays open (entering a submenu / back).
    pub fn choose(&mut self, c: &BusConnection, index: i32) -> bool {
        let Some(menu) = self.menu.as_mut() else { return false };
        let Some(root) = &menu.root else { return false };
        if index < 0 {
            menu.battery.pop(); // « Back »
            return true;
        }
        let level = root.level(&menu.battery);
        let Some(n) = level.lines().get(index as usize).map(|n| (*n).clone()) else { return false };
        if n.separator || !n.active {
            return true;
        }
        if !n.children.is_empty() {
            menu.battery.push(n.id);
            return true;
        }
        let key = menu.key.clone();
        self.menu = None;
        let Some(i) = self.registry.items.iter().find(|i| i.key == key) else { return false };
        let ev = call(&i.bus.clone(), &i.menu.clone(), MENU, "Event", &[
            Value::I32(n.id),
            Value::Str("clicked".into()),
            Value::Variant(Box::new(Value::I32(0))),
            Value::U32(0),
        ]);
        self.send(c, ev, None);
        false
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn service_path_name_or_both() {
        assert_eq!(
            split_service("/org/ayatana/NotificationItem/steam", ":1.42"),
            Some((":1.42/org/ayatana/NotificationItem/steam".into(), ":1.42".into(), "/org/ayatana/NotificationItem/steam".into()))
        );
        assert_eq!(
            split_service("org.kde.StatusNotifierItem-12-1", ":1.9"),
            Some(("org.kde.StatusNotifierItem-12-1".into(), "org.kde.StatusNotifierItem-12-1".into(), "/StatusNotifierItem".into()))
        );
        assert_eq!(split_service(":1.42/a/b", ":1.1").map(|t| (t.1, t.2)), Some((":1.42".into(), "/a/b".into())));
        assert_eq!(split_service("", ":1.1"), None);
    }

    #[test]
    fn single_registration_and_name_departure() {
        let mut r = Registry::default();
        assert!(r.register("/StatusNotifierItem", ":1.7").is_some());
        assert!(r.register("/StatusNotifierItem", ":1.7").is_none(), "no duplicate");
        assert!(r.register("org.kde.StatusNotifierItem-3-1", ":1.8").is_some());
        r.by_key("org.kde.StatusNotifierItem-3-1").unwrap().owner = ":1.8".into();
        assert_eq!(r.name_gone(":1.8"), vec!["org.kde.StatusNotifierItem-3-1".to_string()]);
        assert_eq!(r.keys(), vec![":1.7/StatusNotifierItem".to_string()]);
        assert!(r.name_gone(":1.99").is_empty());
    }

    #[test]
    fn passive_cache() {
        let mut i = Item::default();
        let p = Value::Variant(Box::new(Value::Str("Passive".into())));
        i.properties(&[("Status", &p)]);
        assert!(!i.visible());
    }

    #[test]
    fn mnemonics() {
        assert_eq!(without_mnemonic("_Quitter"), "Quitter");
        assert_eq!(without_mnemonic("a__b"), "a_b");
        assert_eq!(without_mnemonic("Ouvrir _Steam"), "Ouvrir Steam");
    }

    fn node(id: i32, props: Vec<(&str, Value)>, children: Vec<Value>) -> Value {
        Value::Struct(vec![
            Value::I32(id),
            Value::Dict("s".into(), "v".into(), props.into_iter().map(|(k, v)| (Value::Str(k.into()), Value::Variant(Box::new(v)))).collect()),
            Value::Array("v".into(), children.into_iter().map(|e| Value::Variant(Box::new(e))).collect()),
        ])
    }

    #[test]
    fn layout_dbusmenu() {
        let sub = node(5, vec![("label", Value::Str("Amis".into()))], vec![node(6, vec![("label", Value::Str("Alice".into()))], vec![])]);
        let root = node(
            0,
            vec![],
            vec![
                node(9, vec![("type", Value::Str("separator".into()))], vec![]),
                node(1, vec![("label", Value::Str("_Ouvrir".into()))], vec![]),
                node(2, vec![("label", Value::Str("Caché".into())), ("visible", Value::Boolean(false))], vec![]),
                node(3, vec![("type", Value::Str("separator".into()))], vec![]),
                node(10, vec![("type", Value::Str("separator".into()))], vec![]),
                node(4, vec![("label", Value::Str("Muet".into())), ("toggle-type", Value::Str("checkmark".into())), ("toggle-state", Value::I32(1)), ("enabled", Value::Boolean(false))], vec![]),
                sub,
                node(11, vec![("type", Value::Str("separator".into()))], vec![]),
            ],
        );
        let m = read_menu(&root, 0).unwrap();
        let l = m.lines();
        let ids: Vec<i32> = l.iter().map(|n| n.id).collect();
        assert_eq!(ids, vec![1, 3, 4, 5], "leading, doubled and trailing separators removed; invisible removed");
        assert_eq!(l[0].text, "Ouvrir");
        assert_eq!(l[2].checked, Some(true));
        assert!(!l[2].active);
        assert_eq!(m.level(&[5]).lines()[0].text, "Alice");
        assert_eq!(m.level(&[99]).id, 0, "unknown stack: we stay at the reached level");
        assert!(read_menu(&Value::U32(1), 0).is_none());
    }

    #[test]
    fn pixmaps_a_iiay() {
        let v = Value::Variant(Box::new(Value::Array(
            "(iiay)".into(),
            vec![Value::Struct(vec![Value::I32(1), Value::I32(1), Value::Bytes(vec![255, 1, 2, 3])])],
        )));
        assert_eq!(pixmaps(&v), vec![(1, 1, vec![255, 1, 2, 3])]);
    }
}
