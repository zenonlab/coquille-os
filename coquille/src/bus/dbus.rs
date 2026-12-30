//! D-Bus WITHOUT a thread or a Rust library: the SYSTEM's libdbus-1, called directly (about twenty functions).
//!
//! 🛑 Why not zbus / the `dbus` crate: zbus pulls ~40 crates and an asynchronous executor (a thread that runs for
//! nothing); the rule « a feature adds no library » (operator, 21/11/2026) requires calling the
//! system. libdbus-1 is present on every Arch (dbus-broker/dbus depends on it).
//! 🔑 Integration in the loop: the connection's descriptor (`dbus_connection_get_unix_fd`) is watched by calloop;
//! when the kernel says « readable », `read()` does ONE non-blocking pass (`read_write(0)`) then empties the queue.
//! ⚠️ NEVER call `dbus_connection_read_write` with a delay > 0 nor `dbus_connection_read_write_dispatch`:
//! the single loop would be blocked. ⚠️ A BLOCKING call (`ask_name`, `add_rule`) can read messages
//! ahead: the loop therefore empties the queue after each pass (`read()`), never only on fd wake-up.
//! ⚠️ Single-threaded: `BusConnection` and `Message` are neither Send nor Sync (raw pointers), on purpose.

use crate::pw::ffi::owned;
use std::ffi::{CString, c_char, c_int, c_uint, c_void};
use std::ptr::NonNull;

#[repr(C)]
struct RawConnection(c_void);
#[repr(C)]
struct RawMessage(c_void);

/// `DBusError` (dbus-errors.h) : deux pointeurs, un champ de bits, un pointeur.
#[repr(C)]
struct DBusError {
    name: *const c_char,
    message: *const c_char,
    bits: c_uint,
    padding: *mut c_void,
}

/// `DBusMessageIter`: opaque structure of 72 bytes on x86_64 (dbus-message.h); 128 aligned on 8 = safe margin.
#[repr(C, align(8))]
struct Iter([u8; 128]);

impl Iter {
    fn empty() -> Self {
        Iter([0; 128])
    }
}

