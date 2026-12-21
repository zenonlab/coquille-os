//! THE COMPUTATION THREAD of dictation — the ONLY exception to the shell's « one thread » (operator, 28/11/2026): it exists
//! ONLY during a dictation (created on press, given back at the end), otherwise the bar would freeze at each sentence.
//! 🛑 Bounded: ONE thread, and ONNX Runtime set to ONE computation thread per session (`CHILDREN_COMPUTATION`): no hidden
//! library thread. It NEVER touches Slint, Wayland or the core: it receives the audio (`ToThread`) through a channel and returns
//! its results (`OfThread`) through another channel + an `eventfd` the single loop watches (the kernel wakes the
//! shell: no polling).
//! 🔑 The loaded model is GIVEN BACK to the main thread at the end (`OfThread::Finished`): kept 60 s then released by the piece;
//! a new press within the 60 s gives it back to the thread (warm start).
//! Audio received during loading: waits in the channel (bounded to `CHANNEL_MAX` pieces), never lost below that.

use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
use std::path::PathBuf;
use std::sync::Arc;
use std::sync::mpsc;
use std::time::Instant;

use super::asr::Recognizer;
use super::model::Choice;
use super::ort::Runtime;
use super::vad::{Decoupage, Split, WINDOW, Silero};

/// ONNX Runtime computation threads per session. ⚠️ 1 = the « one bounded thread » law: beyond, ONNX Runtime creates its own
/// pool of threads (measure of the gain in the piece's doc; changing = the operator's agreement).
pub const CHILDREN_COMPUTATION: i32 = 1;
/// ~60 s of audio at PipeWire's pace (one piece every ~20 ms): beyond, the thread is late and the
/// most recent audio is dropped (counted and said).
pub const CHANNEL_MAX: usize = 3000;

pub enum ToThread {
    Audio(Vec<f32>),
    End,
}

pub enum OfThread {
    /// Model ready: loaded cold or taken back warm, in how long.
    Ready { cold: bool, ms: u128 },
    Speech(bool),
    /// Recognised sentence (text, ms of computation, duration of the sentence in ms).
    Text(String, u128, u128),
    Error(String),
    /// End of the thread: the model (if it could be loaded) comes back to the piece.
    Finished(Option<Engine>),
}

/// Loaded model. ⚠️ Field order: the sessions BEFORE the runtime (library closed last).
pub struct Engine {
    asr: Recognizer,
    /// Loaded model: another choice made in the meantime (Settings) ⇒ this engine is dropped, never reused.
    pub choice: Choice,
    silero: Silero,
    _rt: Arc<Runtime>,
    /// ⚠️ MUST stay the LAST field (Rust drops fields in order): see `RenderMemory`.
    _render: RenderMemory,
}

/// Gives back to the system the memory released by ONNX Runtime, AFTER the sessions and the library.
/// 🛑 DO NOT REMOVE: glibc keeps released blocks in its pools (one per thread); measured on 28/11/2026, without
/// `malloc_trim` the shell stayed at 870 MiB of PSS after the model's release (7 MiB before loading).
struct RenderMemory;

impl Drop for RenderMemory {
    fn drop(&mut self) {
        // SAFETY: glibc function without precondition; 0 = keep no margin at the top of the heap.
        unsafe { libc::malloc_trim(0) };
    }
}

/// FIXED threshold for giving back the top of glibc's heap (its default value, but FIXED).
pub const THRESHOLD_RENDER_HEAP: i32 = 128 * 1024;

/// Fixes the heap's trim threshold (`mallopt(M_TRIM_THRESHOLD)`), for the whole process, before any loading.
/// 🛑 DO NOT REMOVE — cause MEASURED on 28/11/2026 of the ~30 MiB that remained after release: glibc raises its
/// thresholds BY ITSELF after each big `free` (up to 32 MiB for mapping, 64 MiB for trimming) and `malloc_trim` NEVER gives back
/// the top of a secondary thread's arena (only the main arena goes through `systrim`). Measured (Canary, 2
/// sentences, release): without, 80 MiB anonymous at the peak and 34 MiB left after release; with, 28 and 0; computation
/// +15 % (still ~4 times faster than speech). `MALLOC_ARENA_MAX=1` also gave back the 34 MiB but kept 66
/// at the peak: discarded. Fixing ONE threshold turns off the automatic adjustment (`mallopt` doc, « dynamic threshold »).
pub fn set_heap_threshold() -> bool {
    // SAFETY: glibc function without precondition; 1 = accepted.
    unsafe { libc::mallopt(libc::M_TRIM_THRESHOLD, THRESHOLD_RENDER_HEAP) == 1 }
}

impl Engine {
    pub fn load(folder: &std::path::Path, choice: Choice) -> Result<Engine, String> {
        if !set_heap_threshold() {
            eprintln!("coquille: dictation: mallopt(M_TRIM_THRESHOLD) refused");
        }
        let rt = Runtime::open()?;
        let asr = Recognizer::load(&rt, folder, choice, CHILDREN_COMPUTATION)?;
        let silero = Silero::load(&rt, &folder.join(super::model::SILERO))?;
        Ok(Engine { asr, choice, silero, _rt: rt, _render: RenderMemory })
    }

    #[cfg(test)]
    /// Recognition of a whole audio WITHOUT cutting (proof: isolates mel + decoding from the speech detector).
    pub fn transcribe_integer(&mut self, sound: &[f32]) -> Result<String, String> {
        self.asr.recognize(sound)
    }

