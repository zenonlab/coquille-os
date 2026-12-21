//! The shell's PipeWire CORE (the system's libpipewire-0.3, FFI written by hand): ONE copy for all the pieces
//! (bar: volume and lights; gauge; dictation: microphone). 🛑 A piece NEVER declares its own PipeWire FFI: it
//! adds here what it lacks, with its test.
//!
//! 🔑 Mechanics (contract `Context::watch_fd`): OWN PipeWire loop (`pw_loop_new`), its descriptor
//! (`pw_loop_get_fd`, duplicated) handed to the shell's single loop; on each `Event::Fd`, `BusConnection::iterate`
//! calls `pw_loop_iterate(0)` until exhausted (LEVEL-triggered watch: consume everything). The C callbacks only
//! fill the piece's state, read afterwards.
//! ⚠️ NEVER use `pw_main_loop_run` nor `pw_thread_loop`: one more thread or blocking loop.
//! - `ffi`: C structures and functions. `spa`: SINGLE PURE reading/writing of the PODs (`Props`, the microphone's `EnumFormat`,
//!   cubic scale). `BusConnection`: loop + context + core (loss of connection said). `Capture`: input stream
//!   (default microphone) in mono f32 at the requested rate.
//! - `son`: default output (volume, mute) + microphone/camera lights (bar, gauge). `mixer`: every audio
//!   node, volume per node, default device (Settings > Sound, Dashboard); `mixer::name_of_default` =
//!   ONLY reader of the JSON value `{"name":...}` of the defaults (for `son` too).
//! 🛑 Merge of 28/11/2026: the old `pod.rs` (a second reader of `Props`) is REMOVED. If you need a POD, add it
//!   to `spa.rs` with its test: never a second POD file.

// Neighbouring bricks seen under `crate::` (one crate per brick since 29/11/2026).
#[allow(unused_imports)]
use coquille_json as json;

pub mod ffi;
pub mod mixer;
pub mod sound;
pub mod spa;

mod capture;
mod connection;

pub use capture::Capture;
pub use connection::BusConnection;