#[link(name = "dbus-1")]
unsafe extern "C" {
    fn dbus_error_init(e: *mut DBusError);
    fn dbus_error_free(e: *mut DBusError);
    fn dbus_error_is_set(e: *const DBusError) -> u32;
    fn dbus_bus_get_private(t: c_int, e: *mut DBusError) -> *mut RawConnection;
    fn dbus_bus_request_name(c: *mut RawConnection, name: *const c_char, flags: c_uint, e: *mut DBusError) -> c_int;
    fn dbus_bus_add_match(c: *mut RawConnection, rule: *const c_char, e: *mut DBusError);
    fn dbus_bus_remove_match(c: *mut RawConnection, rule: *const c_char, e: *mut DBusError);
    fn dbus_bus_get_unique_name(c: *mut RawConnection) -> *const c_char;
    fn dbus_connection_set_exit_on_disconnect(c: *mut RawConnection, v: u32);
    fn dbus_connection_get_unix_fd(c: *mut RawConnection, fd: *mut c_int) -> u32;
    fn dbus_connection_read_write(c: *mut RawConnection, delay_ms: c_int) -> u32;
    fn dbus_connection_pop_message(c: *mut RawConnection) -> *mut RawMessage;
    fn dbus_connection_send(c: *mut RawConnection, m: *mut RawMessage, series: *mut u32) -> u32;
    fn dbus_connection_flush(c: *mut RawConnection);
    fn dbus_connection_close(c: *mut RawConnection);
    fn dbus_connection_unref(c: *mut RawConnection);
    fn dbus_message_new_method_call(dest: *const c_char, path: *const c_char, iface: *const c_char, method: *const c_char) -> *mut RawMessage;
    fn dbus_message_new_signal(path: *const c_char, iface: *const c_char, name: *const c_char) -> *mut RawMessage;
    fn dbus_message_new_method_return(m: *mut RawMessage) -> *mut RawMessage;
    fn dbus_message_new_error(m: *mut RawMessage, name: *const c_char, text: *const c_char) -> *mut RawMessage;
    fn dbus_message_ref(m: *mut RawMessage) -> *mut RawMessage;
    fn dbus_message_unref(m: *mut RawMessage);
    fn dbus_message_get_type(m: *mut RawMessage) -> c_int;
    fn dbus_message_get_path(m: *mut RawMessage) -> *const c_char;
    fn dbus_message_get_interface(m: *mut RawMessage) -> *const c_char;
    fn dbus_message_get_member(m: *mut RawMessage) -> *const c_char;
    fn dbus_message_get_sender(m: *mut RawMessage) -> *const c_char;
    fn dbus_message_get_destination(m: *mut RawMessage) -> *const c_char;
    fn dbus_message_get_error_name(m: *mut RawMessage) -> *const c_char;
    fn dbus_message_get_serial(m: *mut RawMessage) -> u32;
    fn dbus_message_get_reply_serial(m: *mut RawMessage) -> u32;
    fn dbus_message_get_no_reply(m: *mut RawMessage) -> u32;
    fn dbus_message_set_no_reply(m: *mut RawMessage, no_reply: u32);
    fn dbus_message_iter_init(m: *mut RawMessage, it: *mut Iter) -> u32;
    fn dbus_message_iter_init_append(m: *mut RawMessage, it: *mut Iter);
    fn dbus_message_iter_get_arg_type(it: *mut Iter) -> c_int;
    fn dbus_message_iter_get_element_type(it: *mut Iter) -> c_int;
    fn dbus_message_iter_get_basic(it: *mut Iter, v: *mut c_void);
    fn dbus_message_iter_get_fixed_array(it: *mut Iter, v: *mut c_void, n: *mut c_int);
    fn dbus_message_iter_get_signature(it: *mut Iter) -> *mut c_char;
    fn dbus_message_iter_next(it: *mut Iter) -> u32;
    fn dbus_message_iter_recurse(it: *mut Iter, sub: *mut Iter);
    fn dbus_message_iter_append_basic(it: *mut Iter, t: c_int, v: *const c_void) -> u32;
    fn dbus_message_iter_append_fixed_array(it: *mut Iter, t: c_int, v: *const c_void, n: c_int) -> u32;
    fn dbus_message_iter_open_container(it: *mut Iter, t: c_int, sig: *const c_char, sub: *mut Iter) -> u32;
    fn dbus_message_iter_close_container(it: *mut Iter, sub: *mut Iter) -> u32;
    fn dbus_free(p: *mut c_void);
    fn dbus_connection_open_private(address: *const c_char, e: *mut DBusError) -> *mut RawConnection;
    fn dbus_bus_register(c: *mut RawConnection, e: *mut DBusError) -> u32;
    fn dbus_connection_send_with_reply_and_block(c: *mut RawConnection, m: *mut RawMessage, delay_ms: c_int, e: *mut DBusError) -> *mut RawMessage;
}

/// Targeted bus: session (notifications, MPRIS, the shell itself), system (NetworkManager, BlueZ) or
/// accessibility (AT-SPI: private bus whose address is asked from `org.a11y.Bus`; opened by `open_address`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum WhichBus {
    Session,
    System,
    Accessibility,
}

/// Genre d'un message (constantes DBUS_MESSAGE_TYPE_*).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Genre {
    Call,
    Reply,
    Error,
    Signal,
    Unknown,
}

/// D-Bus value decoded or to encode. `Bytes` = `ay` array in one block (notification images: never one
/// `Value` per byte). Descriptors (`h`) are not handled: `NonManaged` reports them without crashing.
#[derive(Clone, Debug, PartialEq)]
pub enum Value {
    Octet(u8),
    Boolean(bool),
    I16(i16),
    U16(u16),
    I32(i32),
    U32(u32),
    I64(i64),
    U64(u64),
    Double(f64),
    Str(String),
    Path(String),
    Signature(String),
    Bytes(Vec<u8>),
    /// Homogeneous array: signature of ONE element (mandatory: an empty array must still say its type).
    Array(String, Vec<Value>),
    /// `a{kv}` dictionary: signatures of the key and the value, then the entries.
    Dict(String, String, Vec<(Value, Value)>),
    Struct(Vec<Value>),
    Variant(Box<Value>),
    NonManaged(char),
}

