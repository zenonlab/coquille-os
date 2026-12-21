//! Connection to PipeWire: own loop (never run: iterated by the shell), context, core. Loss of connection
//! (core error, id 0) noted and returned by `error()`; an object's error said in the journal.

use std::ffi::{c_char, c_int, c_void};
use std::os::fd::{FromRawFd, OwnedFd};

use super::ffi::*;

struct StateCore {
    error: Option<String>,
    /// Sequence of the last `done` of the core (answer to `sync`).
    done: Option<c_int>,
}

static EV_CORE: CoreEvents = CoreEvents {
    version: 0,
    info: std::ptr::null(),
    done: Some(callback_done),
    ping: std::ptr::null(),
    error: Some(callback_error),
    remove_id: std::ptr::null(),
    bound_id: std::ptr::null(),
    add_mem: std::ptr::null(),
    remove_mem: std::ptr::null(),
    bound_props: std::ptr::null(),
};

unsafe extern "C" fn callback_done(data: *mut c_void, id: u32, seq: c_int) {
    // id 0 = the core: answer to OUR `sync` (another id would be an object's own round trip, none asked).
    if id == 0 {
        unsafe { &mut *(data as *mut StateCore) }.done = Some(seq);
    }
}

unsafe extern "C" fn callback_error(data: *mut c_void, id: u32, _seq: c_int, res: c_int, message: *const c_char) {
    let e = unsafe { &mut *(data as *mut StateCore) };
    // id 0 = the core itself: connection lost (PipeWire restarted). The other errors target an object: said.
    let t = text(message);
    if id == 0 {
        e.error = Some(format!("PipeWire: {t} ({res})"));
    } else {
        eprintln!("coquille: PipeWire object {id}: {t} ({res})");
    }
}

/// Live connection. `Drop` destroys everything in order; the objects bound by a piece (proxies, streams) MUST be
/// destroyed BEFORE (field declared before the connection, or emptied in the piece's `Drop`).
pub struct BusConnection {
    event_loop: *mut c_void,
    context: *mut c_void,
    core: *mut c_void,
    _hook: Box<SpaHook>,
    state: Box<StateCore>,
}

impl Drop for BusConnection {
    fn drop(&mut self) {
        // ⚠️ MANDATORY order: core ⇒ context ⇒ loop; the hook (chained in the core) is freed AFTER this body.
        unsafe {
            pw_core_disconnect(self.core);
            pw_context_destroy(self.context);
            pw_loop_leave(self.event_loop);
            pw_loop_destroy(self.event_loop);
        }
    }
}

impl BusConnection {
    /// Connects (LOCAL socket: the kernel answers at once) and returns the connection + a COPY of its loop's
    /// descriptor, to hand to `Context::watch_fd`. Failure ⇒ nothing leaks, named refusal.
    pub fn open() -> Result<(BusConnection, OwnedFd), String> {
        unsafe { pw_init(std::ptr::null_mut(), std::ptr::null_mut()) };
        let event_loop = unsafe { pw_loop_new(std::ptr::null()) };
        if event_loop.is_null() {
            return Err("PipeWire: loop refused".into());
        }
        let context = unsafe { pw_context_new(event_loop, std::ptr::null_mut(), 0) };
        if context.is_null() {
            unsafe { pw_loop_destroy(event_loop) };
            return Err("PipeWire: context refused".into());
        }
        let core = unsafe { pw_context_connect(context, std::ptr::null_mut(), 0) };
        if core.is_null() {
            let e = std::io::Error::last_os_error();
            unsafe {
                pw_context_destroy(context);
                pw_loop_destroy(event_loop);
            }
            return Err(format!("PipeWire unreachable: {e}"));
        }
        // ONE thread: the loop is « entered » once and for all by the single thread (doc of spa_loop_control.enter).
        unsafe { pw_loop_enter(event_loop) };
        let mut c = BusConnection { event_loop, context, core, _hook: SpaHook::new(), state: Box::new(StateCore { error: None, done: None }) };
        let data = &mut *c.state as *mut StateCore as *mut c_void;
        unsafe { pw_core_add_listener(core, &mut *c._hook, &EV_CORE, data) };
        let fd = unsafe { pw_loop_get_fd(event_loop) };
        let copy = if fd < 0 { -1 } else { unsafe { libc::dup(fd) } };
        if copy < 0 {
            return Err("PipeWire: loop descriptor refused".into());
        }
        Ok((c, unsafe { OwnedFd::from_raw_fd(copy) }))
    }

    pub fn core(&self) -> *mut c_void {
        self.core
    }

    /// The core's registry (proxy destroyed with the core).
    pub fn registry(&self, version: u32) -> *mut c_void {
        unsafe { pw_core_get_registry(self.core, version, 0) }
    }

    /// Consumes EVERYTHING ready (level-triggered watch). Pass ceiling: never an endless loop.
    pub fn iterate(&mut self) {
        for _ in 0..256 {
            if unsafe { pw_loop_iterate(self.event_loop, 0) } <= 0 {
                break;
            }
        }
    }

    /// Asks a round trip of the core; its sequence comes back in `last_done` once the server answered everything
    /// sent before (no timer: the server says it). Negative = refused (connection lost, said by `error`).
    pub fn sync(&mut self) -> c_int {
        unsafe { pw_core_sync(self.core, 0, 0) }
    }

    pub fn last_done(&self) -> Option<c_int> {
        self.state.done
    }

    /// Connection lost (message to say once).
    pub fn error(&mut self) -> Option<String> {
        self.state.error.take()
    }
}
