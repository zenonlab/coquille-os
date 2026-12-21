//! Code SHARED by the two prototypes of the « coquille » bench (proto-slint and proto-gtk4).
//! Included by `#[path = "../../commun/hypr.rs"] mod hypr;`: SINGLE SOURCE, never a copy
//! (otherwise the two prototypes diverge and the bench compares something other than the rendering technique).
//!
//! Contains: Hyprland's event socket (no polling), the single question
//! « which workspace is active » at startup, the delay to the next minute, the
//! first-image marker read by `bench.sh`.

use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

/// Number of workspace dots drawn in the bar (workspaces 1 to 5).
pub const NB_DESKTOPS: i32 = 5;

/// `$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE` (Hyprland doc « IPC »).
/// `None` = not in a Hyprland session: the prototype SAYS so on stderr and goes on without workspaces.
pub fn folder_hypr() -> Option<PathBuf> {
    let run = std::env::var_os("XDG_RUNTIME_DIR")?;
    let sig = std::env::var_os("HYPRLAND_INSTANCE_SIGNATURE")?;
    Some(PathBuf::from(run).join("hypr").join(sig))
}

/// Asks ONCE at startup for the active workspace (`j/activeworkspace` on `.socket.sock`).
/// ⚠️ NEVER call this function again in a loop: what follows arrives through `.socket2.sock` (events).
pub fn desktop_active() -> Option<i32> {
    let mut s = UnixStream::connect(folder_hypr()?.join(".socket.sock")).ok()?;
    s.write_all(b"j/activeworkspace").ok()?;
    let mut rep = String::new();
    s.read_to_string(&mut rep).ok()?;
    id_of_json(&rep)
}

/// Extracts the first `"id": N` field of a Hyprland JSON answer (without a JSON library).
pub fn id_of_json(json: &str) -> Option<i32> {
    let start = json.find("\"id\"")? + 4;
    let rest = json[start..].trim_start().strip_prefix(':')?.trim_start();
    let end = rest
        .char_indices()
        .find(|&(i, c)| !(c.is_ascii_digit() || (i == 0 && c == '-')))
        .map_or(rest.len(), |(i, _)| i);
    rest[..end].parse().ok()
}

/// Opens the event socket, NON BLOCKING: it is then watched by the prototype's event
/// loop (calloop or GLib), woken by the kernel when a line arrives.
pub fn open_events() -> Option<UnixStream> {
    let s = UnixStream::connect(folder_hypr()?.join(".socket2.sock")).ok()?;
    s.set_nonblocking(true).ok()?;
    Some(s)
}

/// `workspace>>N` ⇒ `Some(N)`; any other event (or a named workspace) ⇒ `None`.
pub fn desktop_of_line(line: &str) -> Option<i32> {
    line.strip_prefix("workspace>>")?.trim().parse().ok()
}

/// Splits the stream into lines: an event can arrive cut between two reads.
#[derive(Default)]
pub struct Lines {
    rest: Vec<u8>,
}

impl Lines {
    /// Adds the bytes read and calls `f` on each complete line (O(bytes), no quadratic copy).
    pub fn push(&mut self, bytes: &[u8], mut f: impl FnMut(&str)) {
        self.rest.extend_from_slice(bytes);
        let mut start = 0;
        while let Some(pos) = self.rest[start..].iter().position(|&b| b == b'\n') {
            if let Ok(l) = std::str::from_utf8(&self.rest[start..start + pos]) {
                f(l);
            }
            start += pos + 1;
        }
        self.rest.drain(..start);
        // Ceiling: an endless « line » over 64 KiB is not a Hyprland event, it is dropped.
        if self.rest.len() > 65_536 {
            self.rest.clear();
        }
    }
}

/// Delay to the start of the next minute (+5 ms to land AFTER the change).
/// Aligned timer: a single wake-up per minute, never a loop every second.
pub fn delay_next_minute() -> Duration {
    let ms = SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_millis() % 60_000) as u64;
    Duration::from_millis(60_000 - ms + 5)
}

/// Marker read by `bench.sh`: WALL clock in nanoseconds, when BOTH surfaces
/// (bar and dock) have handed their first image to the compositor.
pub fn announce_first_image() {
    let ns = SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_nanos());
    println!("PREMIERE_IMAGE_NS={ns}");
    let _ = std::io::stdout().flush();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn id_read_from_hyprland_json() {
        assert_eq!(id_of_json("{\n    \"id\": 3,\n    \"name\": \"3\"}"), Some(3));
        assert_eq!(id_of_json("{\"id\":-98,\"name\":\"special\"}"), Some(-98));
        assert_eq!(id_of_json("{\"name\":\"x\"}"), None);
    }

    #[test]
    fn event_workspace_only() {
        assert_eq!(desktop_of_line("workspace>>4"), Some(4));
        assert_eq!(desktop_of_line("workspacev2>>4,4"), None);
        assert_eq!(desktop_of_line("workspace>>nom"), None);
    }

    #[test]
    fn lines_off_rejoined() {
        let mut l = Lines::default();
        let mut vu = Vec::new();
        l.push(b"workspace>>2\nactivewin", |s| vu.push(s.to_string()));
        l.push(b"dow>>a,b\n", |s| vu.push(s.to_string()));
        assert_eq!(vu, ["workspace>>2", "activewindow>>a,b"]);
    }

    #[test]
    fn delay_bounded_to_one_minute() {
        let d = delay_next_minute();
        assert!(d > Duration::ZERO && d <= Duration::from_millis(60_005));
    }
}