impl Value {
    /// D-Bus signature of the value (`s`, `a{sv}`, `(iiibiiay)`...).
    pub fn signature(&self) -> String {
        match self {
            Value::Octet(_) => "y".into(),
            Value::Boolean(_) => "b".into(),
            Value::I16(_) => "n".into(),
            Value::U16(_) => "q".into(),
            Value::I32(_) => "i".into(),
            Value::U32(_) => "u".into(),
            Value::I64(_) => "x".into(),
            Value::U64(_) => "t".into(),
            Value::Double(_) => "d".into(),
            Value::Str(_) => "s".into(),
            Value::Path(_) => "o".into(),
            Value::Signature(_) => "g".into(),
            Value::Bytes(_) => "ay".into(),
            Value::Array(e, _) => format!("a{e}"),
            Value::Dict(k, v, _) => format!("a{{{k}{v}}}"),
            Value::Struct(c) => format!("({})", c.iter().map(Value::signature).collect::<String>()),
            Value::Variant(_) => "v".into(),
            Value::NonManaged(c) => c.to_string(),
        }
    }

    pub fn string(&self) -> Option<&str> {
        match self {
            Value::Str(s) | Value::Path(s) | Value::Signature(s) => Some(s),
            Value::Variant(v) => v.string(),
            _ => None,
        }
    }
}

fn cstring(s: &str) -> Result<CString, String> {
    CString::new(s).map_err(|_| format!("D-Bus: NUL byte in '{s}'"))
}

/// D-Bus message (libdbus's reference counter: `Clone` = `ref`, `Drop` = `unref`).
pub struct Message {
    ptr: NonNull<RawMessage>,
}

impl Clone for Message {
    fn clone(&self) -> Self {
        unsafe { dbus_message_ref(self.ptr.as_ptr()) };
        Message { ptr: self.ptr }
    }
}

impl Drop for Message {
    fn drop(&mut self) {
        unsafe { dbus_message_unref(self.ptr.as_ptr()) };
    }
}

impl std::fmt::Debug for Message {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "Message({:?} {:?}.{:?} {:?})", self.genre(), self.interface(), self.member(), self.path())
    }
}

impl Message {
    fn from(p: *mut RawMessage) -> Result<Self, String> {
        NonNull::new(p).map(|ptr| Message { ptr }).ok_or_else(|| "D-Bus: out of memory".to_string())
    }

    /// Method call towards `destination`.
    pub fn call(destination: &str, path: &str, interface: &str, method: &str) -> Result<Self, String> {
        let (d, c, i, m) = (cstring(destination)?, cstring(path)?, cstring(interface)?, cstring(method)?);
        Self::from(unsafe { dbus_message_new_method_call(d.as_ptr(), c.as_ptr(), i.as_ptr(), m.as_ptr()) })
    }

    pub fn signal(path: &str, interface: &str, name: &str) -> Result<Self, String> {
        let (c, i, n) = (cstring(path)?, cstring(interface)?, cstring(name)?);
        Self::from(unsafe { dbus_message_new_signal(c.as_ptr(), i.as_ptr(), n.as_ptr()) })
    }

    /// (Empty) answer to this call; add values to it with `ajouter`.
    pub fn reply(&self) -> Result<Self, String> {
        Self::from(unsafe { dbus_message_new_method_return(self.ptr.as_ptr()) })
    }

    /// The three makers above with their values: ONE writing, for every piece.
    pub fn call_with(destination: &str, path: &str, interface: &str, method: &str, values: &[Value]) -> Result<Self, String> {
        Self::call(destination, path, interface, method)?.with(values)
    }

    pub fn signal_with(path: &str, interface: &str, name: &str, values: &[Value]) -> Result<Self, String> {
        Self::signal(path, interface, name)?.with(values)
    }

    pub fn reply_with(&self, values: &[Value]) -> Result<Self, String> {
        self.reply()?.with(values)
    }

