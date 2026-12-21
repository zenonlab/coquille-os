//! PipeWire MIXER (outputs, inputs, application streams; volume, mute, default device): Sound section of
//! Settings AND mixer of the Dashboard. CORE `crate::pw` (moved from `settings/sound.rs` on 28/11/2026: the dashboard
//! imported it from another piece, and it had its own FFI through `dlopen`). FFI = `pw::ffi` (a single one), loop and
//! core = `pw::BusConnection` (descriptor watched by the single loop, `Context::watch_fd`).
//!
//! 🛑 Why not `wpctl`/`pactl` in a loop: polling. Why not the `pipewire` crate: one more library
//! (operator's rule of 21/11). The old `dlopen` (« a machine without PipeWire keeps its shell ») no longer protected
//! anything: the shell is LINKED to libpipewire since `pw/` (bar), and the PKGBUILD requires it.
//! ⚠️ NEVER call `pw_main_loop_run` nor `pw_thread_loop_*`: the first blocks the loop, the second creates a thread.
//! ⚠️ The C callbacks (registry, node, metadata) do NOT act: they NOTE (`Note`); the piece applies the notes
//! after the pass (`iterate`). No reentrance into PipeWire from a callback.
//! 🛑 `Drop` of `Pw` = connection CLOSED (proxies destroyed, then core, context, loop): a piece that drops it
//! (dashboard closed) keeps NOTHING; it MUST first `ctx.forget_fd` its token.
//!
//! Volume: `Props.channelVolumes` of the node (outputs, inputs, application streams); default device: metadata
//! « default », keys `default.configured.audio.sink|source` (what WirePlumber remembers), value `{"name":"..."}`.

use std::collections::BTreeMap;
use std::ffi::{CStr, CString, c_char, c_int, c_void};
use std::os::fd::OwnedFd;

use crate::json::{Json, escape};
use super::BusConnection;
use super::ffi::{self, MetadataEvents, MetadataMethods, NodeEvents, PwNodeInfo, RegistryEvents, SpaDict, SpaHook, SpaInterface, SpaPod};
use super::spa;

// ---------------------------------------------------------------------------------------------------------------
// PURE model (tested)
// ---------------------------------------------------------------------------------------------------------------

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Genre {
    /// Audio/Sink : haut-parleurs, casque.
    Output,
    /// Audio/Source : micro.
    Input,
    /// Stream/Output/Audio: an application playing sound.
    App,
    /// Stream/Input/Audio: an application LISTENING to a microphone (Settings > Privacy).
    Listening,
    /// Stream/Input/Video: an application reading a camera or a shared screen (Settings > Privacy).
    Filmed,
}

