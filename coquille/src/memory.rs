//! CORE — the ONE place where the coquille's memory is given back to the kernel (15/12/2026, operator: « memory
//! leaks are THE thing to fight, centralise »). Two laws, both for the WHOLE process, never per piece:
//!
//! 1. The allocator runs WITHOUT glibc's per-thread cache (`own_allocator`, first gesture of `main`). Measured on
//!    15/12 in a copy of the bench VM (route 37's measure, Private_Dirty outside the program file): tcache ON = rest
//!    3,184 KiB, 4,140 after one opening of Settings, plateau ~4,400; tcache OFF = 3,124, 3,612, plateau ~3,650.
//!    heaptrack the same day: the LIVE heap grew only 91 KiB on the first opening (text caches) and 9 KiB on the
//!    next four: the rest was FREED chunks kept by tcache, which `malloc_trim` cannot give back (for glibc they are
//!    still in use) and which pin whole pages. A fixed `mmap_threshold` changed nothing (measured, rejected).
//! 2. The memory is given back by the CORE LOOP alone (`release_if_due`), when it is about to sleep, AFTER every
//!    free of the turn: a piece never trims. Before, each piece called `malloc_trim` itself, sometimes BEFORE the
//!    last frees of its close (Slint drops some of its tree later in the same turn), and a piece that forgot kept
//!    its pages forever. Now a close only REQUESTS (`release_memory`, the bridge's `destroy`), and any growth of the
//!    free heap beyond `GROWTH` is given back too, asked or not: forgetting is impossible by construction.
//!
//! Guard: `pieces::tests::memory_given_back_by_the_core_alone` (Rust): `release_memory(`, `release_now(`,
//! `release_if_due(` and `malloc_trim` outside this file, core.rs and bridge/mod.rs (production code) = RED.
//! Route 37 reads the running coquille's environment: tcache back ON = RED.

use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};

/// The glibc tunable that turns the per-thread cache off (glibc manual, « Memory Allocation Tunables »:
/// `glibc.malloc.tcache_count`, 0 = disabled). Read by glibc ONCE, before `main`: hence the re-execution.
pub const TCACHE_OFF: &str = "glibc.malloc.tcache_count=0";

/// Freed bytes that, accumulated since the last give-back, trigger one even if nobody asked (64 KiB = 16 pages:
/// below, one `malloc_trim` (~1 ms) costs more than it gives).
pub const GROWTH: usize = 64 * 1024;

const VARIABLE: &str = "GLIBC_TUNABLES";

/// The tunables to EXECUTE again with, or `None` if ours are already in force. Others' tunables are KEPT
/// (colon-separated list, glibc manual). Pure, tested.
pub fn tunables_to_exec(current: Option<&str>) -> Option<String> {
    match current {
        Some(c) if c.split(':').any(|t| t == TCACHE_OFF) => None,
        Some(c) if !c.is_empty() => Some(format!("{c}:{TCACHE_OFF}")),
        _ => Some(TCACHE_OFF.to_string()),
    }
}

/// The tunables the programs WE launch must inherit: ours removed (an app the user opens keeps glibc's default),
/// `None` = the variable is removed. Pure, tested.
pub fn tunables_for_children(current: &str) -> Option<String> {
    let rest: Vec<&str> = current.split(':').filter(|t| !t.is_empty() && *t != TCACHE_OFF).collect();
    (!rest.is_empty()).then(|| rest.join(":"))
}

