//! The shell's AT-SPI (29/11/2026): its windows and their clickable elements published on the accessibility bus,
//! the STANDARD that GTK, Qt and Firefox already speak. An AI (client `coquille ordi`, src/computer.rs) or a screen reader
//! thus uses the WHOLE machine through a single door. PURE decision here (tested), I/O in the kernel.
//!
//! Contract read on 29/11/2026 (official at-spi2-core devel-docs, `doc-org.a11y.atspi.*.html`):
//! - objet = `(so)` (nom de bus, chemin) ; nul = `("", "/org/a11y/atspi/null")` ; racine de l'appli =
//!   `/org/a11y/atspi/accessible/root` (Application + Accessible); registration = `Socket.Embed((so))` to the registry.
//! - Tree: root (application, role 75) → one WINDOW per visible class (frame, 23) → its elements (button, 43).
//!   Paths: `.../accessible/c/<window>` and `.../accessible/c/<window>/<element>`, IDENTITIES made of the names.
//! - 🛑 A path NEVER carries the place in the survey. A client reads a name, then acts on the path in ANOTHER question: when
//!   the screen changed in between, the same place was another button (28/12/2026, route 36: « Conserver » asked,
//!   « Position suivante de Virtual-2 » activated). Now the element is found by its identity, or said gone.
//! - 🛑 `Action.DoAction(0)` ACTIVATES the element IN its window (`Bridge::activate`, injected event): the user's mouse and
//!   keyboard NEVER move (they work while the AI works). NEVER go through
//!   ydotool or a real mouse here.
//! - Text field (`Genre::Field`/`Secret`, 30/11/2026): role entry (79) or password text (40), state editable (7),
//!   interface `EditableText` (at-spi2-core's xml/EditableText.xml): `SetTextContents(s) -> b` REPLACES the text IN
//!   the window (`Bridge::write`: click in the centre = focus, Ctrl+A, injected text). The other methods answer false
//!   (not done, said to the client); a masked field NEVER returns its text.
//! - Coordinates: RELATIVE to the window for every `coord_type` (Wayland gives a client no place on the screen;
//!   same limit as GTK 4). Said, never guessed.

use std::collections::HashMap;
use std::hash::{DefaultHasher, Hash, Hasher};

use crate::bus::names::{ERROR_INVALID_ARGS, ERROR_UNKNOWN_METHOD, ERROR_UNKNOWN_OBJECT, ERROR_UNKNOWN_PROPERTY, PROPERTIES};
use crate::tr;
use crate::bus::Value;
use crate::targets::{Target, Genre};
use crate::bridge::IdSurface;

pub const ROOT: &str = "/org/a11y/atspi/accessible/root";
pub const NULL: &str = "/org/a11y/atspi/null";
const PREFIX: &str = "/org/a11y/atspi/accessible/c/";
pub const REGISTRY: &str = "org.a11y.atspi.Registry";
pub const ACCESSIBLE: &str = "org.a11y.atspi.Accessible";
pub const APPLICATION: &str = "org.a11y.atspi.Application";
pub const COMPONENT: &str = "org.a11y.atspi.Component";
pub const ACTION: &str = "org.a11y.atspi.Action";
pub const TEXT_EDITABLE: &str = "org.a11y.atspi.EditableText";

/// Roles (AtspiRole) and states (AtspiStateType, bit n of word n/32) read in the official doc.
const ROLE_APPLICATION: u32 = 75;
const ROLE_FRAME: u32 = 23;
const ROLE_BUTTON: u32 = 43;
const ROLE_PASSWORD_TEXT: u32 = 40;
const ROLE_ENTRY: u32 = 79;
const ROLE_LABEL: u32 = 29;
const STATE_EDITABLE: u32 = 7;
const STATE_ENABLED: u32 = 8;
const STATE_FOCUSABLE: u32 = 11;
const STATE_SENSITIVE: u32 = 24;
const STATE_SHOWING: u32 = 25;
const STATE_VISIBLE: u32 = 30;

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Object {
    Root,
    Window(usize),
    Element(usize, usize),
}