/// `media.class` ⇒ kind (the rest — video sources, MIDI — is not shown; recording and camera streams = Privacy). Same classes as
/// pipewire-pulse (pavucontrol): a VIRTUAL source (`Audio/Source/Virtual`: the VM's microphone, echo filter) is a
/// microphone. 🛑 Do not remove it: Settings said « No microphone » (test `classes_shown_like_pavucontrol`).
/// `Audio/Duplex` (output AND input at once) is not shown: a node has only one kind here (known, not done).
pub fn genre_of(class: &str) -> Option<Genre> {
    match class {
        "Audio/Sink" => Some(Genre::Output),
        "Audio/Source" | "Audio/Source/Virtual" => Some(Genre::Input),
        "Stream/Output/Audio" => Some(Genre::App),
        "Stream/Input/Audio" => Some(Genre::Listening),
        "Stream/Input/Video" => Some(Genre::Filmed),
        _ => None,
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Node {
    pub id: u32,
    pub genre: Genre,
    /// `node.name` (key of the « default »).
    pub name: String,
    /// Shown text.
    pub title: String,
    pub sub_title: String,
    pub volumes: Vec<f32>,
    pub mute: bool,
}

/// Readable title of a node from its properties.
pub fn titles(genre: Genre, props: &BTreeMap<String, String>) -> (String, String) {
    let p = |k: &str| props.get(k).filter(|v| !v.is_empty()).cloned();
    match genre {
        Genre::App | Genre::Listening | Genre::Filmed => (
            p("application.name").or_else(|| p("node.description")).or_else(|| p("node.name")).unwrap_or_else(|| "Application".into()),
            p("media.name").unwrap_or_default(),
        ),
        _ => (
            p("node.description").or_else(|| p("node.nick")).or_else(|| p("node.name")).unwrap_or_else(|| coquille_i18n::tr!("Device").into()),
            p("device.api").map(|a| if a == "bluez5" { "Bluetooth".to_string() } else { String::new() }).unwrap_or_default(),
        ),
    }
}

/// Value `{"name":"alsa_output..."}` of the « default » metadata ⇒ the name.
pub fn name_of_default(value: &str) -> Option<String> {
    Json::read(value).ok()?.field("name")?.text().map(String::from)
}

pub fn value_default(name: &str) -> String {
    format!("{{\"name\":\"{}\"}}", escape(name))
}

/// « Configured » key of the default (what WirePlumber remembers from one session to the next).
pub fn key_default_configure(g: Genre) -> Option<&'static str> {
    match g {
        Genre::Output => Some("default.configured.audio.sink"),
        Genre::Input => Some("default.configured.audio.source"),
        Genre::App | Genre::Listening | Genre::Filmed => None,
    }
}

#[derive(Default, Debug)]
pub struct StateSound {
    pub nodes: BTreeMap<u32, Node>,
    pub default_output: Option<String>,
    pub default_input: Option<String>,
}

impl StateSound {
    /// The hand moved a volume slider: sent to PipeWire (`pw` absent = nothing sent), and the slider follows at
    /// once (optimistic: PipeWire confirms through its `param` event). ONE door for Settings > Sound and the
    /// dashboard (guard 90 found the copy on 07/12/2026). `false` = no node of this kind under `id`.
    pub fn set_volume(&mut self, pw: Option<&Pw>, g: Genre, id: u32, cursor: f32) -> bool {
        let Some(n) = self.nodes.get_mut(&id).filter(|n| n.genre == g) else { return false };
        let channels = n.volumes.len();
        if let Some(pw) = pw {
            pw.set(id, channels, Some(cursor), None);
        }
        n.volumes = vec![spa::from_cursor(cursor); channels.max(1)];
        true
    }

    /// Nodes of a kind, the default device first then by title (stable order on screen).
    pub fn list(&self, g: Genre) -> Vec<&Node> {
        let default = match g {
            Genre::Output => self.default_output.as_deref(),
            Genre::Input => self.default_input.as_deref(),
            Genre::App | Genre::Listening | Genre::Filmed => None,
        };
        let mut v: Vec<&Node> = self.nodes.values().filter(|n| n.genre == g).collect();
        v.sort_by(|a, b| (Some(b.name.as_str()) == default).cmp(&(Some(a.name.as_str()) == default)).then(a.title.cmp(&b.title)));
        v
    }

    pub fn is_default(&self, n: &Node) -> bool {
        match n.genre {
            Genre::Output => self.default_output.as_deref() == Some(n.name.as_str()),
            Genre::Input => self.default_input.as_deref() == Some(n.name.as_str()),
            Genre::App | Genre::Listening | Genre::Filmed => false,
        }
    }

    /// Applies a note of the PipeWire loop. Returns true if the display changes.
    pub fn apply(&mut self, n: &Note) -> bool {
        match n {
            Note::Global { id, props, .. } => {
                let Some(g) = props.get("media.class").and_then(|c| genre_of(c)) else { return false };
                let (title, sub_title) = titles(g, props);
                let name = props.get("node.name").cloned().unwrap_or_default();
                self.nodes.insert(*id, Node { id: *id, genre: g, name, title, sub_title, volumes: vec![], mute: false });
                true
            }
            Note::Removed { id } => self.nodes.remove(id).is_some(),
            Note::Info { id, props } => {
                // 🛑 An `info` without properties (STATE change only: the protocol sends the props only if
                // `PW_NODE_CHANGE_MASK_PROPS`) says NOTHING about the name: ignore it. Otherwise the title became « Device »
                // as soon as a stream started (seen on 28/11: the VM's output renamed during dictation).
                if props.is_empty() {
                    return false;
                }
                let Some(no) = self.nodes.get_mut(id) else { return false };
                let (t, s) = titles(no.genre, props);
                let change = (t.as_str(), s.as_str()) != (no.title.as_str(), no.sub_title.as_str());
                no.title = t;
                no.sub_title = s;
                change
            }
            Note::Param { id, pod } => {
                let (Some(no), Some(read)) = (self.nodes.get_mut(id), spa::read_props(pod)) else { return false };
                if let Some(v) = read.volumes {
                    no.volumes = v;
                }
                if let Some(m) = read.mute {
                    no.mute = m;
                }
                true
            }
            Note::Meta { key, value } => {
                let v = value.as_deref().and_then(name_of_default);
                match key.as_str() {
                    "default.audio.sink" => self.default_output = v,
                    "default.audio.source" => self.default_input = v,
                    _ => return false,
                }
                true
            }
        }
    }
}

/// What a C callback saw (applied AFTER the pass of the PipeWire loop).
#[derive(Clone, Debug, PartialEq)]
pub enum Note {
    Global { id: u32, interface: String, props: BTreeMap<String, String> },
    Removed { id: u32 },
    Info { id: u32, props: BTreeMap<String, String> },
    Param { id: u32, pod: Vec<u8> },
    Meta { key: String, value: Option<String> },
}

// ---------------------------------------------------------------------------------------------------------------
// Connexion (FFI = `pw::ffi`)
// ---------------------------------------------------------------------------------------------------------------

type P = *mut c_void;

const VERSION_NODE: u32 = 3;
const VERSION_METADATA: u32 = 3;
const INTERFACE_NODE: &str = "PipeWire:Interface:Node";
const INTERFACE_METADATA: &str = "PipeWire:Interface:Metadata";

/// Where the C callbacks take notes (fixed address: Box).
struct Collection {
    notes: std::cell::RefCell<Vec<Note>>,
}

struct DatumNode {
    collection: *const Collection,
    id: u32,
}

struct ProxyNode {
    proxy: P,
    _hook: Box<SpaHook>,
    _datum: Box<DatumNode>,
}

/// Live PipeWire connection. ⚠️ Single-thread (raw pointers), on purpose.
/// ⚠️ Order of the fields MANDATORY (Rust releases them in order, AFTER `Drop::drop`): `connexion` (core ⇒ context
/// ⇒ loop) BEFORE the registry hook and the collector (read by the callbacks until disconnection).
pub struct Pw {
    nodes: BTreeMap<u32, ProxyNode>,
    meta: Option<(P, Box<SpaHook>)>,
    registry: P,
    connection: BusConnection,
    _hook_registry: Box<SpaHook>,
    collection: Box<Collection>,
    /// Round trip asked after the last binding (`BusConnection::sync`); `None` = state complete (`synced`).
    waiting: Option<i32>,
    /// Bindings made since the connection (a removal in the same batch must not hide one).
    bindings: u64,
}

impl Drop for Pw {
    fn drop(&mut self) {
        // Bound proxies (nodes, metadata) destroyed BEFORE the connection (the registry leaves with the core).
        for (_, n) in std::mem::take(&mut self.nodes) {
            unsafe { ffi::pw_proxy_destroy(n.proxy) };
        }
        if let Some((p, _)) = self.meta.take() {
            unsafe { ffi::pw_proxy_destroy(p) };
        }
    }
}

unsafe fn dict(d: *const SpaDict) -> BTreeMap<String, String> {
    let mut m = BTreeMap::new();
    if d.is_null() {
        return m;
    }
    let d = unsafe { &*d };
    for k in 0..d.n_items as usize {
        let it = unsafe { &*d.items.add(k) };
        if it.key.is_null() || it.value.is_null() {
            continue;
        }
        let (c, v) = unsafe { (CStr::from_ptr(it.key), CStr::from_ptr(it.value)) };
        m.insert(c.to_string_lossy().into_owned(), v.to_string_lossy().into_owned());
    }
    m
}

unsafe fn text(p: *const c_char) -> Option<String> {
    if p.is_null() { None } else { Some(unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned()) }
}

unsafe extern "C" fn callback_global(data: P, id: u32, _perm: u32, interface: *const c_char, _v: u32, props: *const SpaDict) {
    let r = unsafe { &*(data as *const Collection) };
    let interface = unsafe { text(interface) }.unwrap_or_default();
    if interface != INTERFACE_NODE && interface != INTERFACE_METADATA {
        return;
    }
    let props = unsafe { dict(props) };
    r.notes.borrow_mut().push(Note::Global { id, interface, props });
}

unsafe extern "C" fn callback_removed(data: P, id: u32) {
    let r = unsafe { &*(data as *const Collection) };
    r.notes.borrow_mut().push(Note::Removed { id });
}

unsafe extern "C" fn callback_info(data: P, info: *const c_void) {
    let info = info as *const PwNodeInfo;
    let d = unsafe { &*(data as *const DatumNode) };
    if info.is_null() {
        return;
    }
    let props = unsafe { dict((*info).props) };
    unsafe { &*d.collection }.notes.borrow_mut().push(Note::Info { id: d.id, props });
}

unsafe extern "C" fn callback_param(data: P, _seq: c_int, id_param: u32, _i: u32, _n: u32, pod: *const SpaPod) {
    let d = unsafe { &*(data as *const DatumNode) };
    if pod.is_null() || id_param != spa::PARAM_PROPS {
        return;
    }
    // Size of the pod = header (8) + size of the body (first word).
    let size = unsafe { *(pod as *const u32) } as usize + 8;
    let bytes = unsafe { std::slice::from_raw_parts(pod as *const u8, size) }.to_vec();
    unsafe { &*d.collection }.notes.borrow_mut().push(Note::Param { id: d.id, pod: bytes });
}

unsafe extern "C" fn callback_meta(data: P, subject: u32, key: *const c_char, _t: *const c_char, value: *const c_char) -> c_int {
    let r = unsafe { &*(data as *const Collection) };
    if subject == 0
        && let Some(key) = unsafe { text(key) }
    {
        r.notes.borrow_mut().push(Note::Meta { key, value: unsafe { text(value) } });
    }
    0
}

static EV_REGISTRY: RegistryEvents = RegistryEvents { version: 0, global: Some(callback_global), global_remove: Some(callback_removed) };
static EV_NODE: NodeEvents = NodeEvents { version: 0, info: Some(callback_info), param: Some(callback_param) };
static EV_META: MetadataEvents = MetadataEvents { version: 0, property: Some(callback_meta) };

impl Pw {
    /// Connects to the daemon (`pw::BusConnection`), listens to the registry. Also returns the descriptor to watch.
    pub fn connect() -> Result<(Pw, OwnedFd), String> {
        let (connection, fd) = BusConnection::open()?;
        let registry = connection.registry(3);
        if registry.is_null() {
            return Err("PipeWire: registry refused".into());
        }
        let pw = Pw { nodes: BTreeMap::new(), meta: None, registry, connection, _hook_registry: SpaHook::new(), collection: Box::new(Collection { notes: Default::default() }), waiting: None, bindings: 0 };
        let mut pw = pw;
        let data = &*pw.collection as *const Collection as P;
        unsafe { ffi::pw_registry_add_listener(pw.registry, &mut *pw._hook_registry, &EV_REGISTRY, data) };
        pw.waiting = Some(pw.connection.sync());
        Ok((pw, fd))
    }

    /// Connection lost (PipeWire restarted): message to say once; the piece then drops `Pw` and reconnects.
    pub fn error(&mut self) -> Option<String> {
        self.connection.error()
    }

    /// ONE non-blocking pass of the PipeWire loop, then the callbacks' notes (called on `Event::Fd`).
    pub fn iterate(&mut self) -> Vec<Note> {
        self.connection.iterate();
        let notes: Vec<Note> = self.collection.notes.borrow_mut().drain(..).collect();
        let bound = self.bindings;
        for n in &notes {
            match n {
                Note::Global { id, interface, props } if interface == INTERFACE_NODE => {
                    if props.get("media.class").is_some_and(|c| genre_of(c).is_some()) {
                        self.bind_node(*id);
                    }
                }
                Note::Global { id, interface, props } if interface == INTERFACE_METADATA => {
                    if props.get("metadata.name").map(String::as_str) == Some("default") && self.meta.is_none() {
                        self.bind_meta(*id);
                    }
                }
                Note::Removed { id } => {
                    if let Some(p) = self.nodes.remove(id) {
                        unsafe { ffi::pw_proxy_destroy(p.proxy) };
                    }
                }
                _ => {}
            }
        }
        // 🛑 COMPLETE STATE by round trips, never a delay (goal step 5, 06/12/2026: a setting read by key must see the
        // default device and its volume). The first `done` says every global is announced; each new binding asks
        // ANOTHER round trip, whose `done` comes after the bound objects' info and params (protocol order).
        if self.bindings != bound {
            self.waiting = Some(self.connection.sync());
        } else if self.waiting.is_some() && self.waiting == self.connection.last_done() {
            self.waiting = None;
        }
        notes
    }

    /// Every node and the default devices known (round trip answered after the last binding).
    pub fn synced(&self) -> bool {
        self.waiting.is_none()
    }

    /// Asks a new round trip after a change sent by `set`/`choose_default`: `synced` turns true once the server
    /// has handled it and sent the params it changed (a setting asked by key reads the value back then).
    pub fn resync(&mut self) {
        self.waiting = Some(self.connection.sync());
    }

    fn bind_node(&mut self, id: u32) {
        let t = CString::new(INTERFACE_NODE).expect("constante");
        let proxy = unsafe { ffi::pw_registry_bind(self.registry, id, t.as_ptr(), VERSION_NODE, 0) };
        if proxy.is_null() {
            eprintln!("coquille: PipeWire: node {id} not bound");
            return;
        }
        let datum = Box::new(DatumNode { collection: &*self.collection, id });
        let mut hook = SpaHook::new();
        let mut ids = [spa::PARAM_PROPS];
        unsafe {
            ffi::pw_node_add_listener(proxy, &mut *hook, &EV_NODE, &*datum as *const DatumNode as P);
            ffi::pw_node_subscribe_params(proxy, ids.as_mut_ptr(), 1);
        }
        self.nodes.insert(id, ProxyNode { proxy, _hook: hook, _datum: datum });
        self.bindings += 1;
    }

    fn bind_meta(&mut self, id: u32) {
        let t = CString::new(INTERFACE_METADATA).expect("constante");
        let proxy = unsafe { ffi::pw_registry_bind(self.registry, id, t.as_ptr(), VERSION_METADATA, 0) };
        if proxy.is_null() {
            return;
        }
        let mut hook = SpaHook::new();
        unsafe {
            // pw_metadata_add_listener is not exported: call through the interface's method table (what
            // the C macro `spa_api_method_r` does).
            let i = &*(proxy as *const SpaInterface);
            let m = &*(i.cb.funcs as *const MetadataMethods);
            (m.add_listener)(i.cb.data, &mut *hook, &EV_META, &*self.collection as *const Collection as P);
        }
        self.meta = Some((proxy, hook));
        self.bindings += 1;
    }

    /// Volume (slider position 0..1, same value on each channel) and/or mute of a node.
    pub fn set(&self, id: u32, channels: usize, cursor: Option<f32>, mute: Option<bool>) {
        let Some(n) = self.nodes.get(&id) else { return };
        let volumes = cursor.map(|c| vec![spa::from_cursor(c); channels.max(1)]);
        let bytes = spa::props(volumes.as_deref(), mute);
        // Pod aligned on 8 bytes (SPA requirement): copied into 64-bit words.
        let mut words = vec![0u64; bytes.len().div_ceil(8)];
        unsafe { std::ptr::copy_nonoverlapping(bytes.as_ptr(), words.as_mut_ptr() as *mut u8, bytes.len()) };
        unsafe { ffi::pw_node_set_param(n.proxy, spa::PARAM_PROPS, 0, words.as_ptr() as *const SpaPod) };
    }

    /// Default device (WirePlumber remembers it and moves the streams to it).
    pub fn choose_default(&self, genre: Genre, name: &str) {
        let (Some((proxy, _)), Some(key)) = (&self.meta, key_default_configure(genre)) else { return };
        let (Ok(c), Ok(t), Ok(v)) = (CString::new(key), CString::new("Spa:String:JSON"), CString::new(value_default(name))) else { return };
        unsafe {
            let i = &*(*proxy as *const SpaInterface);
            let m = &*(i.cb.funcs as *const MetadataMethods);
            (m.set_property)(i.cb.data, 0, c.as_ptr(), t.as_ptr(), v.as_ptr());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn props(p: &[(&str, &str)]) -> BTreeMap<String, String> {
        p.iter().map(|(a, b)| (a.to_string(), b.to_string())).collect()
    }

    #[test]
    fn layouts_c_reread() {
        assert_eq!(std::mem::size_of::<SpaHook>(), 48);
        assert_eq!(std::mem::size_of::<SpaInterface>(), 32);
        assert_eq!(std::mem::size_of::<SpaDict>(), 16);
        assert_eq!(std::mem::offset_of!(PwNodeInfo, change_mask), 16);
        assert_eq!(std::mem::offset_of!(PwNodeInfo, props), 48);
        assert_eq!(std::mem::offset_of!(PwNodeInfo, n_params), 64);
    }

    #[test]
    fn state_follows_notes() {
        let mut e = StateSound::default();
        let hp = props(&[("media.class", "Audio/Sink"), ("node.name", "alsa.hp"), ("node.description", "Haut-parleurs")]);
        assert!(e.apply(&Note::Global { id: 40, interface: INTERFACE_NODE.into(), props: hp }));
        let headset = props(&[("media.class", "Audio/Sink"), ("node.name", "bluez.casque"), ("node.description", "Casque"), ("device.api", "bluez5")]);
        assert!(e.apply(&Note::Global { id: 41, interface: INTERFACE_NODE.into(), props: headset }));
        assert!(!e.apply(&Note::Global { id: 42, interface: INTERFACE_NODE.into(), props: props(&[("media.class", "Video/Source")]) }));
        assert!(!e.apply(&Note::Info { id: 40, props: BTreeMap::new() }), "info without props (state only): name kept");
        assert_eq!(e.nodes[&40].title, "Haut-parleurs");
        assert!(e.apply(&Note::Param { id: 40, pod: spa::props(Some(&[0.125, 0.125]), Some(true)) }));
        assert_eq!((e.nodes[&40].volumes.len(), e.nodes[&40].mute), (2, true));
        assert!(e.apply(&Note::Meta { key: "default.audio.sink".into(), value: Some(value_default("bluez.casque")) }));
        let l = e.list(Genre::Output);
        assert_eq!(l[0].name, "bluez.casque", "the default first");
        assert_eq!(l[0].sub_title, "Bluetooth");
        assert!(e.is_default(l[0]) && !e.is_default(l[1]));
        assert!(e.apply(&Note::Removed { id: 41 }));
        assert!(!e.apply(&Note::Removed { id: 41 }));
        assert!(e.apply(&Note::Meta { key: "default.audio.sink".into(), value: None }));
        assert_eq!(e.default_output, None);
    }

    /// The ONE volume door (Settings > Sound and the dashboard) moves only a node of the asked kind: a slider of
    /// the outputs never moves a microphone sharing nothing but an id range (found blind by `--mutate auto`, 07/12).
    #[test]
    fn set_volume_moves_only_a_node_of_the_asked_kind() {
        let mut e = StateSound::default();
        let hp = props(&[("media.class", "Audio/Sink"), ("node.name", "alsa.hp")]);
        assert!(e.apply(&Note::Global { id: 40, interface: INTERFACE_NODE.into(), props: hp }));
        assert!(e.apply(&Note::Param { id: 40, pod: spa::props(Some(&[0.125, 0.125]), Some(false)) }));
        assert!(!e.set_volume(None, Genre::Input, 40, 1.0), "an output is never moved as a microphone");
        assert_eq!(e.nodes[&40].volumes, vec![0.125, 0.125]);
        assert!(!e.set_volume(None, Genre::Output, 41, 1.0), "no node under that id");
        assert!(e.set_volume(None, Genre::Output, 40, 1.0));
        assert_eq!(e.nodes[&40].volumes, vec![spa::from_cursor(1.0); 2], "the slider follows at once, every channel");
    }

    #[test]
    fn titles_of_apps() {
        let p = props(&[("application.name", "Firefox"), ("media.name", "Video")]);
        assert_eq!(titles(Genre::App, &p), ("Firefox".into(), "Video".into()));
        assert_eq!(titles(Genre::App, &props(&[])).0, "Application");
        // Recording stream = separate kind (Privacy), never among the applications that PLAY (Sound, dashboard).
        assert_eq!(genre_of("Stream/Input/Audio"), Some(Genre::Listening));
        assert_eq!(titles(Genre::Listening, &p).0, "Firefox");
        assert_eq!(key_default_configure(Genre::App), None);
        assert_eq!(name_of_default("not json"), None);
        // Values written by WirePlumber (cases taken from the old `pod::name_default`, removed on 28/11): `son` reads here.
        assert_eq!(name_of_default(r#"{"name":"alsa_output.pci-0000_03_00.1.hdmi-stereo"}"#).as_deref(), Some("alsa_output.pci-0000_03_00.1.hdmi-stereo"));
        assert_eq!(name_of_default(r#"{ "name" : "a\"b" }"#).as_deref(), Some("a\"b"));
        assert_eq!(name_of_default(r#"{"nom":"x"}"#), None);
        assert_eq!(name_of_default(r#"{"name":"unfinished"#), None);
    }

    /// Node classes shown, those of pipewire-pulse (`stream_type_from_media_class` of
    /// module-protocol-pulse/manager.c, read on 28/11/2026): a VIRTUAL source (the VM's microphone, `loopback`, echo
    /// filter) is a microphone as for pavucontrol. 🛑 Without `Audio/Source/Virtual`, Settings said « No microphone »
    /// while the VM's microphone existed (seen on 28/11).
    #[test]
    fn classes_shown_like_pavucontrol() {
        assert_eq!(genre_of("Audio/Sink"), Some(Genre::Output));
        assert_eq!(genre_of("Audio/Source"), Some(Genre::Input));
        assert_eq!(genre_of("Audio/Source/Virtual"), Some(Genre::Input));
        assert_eq!(genre_of("Stream/Output/Audio"), Some(Genre::App));
        assert_eq!(genre_of("Stream/Input/Audio"), Some(Genre::Listening));
        assert_eq!(genre_of("Stream/Input/Video"), Some(Genre::Filmed));
        assert_eq!(genre_of("Video/Source"), None);
    }
}
