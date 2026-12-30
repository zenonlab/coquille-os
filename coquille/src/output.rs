//! CORE — standard output of a program started by a piece, read WITHOUT BLOCKING the loop.
//! `Output::launch` = `Context::launch_reading` + watching of the descriptor; at each `Event::Fd { token }`,
//! `read()` consumes EVERYTHING that is ready (level-triggered watching) and says if reading is over (output closed,
//! cap, error). Byte cap = `Cap` (policy chosen by the piece): a chatty program never makes
//! the shell grow.
//! 🛑 SINGLE DOOR (30/11/2026: the last 7 copies migrated: preview, capture ×2, launcher ×2, dashboard, Settings
//! video thumbnail). A piece that reads a program's output MUST go through here; `Context::launch_reading`
//! is called ONLY in this file (guard `pieces::single_copy_in_foundation`).
//! End of the PROGRAM (exit code): `Event::ProcessFinished` (the kernel's pidfd), independent of the end of the pipe.

use std::io::Read;

use crate::piece::Context;

/// What to do beyond the cap of kept bytes.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Cap {
    /// The most recent count (progress, final message): the oldest are dropped, reading goes on.
    KeepEnd,
    /// The start counts (lists, results, text): beyond, reading ENDS with what is kept.
    KeepStart,
    /// All or nothing (binary image: a truncated image would be wrong): beyond, everything is dropped, `overflows()` true.
    Refuse,
}

pub struct Output {
    pub token: u64,
    pub pid: u32,
    file: std::fs::File,
    bytes: Vec<u8>,
    cap: usize,
    policy: Cap,
    read_count: usize,
    overflows: bool,
    error: Option<String>,
}

impl Output {
    /// Policy `KeepEnd` (progress of a task: Settings).
    pub fn launch(ctx: &mut Context, argv: &[impl AsRef<str>], token: u64, cap: usize) -> Result<Output, String> {
        Self::launch_with(ctx, argv, token, cap, Cap::KeepEnd)
    }

    pub fn launch_with(ctx: &mut Context, argv: &[impl AsRef<str>], token: u64, cap: usize, policy: Cap) -> Result<Output, String> {
        let (pid, fd) = ctx.launch_reading(argv)?;
        let copy = fd.try_clone().map_err(|e| format!("dup: {e}"))?;
        ctx.watch_fd(copy, token)?;
        let file = std::fs::File::from(fd);
        Ok(Output { token, pid, file, bytes: Vec::new(), cap, policy, read_count: 0, overflows: false, error: None })
    }

    /// Consumes everything that is ready; `true` = reading OVER (output closed, cap depending on the policy, error).
    pub fn read(&mut self) -> bool {
        let mut t = vec![0u8; 65_536];
        loop {
            match self.file.read(&mut t) {
                Ok(0) => return true,
                Ok(n) => {
                    self.read_count += n;
                    if receive(&mut self.bytes, &t[..n], self.cap, self.policy, &mut self.overflows) {
                        return true;
                    }
                }
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => return false,
                Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
                Err(e) => {
                    self.error = Some(e.to_string());
                    return true;
                }
            }
        }
    }

    /// Reserves the room of an output of known size (screen image: a single allocation).
    pub fn reserve(&mut self, n: usize) {
        self.bytes.reserve(n.min(self.cap));
    }

    pub fn text(&self) -> String {
        String::from_utf8_lossy(&self.bytes).into_owned()
    }

    pub fn bytes(&self) -> &[u8] {
        &self.bytes
    }

    /// Buffer of the kept bytes, for an AS-IT-COMES reading (the piece removes what it has processed).
    pub fn buffer(&mut self) -> &mut Vec<u8> {
        &mut self.bytes
    }

    /// Bytes received since the start (kept or not).
    pub fn read_count(&self) -> usize {
        self.read_count
    }

    /// Policy `Refuse`: the cap was exceeded, nothing is kept.
    pub fn overflows(&self) -> bool {
        self.overflows
    }

    /// Read error of the pipe (other than « nothing ready »).
    pub fn error(&self) -> Option<&str> {
        self.error.as_deref()
    }

    /// Last non-empty line received (progress of a program that writes as it goes).
    pub fn last_line(&self) -> String {
        last_line(&self.text())
    }

    /// Stops the watching (to call at the end, or when the piece gives up reading).
    pub fn close(self, ctx: &mut Context) -> String {
        ctx.forget_fd(self.token);
        self.text()
    }

    /// Comme `fermer`, octets bruts (image).
    pub fn close_bytes(self, ctx: &mut Context) -> Vec<u8> {
        ctx.forget_fd(self.token);
        self.bytes
    }
}

/// Consumes everything that is ready on a NON-BLOCKING source (greetd's socket, polkit helper) into `tampon`;
/// `true` = source closed or in error. SINGLE SOURCE (guard 90: accueil and motdepasse copied it before 03/12/2026).
pub fn read_ready(source: &mut impl Read, buffer: &mut Vec<u8>) -> bool {
    let mut b = [0u8; 1024];
    loop {
        match source.read(&mut b) {
            Ok(0) => return true,
            Ok(n) => buffer.extend_from_slice(&b[..n]),
            Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => return false,
            Err(e) if e.kind() == std::io::ErrorKind::Interrupted => {}
            Err(_) => return true,
        }
    }
}

