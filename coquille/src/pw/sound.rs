//! PipeWire CORE: default OUTPUT sound (volume, mute) and microphone/camera indicators, followed by PipeWire's
//! EVENTS. ONE copy for the bar (icon, indicators) AND the gauge (osd); moved here on 28/11/2026 from
//! `bar/sound.rs` (the gauge had its own FFI, `osd/pipewire.rs`, removed).
//!
//! 🔑 Mechanics: `BusConnection` (own loop, descriptor entrusted to `Context::watch_fd`); at each
//! `Event::Fd`, `iterate()` consumes everything. The C callbacks (registry, node, metadata) only fill
//! `Internal`; the piece then reads `state()` again.
//! - Default output = metadata `default` / key `default.audio.sink` (`{"name":"..."}`), written by WirePlumber.
//! - Volume/mute = `Props` parameter of the `Audio/Sink` node (`subscribe_params` subscription): linear `channelVolumes`,
//!   shown CUBIC like pavucontrol/pactl/waybar (`percent`).
//! - Microphone in use = a `Stream/Input/Audio` node exists (outside measuring streams: `stream.monitor`); camera =
//!   `Stream/Input/Video`. Announced on state change: NO polling.
//! 🛑 Writes (wheel, mute, volume keys) go through `wpctl` (WirePlumber) started on the user's
//!   ACTION: never a write of `Props` by hand (WirePlumber keeps volumes per route, it would be bypassed).
//! 🛑 A piece that needs another PipeWire object adds it HERE (or in `pw/`) with its test, never a copy.

use std::collections::{HashMap, HashSet};
use std::ffi::{CStr, c_char, c_int, c_void};
use std::os::fd::{AsFd, AsRawFd, BorrowedFd, OwnedFd};
use std::time::{Duration, Instant};

use super::BusConnection;
use super::ffi::*;
use super::mixer::name_of_default;
use super::spa::{PARAM_PROPS, read_props, percent};

/// Role of a node from its properties (`media.class`, `stream.monitor`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Role {
    Output,
    Micro,
    Camera,
    Other,
}

pub fn role(class: &str, monitor: bool) -> Role {
    match class {
        "Audio/Sink" => Role::Output,
        "Stream/Input/Audio" if !monitor => Role::Micro,
        "Stream/Input/Video" => Role::Camera,
        _ => Role::Other,
    }
}

/// State of the default sound, read by the bar (icon, text, indicators) and the gauge (percent, mute).
#[derive(Clone, Debug, Default, PartialEq)]
pub struct StateSound {
    pub known: bool,
    pub percent: u32,
    pub mute: bool,
    pub micro: bool,
    pub camera: bool,
}

// ---------------------------------------------------------------- Rappels de PipeWire

static EV_REGISTRY: RegistryEvents = RegistryEvents { version: 0, global: Some(callback_global), global_remove: Some(callback_removal) };
static EV_NODE: NodeEvents = NodeEvents { version: 0, info: None, param: Some(callback_param) };
static EV_META: MetadataEvents = MetadataEvents { version: 0, property: Some(callback_property) };
const TYPE_NODE: &CStr = c"PipeWire:Interface:Node";
const TYPE_META: &CStr = c"PipeWire:Interface:Metadata";

/// Bound object (output node or metadata): its proxy, its hook, its callback context.
struct Linked {
    proxy: *mut c_void,
    _hook: Box<SpaHook>,
    _ctx: Box<CtxNode>,
}

impl Drop for Linked {
    fn drop(&mut self) {
        // The destroyed proxy takes the list where the hook is chained: the hook is freed AFTER (field order).
        unsafe { pw_proxy_destroy(self.proxy) };
    }
}

struct CtxNode {
    internal: *mut Internal,
    id: u32,
}

struct Output {
    name: String,
    volume: Option<f32>,
    mute: bool,
    _link: Linked,
}

struct Internal {
    registry: *mut c_void,
    exited: HashMap<u32, Output>,
    meta: Option<Linked>,
    default: String,
    micros: HashSet<u32>,
    cameras: HashSet<u32>,
}

impl Default for Internal {
    fn default() -> Self {
        Internal {
            registry: std::ptr::null_mut(),
            exited: HashMap::new(),
            meta: None,
            default: String::new(),
            micros: HashSet::new(),
            cameras: HashSet::new(),
        }
    }
}