/// A path of the shell's tree, living or gone (asked BEFORE any survey: a foreign path costs nothing).
pub fn known(path: &str) -> bool {
    path == ROOT || path.starts_with(PREFIX)
}

/// Object designated by a D-Bus path in the survey `a` (None = no longer there: tree changed).
pub fn object(a: &[Window], path: &str) -> Option<Object> {
    if path == ROOT {
        return Some(Object::Root);
    }
    let rest = path.strip_prefix(PREFIX)?;
    let (window, element) = rest.split_once('/').map_or((rest, None), |(w, e)| (w, Some(e)));
    let f = a.iter().position(|w| w.id == window)?;
    match element {
        None => Some(Object::Window(f)),
        Some(e) => a[f].ids.iter().position(|i| i == e).map(|e| Object::Element(f, e)),
    }
}

pub fn path(a: &[Window], o: Object) -> String {
    match o {
        Object::Root => ROOT.into(),
        Object::Window(f) => format!("{PREFIX}{}", a[f].id),
        Object::Element(f, e) => format!("{PREFIX}{}/{}", a[f].id, a[f].ids[e]),
    }
}

/// Name ⇒ characters a D-Bus path accepts.
fn identity(name: &str) -> String {
    let mut h = DefaultHasher::new();
    name.hash(&mut h);
    format!("{:016x}", h.finish())
}

/// Identity of each element of a window: its name, its rank among its namesakes AND how many they are. One « Apply » per
/// screen card: when one of them goes, the others' ranks no longer say which is which, so every path of that name is gone
/// and the client asks again, never a click on the neighbour's « Apply ». O(N).
fn identities(elements: &[Target]) -> Vec<String> {
    let mut total: HashMap<&str, usize> = HashMap::new();
    for c in elements {
        *total.entry(&c.name).or_default() += 1;
    }
    let mut seen: HashMap<&str, usize> = HashMap::new();
    let mut ids = Vec::with_capacity(elements.len());
    for c in elements {
        let rank = seen.entry(&c.name).or_default();
        ids.push(format!("{}_{rank}_{}", identity(&c.name), total[c.name.as_str()]));
        *rank += 1;
    }
    ids
}

/// A visible window and its elements, in survey order.
#[derive(Debug, PartialEq)]
pub struct Window {
    pub class: String,
    pub elements: Vec<Target>,
    id: String,
    /// One per element, same order (`identities`).
    ids: Vec<String>,
}

/// Groups a survey by window (order of first appearance). O(N × windows), windows ≤ a handful.
pub fn tree(targets: Vec<Target>) -> Vec<Window> {
    let mut a: Vec<Window> = Vec::new();
    for c in targets {
        match a.iter_mut().find(|f| f.class == c.window) {
            Some(f) => f.elements.push(c),
            None => a.push(Window { class: c.window.clone(), id: identity(&c.window), elements: vec![c], ids: Vec::new() }),
        }
    }
    for w in &mut a {
        w.ids = identities(&w.elements);
    }
    a
}

