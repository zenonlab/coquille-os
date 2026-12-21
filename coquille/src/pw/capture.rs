//! CAPTURE of the default microphone (dictation) or of the default output's monitor (`open_output`, live captions): INPUT `pw_stream`, mono f32 at the requested rate (PipeWire converts and
//! resamples itself), connected by the session manager (WirePlumber: `AUTOCONNECT`, default source).
//! 🛑 `PW_STREAM_FLAG_RT_PROCESS` MANDATORY: the `process` callback runs in PipeWire's data thread (the one
//! libpipewire already creates for EACH context, named `module-rt`: no extra thread), at each graph cycle.
//! Without it, `process` went through OUR loop, always AFTER the cycle's deadline: 112 errors in 2 s (pw-top) and
//! 64 ms blocks of sound REPLAYED instead of the right ones (measured on 28/11 in the VM: FLEURS sentence recognised « Pensé à
//! l'étudiant Rebusky… » instead of « Pensez à l'itinéraire de ski… »; the same sound taken by pw-record, which is RT,
//! was recognised exactly; emptying the whole queue at each call changed nothing).
//! The callback ONLY copies into a BOUNDED buffer under a lock (`plafond`, the oldest dropped and counted) and
//! wakes the loop through an eventfd (`wakeup`, when the buffer goes from empty to non-empty); `take()` empties the eventfd
//! then the buffer. ⚠️ In `callback_process`, NEVER allocate beyond the buffer, log, or call the loop.
//! ⚠️ The `Capture` MUST be destroyed BEFORE its `BusConnection` (stream attached to the core); `pw_stream_destroy` stops the
//! callback before the shared state is freed.

use std::ffi::{CStr, c_char, c_int, c_void};
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
use std::sync::Mutex;
use std::sync::atomic::{AtomicUsize, Ordering};

use super::BusConnection;
use super::ffi::*;

/// 1 << 4 of `enum pw_stream_flags` (stream.h, 1.6): `process` called from the real-time thread.
const PW_STREAM_FLAG_RT_PROCESS: u32 = 16;

/// Shared between PipeWire's data thread (writes) and our loop (reads): only a lock and atomics.
struct StateCapture {
    stream: *mut c_void,
    buffer: Mutex<Vec<f32>>,
    cap: usize,
    perdus: AtomicUsize,
    wakeup: OwnedFd,
    error: Mutex<Option<String>>,
}

static EV_STREAM: StreamEvents = StreamEvents {
    version: 0,
    destroy: std::ptr::null(),
    state_changed: Some(callback_state),
    control_info: std::ptr::null(),
    io_changed: std::ptr::null(),
    param_changed: std::ptr::null(),
    add_buffer: std::ptr::null(),
    remove_buffer: std::ptr::null(),
    process: Some(callback_process),
    drained: std::ptr::null(),
    command: std::ptr::null(),
    trigger_done: std::ptr::null(),
};

unsafe extern "C" fn callback_state(data: *mut c_void, _old: c_int, state: c_int, error: *const c_char) {
    let e = unsafe { &*(data as *const StateCapture) };
    if state == PW_STREAM_STATE_ERROR
        && let Ok(mut x) = e.error.lock()
    {
        *x = Some(format!("microphone: {}", text(error)));
    }
}

/// PipeWire's DATA thread (real time): empties the whole queue, copies, wakes the loop.
unsafe extern "C" fn callback_process(data: *mut c_void) {
    let e = unsafe { &*(data as *const StateCapture) };
    loop {
        let b = unsafe { pw_stream_dequeue_buffer(e.stream) };
        if b.is_null() {
            return;
        }
        unsafe { read_buffer(e, b) };
    }
}