    fn with(mut self, values: &[Value]) -> Result<Self, String> {
        self.add(values)?;
        Ok(self)
    }

    pub fn error(&self, name: &str, text: &str) -> Result<Self, String> {
        let (n, t) = (cstring(name)?, cstring(text)?);
        Self::from(unsafe { dbus_message_new_error(self.ptr.as_ptr(), n.as_ptr(), t.as_ptr()) })
    }

    pub fn genre(&self) -> Genre {
        match unsafe { dbus_message_get_type(self.ptr.as_ptr()) } {
            1 => Genre::Call,
            2 => Genre::Reply,
            3 => Genre::Error,
            4 => Genre::Signal,
            _ => Genre::Unknown,
        }
    }

    pub fn path(&self) -> Option<String> {
        owned(unsafe { dbus_message_get_path(self.ptr.as_ptr()) })
    }
    pub fn interface(&self) -> Option<String> {
        owned(unsafe { dbus_message_get_interface(self.ptr.as_ptr()) })
    }
    pub fn member(&self) -> Option<String> {
        owned(unsafe { dbus_message_get_member(self.ptr.as_ptr()) })
    }
    pub fn sender(&self) -> Option<String> {
        owned(unsafe { dbus_message_get_sender(self.ptr.as_ptr()) })
    }
    pub fn destination(&self) -> Option<String> {
        owned(unsafe { dbus_message_get_destination(self.ptr.as_ptr()) })
    }
    pub fn name_error(&self) -> Option<String> {
        owned(unsafe { dbus_message_get_error_name(self.ptr.as_ptr()) })
    }
    pub fn number(&self) -> u32 {
        unsafe { dbus_message_get_serial(self.ptr.as_ptr()) }
    }
    pub fn number_answered(&self) -> u32 {
        unsafe { dbus_message_get_reply_serial(self.ptr.as_ptr()) }
    }
    /// Says no answer is expected (the bus sends none back): for a call whose result nobody reads.
    pub fn no_reply(&mut self) {
        unsafe { dbus_message_set_no_reply(self.ptr.as_ptr(), 1) }
    }
    /// True if the caller said it expects no answer.
    pub fn without_reply(&self) -> bool {
        unsafe { dbus_message_get_no_reply(self.ptr.as_ptr()) != 0 }
    }

    /// Decodes ALL the arguments.
    pub fn arguments(&self) -> Vec<Value> {
        let mut it = Iter::empty();
        let mut v = Vec::new();
        if unsafe { dbus_message_iter_init(self.ptr.as_ptr(), &mut it) } == 0 {
            return v;
        }
        loop {
            if unsafe { dbus_message_iter_get_arg_type(&mut it) } == 0 {
                break;
            }
            v.push(read_value(&mut it));
            if unsafe { dbus_message_iter_next(&mut it) } == 0 {
                break;
            }
        }
        v
    }

    /// Adds arguments at the end of the message.
    pub fn add(&mut self, values: &[Value]) -> Result<(), String> {
        let mut it = Iter::empty();
        unsafe { dbus_message_iter_init_append(self.ptr.as_ptr(), &mut it) };
        for v in values {
            write_value(&mut it, v)?;
        }
        Ok(())
    }
}

