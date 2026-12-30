//! FFI of libpipewire-0.3 (the SYSTEM's C library, written by hand: no Rust library). ONE single copy
//! for the whole shell: bar (volume, lights), gauge, dictation (microphone).
//! ⚠️ Structures copied from the 1.6.12 headers (`spa/utils/hook.h`, `spa/utils/dict.h`, `spa/buffer/buffer.h`,
//! `pipewire/core.h`, `node.h`, `stream.h`, `extensions/metadata.h`); sizes and offsets checked on 28/11/2026 by a
//! C program compiled against these headers (`offsetof`, `sizeof`): `pw_stream_events` = 96 bytes, `process` at 64,
//! `spa_data` = 40 bytes, `data` at 24, `chunk` at 32. If PipeWire changes these structures, it is HERE and nowhere else.
//! ⚠️ Since PipeWire 1.1, `pw_loop_get_fd`, `pw_registry_bind`, `pw_node_add_listener`... are EXPORTED
//! (`PW_API_*_IMPL`, checked with `nm -D` on 1.6.12).

use std::ffi::{CStr, c_char, c_int, c_void};

#[repr(C)]
pub struct SpaList {
    pub next: *mut c_void,
    pub prev: *mut c_void,
}

#[repr(C)]
pub struct SpaHook {
    pub link: SpaList,
    pub funcs: *const c_void,
    pub data: *mut c_void,
    pub removed: *const c_void,
    pub private: *mut c_void,
}

impl SpaHook {
    pub fn new() -> Box<SpaHook> {
        // ⚠️ MANDATORY: zero everywhere (an uninitialised spa_hook = corrupted linked list). Box: FIXED address,
        // PipeWire chains this hook as long as the listened object lives.
        Box::new(SpaHook {
            link: SpaList { next: std::ptr::null_mut(), prev: std::ptr::null_mut() },
            funcs: std::ptr::null(),
            data: std::ptr::null_mut(),
            removed: std::ptr::null(),
            private: std::ptr::null_mut(),
        })
    }
}

#[repr(C)]
pub struct SpaDictItem {
    pub key: *const c_char,
    pub value: *const c_char,
}

#[repr(C)]
pub struct SpaDict {
    pub flags: u32,
    pub n_items: u32,
    pub items: *const SpaDictItem,
}

#[repr(C)]
pub struct SpaPod {
    pub size: u32,
    pub type_: u32,
}

#[repr(C)]
pub struct SpaCallbacks {
    pub funcs: *const c_void,
    pub data: *mut c_void,
}

/// `struct spa_interface` (head of every proxy): its method table serves the NON exported functions (metadata).
#[repr(C)]
pub struct SpaInterface {
    pub type_: *const c_char,
    pub version: u32,
    pub cb: SpaCallbacks,
}

/// `struct pw_node_info` (pipewire/node.h).
#[repr(C)]
pub struct PwNodeInfo {
    pub id: u32,
    pub max_input_ports: u32,
    pub max_output_ports: u32,
    pub change_mask: u64,
    pub n_input_ports: u32,
    pub n_output_ports: u32,
    pub state: c_int,
    pub error: *const c_char,
    pub props: *const SpaDict,
    pub params: *const c_void,
    pub n_params: u32,
}

/// `struct pw_metadata_methods` version 0 (extensions/metadata.h): `pw_metadata_add_listener`/`set_property` are
/// NOT exported, we go through this table (what the C macro `spa_api_method_r` does).
#[repr(C)]
pub struct MetadataMethods {
    pub version: u32,
    pub add_listener: unsafe extern "C" fn(*mut c_void, *mut SpaHook, *const MetadataEvents, *mut c_void) -> c_int,
    pub set_property: unsafe extern "C" fn(*mut c_void, u32, *const c_char, *const c_char, *const c_char) -> c_int,
    pub clear: *const c_void,
}