    #[cfg(test)]
    /// Direct recognition of a whole audio (proof and trials): Silero cutting then the text of each sentence.
    pub fn transcribe(&mut self, sound: &[f32]) -> Result<Vec<String>, String> {
        self.silero.restore();
        let mut d = Split::default();
        let mut phrases = Vec::new();
        for f in sound.chunks_exact(WINDOW) {
            let p = self.silero.prob(f)?;
            if let Some(Decoupage::Phrase(a)) = d.push(f, p) {
                phrases.push(self.asr.recognize(&a)?);
            }
        }
        if let Some(Decoupage::Phrase(a)) = d.finish() {
            phrases.push(self.asr.recognize(&a)?);
        }
        Ok(phrases)
    }
}

/// Piece side: channels and wake-up.
pub struct Link {
    pub send: mpsc::SyncSender<ToThread>,
    pub received: mpsc::Receiver<OfThread>,
    wakeup: OwnedFd,
    thread: Option<std::thread::JoinHandle<()>>,
}

impl Link {
    /// Empties the eventfd's counter (level-triggered watching: consume everything) then returns the arrived messages.
    pub fn messages(&mut self) -> Vec<OfThread> {
        let mut n = 0u64;
        unsafe { libc::read(self.wakeup.as_raw_fd(), &mut n as *mut u64 as *mut libc::c_void, 8) };
        self.received.try_iter().collect()
    }

    /// Waits for the end of the thread (it sent `Finished`: all it has left is to give back control).
    pub fn join(&mut self) {
        if let Some(f) = self.thread.take() {
            let _ = f.join();
        }
    }
}

fn wake(fd: i32) {
    let one = 1u64;
    unsafe { libc::write(fd, &one as *const u64 as *const libc::c_void, 8) };
}

/// Starts the thread. Returns the link and a COPY of the eventfd to entrust to `Context::watch_fd`.
pub fn launch(engine: Option<Engine>, folder: PathBuf, choice: Choice) -> Result<(Link, OwnedFd), String> {
    // Warm engine of ANOTHER model (choice changed in Settings): released here, the right one is loaded cold.
    let engine = engine.filter(|m| m.choice == choice);
    let efd = unsafe { libc::eventfd(0, libc::EFD_NONBLOCK | libc::EFD_CLOEXEC) };
    if efd < 0 {
        return Err(format!("dictation: eventfd refused ({})", std::io::Error::last_os_error()));
    }
    let wakeup = unsafe { OwnedFd::from_raw_fd(efd) };
    let copy = wakeup.try_clone().map_err(|e| format!("dictation: eventfd: {e}"))?;
    let write = wakeup.try_clone().map_err(|e| format!("dictation: eventfd: {e}"))?;
    let (send, input) = mpsc::sync_channel::<ToThread>(CHANNEL_MAX);
    let (output, received) = mpsc::channel::<OfThread>();
    let thread = std::thread::Builder::new()
        .name("coquille-dictee".into())
        .spawn(move || {
            let fd = write.as_raw_fd();
            let send = |m: OfThread| {
                let _ = output.send(m);
                wake(fd);
            };
            let start = Instant::now();
            let cold = engine.is_none();
            let mut m = match engine.map(Ok).unwrap_or_else(|| Engine::load(&folder, choice)) {
                Ok(m) => m,
                Err(e) => {
                    send(OfThread::Error(e));
                    send(OfThread::Finished(None));
                    return;
                }
            };
            send(OfThread::Ready { cold, ms: start.elapsed().as_millis() });
            m.silero.restore();
            let mut d = Split::default();
            let mut rest: Vec<f32> = Vec::new();
            let handle = |m: &mut Engine, ev: Option<Decoupage>| match ev {
                Some(Decoupage::Start) => send(OfThread::Speech(true)),
                Some(Decoupage::Phrase(a)) => {
                    let t0 = Instant::now();
                    match m.asr.recognize(&a) {
                        Ok(t) => send(OfThread::Text(t, t0.elapsed().as_millis(), (a.len() / 16) as u128)),
                        Err(e) => send(OfThread::Error(e)),
                    }
                    send(OfThread::Speech(false));
                }
                Some(Decoupage::Forgotten) => send(OfThread::Speech(false)),
                None => {}
            };
            while let Ok(ToThread::Audio(a)) = input.recv() {
                rest.extend_from_slice(&a);
                let n = rest.len() / WINDOW * WINDOW;
                for i in (0..n).step_by(WINDOW) {
                    let f = &rest[i..i + WINDOW];
                    match m.silero.prob(f) {
                        Ok(p) => {
                            let ev = d.push(f, p);
                            handle(&mut m, ev);
                        }
                        Err(e) => send(OfThread::Error(e)),
                    }
                }
                rest.drain(..n);
            }
            // End (or piece gone): the sentence in progress is returned.
            let ev = d.finish();
            handle(&mut m, ev);
            send(OfThread::Finished(Some(m)));
        })
        .map_err(|e| format!("dictation: thread refused ({e})"))?;
    Ok((Link { send, received, wakeup, thread: Some(thread) }, copy))
}

#[cfg(test)]
mod tests {
    #[test]
    fn heap_threshold_accepted_by_glibc() {
        assert!(super::set_heap_threshold(), "mallopt(M_TRIM_THRESHOLD) refused: 34 MiB would remain after each dictation");
        assert_eq!(super::THRESHOLD_RENDER_HEAP, 128 * 1024);
    }
}