fn read_value(it: &mut Iter) -> Value {
    let t = unsafe { dbus_message_iter_get_arg_type(it) } as u8;
    macro_rules! basic {
        ($ty:ty, $var:ident) => {{
            let mut x: $ty = Default::default();
            unsafe { dbus_message_iter_get_basic(it, (&mut x as *mut $ty).cast()) };
            Value::$var(x)
        }};
    }
    match t {
        b'y' => basic!(u8, Octet),
        b'b' => {
            let mut x: u32 = 0;
            unsafe { dbus_message_iter_get_basic(it, (&mut x as *mut u32).cast()) };
            Value::Boolean(x != 0)
        }
        b'n' => basic!(i16, I16),
        b'q' => basic!(u16, U16),
        b'i' => basic!(i32, I32),
        b'u' => basic!(u32, U32),
        b'x' => basic!(i64, I64),
        b't' => basic!(u64, U64),
        b'd' => basic!(f64, Double),
        b's' | b'o' | b'g' => {
            let mut p: *const c_char = std::ptr::null();
            unsafe { dbus_message_iter_get_basic(it, (&mut p as *mut *const c_char).cast()) };
            let s = owned(p).unwrap_or_default();
            match t {
                b's' => Value::Str(s),
                b'o' => Value::Path(s),
                _ => Value::Signature(s),
            }
        }
        b'v' => {
            let mut sub = Iter::empty();
            unsafe { dbus_message_iter_recurse(it, &mut sub) };
            Value::Variant(Box::new(read_value(&mut sub)))
        }
        b'r' => {
            let mut sub = Iter::empty();
            unsafe { dbus_message_iter_recurse(it, &mut sub) };
            Value::Struct(read_suite(&mut sub))
        }
        b'a' => {
            let elem = unsafe { dbus_message_iter_get_element_type(it) } as u8;
            let mut sub = Iter::empty();
            unsafe { dbus_message_iter_recurse(it, &mut sub) };
            if elem == b'y' {
                let mut p: *const u8 = std::ptr::null();
                let mut n: c_int = 0;
                unsafe { dbus_message_iter_get_fixed_array(&mut sub, (&mut p as *mut *const u8).cast(), &mut n) };
                let bytes = if p.is_null() || n <= 0 { Vec::new() } else { unsafe { std::slice::from_raw_parts(p, n as usize) }.to_vec() };
                return Value::Bytes(bytes);
            }
            // Full signature of the array (« a{sv} », « as »...): the element = everything but the initial « a ».
            let sig = unsafe {
                let p = dbus_message_iter_get_signature(it);
                let s = owned(p).unwrap_or_default();
                dbus_free(p.cast());
                s
            };
            let sig_elem = sig.get(1..).unwrap_or("").to_string();
            if elem == b'e' {
                let (k, v) = split_input(&sig_elem);
                let mut inputs = Vec::new();
                while unsafe { dbus_message_iter_get_arg_type(&mut sub) } != 0 {
                    let mut e = Iter::empty();
                    unsafe { dbus_message_iter_recurse(&mut sub, &mut e) };
                    let c = read_value(&mut e);
                    unsafe { dbus_message_iter_next(&mut e) };
                    let val = read_value(&mut e);
                    inputs.push((c, val));
                    unsafe { dbus_message_iter_next(&mut sub) };
                }
                Value::Dict(k, v, inputs)
            } else {
                Value::Array(sig_elem, read_suite(&mut sub))
            }
        }
        other => Value::NonManaged(other as char),
    }
}

fn read_suite(it: &mut Iter) -> Vec<Value> {
    let mut v = Vec::new();
    while unsafe { dbus_message_iter_get_arg_type(it) } != 0 {
        v.push(read_value(it));
        if unsafe { dbus_message_iter_next(it) } == 0 {
            break;
        }
    }
    v
}

/// « {sv} » ⇒ ("s", "v"); « {s(ii)} » ⇒ ("s", "(ii)"). A dictionary's key is always a simple type.
fn split_input(sig: &str) -> (String, String) {
    let inner = sig.strip_prefix('{').and_then(|s| s.strip_suffix('}')).unwrap_or("");
    let mut c = inner.chars();
    let k = c.next().map(String::from).unwrap_or_default();
    (k, c.collect())
}