#[repr(C)]
pub struct RegistryEvents {
    pub version: u32,
    pub global: Option<unsafe extern "C" fn(*mut c_void, u32, u32, *const c_char, u32, *const SpaDict)>,
    pub global_remove: Option<unsafe extern "C" fn(*mut c_void, u32)>,
}

#[repr(C)]
pub struct NodeEvents {
    pub version: u32,
    pub info: Option<unsafe extern "C" fn(*mut c_void, *const c_void)>,
    pub param: Option<unsafe extern "C" fn(*mut c_void, c_int, u32, u32, u32, *const SpaPod)>,
}

#[repr(C)]
pub struct MetadataEvents {
    pub version: u32,
    pub property: Option<unsafe extern "C" fn(*mut c_void, u32, *const c_char, *const c_char, *const c_char) -> c_int>,
}

/// `pw_core_events` version 0 : info, done, ping, error, remove_id, bound_id, add_mem, remove_mem (+ bound_props, v1).
#[repr(C)]
pub struct CoreEvents {
    pub version: u32,
    pub info: *const c_void,
    pub done: Option<unsafe extern "C" fn(*mut c_void, u32, c_int)>,
    pub ping: *const c_void,
    pub error: Option<unsafe extern "C" fn(*mut c_void, u32, c_int, c_int, *const c_char)>,
    pub remove_id: *const c_void,
    pub bound_id: *const c_void,
    pub add_mem: *const c_void,
    pub remove_mem: *const c_void,
    pub bound_props: *const c_void,
}

// SAFETY: constant function tables, never modified, read by libpipewire on the SINGLE thread.
unsafe impl Sync for CoreEvents {}

/// `pw_stream_events` (96 bytes, version 2): we declare version 0 (destroy..drained), the last two fields
/// (`command`, `trigger_done`) stay null and are not read.
#[repr(C)]
pub struct StreamEvents {
    pub version: u32,
    pub destroy: *const c_void,
    pub state_changed: Option<unsafe extern "C" fn(*mut c_void, c_int, c_int, *const c_char)>,
    pub control_info: *const c_void,
    pub io_changed: *const c_void,
    pub param_changed: *const c_void,
    pub add_buffer: *const c_void,
    pub remove_buffer: *const c_void,
    pub process: Option<unsafe extern "C" fn(*mut c_void)>,
    pub drained: *const c_void,
    pub command: *const c_void,
    pub trigger_done: *const c_void,
}

unsafe impl Sync for StreamEvents {}

/// `struct pw_buffer`: only `buffer` (offset 0) is read.
#[repr(C)]
pub struct PwBuffer {
    pub buffer: *mut SpaBuffer,
}

#[repr(C)]
pub struct SpaBuffer {
    pub n_metas: u32,
    pub n_datas: u32,
    pub metas: *mut c_void,
    pub datas: *mut SpaData,
}

#[repr(C)]
pub struct SpaData {
    pub type_: u32,
    pub flags: u32,
    pub fd: i64,
    pub mapoffset: u32,
    pub maxsize: u32,
    pub data: *mut c_void,
    pub chunk: *mut SpaChunk,
}

#[repr(C)]
pub struct SpaChunk {
    pub offset: u32,
    pub size: u32,
    pub stride: i32,
    pub flags: i32,
}

pub const PW_STREAM_FLAG_AUTOCONNECT: u32 = 1;
pub const PW_STREAM_FLAG_MAP_BUFFERS: u32 = 4;
pub const SPA_DIRECTION_INPUT: u32 = 0;
pub const PW_ID_ANY: u32 = 0xffff_ffff;
pub const PW_STREAM_STATE_ERROR: c_int = -1;