unsafe fn read_buffer(e: &StateCapture, b: *mut PwBuffer) {
    let sb = unsafe { (*b).buffer };
    if !sb.is_null() && unsafe { (*sb).n_datas } > 0 && !unsafe { (*sb).datas }.is_null() {
        let d = unsafe { &*(*sb).datas };
        if !d.data.is_null() && !d.chunk.is_null() {
            let c = unsafe { &*d.chunk };
            // Bounds: the slice read stays WITHIN `maxsize` whatever the chunk's values.
            let start = (c.offset as usize).min(d.maxsize as usize);
            let size = (c.size as usize).min(d.maxsize as usize - start);
            let n = size / 4;
            let samples = unsafe { std::slice::from_raw_parts((d.data as *const u8).add(start) as *const f32, n) };
            if n > 0
                && let Ok(mut t) = e.buffer.lock()
            {
                let was_empty = t.is_empty();
                let mut perdus = 0;
                add_bound(&mut t, samples, e.cap, &mut perdus);
                drop(t);
                if perdus > 0 {
                    e.perdus.fetch_add(perdus, Ordering::Relaxed);
                }
                if was_empty {
                    let one: u64 = 1;
                    unsafe { libc::write(e.wakeup.as_raw_fd(), &one as *const u64 as *const c_void, 8) };
                }
            }
        }
    }
    unsafe { pw_stream_queue_buffer(e.stream, b) };
}

/// PURE: adds `samples` to the buffer without ever exceeding `plafond` (the OLDEST samples are dropped and counted).
pub fn add_bound(buffer: &mut Vec<f32>, samples: &[f32], cap: usize, perdus: &mut usize) {
    buffer.extend_from_slice(samples);
    if buffer.len() > cap {
        let too = buffer.len() - cap;
        buffer.drain(..too);
        *perdus += too;
    }
}

/// What a capture listens to.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Source {
    /// The default microphone (dictation).
    Microphone,
    /// The monitor of the default output: the sound the computer plays (live captions).
    Output,
}

/// PURE: (media.role, extra key, extra value) of a source. Roles of keys.h (`PW_KEY_MEDIA_ROLE`: « Movie, Music,
/// Camera, Screen, Communication, Game, Notification, DSP, Production, Accessibility, Test »).
fn properties_source(source: Source) -> (&'static CStr, Option<&'static CStr>, Option<&'static CStr>) {
    match source {
        Source::Microphone => (c"Communication", None, None),
        Source::Output => (c"Accessibility", Some(c"stream.capture.sink"), Some(c"true")),
    }
}

/// Flux de capture vivant.
pub struct Capture {
    stream: *mut c_void,
    _hook: Box<SpaHook>,
    state: Box<StateCapture>,
}

impl Drop for Capture {
    fn drop(&mut self) {
        // The destroyed stream removes its hook and no longer calls `process`; the hook's box and the shared state are
        // freed AFTER this body.
        unsafe { pw_stream_destroy(self.stream) };
    }
}

impl Capture {
    /// Opens the input stream on `conn`: `nom` = node name seen by PipeWire, `rate` Hz mono f32, `plafond` =
    /// samples kept at most between two `take()`.
    pub fn open(conn: &BusConnection, name: &CStr, rate: u32, cap: usize) -> Result<Capture, String> {
        Capture::open_from(conn, name, rate, cap, Source::Microphone)
    }

    /// Same stream, but on what the computer PLAYS: the monitor of the default output (live captions, 08/12/2026).
    /// `stream.capture.sink = true` (PW_KEY_STREAM_CAPTURE_SINK, keys.h read on 08/12: « Try to capture the sink output
    /// instead of source output ») makes the session manager link the stream to the default SINK's monitor and follow
    /// the default output when it changes. ⚠️ NEVER link to a monitor by its node name: the name changes with the device.
    pub fn open_output(conn: &BusConnection, name: &CStr, rate: u32, cap: usize) -> Result<Capture, String> {
        Capture::open_from(conn, name, rate, cap, Source::Output)
    }