/// What the kernel must do with the question.
#[derive(Debug, PartialEq)]
pub enum Suite {
    Values(Vec<Value>),
    Error(&'static str, String),
    /// `DoAction`: activate at point (x, y) of the surface, then answer true if an element took it.
    Activate { surface: IdSurface, x: f32, y: f32, name: String, window: String },
    /// `SetTextContents`: activate the field at point (x, y) then REPLACE its text with `texte`.
    Write { surface: IdSurface, x: f32, y: f32, name: String, window: String, text: String, secret: bool },
    /// Le registre pose notre `Application.Id`.
    SetId(i32),
}

fn reference(a: &[Window], me: &str, o: Object) -> Value {
    Value::Struct(vec![Value::Str(me.into()), Value::Path(path(a, o))])
}

fn null() -> Value {
    Value::Struct(vec![Value::Str(String::new()), Value::Path(NULL.into())])
}

fn states(bits: &[u32]) -> Value {
    let mut words = [0u32; 2];
    for b in bits {
        words[(*b / 32) as usize] |= 1 << (b % 32);
    }
    Value::Array("u".into(), words.iter().map(|m| Value::U32(*m)).collect())
}

fn genre(a: &[Window], o: Object) -> Option<Genre> {
    match o {
        Object::Element(f, e) => Some(a[f].elements[e].genre),
        _ => None,
    }
}

fn interfaces(a: &[Window], o: Object) -> Vec<&'static str> {
    match (o, genre(a, o)) {
        (Object::Root, _) => vec![ACCESSIBLE, APPLICATION],
        (Object::Window(_), _) => vec![ACCESSIBLE, COMPONENT],
        (_, Some(Genre::Field | Genre::Secret)) => vec![ACCESSIBLE, COMPONENT, ACTION, TEXT_EDITABLE],
        (_, Some(Genre::Label)) => vec![ACCESSIBLE, COMPONENT],
        _ => vec![ACCESSIBLE, COMPONENT, ACTION],
    }
}

/// (role, role name, translated name) of an element.
fn role(g: Option<Genre>) -> (u32, &'static str, &'static str) {
    match g {
        Some(Genre::Field) => (ROLE_ENTRY, "entry", "zone de saisie"),
        Some(Genre::Secret) => (ROLE_PASSWORD_TEXT, "password text", tr!("password text")),
        Some(Genre::Label) => (ROLE_LABEL, "label", tr!("label")),
        _ => (ROLE_BUTTON, "button", "bouton"),
    }
}

/// Box (x, y, width, height) relative to the window; a window = the union of its elements.
fn container(a: &[Window], o: Object) -> (i32, i32, i32, i32) {
    match o {
        Object::Element(f, e) => {
            let c = &a[f].elements[e];
            (c.x, c.y, c.width, c.height)
        }
        Object::Window(f) => {
            let (mut x1, mut y1) = (0, 0);
            for c in &a[f].elements {
                x1 = x1.max(c.x + c.width);
                y1 = y1.max(c.y + c.height);
            }
            (0, 0, x1, y1)
        }
        Object::Root => (0, 0, 0, 0),
    }
}

fn exists(a: &[Window], o: Object) -> bool {
    match o {
        Object::Root => true,
        Object::Window(f) => f < a.len(),
        Object::Element(f, e) => a.get(f).is_some_and(|w| e < w.elements.len()),
    }
}

fn children(a: &[Window], o: Object) -> Vec<Object> {
    match o {
        Object::Root => (0..a.len()).map(Object::Window).collect(),
        Object::Window(f) => (0..a[f].elements.len()).map(|e| Object::Element(f, e)).collect(),
        Object::Element(..) => Vec::new(),
    }
}

fn name(a: &[Window], o: Object) -> String {
    match o {
        Object::Root => "coquille".into(),
        Object::Window(f) => a[f].class.clone(),
        Object::Element(f, e) => a[f].elements[e].name.clone(),
    }
}

fn property(a: &[Window], me: &str, id: i32, o: Object, iface: &str, p: &str) -> Option<Value> {
    Some(match (iface, p) {
        (ACCESSIBLE, "Name") => Value::Str(name(a, o)),
        (ACCESSIBLE, "Description" | "AccessibleId" | "HelpText") => Value::Str(String::new()),
        (ACCESSIBLE, "Locale") => Value::Str(crate::i18n::current_code().into()),
        (ACCESSIBLE, "ChildCount") => Value::I32(children(a, o).len() as i32),
        (ACCESSIBLE, "Parent") => match o {
            Object::Root => null(),
            Object::Window(_) => reference(a, me, Object::Root),
            Object::Element(f, _) => reference(a, me, Object::Window(f)),
        },
        (APPLICATION, "ToolkitName") if o == Object::Root => Value::Str("coquille".into()),
        (APPLICATION, "Version" | "ToolkitVersion") if o == Object::Root => Value::Str(env!("CARGO_PKG_VERSION").into()),
        (APPLICATION, "AtspiVersion") if o == Object::Root => Value::Str("2.1".into()),
        (APPLICATION, "Id") if o == Object::Root => Value::I32(id),
        (ACTION, "NActions") if matches!(o, Object::Element(..)) => Value::I32(1),
        _ => return None,
    })
}