fn write_value(it: &mut Iter, v: &Value) -> Result<(), String> {
    fn basic<T>(it: &mut Iter, t: u8, x: &T) -> Result<(), String> {
        if unsafe { dbus_message_iter_append_basic(it, t as c_int, (x as *const T).cast()) } == 0 {
            return Err("D-Bus: out of memory".into());
        }
        Ok(())
    }
    fn container(it: &mut Iter, t: u8, sig: Option<&str>, f: impl FnOnce(&mut Iter) -> Result<(), String>) -> Result<(), String> {
        let sig_c = match sig {
            Some(s) => Some(cstring(s)?),
            None => None,
        };
        let mut sub = Iter::empty();
        let p = sig_c.as_ref().map_or(std::ptr::null(), |c| c.as_ptr());
        if unsafe { dbus_message_iter_open_container(it, t as c_int, p, &mut sub) } == 0 {
            return Err("D-Bus: container opening refused".into());
        }
        f(&mut sub)?;
        if unsafe { dbus_message_iter_close_container(it, &mut sub) } == 0 {
            return Err("D-Bus: container closing refused".into());
        }
        Ok(())
    }
    match v {
        Value::Octet(x) => basic(it, b'y', x),
        Value::Boolean(b) => basic(it, b'b', &(*b as u32)),
        Value::I16(x) => basic(it, b'n', x),
        Value::U16(x) => basic(it, b'q', x),
        Value::I32(x) => basic(it, b'i', x),
        Value::U32(x) => basic(it, b'u', x),
        Value::I64(x) => basic(it, b'x', x),
        Value::U64(x) => basic(it, b't', x),
        Value::Double(x) => basic(it, b'd', x),
        Value::Str(s) | Value::Path(s) | Value::Signature(s) => {
            let c = cstring(s)?;
            let p = c.as_ptr();
            let t = match v {
                Value::Str(_) => b's',
                Value::Path(_) => b'o',
                _ => b'g',
            };
            basic(it, t, &p)
        }
        Value::Bytes(o) => container(it, b'a', Some("y"), |s| {
            let p = o.as_ptr();
            if unsafe { dbus_message_iter_append_fixed_array(s, b'y' as c_int, (&p as *const *const u8).cast(), o.len() as c_int) } == 0 {
                return Err("D-Bus: byte array refused".into());
            }
            Ok(())
        }),
        Value::Array(sig, elems) => container(it, b'a', Some(sig), |s| {
            for e in elems {
                if e.signature() != *sig {
                    return Err(format!("D-Bus: element '{}' in an array of '{sig}'", e.signature()));
                }
                write_value(s, e)?;
            }
            Ok(())
        }),
        Value::Dict(k, val, inputs) => container(it, b'a', Some(&format!("{{{k}{val}}}")), |s| {
            for (c, x) in inputs {
                container(s, b'e', None, |e| {
                    write_value(e, c)?;
                    write_value(e, x)
                })?;
            }
            Ok(())
        }),
        Value::Struct(fields) => container(it, b'r', None, |s| fields.iter().try_for_each(|c| write_value(s, c))),
        Value::Variant(x) => container(it, b'v', Some(&x.signature()), |s| write_value(s, x)),
        Value::NonManaged(c) => Err(format!("D-Bus: type '{c}' not handled by the shell")),
    }
}

/// PRIVATE connection to a bus (never shared with another library of the process).
pub struct BusConnection {
    ptr: NonNull<RawConnection>,
}

fn check(e: &mut DBusError) -> Result<(), String> {
    if unsafe { dbus_error_is_set(e) } != 0 {
        let msg = format!("{} : {}", owned(e.name).unwrap_or_default(), owned(e.message).unwrap_or_default());
        unsafe { dbus_error_free(e) };
        return Err(msg);
    }
    Ok(())
}

fn error_empty() -> DBusError {
    let mut e = DBusError { name: std::ptr::null(), message: std::ptr::null(), bits: 0, padding: std::ptr::null_mut() };
    unsafe { dbus_error_init(&mut e) };
    e
}

impl BusConnection {
    /// Connection + authentication + `Hello` (blocking, LOCAL socket: a few milliseconds, the kernel answers).
    pub fn open(bus: WhichBus) -> Result<Self, String> {
        let mut e = error_empty();
        let t = match bus {
            WhichBus::Session => 0,
            WhichBus::System => 1,
            WhichBus::Accessibility => return Err("accessibility bus: address required (open_address)".into()),
        };
        let p = unsafe { dbus_bus_get_private(t, &mut e) };
        check(&mut e)?;
        let ptr = NonNull::new(p).ok_or_else(|| format!("bus {bus:?} unreachable"))?;
        // ⚠️ MANDATORY: by default libdbus calls _exit() if the bus disappears. The shell MUST survive and say it.
        unsafe { dbus_connection_set_exit_on_disconnect(ptr.as_ptr(), 0) };
        Ok(BusConnection { ptr })
    }