/// 🛑 FIRST gesture of `main` (after the coverage engine), while the process has ONE thread: if the allocator still
/// has its per-thread cache, the program executes ITSELF again with `TCACHE_OFF` (same pid, same arguments: systemd,
/// D-Bus and the compositor see nothing); once it is in force, the variable is put back as it was, so that no program
/// we launch inherits it. A failed re-execution is SAID and the coquille goes on (memory higher, never a missing desktop).
pub fn own_allocator() {
    let current = std::env::var(VARIABLE).ok();
    match tunables_to_exec(current.as_deref()) {
        Some(wanted) => {
            use std::os::unix::ffi::OsStrExt;
            let c = |s: &[u8]| std::ffi::CString::new(s).ok();
            let args: Option<Vec<std::ffi::CString>> = std::env::args_os().map(|a| c(a.as_bytes())).collect();
            // 🛑 The program's REAL path, never `/proc/self/exe`: the kernel names a process after the file it executes
            // (`comm`), and `exe` made the coquille invisible to `pgrep -x coquille` (measured 15/12: routes 01 and 37
            // red, « coquille.service inactif »). A program replaced on disk reads « … (deleted) »: then /proc/self/exe.
            let real = std::env::current_exe().ok().filter(|p| p.exists());
            let path = real.as_deref().map(|p| p.as_os_str().as_bytes()).unwrap_or(b"/proc/self/exe");
            let (Some(args), Some(exe)) = (args, c(path)) else {
                eprintln!("coquille: memory: argument with a NUL byte, allocator left with its per-thread cache");
                return;
            };
            // SAFETY: first gesture of `main`, ONE thread: nobody reads the environment at the same time.
            unsafe { std::env::set_var(VARIABLE, &wanted) };
            let mut argv: Vec<*const libc::c_char> = args.iter().map(|a| a.as_ptr()).collect();
            argv.push(std::ptr::null());
            // SAFETY: NUL-terminated strings alive across the call, argv ends with NULL. Returns only on failure.
            unsafe { libc::execv(exe.as_ptr(), argv.as_ptr()) };
            eprintln!("coquille: memory: re-execution refused ({}), allocator left with its per-thread cache", std::io::Error::last_os_error());
            restore(current.as_deref());
        }
        None => restore(current.as_deref()),
    }
}

fn restore(before: Option<&str>) {
    // SAFETY: still the first gesture of `main`, ONE thread.
    match before.and_then(tunables_for_children) {
        Some(v) => unsafe { std::env::set_var(VARIABLE, v) },
        None => unsafe { std::env::remove_var(VARIABLE) },
    }
}

static ASKED: AtomicBool = AtomicBool::new(false);
static MARK: AtomicUsize = AtomicUsize::new(0);

/// ASKS the core to give the freed memory back when its loop goes to sleep (after every free of this turn).
/// Called by the bridge's `destroy` and the end of the start; a piece calls nothing (guard).
pub fn release_memory() {
    ASKED.store(true, Ordering::Relaxed);
}

/// Should the core give memory back now (end of a loop turn, every free of the turn done)? ASKED (a close) ⇒ yes,
/// at once: a timer always pending (measured 15/12: route 37 at 4,532-4,968 KiB when the asked give-back waited for
/// rest) must never postpone it. UNASKED ⇒ only if the free heap grew by `GROWTH` since its lowest point after the last
/// give-back AND the loop is `idle` (no timer soon: an animation never pays a trim per frame). Pure, tested.
pub fn trim_due(asked: bool, idle: bool, free_now: usize, mark: usize) -> bool {
    asked || (idle && free_now >= mark.saturating_add(GROWTH))
}

/// The low point the next growth is measured from: the free heap right after a give-back, then its lowest value
/// (blocks reused lower it; a later free raises it). Pure, tested.
pub fn next_mark(trimmed: bool, free_now: usize, mark: usize) -> usize {
    if trimmed { free_now } else { mark.min(free_now) }
}

/// The free bytes of the heap, by glibc's own count (`mallinfo2`, `fordblks`).
fn free_heap() -> usize {
    // SAFETY: glibc function without precondition.
    unsafe { libc::mallinfo2() }.fordblks
}