const PROPERTIES_KNOWN: [(&str, &str); 13] = [
    (ACCESSIBLE, "Name"),
    (ACCESSIBLE, "Description"),
    (ACCESSIBLE, "AccessibleId"),
    (ACCESSIBLE, "HelpText"),
    (ACCESSIBLE, "Locale"),
    (ACCESSIBLE, "ChildCount"),
    (ACCESSIBLE, "Parent"),
    (APPLICATION, "ToolkitName"),
    (APPLICATION, "Version"),
    (APPLICATION, "ToolkitVersion"),
    (APPLICATION, "AtspiVersion"),
    (APPLICATION, "Id"),
    (ACTION, "NActions"),
];

/// Answer to an AT-SPI call on object `o` (survey `a` already done by the kernel).
pub fn answer(a: &[Window], me: &str, id: i32, o: Object, iface: &str, member: &str, args: &[Value]) -> Suite {
    use Value::*;
    if !exists(a, o) {
        return Suite::Error(ERROR_UNKNOWN_OBJECT, format!("{o:?}: element gone (tree changed)"));
    }
    let arg_s = |i: usize| args.get(i).and_then(Value::string).unwrap_or("");
    let arg_i = |i: usize| match args.get(i) {
        Some(I32(v)) => *v as i64,
        Some(U32(v)) => *v as i64,
        _ => -1,
    };
    let v = |x: Vec<Value>| Suite::Values(x);
    if !(iface == PROPERTIES || interfaces(a, o).contains(&iface)) {
        return Suite::Error(ERROR_UNKNOWN_METHOD, format!("{iface} missing on {}", path(a, o)));
    }
    match (iface, member) {
        (PROPERTIES, "Get") => match property(a, me, id, o, arg_s(0), arg_s(1)) {
            Some(p) => v(vec![Variant(Box::new(p))]),
            None => Suite::Error(ERROR_UNKNOWN_PROPERTY, format!("{}.{}", arg_s(0), arg_s(1))),
        },
        (PROPERTIES, "GetAll") => {
            let i = arg_s(0);
            let d = PROPERTIES_KNOWN
                .iter()
                .filter(|(f, _)| *f == i)
                .filter_map(|(f, p)| property(a, me, id, o, f, p).map(|x| (Str((*p).into()), Variant(Box::new(x)))))
                .collect();
            v(vec![Dict("s".into(), "v".into(), d)])
        }
        (PROPERTIES, "Set") if o == Object::Root && arg_s(0) == APPLICATION && arg_s(1) == "Id" => match args.get(2) {
            Some(Variant(b)) => match **b {
                I32(n) => Suite::SetId(n),
                _ => Suite::Error(ERROR_INVALID_ARGS, "Id: integer expected".into()),
            },
            _ => Suite::Error(ERROR_INVALID_ARGS, "Id: variant expected".into()),
        },
        (PROPERTIES, _) => Suite::Error(ERROR_UNKNOWN_METHOD, format!("Properties.{member}")),
        (ACCESSIBLE, "GetChildren") => v(vec![Array("(so)".into(), children(a, o).into_iter().map(|e| reference(a, me, e)).collect())]),
        (ACCESSIBLE, "GetChildAtIndex") => match children(a, o).get(arg_i(0).max(0) as usize).filter(|_| arg_i(0) >= 0) {
            Some(e) => v(vec![reference(a, me, *e)]),
            None => Suite::Error(ERROR_INVALID_ARGS, format!("no child {}", arg_i(0))),
        },
        (ACCESSIBLE, "GetIndexInParent") => v(vec![I32(match o {
            Object::Root => -1,
            Object::Window(f) => f as i32,
            Object::Element(_, e) => e as i32,
        })]),
        (ACCESSIBLE, "GetRole") => v(vec![U32(match o {
            Object::Root => ROLE_APPLICATION,
            Object::Window(_) => ROLE_FRAME,
            Object::Element(..) => role(genre(a, o)).0,
        })]),
        (ACCESSIBLE, "GetRoleName") => v(vec![Str(match o {
            Object::Root => "application".into(),
            Object::Window(_) => "frame".into(),
            Object::Element(..) => role(genre(a, o)).1.into(),
        })]),
        (ACCESSIBLE, "GetLocalizedRoleName") => v(vec![Str(match o {
            Object::Root => "application".into(),
            Object::Window(_) => tr!("window").into(),
            Object::Element(..) => role(genre(a, o)).2.into(),
        })]),
        (ACCESSIBLE, "GetState") => v(vec![match o {
            Object::Root => states(&[]),
            Object::Window(_) => states(&[STATE_ENABLED, STATE_SENSITIVE, STATE_SHOWING, STATE_VISIBLE]),
            // AT-SPI's own meaning of an insensitive control: shown, never ENABLED nor SENSITIVE (screen readers say
            // « dimmed »; an AI or a route waits for it instead of clicking a dead button).
            Object::Element(f, e) if !a[f].elements[e].active => states(&[STATE_SHOWING, STATE_VISIBLE]),
            Object::Element(..) if genre(a, o) == Some(Genre::Label) => states(&[STATE_ENABLED, STATE_SENSITIVE, STATE_SHOWING, STATE_VISIBLE]),
            Object::Element(..) if genre(a, o) != Some(Genre::Button) => {
                states(&[STATE_ENABLED, STATE_SENSITIVE, STATE_SHOWING, STATE_VISIBLE, STATE_FOCUSABLE, STATE_EDITABLE])
            }
            Object::Element(..) => states(&[STATE_ENABLED, STATE_SENSITIVE, STATE_SHOWING, STATE_VISIBLE, STATE_FOCUSABLE]),
        }]),
        (ACCESSIBLE, "GetAttributes") => v(vec![Dict("s".into(), "s".into(), Vec::new())]),
        (ACCESSIBLE, "GetApplication") => v(vec![reference(a, me, Object::Root)]),
        (ACCESSIBLE, "GetInterfaces") => v(vec![Array("s".into(), interfaces(a, o).into_iter().map(|i| Str(i.into())).collect())]),
        (ACCESSIBLE, "GetRelationSet") => v(vec![Array("(ua(so))".into(), Vec::new())]),
        (COMPONENT, "GetExtents") => {
            let (x, y, l, h) = container(a, o);
            v(vec![Struct(vec![I32(x), I32(y), I32(l), I32(h)])])
        }
        (COMPONENT, "Contains") => {
            let (x, y, l, h) = container(a, o);
            let (px, py) = (arg_i(0) as i32, arg_i(1) as i32);
            v(vec![Boolean(px >= x && px < x + l && py >= y && py < y + h)])
        }
        (COMPONENT, "GetAccessibleAtPoint") => {
            let (px, py) = (arg_i(0) as i32, arg_i(1) as i32);
            let found = children(a, o).into_iter().find(|e| {
                let (x, y, l, h) = container(a, *e);
                px >= x && px < x + l && py >= y && py < y + h
            });
            v(vec![found.map_or_else(null, |e| reference(a, me, e))])
        }
        (COMPONENT, "GrabFocus") => v(vec![Boolean(false)]),
        (ACTION, "GetName") => v(vec![Str(if arg_i(0) == 0 { "click".into() } else { String::new() })]),
        (ACTION, "GetLocalizedName") => v(vec![Str(if arg_i(0) == 0 { "cliquer".into() } else { String::new() })]),
        (ACTION, "GetDescription" | "GetKeyBinding") => v(vec![Str(String::new())]),
        (ACTION, "GetActions") => v(vec![Array("(sss)".into(), vec![Struct(vec![Str("cliquer".into()), Str(String::new()), Str(String::new())])])]),
        (ACTION, "DoAction") => match o {
            Object::Element(f, e) if arg_i(0) == 0 => {
                let c = &a[f].elements[e];
                let Some((x, y)) = c.center() else { return v(vec![Boolean(false)]) };
                Suite::Activate {
                    surface: c.surface,
                    x,
                    y,
                    name: c.name.clone(),
                    window: c.window.clone(),
                }
            }
            _ => v(vec![Boolean(false)]),
        },
        (TEXT_EDITABLE, "SetTextContents") => match o {
            Object::Element(f, e) => {
                let c = &a[f].elements[e];
                let Some((x, y)) = c.center() else { return v(vec![Boolean(false)]) };
                Suite::Write {
                    surface: c.surface,
                    x,
                    y,
                    name: c.name.clone(),
                    window: c.window.clone(),
                    text: arg_s(0).to_string(),
                    secret: c.genre == Genre::Secret,
                }
            }
            _ => v(vec![Boolean(false)]),
        },
        // Published contract, not done: « false » tells the client nothing changed (never a silent error).
        (TEXT_EDITABLE, "InsertText" | "CutText" | "DeleteText" | "PasteText") => v(vec![Boolean(false)]),
        (TEXT_EDITABLE, "CopyText") => v(vec![]),
        _ => Suite::Error(ERROR_UNKNOWN_METHOD, format!("{iface}.{member}")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn reading() -> Vec<Window> {
        let c = |f: &str, n: &str, x: i32| Target { window: f.into(), surface: IdSurface::for_test(1), name: n.into(), genre: Genre::Button, active: true, x, y: 10, width: 80, height: 32 };
        tree(vec![c("coquille-reglages", "Activer", 100), c("coquille-tableau", "Arrêter", 5), c("coquille-reglages", "Associer", 300)])
    }

    /// Field: role entry, editable, `SetTextContents` = write in the centre; button: no EditableText; masked:
    /// password role and `secret` carried up to the kernel (text never in the journal).
    #[test]
    fn field_written_by_name() {
        let c = |n: &str, g: Genre| Target { window: "coquille-lanceur".into(), surface: IdSurface::for_test(1), name: n.into(), genre: g, active: true, x: 0, y: 10, width: 80, height: 30 };
        let a = tree(vec![c("Recherche", Genre::Field), c("Mot de passe", Genre::Secret), c("Fermer", Genre::Button)]);
        let r = |e: usize, i: &str, m: &str, args: &[Value]| answer(&a, ":1.5", 0, Object::Element(0, e), i, m, args);
        assert_eq!(r(0, ACCESSIBLE, "GetRole", &[]), Suite::Values(vec![Value::U32(ROLE_ENTRY)]));
        assert_eq!(r(1, ACCESSIBLE, "GetRole", &[]), Suite::Values(vec![Value::U32(ROLE_PASSWORD_TEXT)]));
        assert_eq!(r(2, ACCESSIBLE, "GetRole", &[]), Suite::Values(vec![Value::U32(ROLE_BUTTON)]));
        assert_eq!(r(0, ACCESSIBLE, "GetState", &[]), Suite::Values(vec![states(&[STATE_ENABLED, STATE_SENSITIVE, STATE_SHOWING, STATE_VISIBLE, STATE_FOCUSABLE, STATE_EDITABLE])]));
        assert_eq!(
            r(0, TEXT_EDITABLE, "SetTextContents", &[Value::Str("bonjour".into())]),
            Suite::Write { surface: IdSurface::for_test(1), x: 40.0, y: 25.0, name: "Recherche".into(), window: "coquille-lanceur".into(), text: "bonjour".into(), secret: false }
        );
        assert!(matches!(r(1, TEXT_EDITABLE, "SetTextContents", &[Value::Str("x".into())]), Suite::Write { secret: true, .. }));
        assert!(matches!(r(2, TEXT_EDITABLE, "SetTextContents", &[Value::Str("x".into())]), Suite::Error(ERROR_UNKNOWN_METHOD, _)));
        assert_eq!(r(0, TEXT_EDITABLE, "InsertText", &[Value::I32(0), Value::Str("x".into()), Value::I32(1)]), Suite::Values(vec![Value::Boolean(false)]));
    }

    #[test]
    fn paths_go_back() {
        let a = reading();
        for o in [Object::Root, Object::Window(1), Object::Element(0, 1), Object::Element(1, 0)] {
            let p = path(&a, o);
            assert_eq!((known(&p), object(&a, &p)), (true, Some(o)));
            assert!(p.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'/'), "accepted by D-Bus: {p}");
        }
        assert!(!known("/fr/coquille/Coquille") && !known(NULL));
        assert_eq!(object(&a, "/fr/coquille/Coquille"), None);
        assert_eq!(object(&a, &format!("{}/3", path(&a, Object::Element(0, 1)))), None);
    }

    /// 🛑 A path read BEFORE the screen changed designates the same button after, or nothing: never its neighbour.
    #[test]
    fn a_path_follows_its_element_never_its_place() {
        let c = |n: &str| Target { window: "coquille-reglages".into(), surface: IdSurface::for_test(1), name: n.into(), genre: Genre::Button, active: true, x: 0, y: 10, width: 80, height: 32 };
        let survey = |names: &[&str]| tree(names.iter().map(|n| c(n)).collect());
        let named = |a: &[Window], p: &str| object(a, p).map(|o| name(a, o));
        let before = survey(&["Appliquer", "Conserver", "Appliquer", "Position suivante"]);
        let kept = path(&before, Object::Element(0, 1));
        let apply = path(&before, Object::Element(0, 2));
        assert_eq!(named(&survey(&["Titre", "Appliquer", "Conserver", "Appliquer"]), &kept).as_deref(), Some("Conserver"), "moved");
        assert_eq!(named(&survey(&["Appliquer", "Position suivante", "Appliquer"]), &kept), None, "gone, never the next one");
        assert_eq!(object(&survey(&["Titre", "Appliquer", "Conserver", "Appliquer"]), &apply), Some(Object::Element(0, 3)), "second namesake");
        assert_eq!(object(&survey(&["Conserver", "Appliquer"]), &apply), None, "a namesake left: which one is no longer known");
        assert_eq!(object(&survey(&["Conserver", "Appliquer"]), &path(&before, Object::Element(0, 0))), None);
    }

    #[test]
    fn tree_per_window_in_order() {
        let a = reading();
        assert_eq!(a.len(), 2);
        assert_eq!(a[0].elements.iter().map(|c| c.name.as_str()).collect::<Vec<_>>(), ["Activer", "Associer"]);
        let Suite::Values(v) = answer(&a, ":1.5", 0, Object::Root, ACCESSIBLE, "GetChildren", &[]) else { panic!() };
        assert_eq!(v[0].signature(), "a(so)");
        assert_eq!(
            answer(&a, ":1.5", 0, Object::Element(0, 1), PROPERTIES, "Get", &[Value::Str(ACCESSIBLE.into()), Value::Str("Name".into())]),
            Suite::Values(vec![Value::Variant(Box::new(Value::Str("Associer".into())))])
        );
    }

    /// 🛑 Activate = point in the CENTRE of the element, in ITS window: never the user's mouse.
    #[test]
    fn activate_at_element_center() {
        let a = reading();
        assert_eq!(
            answer(&a, ":1.5", 0, Object::Element(0, 1), ACTION, "DoAction", &[Value::I32(0)]),
            Suite::Activate { surface: IdSurface::for_test(1), x: 340.0, y: 26.0, name: "Associer".into(), window: "coquille-reglages".into() }
        );
        assert_eq!(answer(&a, ":1.5", 0, Object::Element(0, 1), ACTION, "DoAction", &[Value::I32(1)]), Suite::Values(vec![Value::Boolean(false)]));
    }

    /// An information text is READ (role label, its text as name) and never activated nor written.
    #[test]
    fn label_read_never_acted() {
        let c = Target { window: "coquille-reglages".into(), surface: IdSurface::for_test(1), name: "1 scanner found".into(), genre: Genre::Label, active: true, x: 40, y: 10, width: 120, height: 16 };
        let a = tree(vec![c]);
        let e = Object::Element(0, 0);
        assert_eq!(answer(&a, ":1.5", 0, e, ACCESSIBLE, "GetRole", &[]), Suite::Values(vec![Value::U32(ROLE_LABEL)]));
        assert!(matches!(answer(&a, ":1.5", 0, e, ACTION, "DoAction", &[Value::I32(0)]), Suite::Error(ERROR_UNKNOWN_METHOD, _)), "never activated");
        assert!(matches!(answer(&a, ":1.5", 0, e, TEXT_EDITABLE, "SetTextContents", &[Value::Str("x".into())]), Suite::Error(ERROR_UNKNOWN_METHOD, _)), "never written");
        assert_eq!(answer(&a, ":1.5", 0, e, ACCESSIBLE, "GetState", &[]), Suite::Values(vec![states(&[STATE_ENABLED, STATE_SENSITIVE, STATE_SHOWING, STATE_VISIBLE])]), "neither focusable nor editable");
    }

    /// 🛑 Zero-size element: refused, never a click on the neighbour occupying its centre.
    #[test]
    fn zero_size_element_refused() {
        let c = Target { window: "coquille-reglages".into(), surface: IdSurface::for_test(1), name: "Replié".into(), genre: Genre::Button, active: true, x: 40, y: 10, width: 0, height: 32 };
        let a = tree(vec![c]);
        assert_eq!(answer(&a, ":1.5", 0, Object::Element(0, 0), ACTION, "DoAction", &[Value::I32(0)]), Suite::Values(vec![Value::Boolean(false)]));
    }

    /// 🛑 Inactive button (`active: false`, its TouchArea disabled): shown without ENABLED/SENSITIVE and its DoAction
    /// REFUSED, never an injected click lost in silence (08/12/2026).
    #[test]
    fn inactive_element_refused_and_dimmed() {
        let c = Target { window: "coquille-reglages".into(), surface: IdSurface::for_test(1), name: "Installer mousepad".into(), genre: Genre::Button, active: false, x: 40, y: 10, width: 80, height: 32 };
        let a = tree(vec![c.clone()]);
        let e = Object::Element(0, 0);
        assert_eq!(answer(&a, ":1.5", 0, e, ACTION, "DoAction", &[Value::I32(0)]), Suite::Values(vec![Value::Boolean(false)]), "never injected");
        assert_eq!(answer(&a, ":1.5", 0, e, ACCESSIBLE, "GetState", &[]), Suite::Values(vec![states(&[STATE_SHOWING, STATE_VISIBLE])]), "dimmed");
        let a = tree(vec![Target { active: true, ..c }]);
        assert!(matches!(answer(&a, ":1.5", 0, e, ACTION, "DoAction", &[Value::I32(0)]), Suite::Activate { .. }), "active again ⇒ activated");
    }

    #[test]
    fn gone_element_and_missing_interface_refused() {
        let a = reading();
        assert!(matches!(answer(&a, ":1.5", 0, Object::Element(0, 9), ACCESSIBLE, "GetRole", &[]), Suite::Error(ERROR_UNKNOWN_OBJECT, _)));
        assert!(matches!(answer(&a, ":1.5", 0, Object::Window(0), ACTION, "DoAction", &[Value::I32(0)]), Suite::Error(ERROR_UNKNOWN_METHOD, _)));
    }

    #[test]
    fn states_in_the_right_bits_and_id_set() {
        assert_eq!(states(&[8, 30, 33]), Value::Array("u".into(), vec![Value::U32((1 << 8) | (1 << 30)), Value::U32(1 << 1)]));
        let a = reading();
        let id = vec![Value::Str(APPLICATION.into()), Value::Str("Id".into()), Value::Variant(Box::new(Value::I32(42)))];
        assert_eq!(answer(&a, ":1.5", 0, Object::Root, PROPERTIES, "Set", &id), Suite::SetId(42));
    }
}
