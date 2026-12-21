//! System accounts (CORE, 29/11/2026): login name of a uid, read in the account database by
//! `getpwuid_r` (reentrant), NEVER `$USER` (changeable through the environment). Shared by Settings (Wi-Fi: the user's
//! connection) and the password window (account that authenticates). 🛑 Single copy: guard
//! `pieces::single_copy_in_foundation` (a second `getpwuid_r` outside this file = RED).

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Count {
    pub login: String,
    pub name: String,
    pub uid: u32,
    pub admin: bool,
}

/// HUMAN accounts of `/etc/passwd` (passwd(5): uid 1000 to 59999, real login shell), sorted by uid;
/// administrator = member of `wheel` (`/etc/group`). PURE. SINGLE SOURCE: Settings > Accounts AND login screen.
pub fn humans(passwd: &str, group: &str) -> Vec<Count> {
    let wheel: Vec<&str> = group
        .lines()
        .find(|l| l.starts_with("wheel:"))
        .and_then(|l| l.split(':').nth(3))
        .map(|m| m.split(',').filter(|s| !s.is_empty()).collect())
        .unwrap_or_default();
    let mut v: Vec<Count> = passwd
        .lines()
        .filter_map(|l| {
            let c: Vec<&str> = l.split(':').collect();
            if c.len() < 7 {
                return None;
            }
            let uid: u32 = c[2].parse().ok()?;
            let shell = c[6];
            if !(1000..60000).contains(&uid) || shell.ends_with("nologin") || shell.ends_with("false") {
                return None;
            }
            let name = c[4].split(',').next().unwrap_or("").trim();
            Some(Count { login: c[0].into(), name: if name.is_empty() { c[0].into() } else { name.into() }, uid, admin: wheel.contains(&c[0]) })
        })
        .collect();
    v.sort_by_key(|c| c.uid);
    v
}

/// The machine's human accounts (files read on demand, never kept).
pub fn humans_of_system() -> Vec<Count> {
    let read = |p: &str| std::fs::read_to_string(p).unwrap_or_default();
    humans(&read("/etc/passwd"), &read("/etc/group"))
}

/// Uid of the program.
pub fn uid() -> u32 {
    // SAFETY: getuid cannot fail (POSIX).
    unsafe { libc::getuid() }
}

/// Login name of `uid`; unknown to the account database ⇒ `None`.
pub fn name_of(uid: u32) -> Option<String> {
    // SAFETY: `passwd` is filled by getpwuid_r in OUR buffer (reentrant), read before the function ends.
    let mut pw: libc::passwd = unsafe { std::mem::zeroed() };
    let mut buffer = vec![0 as libc::c_char; 4096];
    let mut res: *mut libc::passwd = std::ptr::null_mut();
    let r = unsafe { libc::getpwuid_r(uid, &mut pw, buffer.as_mut_ptr(), buffer.len(), &mut res) };
    if r != 0 || res.is_null() || pw.pw_name.is_null() {
        return None;
    }
    Some(unsafe { std::ffi::CStr::from_ptr(pw.pw_name) }.to_string_lossy().into_owned())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn root_and_me_have_a_name() {
        assert_eq!(name_of(0).as_deref(), Some("root"));
        assert!(name_of(uid()).is_some_and(|n| !n.is_empty()), "the user running the tests has an account");
        assert_eq!(name_of(4_000_000_000), None, "uid inconnu ⇒ None");
    }
}