    /// Private bus by its ADDRESS (AT-SPI accessibility bus), registered with its daemon (`Hello`, local).
    pub fn open_address(address: &str) -> Result<Self, String> {
        let a = cstring(address)?;
        let mut e = error_empty();
        let p = unsafe { dbus_connection_open_private(a.as_ptr(), &mut e) };
        check(&mut e)?;
        let ptr = NonNull::new(p).ok_or_else(|| format!("bus {address} unreachable"))?;
        // ⚠️ MANDATORY: by default libdbus calls _exit() if the bus disappears. The shell MUST survive.
        unsafe { dbus_connection_set_exit_on_disconnect(ptr.as_ptr(), 0) };
        let c = BusConnection { ptr };
        let mut e = error_empty();
        unsafe { dbus_bus_register(c.ptr.as_ptr(), &mut e) };
        check(&mut e)?;
        Ok(c)
    }

    /// BLOCKING call (answer or error, bounded to `delay_ms`). 🛑 RESERVED to the `coquille ordi` client (separate
    /// process, src/computer.rs): NEVER in the shell, which has a single thread and never blocks (test
    /// `blocking_call_reserved_to_client`).
    pub fn call_blocking(&self, m: &Message, delay_ms: i32) -> Result<Message, String> {
        let mut e = error_empty();
        let p = unsafe { dbus_connection_send_with_reply_and_block(self.ptr.as_ptr(), m.ptr.as_ptr(), delay_ms, &mut e) };
        check(&mut e)?;
        Message::from(p)
    }

    /// Descriptor to watch (readable ⇒ call `read`).
    pub fn fd(&self) -> Result<c_int, String> {
        let mut fd: c_int = -1;
        if unsafe { dbus_connection_get_unix_fd(self.ptr.as_ptr(), &mut fd) } == 0 {
            return Err("D-Bus: no descriptor".into());
        }
        Ok(fd)
    }

    pub fn name_unique(&self) -> Option<String> {
        owned(unsafe { dbus_bus_get_unique_name(self.ptr.as_ptr()) })
    }

    /// Sends then empties the send buffer (local socket: the kernel takes everything at once).
    pub fn send(&self, m: &Message) -> Result<u32, String> {
        let mut series = 0;
        if unsafe { dbus_connection_send(self.ptr.as_ptr(), m.ptr.as_ptr(), &mut series) } == 0 {
            return Err("D-Bus: send refused (memory)".into());
        }
        unsafe { dbus_connection_flush(self.ptr.as_ptr()) };
        Ok(series)
    }

    /// Asks for a well-known name (blocking, local). True = primary owner; false = already taken by another.
    /// Flag 4 = DBUS_NAME_FLAG_DO_NOT_QUEUE: never in a silent queue.
    pub fn ask_name(&self, name: &str) -> Result<bool, String> {
        let n = cstring(name)?;
        let mut e = error_empty();
        let r = unsafe { dbus_bus_request_name(self.ptr.as_ptr(), n.as_ptr(), 4, &mut e) };
        check(&mut e)?;
        // 1 = PRIMARY_OWNER, 4 = ALREADY_OWNER.
        Ok(r == 1 || r == 4)
    }

    /// Signal subscription (rule « type='signal',interface='...' »), blocking, local.
    pub fn add_rule(&self, rule: &str) -> Result<(), String> {
        let r = cstring(rule)?;
        let mut e = error_empty();
        unsafe { dbus_bus_add_match(self.ptr.as_ptr(), r.as_ptr(), &mut e) };
        check(&mut e)
    }

    /// End of a subscription set by `add_rule` (SAME rule text), blocking, local. A TRANSIENT listening
    /// (panel open) MUST end here: a forgotten rule would wake the shell at rest at each signal.
    pub fn remove_rule(&self, rule: &str) -> Result<(), String> {
        let r = cstring(rule)?;
        let mut e = error_empty();
        unsafe { dbus_bus_remove_match(self.ptr.as_ptr(), r.as_ptr(), &mut e) };
        check(&mut e)
    }