/// 🛑 CORE LOOP ONLY, right before it sleeps: gives the freed pages back if `trim_due`. True if it did.
pub fn release_if_due(idle: bool) -> bool {
    let free = free_heap();
    let asked = ASKED.load(Ordering::Relaxed);
    let due = trim_due(asked, idle, free, MARK.load(Ordering::Relaxed));
    if due {
        ASKED.store(false, Ordering::Relaxed);
        release_now();
    }
    MARK.store(next_mark(due, free_heap(), MARK.load(Ordering::Relaxed)), Ordering::Relaxed);
    due
}

/// The LIVE heap: bytes the program still holds, by the allocator's own count over every arena (`mallinfo2`:
/// `uordblks` in the arenas + `hblkhd` in mmapped blocks). Answered on D-Bus (`Memoire`, core.rs): route 37 reads it
/// after every opening of Settings and is red if it still grows once the caches are warm (a LEAK, whatever its size,
/// never confused with pages the allocator keeps: those are `free_heap`).
pub fn live_heap() -> u64 {
    // SAFETY: glibc function without precondition.
    let i = unsafe { libc::mallinfo2() };
    (i.uordblks + i.hblkhd) as u64
}

/// Gives the kernel back the free pages NOW (`malloc_trim(0)`: only pages already free, no risk, ~1 ms).
/// 🛑 The core loop (through `release_if_due`) and the memory TESTS only (they measure right after a close).
pub fn release_now() {
    // SAFETY: glibc function without precondition.
    unsafe { libc::malloc_trim(0) };
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tunables_added_once_and_never_to_children() {
        assert_eq!(tunables_to_exec(None).as_deref(), Some(TCACHE_OFF));
        assert_eq!(tunables_to_exec(Some("")).as_deref(), Some(TCACHE_OFF));
        assert_eq!(tunables_to_exec(Some("glibc.malloc.check=3")), Some(format!("glibc.malloc.check=3:{TCACHE_OFF}")));
        // Already in force (alone or among others) ⇒ never a second execution (no loop).
        assert_eq!(tunables_to_exec(Some(TCACHE_OFF)), None);
        assert_eq!(tunables_to_exec(Some(&format!("a=1:{TCACHE_OFF}"))), None);
        // A longer tunable that CONTAINS ours is not ours.
        assert!(tunables_to_exec(Some("glibc.malloc.tcache_count=07")).is_some());
        assert_eq!(tunables_for_children(TCACHE_OFF), None);
        assert_eq!(tunables_for_children(&format!("a=1:{TCACHE_OFF}")).as_deref(), Some("a=1"));
        assert_eq!(tunables_for_children(&format!("{TCACHE_OFF}:b=2::")).as_deref(), Some("b=2"));
    }

    /// `release_memory` is a REQUEST the core's loop honours at the end of its next turn, even busy (a close never
    /// waits for rest), then forgets (one request, one give-back). Mutation proof of 15/12: the request was blind.
    #[test]
    fn a_release_asked_is_given_back_once_at_the_next_turn_end() {
        release_memory();
        assert!(release_if_due(false), "asked: given back at once, even with a timer pending");
        assert!(!release_if_due(false), "the request is consumed: no second give-back while busy");
    }

    #[test]
    fn memory_given_back_when_asked_or_grown_and_only_at_rest() {
        let m = 1000;
        assert!(trim_due(true, true, m, m), "asked, at rest");
        assert!(trim_due(true, false, m, m), "asked: at once, even with a timer pending");
        assert!(!trim_due(false, false, m + 10 * GROWTH, m), "unasked: never during an animation");
        assert!(trim_due(false, true, m + GROWTH, m), "grown by GROWTH: given back unasked");
        assert!(!trim_due(false, true, m + GROWTH - 1, m), "below GROWTH: not worth a trim");
        assert!(!trim_due(false, true, 0, usize::MAX), "no overflow");
        assert_eq!(next_mark(true, 5, 1), 5, "after a give-back: measured from there");
        assert_eq!(next_mark(false, 5, 9), 5, "the lowest point is kept");
        assert_eq!(next_mark(false, 9, 5), 5);
    }
}
