//! A folder watched by the KERNEL (inotify): who appears or is replaced in it, with no poll and nothing at rest.
//! Used by the core (our own program updated) and the dock (a program that crashed).

use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
use std::path::Path;

/// Watch on `folder` for these events (`libc::IN_…`); the descriptor goes to the loop, `changed` reads it.
pub fn watch(folder: &Path, events: u32) -> std::io::Result<OwnedFd> {
    let c = std::ffi::CString::new(std::os::unix::ffi::OsStrExt::as_bytes(folder.as_os_str()))?;
    // SAFETY: a fresh descriptor, owned at once: closed on every way out.
    let fd = unsafe { libc::inotify_init1(libc::IN_NONBLOCK | libc::IN_CLOEXEC) };
    if fd < 0 {
        return Err(std::io::Error::last_os_error());
    }
    let fd = unsafe { OwnedFd::from_raw_fd(fd) };
    if unsafe { libc::inotify_add_watch(fd.as_raw_fd(), c.as_ptr(), events) } < 0 {
        return Err(std::io::Error::last_os_error());
    }
    Ok(fd)
}

/// A file put in place whole (linked or renamed there): what a crash report of systemd-coredump does.
pub fn watch_arrivals(folder: &Path) -> std::io::Result<OwnedFd> {
    watch(folder, libc::IN_CREATE | libc::IN_MOVED_TO)
}

/// Names of the files the kernel spoke of since the last reading; empty = nothing left to read.
pub fn changed(fd: &impl AsRawFd) -> Vec<Vec<u8>> {
    let mut buffer = [0u8; 4096];
    let mut out = Vec::new();
    loop {
        let n = unsafe { libc::read(fd.as_raw_fd(), buffer.as_mut_ptr().cast(), buffer.len()) };
        if n <= 0 {
            return out;
        }
        out.extend(names(&buffer[..n as usize]).into_iter().map(<[u8]>::to_vec));
    }
}

/// Names carried by a buffer of `inotify_event` (PURE, tested): `wd i32, mask u32, cookie u32, len u32, name[len]`
/// (name padded with NULs).
fn names(mut b: &[u8]) -> Vec<&[u8]> {
    const HEAD: usize = 16;
    let mut out = Vec::new();
    while b.len() >= HEAD {
        let len = u32::from_ne_bytes([b[12], b[13], b[14], b[15]]) as usize;
        let Some(name) = b.get(HEAD..HEAD + len) else { break };
        out.push(&name[..name.iter().position(|&c| c == 0).unwrap_or(len)]);
        b = &b[HEAD + len..];
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_file_that_arrives_is_named_once() {
        let d = std::env::temp_dir().join(format!("coquille-watch-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        let fd = watch_arrivals(&d).unwrap();
        assert!(changed(&fd).is_empty(), "nothing arrived");
        std::fs::write(d.join("one"), b"x").unwrap();
        std::fs::rename(d.join("one"), d.join("two")).unwrap();
        assert_eq!(changed(&fd), [b"one".to_vec(), b"two".to_vec()]);
        assert!(changed(&fd).is_empty(), "read twice");
        std::fs::remove_dir_all(&d).unwrap();
        assert!(watch_arrivals(&d).is_err(), "a folder that is not there is refused, never watched in silence");
    }

    fn event(name: &[u8], padded: usize) -> Vec<u8> {
        let mut e = vec![1, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0, 0];
        e.extend_from_slice(&(padded as u32).to_ne_bytes());
        let mut n = name.to_vec();
        n.resize(padded, 0);
        e.extend(n);
        e
    }

    #[test]
    fn the_kernel_events_name_the_replaced_file() {
        let mut b = event(b"coquille", 16);
        b.extend(event(b"other", 8));
        b.extend(event(b"coquille.new", 16));
        assert_eq!(names(&b), [&b"coquille"[..], b"other", b"coquille.new"]);
        assert!(names(&b[..20]).is_empty(), "a cut event is never read past its end");
    }
}