/// Program started for a piece's TASK: its output read as it comes, its exit code. SINGLE SOURCE
/// (guard 90: six copies of this structure and its reading lived in Settings before 03/12/2026).
/// ⚠️ DO NOT copy into a piece: the finished task is judged by `finished()` (output closed AND code received, in
/// any order: the pipe may close before or after the end of the process).
pub struct Launch<T> {
    pub task: T,
    pub pid: u32,
    output: Option<Output>,
    pub text: String,
    pub code: Option<Option<i32>>,
}

impl<T> Launch<T> {
    /// Starts `argv` (policy `KeepEnd`), output watched under `jeton`.
    pub fn launch(ctx: &mut Context, task: T, argv: &[impl AsRef<str>], token: u64, cap: usize) -> Result<Self, String> {
        let s = Output::launch(ctx, argv, token, cap)?;
        Ok(Launch { task, pid: s.pid, output: Some(s), text: String::new(), code: None })
    }

    /// Output readable (`Event::Fd`): consumes; closed ⇒ full `texte`. `false` = output already closed, nothing read.
    pub fn read(&mut self, ctx: &mut Context) -> bool {
        let Some(s) = self.output.as_mut() else { return false };
        if s.read()
            && let Some(s) = self.output.take()
        {
            self.text = s.close(ctx);
        }
        true
    }

    /// End of the program (`Event::ProcessFinished`): keeps the code and reads the pipe to the end.
    pub fn finish(&mut self, code: Option<i32>, ctx: &mut Context) {
        self.code = Some(code);
        if let Some(mut s) = self.output.take() {
            s.read();
            self.text = s.close(ctx);
        }
    }

    /// Output closed AND program finished: the result is complete.
    pub fn finished(&self) -> bool {
        self.output.is_none() && self.code.is_some()
    }

    /// Last non-empty line received, output open or closed (progress).
    pub fn last_line(&self) -> String {
        self.output.as_ref().map_or_else(|| last_line(&self.text), Output::last_line)
    }
}

/// Stores `chunk` according to the policy (PURE, tested). `true` = reading must end.
pub fn receive(bytes: &mut Vec<u8>, chunk: &[u8], cap: usize, policy: Cap, overflows: &mut bool) -> bool {
    match policy {
        Cap::KeepEnd => {
            bytes.extend_from_slice(chunk);
            keep_end(bytes, cap);
            false
        }
        Cap::KeepStart => {
            let place = cap.saturating_sub(bytes.len());
            bytes.extend_from_slice(&chunk[..chunk.len().min(place)]);
            chunk.len() > place
        }
        Cap::Refuse => {
            if bytes.len() + chunk.len() > cap {
                *bytes = Vec::new();
                *overflows = true;
                return true;
            }
            bytes.extend_from_slice(chunk);
            false
        }
    }
}

/// Keeps the last `plafond` bytes (the most recent count: progress, final message).
pub fn keep_end(bytes: &mut Vec<u8>, cap: usize) {
    if bytes.len() > cap {
        bytes.drain(..bytes.len() - cap);
    }
}

/// Last non-empty line; carriage returns (progress bars) also cut.
pub fn last_line(t: &str) -> String {
    t.split(['\n', '\r']).map(str::trim).rfind(|l| !l.is_empty()).unwrap_or("").to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ceiling_keeps_the_end_and_last_line() {
        let mut v = b"abcdef".to_vec();
        keep_end(&mut v, 4);
        assert_eq!(v, b"cdef");
        keep_end(&mut v, 10);
        assert_eq!(v, b"cdef");
        assert_eq!(last_line("a\n( 1/2) x\r( 2/2) y\n\n"), "( 2/2) y");
        assert_eq!(last_line(""), "");
    }

    /// The three policies at the cap (those of the 7 copies migrated on 30/11).
    #[test]
    fn three_policies_at_ceiling() {
        let mut d = false;
        let mut v = Vec::new();
        assert!(!receive(&mut v, b"abc", 4, Cap::KeepEnd, &mut d));
        assert!(!receive(&mut v, b"def", 4, Cap::KeepEnd, &mut d), "the kept end never ends reading");
        assert_eq!(v, b"cdef");

        let mut v = Vec::new();
        assert!(!receive(&mut v, b"ab", 4, Cap::KeepStart, &mut d));
        assert!(!receive(&mut v, b"cd", 4, Cap::KeepStart, &mut d), "exactly full: the end of the stream will say it");
        assert!(receive(&mut v, b"e", 4, Cap::KeepStart, &mut d), "beyond: over");
        assert_eq!(v, b"abcd", "never more than the cap, the start kept");

        let mut v = Vec::new();
        assert!(!receive(&mut v, b"abcd", 4, Cap::Refuse, &mut d));
        assert!(!d);
        assert!(receive(&mut v, b"e", 4, Cap::Refuse, &mut d), "beyond: over");
        assert!(d && v.is_empty(), "refused: nothing truncated is returned");
    }
}