unsafe extern "C" fn callback_global(data: *mut c_void, id: u32, _perm: u32, type_: *const c_char, _version: u32, props: *const SpaDict) {
    let i = unsafe { &mut *(data as *mut Internal) };
    if type_.is_null() {
        return;
    }
    let t = unsafe { CStr::from_ptr(type_) };
    if t == TYPE_NODE {
        let class = dict_value(props, "media.class").unwrap_or_default();
        let monitor = dict_value(props, "stream.monitor").as_deref() == Some("true");
        match role(&class, monitor) {
            Role::Micro => {
                i.micros.insert(id);
            }
            Role::Camera => {
                i.cameras.insert(id);
            }
            Role::Output => {
                let name = dict_value(props, "node.name").unwrap_or_default();
                if let Some(link) = bind(i, id, TYPE_NODE, 3) {
                    let mut ids = [PARAM_PROPS];
                    unsafe { pw_node_subscribe_params(link.proxy, ids.as_mut_ptr(), 1) };
                    i.exited.insert(id, Output { name, volume: None, mute: false, _link: link });
                }
            }
            Role::Other => {}
        }
    } else if t == TYPE_META && dict_value(props, "metadata.name").as_deref() == Some("default") && i.meta.is_none() {
        i.meta = bind(i, id, TYPE_META, 3);
    }
}

/// Binds a registry object and hooks our callbacks onto it (node or metadata).
fn bind(i: &mut Internal, id: u32, type_: &CStr, version: u32) -> Option<Linked> {
    let proxy = unsafe { pw_registry_bind(i.registry, id, type_.as_ptr(), version, 0) };
    if proxy.is_null() {
        return None;
    }
    let mut hook = SpaHook::new();
    let mut ctx = Box::new(CtxNode { internal: i as *mut Internal, id });
    let data = &mut *ctx as *mut CtxNode as *mut c_void;
    if type_ == TYPE_NODE {
        unsafe { pw_node_add_listener(proxy, &mut *hook, &EV_NODE, data) };
    } else {
        unsafe { pw_proxy_add_object_listener(proxy, &mut *hook, &EV_META as *const MetadataEvents as *const c_void, data) };
    }
    Some(Linked { proxy, _hook: hook, _ctx: ctx })
}

unsafe extern "C" fn callback_removal(data: *mut c_void, id: u32) {
    let i = unsafe { &mut *(data as *mut Internal) };
    i.micros.remove(&id);
    i.cameras.remove(&id);
    i.exited.remove(&id); // Drop de Lie : pw_proxy_destroy
}

unsafe extern "C" fn callback_param(data: *mut c_void, _seq: c_int, id: u32, _index: u32, _next: u32, param: *const SpaPod) {
    if param.is_null() || id != PARAM_PROPS {
        return;
    }
    let ctx = unsafe { &*(data as *const CtxNode) };
    let i = unsafe { &mut *ctx.internal };
    let size = unsafe { (*param).size } as usize + 8;
    let bytes = unsafe { std::slice::from_raw_parts(param as *const u8, size) };
    if let (Some(s), Some((volume, mute))) = (i.exited.get_mut(&ctx.id), read_props(bytes).map(|l| (l.average(), l.mute))) {
        if volume.is_some() {
            s.volume = volume;
        }
        if let Some(m) = mute {
            s.mute = m;
        }
    }
}

unsafe extern "C" fn callback_property(data: *mut c_void, subject: u32, key: *const c_char, _t: *const c_char, value: *const c_char) -> c_int {
    let ctx = unsafe { &*(data as *const CtxNode) };
    let i = unsafe { &mut *ctx.internal };
    if subject != 0 {
        return 0;
    }
    if key.is_null() {
        i.default.clear(); // everything cleared
        return 0;
    }
    if unsafe { CStr::from_ptr(key) }.to_bytes() == b"default.audio.sink" {
        i.default = if value.is_null() { String::new() } else { name_of_default(&unsafe { CStr::from_ptr(value) }.to_string_lossy()).unwrap_or_default() };
    }
    0
}

/// The default sound's PipeWire connection: ONE for the whole shell, opened by the core (`Context::sound_connect`), read by
/// the bar and the gauge through `Event::Sound`. Connection lost ⇒ SAID, then remade at the next gesture
/// on the volume (no reconnection timer); the old one is destroyed ENTIRELY (`Drop`): nothing leaks.
/// ⚠️ Field order MANDATORY (Rust frees them in order): `connexion` (core ⇒ context ⇒ loop) BEFORE the
/// registry hook (memory chained in the registry) and `internal` (read by the callbacks).
pub struct Sound {
    connection: BusConnection,
    _hook_registry: Box<SpaHook>,
    internal: Box<Internal>,
}

impl Drop for Sound {
    fn drop(&mut self) {
        // Bound proxies (outputs, metadata) destroyed BEFORE the connection (fields freed after this body).
        self.internal.exited.clear();
        self.internal.meta = None;
    }
}

impl Sound {
    /// Opens the connection and returns the descriptor to entrust to `Context::watch_fd`.
    pub fn open() -> Result<(Sound, OwnedFd), String> {
        let (connection, fd) = BusConnection::open()?;
        // From here on, any exit in error destroys everything through `Drop` (nothing leaks).
        let mut sound = Sound { connection, _hook_registry: SpaHook::new(), internal: Box::default() };
        let data = &mut *sound.internal as *mut Internal as *mut c_void;
        sound.internal.registry = sound.connection.registry(3);
        if sound.internal.registry.is_null() {
            return Err("PipeWire: registry refused".into());
        }
        unsafe { pw_registry_add_listener(sound.internal.registry, &mut *sound._hook_registry, &EV_REGISTRY, data) };
        Ok((sound, fd))
    }

