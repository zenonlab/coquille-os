//! Room left on the disk that holds a file, asked to the kernel (`statvfs`, no program started).

use std::os::unix::ffi::OsStrExt;
use std::path::Path;

/// What the user can still write, and the size of the disk, in bytes.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Room {
    pub free: u64,
    pub total: u64,
}

pub fn room(p: &Path) -> Option<Room> {
    let c = std::ffi::CString::new(p.as_os_str().as_bytes()).ok()?;
    // SAFETY: `statvfs` is plain data the kernel fills; `c` is a valid C string for the whole call.
    let (r, s) = unsafe {
        let mut s: libc::statvfs = std::mem::zeroed();
        (libc::statvfs(c.as_ptr(), &mut s), s)
    };
    (r == 0 && s.f_blocks > 0).then(|| Room { free: s.f_bavail as u64 * s.f_frsize as u64, total: s.f_blocks as u64 * s.f_frsize as u64 })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_real_disk_answers_and_a_missing_folder_does_not() {
        let r = room(Path::new("/")).expect("the root");
        assert!(r.total > 1 << 20 && r.free <= r.total, "{r:?}");
        assert_eq!(room(Path::new("/no/such/folder")), None);
    }
}
