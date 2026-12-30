//! CORE — a window that takes a PASSWORD for a system service (login screen and greetd, password window and polkit's
//! helper): the secret, the service's socket, the form. ONE writing (30/12/2026: the two windows each carried theirs).
//! 🛑 A password NEVER goes to the journal and never lingers in freed memory: it lives in a `Secret`, erased when it is
//! dropped. A piece MUST NOT hold one in a bare `Vec` or `String`.

use std::io::Write;
use std::os::unix::net::UnixStream;
use std::path::Path;

use crate::piece::Context;

/// Bytes erased when dropped: replaced, sent or forgotten, the way out does not matter.
#[derive(Default)]
pub struct Secret(Vec<u8>);

impl Secret {
    /// What was typed, `end` after it (a protocol's end of line). Reserved in one go: a buffer that grows would leave a
    /// copy behind.
    pub fn typed(text: &str, end: &[u8]) -> Secret {
        let mut v = Vec::with_capacity(text.len() + end.len());
        v.extend_from_slice(text.as_bytes());
        v.extend_from_slice(end);
        Secret(v)
    }

    pub fn bytes(&self) -> &[u8] {
        &self.0
    }

    fn erase(&mut self) {
        self.0.iter_mut().for_each(|o| *o = 0);
        // The compiler must not drop a write nobody reads.
        std::hint::black_box(&self.0);
    }
}

/// A message that carries a secret (a protocol's frame).
impl From<Vec<u8>> for Secret {
    fn from(v: Vec<u8>) -> Secret {
        Secret(v)
    }
}

impl Drop for Secret {
    fn drop(&mut self) {
        self.erase();
    }
}

/// Conversation with a service through its socket, read by the loop (`Event::Fd { token }`), never waited for.
#[derive(Default)]
pub struct Service {
    stream: Option<UnixStream>,
    token: u64,
    /// Received, not understood yet: the piece takes its messages out of it.
    pub received: Vec<u8>,
}

impl Service {
    pub fn is_open(&self) -> bool {
        self.stream.is_some()
    }

    /// Connects, says `hello`, then has the loop watch the answers under `token`.
    pub fn open(&mut self, ctx: &mut Context, path: &Path, hello: &[u8], token: u64) -> Result<(), String> {
        let connected = UnixStream::connect(path).and_then(|mut s| {
            s.write_all(hello)?;
            s.set_nonblocking(true)?;
            Ok((s.try_clone()?, s))
        });
        let (watched, stream) = connected.map_err(|e| format!("({}): {e}", path.display()))?;
        ctx.watch_fd(watched.into(), token)?;
        *self = Service { stream: Some(stream), token, received: Vec::new() };
        Ok(())
    }

    /// `false` = not sent (closed, or the service left).
    pub fn send(&mut self, message: &Secret) -> bool {
        self.stream.as_mut().is_some_and(|s| s.write_all(message.bytes()).is_ok())
    }

    /// Takes everything ready into `received`; `true` = the service closed.
    pub fn read(&mut self) -> bool {
        self.stream.as_mut().is_some_and(|s| crate::output::read_ready(s, &mut self.received))
    }

    pub fn close(&mut self, ctx: &mut Context) {
        if self.stream.take().is_some() {
            ctx.forget_fd(self.token);
        }
        self.received.clear();
    }
}

/// The form itself, for the piece's component `$form` (one Slint type per `<piece>-ui` crate, hence a macro):
/// `connect_form(ctx, ui, window)` (targets, « Validate » and « Cancel » of the piece's `Msg`) and `say_in(ui, text)`.
#[macro_export]
macro_rules! password_form {
    ($form:ident) => {
        fn connect_form(ctx: &Context, ui: &Win<$form>, window: &'static str) {
            ui.global::<Targets>().on_note($crate::targets::callback(window, ui.id()));
            ui.on_validate(ctx.sender().callback(Msg::Validate));
            ui.on_cancel(ctx.sender().callback(Msg::Cancel));
        }

        /// A sentence under the field; the form can be used again. Window closed ⇒ nothing.
        fn say_in(ui: &Option<(IdSurface, Win<$form>)>, text: &str) {
            if let Some((_, ui)) = ui {
                ui.set_error(text.into());
                ui.set_busy(false);
            }
        }
    };
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_secret_is_typed_whole_and_erased_in_place() {
        let mut s = Secret::typed("pass", b"\n");
        assert_eq!(s.bytes(), b"pass\n");
        assert_eq!(s.0.capacity(), 5, "no growth, so no copy left behind");
        s.erase();
        assert_eq!(s.bytes(), [0; 5]);
    }

    #[test]
    fn a_closed_service_takes_nothing() {
        let mut s = Service::default();
        assert!(!s.is_open() && !s.send(&Secret::typed("x", b"")) && !s.read());
        let (ours, mut theirs) = UnixStream::pair().unwrap();
        ours.set_nonblocking(true).unwrap();
        s.stream = Some(ours);
        assert!(s.is_open() && s.send(&Secret::typed("x", b"\n")));
        theirs.write_all(b"ok").unwrap();
        assert!(!s.read(), "still open");
        assert_eq!(s.received, b"ok");
        drop(theirs);
        assert!(s.read(), "the service left");
    }
}