    /// Consumes EVERYTHING that is ready (level-triggered watching, pass cap: see `pw::BusConnection::iterate`).
    pub fn iterate(&mut self) {
        self.connection.iterate();
    }

    /// Connection lost (message to say once).
    pub fn error(&mut self) -> Option<String> {
        self.connection.error()
    }

    pub fn state(&self) -> StateSound {
        let i = &self.internal;
        let output = the_default(&i.default, i.exited.values(), |o| &o.name);
        let (known, pct, mute) = match output.and_then(|s| s.volume.map(|v| (percent(v), s.mute))) {
            Some((p, m)) => (true, p, m),
            None => (false, 0, false),
        };
        StateSound { known, percent: pct, mute, micro: !i.micros.is_empty(), camera: !i.cameras.is_empty() }
    }
}

/// Is there a default output, waited for at most `bound`? For a SHORT process that asks at session start: PipeWire is
/// started by its first client, and WirePlumber names the default output only once it has found the cards (23/12/2026:
/// « no sound output » said at each start of a healthy computer, 20 ms after WirePlumber was launched).
/// The bound (`indécidable`: no card, or not found yet?) is only reached on a computer without any output.
pub fn output_within(bound: Duration) -> bool {
    let Ok((mut sound, fd)) = Sound::open() else { return false };
    let settled = settled_within(fd.as_fd(), bound, || {
        sound.iterate();
        sound.error().is_some() || the_default(&sound.internal.default, sound.internal.exited.values(), |o| &o.name).is_some()
    });
    settled && sound.error().is_none()
}

/// The default output: named by WirePlumber AND present (it keeps the name of an unplugged one). PURE.
/// 🛑 NEVER « the only output there is » as a fallback: at session start the card exists BEFORE WirePlumber has put
/// its saved volume back, and names it only after (measured 23/12/2026 in a PC with a sound card): the volume read in
/// between then « changed », and the gauge showed itself at every sign-in though nobody had touched the sound.
fn the_default<'a, O>(default: &str, mut outputs: impl Iterator<Item = &'a O>, name: impl Fn(&'a O) -> &'a str) -> Option<&'a O> {
    outputs.find(|o| !default.is_empty() && name(o) == default)
}

/// `settled` asked now, then at each EVENT of `fd`, until it says yes or `bound` is over.
fn settled_within(fd: BorrowedFd, bound: Duration, mut settled: impl FnMut() -> bool) -> bool {
    let end = Instant::now() + bound;
    while !settled() {
        let left = end.saturating_duration_since(Instant::now());
        let mut p = libc::pollfd { fd: fd.as_raw_fd(), events: libc::POLLIN, revents: 0 };
        if left.is_zero() || unsafe { libc::poll(&mut p, 1, left.as_millis() as c_int + 1) } == 0 {
            return false;
        }
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_late_sound_output_is_waited_for_and_an_absent_one_is_not_invented() {
        use std::io::{Read, Write};
        let (mut here, mut there) = std::os::unix::net::UnixStream::pair().unwrap();
        there.write_all(b"abc").unwrap();
        let watched = here.try_clone().unwrap();
        let mut asked = 0;
        // Said at the third question only: two events were followed.
        assert!(settled_within(watched.as_fd(), Duration::from_secs(5), || {
            asked += 1;
            asked == 3 || (here.read_exact(&mut [0]).is_err())
        }));
        assert_eq!(asked, 3);
        here.read_exact(&mut [0]).unwrap();
        assert!(!settled_within(watched.as_fd(), Duration::from_millis(1), || false), "nothing comes: the bound ends it");
        assert!(settled_within(watched.as_fd(), Duration::ZERO, || true), "already there: no wait");
    }

    #[test]
    fn a_lone_output_is_not_the_default_before_wireplumber_names_it() {
        let found = |default: &str, outputs: &[&'static str]| the_default(default, outputs.iter(), |o| *o).copied();
        assert_eq!(found("", &["card"]), None, "its volume is not the saved one yet: no state, so no gauge at sign-in");
        assert_eq!(found("card", &["card"]), Some("card"));
        assert_eq!(found("hdmi", &["usb", "hdmi"]), Some("hdmi"));
        assert_eq!(found("hdmi", &["usb"]), None, "named, but unplugged");
        assert_eq!(found("", &[""]), None, "WirePlumber has not chosen yet");
    }

    #[test]
    fn roles_of_nodes() {
        assert_eq!(role("Audio/Sink", false), Role::Output);
        assert_eq!(role("Stream/Input/Audio", false), Role::Micro);
        assert_eq!(role("Stream/Input/Audio", true), Role::Other, "pavucontrol's meter: not a microphone");
        assert_eq!(role("Stream/Input/Video", false), Role::Camera);
        assert_eq!(role("Audio/Source", false), Role::Other);
    }
}