    /// ONE non-blocking pass then all the messages already received. `Err` = connection lost.
    pub fn read(&self) -> Result<Vec<Message>, String> {
        let alive = unsafe { dbus_connection_read_write(self.ptr.as_ptr(), 0) } != 0;
        let mut v = Vec::new();
        loop {
            let p = unsafe { dbus_connection_pop_message(self.ptr.as_ptr()) };
            match NonNull::new(p) {
                Some(ptr) => v.push(Message { ptr }),
                None => break,
            }
        }
        if !alive && v.is_empty() {
            return Err("D-Bus connection lost".into());
        }
        Ok(v)
    }
}

impl Drop for BusConnection {
    fn drop(&mut self) {
        unsafe {
            dbus_connection_close(self.ptr.as_ptr());
            dbus_connection_unref(self.ptr.as_ptr());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Encoding ⇒ decoding round trip without a bus (libdbus builds messages outside a connection).
    #[test]
    fn values_round_trip() {
        let values = vec![
            Value::Str("Firefox".into()),
            Value::U32(7),
            Value::Boolean(true),
            Value::Array("s".into(), vec![Value::Str("défaut".into()), Value::Str("Ouvrir".into())]),
            Value::Array("s".into(), vec![]),
            Value::Dict(
                "s".into(),
                "v".into(),
                vec![
                    (Value::Str("urgency".into()), Value::Variant(Box::new(Value::Octet(2)))),
                    (
                        Value::Str("image-data".into()),
                        Value::Variant(Box::new(Value::Struct(vec![
                            Value::I32(1),
                            Value::I32(1),
                            Value::I32(4),
                            Value::Boolean(true),
                            Value::I32(8),
                            Value::I32(4),
                            Value::Bytes(vec![1, 2, 3, 255]),
                        ]))),
                    ),
                ],
            ),
            Value::I32(-1),
            Value::Path("/fr/coquille/Coquille".into()),
            Value::Double(0.5),
        ];
        let mut m = Message::signal("/test", "fr.coquille.Test", "Essai").unwrap();
        m.add(&values).unwrap();
        assert_eq!(m.arguments(), values);
        assert_eq!(m.genre(), Genre::Signal);
        assert_eq!(m.interface().as_deref(), Some("fr.coquille.Test"));
        let sig: String = values.iter().map(Value::signature).collect();
        assert_eq!(sig, "subasasa{sv}iod");
    }

    #[test]
    fn dashboard_heterogeneous_refused() {
        let mut m = Message::signal("/test", "fr.coquille.Test", "Essai").unwrap();
        let r = m.add(&[Value::Array("s".into(), vec![Value::U32(1)])]);
        assert!(r.unwrap_err().contains("array"));
    }

    /// 🛑 A blocking call in the shell would freeze bar, dock and windows: only the `ordi` client is allowed.
    #[test]
    fn blocking_call_reserved_to_client() {
        let src = coquille_files::repo().join("coquille/src");
        let mut faults = Vec::new();
        let mut battery = vec![src.clone()];
        while let Some(d) = battery.pop() {
            for f in std::fs::read_dir(&d).unwrap().flatten() {
                let p = f.path();
                if p.is_dir() {
                    battery.push(p);
                } else if p.extension().is_some_and(|e| e == "rs") {
                    let name = p.strip_prefix(&src).unwrap().to_string_lossy().replace('\\', "/");
                    let text = std::fs::read_to_string(&p).unwrap();
                    if name != "computer.rs" && name != "bus/dbus.rs" && text.contains(".call_blocking(") {
                        faults.push(name);
                    }
                }
            }
        }
        assert!(faults.is_empty(), "blocking D-Bus call outside the ordi client: {faults:?}");
    }

    #[test]
    fn input_of_dictionary() {
        assert_eq!(split_input("{sv}"), ("s".into(), "v".into()));
        assert_eq!(split_input("{s(ii)}"), ("s".into(), "(ii)".into()));
    }
}