#[link(name = "pipewire-0.3")]
unsafe extern "C" {
    pub fn pw_init(argc: *mut c_int, argv: *mut *mut *mut c_char);
    pub fn pw_loop_new(props: *const SpaDict) -> *mut c_void;
    pub fn pw_loop_get_fd(l: *mut c_void) -> c_int;
    pub fn pw_loop_enter(l: *mut c_void);
    pub fn pw_loop_iterate(l: *mut c_void, timeout: c_int) -> c_int;
    pub fn pw_context_new(l: *mut c_void, props: *mut c_void, user_data_size: usize) -> *mut c_void;
    pub fn pw_context_connect(ctx: *mut c_void, props: *mut c_void, user_data_size: usize) -> *mut c_void;
    pub fn pw_core_add_listener(core: *mut c_void, hook: *mut SpaHook, events: *const CoreEvents, data: *mut c_void) -> c_int;
    pub fn pw_core_get_registry(core: *mut c_void, version: u32, user_data_size: usize) -> *mut c_void;
    /// Round trip (exported since 1.2, measured in 1.6.12 `nm -D`): `done(id, seq)` arrives once the server has
    /// answered every request sent BEFORE it (protocol order).
    pub fn pw_core_sync(core: *mut c_void, id: u32, seq: c_int) -> c_int;
    pub fn pw_registry_add_listener(reg: *mut c_void, hook: *mut SpaHook, events: *const RegistryEvents, data: *mut c_void) -> c_int;
    pub fn pw_registry_bind(reg: *mut c_void, id: u32, type_: *const c_char, version: u32, user_data_size: usize) -> *mut c_void;
    pub fn pw_node_add_listener(node: *mut c_void, hook: *mut SpaHook, events: *const NodeEvents, data: *mut c_void) -> c_int;
    pub fn pw_node_subscribe_params(node: *mut c_void, ids: *mut u32, n_ids: u32) -> c_int;
    pub fn pw_node_set_param(node: *mut c_void, id: u32, flags: u32, param: *const SpaPod) -> c_int;
    pub fn pw_proxy_add_object_listener(proxy: *mut c_void, hook: *mut SpaHook, funcs: *const c_void, data: *mut c_void);
    pub fn pw_proxy_destroy(proxy: *mut c_void);
    pub fn pw_core_disconnect(core: *mut c_void) -> c_int;
    pub fn pw_context_destroy(ctx: *mut c_void);
    pub fn pw_loop_leave(l: *mut c_void);
    pub fn pw_loop_destroy(l: *mut c_void);
    pub fn pw_properties_new(key: *const c_char, ...) -> *mut c_void;
    pub fn pw_stream_new(core: *mut c_void, name: *const c_char, props: *mut c_void) -> *mut c_void;
    pub fn pw_stream_add_listener(s: *mut c_void, hook: *mut SpaHook, events: *const StreamEvents, data: *mut c_void);
    pub fn pw_stream_connect(s: *mut c_void, direction: u32, target_id: u32, flags: u32, params: *mut *const SpaPod, n_params: u32) -> c_int;
    pub fn pw_stream_dequeue_buffer(s: *mut c_void) -> *mut PwBuffer;
    pub fn pw_stream_queue_buffer(s: *mut c_void, b: *mut PwBuffer) -> c_int;
    pub fn pw_stream_destroy(s: *mut c_void);
}

/// Value of a key of a `spa_dict` (properties of a registry object).
pub fn dict_value(d: *const SpaDict, key: &str) -> Option<String> {
    if d.is_null() {
        return None;
    }
    let d = unsafe { &*d };
    if d.items.is_null() {
        return None;
    }
    let items = unsafe { std::slice::from_raw_parts(d.items, d.n_items as usize) };
    items.iter().find_map(|it| {
        if it.key.is_null() || it.value.is_null() {
            return None;
        }
        let k = unsafe { CStr::from_ptr(it.key) };
        (k.to_bytes() == key.as_bytes()).then(|| unsafe { CStr::from_ptr(it.value) }.to_string_lossy().into_owned())
    })
}

/// C text ⇒ owned; null ⇒ `None`. SINGLE SOURCE (PipeWire here, libdbus in `bus/dbus.rs`).
pub fn owned(p: *const c_char) -> Option<String> {
    if p.is_null() { None } else { Some(unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned()) }
}

/// C text; null ⇒ empty.
pub fn text(p: *const c_char) -> String {
    owned(p).unwrap_or_default()
}