    fn open_from(conn: &BusConnection, name: &CStr, rate: u32, cap: usize, source: Source) -> Result<Capture, String> {
        let efd = unsafe { libc::eventfd(0, libc::EFD_NONBLOCK | libc::EFD_CLOEXEC) };
        if efd < 0 {
            return Err(format!("microphone: eventfd refused ({})", std::io::Error::last_os_error()));
        }
        let wakeup = unsafe { OwnedFd::from_raw_fd(efd) };
        let (role, sink_key, sink_value) = properties_source(source);
        // A NULL key ends the list (pw_properties_new): the microphone passes NULL as its 5th key.
        let props = unsafe {
            pw_properties_new(
                c"media.type".as_ptr(),
                c"Audio".as_ptr(),
                c"media.category".as_ptr(),
                c"Capture".as_ptr(),
                c"media.role".as_ptr(),
                role.as_ptr(),
                c"node.name".as_ptr(),
                name.as_ptr(),
                sink_key.map_or(std::ptr::null(), CStr::as_ptr),
                sink_value.map_or(std::ptr::null(), CStr::as_ptr),
                std::ptr::null::<c_char>(),
            )
        };
        // `pw_stream_new` takes ownership of `props` (even on failure: stream.h doc).
        let stream = unsafe { pw_stream_new(conn.core(), name.as_ptr(), props) };
        if stream.is_null() {
            return Err("microphone: PipeWire stream refused".into());
        }
        let mut c = Capture {
            stream,
            _hook: SpaHook::new(),
            state: Box::new(StateCapture {
                stream,
                buffer: Mutex::new(Vec::new()),
                cap,
                perdus: AtomicUsize::new(0),
                wakeup,
                error: Mutex::new(None),
            }),
        };
        let data = &*c.state as *const StateCapture as *mut c_void;
        unsafe { pw_stream_add_listener(stream, &mut *c._hook, &EV_STREAM, data) };
        let format = super::spa::format_audio_f32(rate, 1);
        let mut params = [format.as_ptr() as *const SpaPod];
        let flags = PW_STREAM_FLAG_AUTOCONNECT | PW_STREAM_FLAG_MAP_BUFFERS | PW_STREAM_FLAG_RT_PROCESS;
        let r = unsafe { pw_stream_connect(stream, SPA_DIRECTION_INPUT, PW_ID_ANY, flags, params.as_mut_ptr(), 1) };
        // `format` (copied by pw_stream_connect) can be freed here.
        if r < 0 {
            return Err(format!("microphone: stream connection refused ({r})"));
        }
        Ok(c)
    }

    /// Descriptor that becomes readable when samples are waiting (to watch; `take()` empties it).
    pub fn wakeup(&self) -> Result<OwnedFd, String> {
        self.state.wakeup.try_clone().map_err(|e| format!("microphone: eventfd: {e}"))
    }

    /// Samples received since the last call (mono f32, -1..1). Empties the eventfd first (level-triggered watching),
    /// then the buffer: an addition arriving between the two is taken here, one arriving after rewrites the eventfd.
    pub fn take(&mut self) -> Vec<f32> {
        let mut n: u64 = 0;
        unsafe { libc::read(self.state.wakeup.as_raw_fd(), &mut n as *mut u64 as *mut c_void, 8) };
        self.state.buffer.lock().map(|mut t| std::mem::take(&mut *t)).unwrap_or_default()
    }

    /// Samples dropped since opening (buffer full) and the stream's error (said once).
    pub fn perdus(&self) -> usize {
        self.state.perdus.load(Ordering::Relaxed)
    }

    pub fn error(&mut self) -> Option<String> {
        self.state.error.lock().ok().and_then(|mut e| e.take())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bounded_buffer_drops_oldest_and_counts_them() {
        let (mut t, mut perdus) = (Vec::new(), 0);
        add_bound(&mut t, &[1.0, 2.0, 3.0], 4, &mut perdus);
        assert_eq!((t.as_slice(), perdus), (&[1.0, 2.0, 3.0][..], 0));
        add_bound(&mut t, &[4.0, 5.0, 6.0], 4, &mut perdus);
        assert_eq!((t.as_slice(), perdus), (&[3.0, 4.0, 5.0, 6.0][..], 2));
    }

    /// The microphone stays an ordinary capture (with the sink key it would hear what the computer plays); captions
    /// capture the default output's monitor, under the key keys.h names.
    #[test]
    fn output_capture_asks_the_sink_monitor_microphone_does_not() {
        assert_eq!(properties_source(Source::Microphone), (c"Communication", None, None));
        assert_eq!(properties_source(Source::Output), (c"Accessibility", Some(c"stream.capture.sink"), Some(c"true")));
    }

    #[test]
    fn stream_h_realtime_flag() {
        // stream.h 1.6 : AUTOCONNECT 1<<0, INACTIVE 1<<1, MAP_BUFFERS 1<<2, DRIVER 1<<3, RT_PROCESS 1<<4.
        assert_eq!(PW_STREAM_FLAG_RT_PROCESS, 1 << 4);
        assert_eq!(PW_STREAM_FLAG_MAP_BUFFERS, 1 << 2);
    }
}
