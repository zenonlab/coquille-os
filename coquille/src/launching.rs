//! How the shell STARTS a program: signal mask given back, priority, pipes. ONE door for the loop (`Engine::launch…`) and
//! for the short commands (appearance, remote desktop, updates), so nobody needs the loop to start a program.

use std::os::fd::OwnedFd;
use std::os::unix::process::CommandExt;
use std::process::{Command, Stdio};

/// Gives the started program an EMPTY signal mask. 🛑 MANDATORY on EVERY program started by the shell: it
/// blocks SIGTERM (signalfd, `signal_stop`) and a child INHERITS the mask at exec (measured on 02/12: orca started with
/// SigBlk 0x4000, `pkill -TERM` without effect, route 49 RED). std::process does NOT reset it.
pub fn signals_renders(c: &mut Command) -> &mut Command {
    // SAFETY: between fork and exec, only async-signal-safe calls (sigemptyset, sigprocmask).
    unsafe {
        c.pre_exec(|| {
            let mut empty: libc::sigset_t = std::mem::zeroed();
            libc::sigemptyset(&mut empty);
            if libc::sigprocmask(libc::SIG_SETMASK, &empty, std::ptr::null_mut()) != 0 {
                return Err(std::io::Error::last_os_error());
            }
            Ok(())
        })
    }
}

/// Puts the program about to start at the LOWEST priority, CPU and disk (programs in `programs::BACKGROUND`):
/// `SCHED_IDLE` (sched(7): runs only when nothing else wants the CPU) and I/O class idle (ioprio_set(2):
/// IOPRIO_WHO_PROCESS = 1, IOPRIO_CLASS_IDLE = 3 in bits 13 and up). 🛑 Both, or the disk walk still competes.
/// `background` false = nothing changed (every other launch keeps the normal priority).
fn background_priority(c: &mut Command, background: bool) -> &mut Command {
    if !background {
        return c;
    }
    // SAFETY: between fork and exec, only raw system calls (sched_setscheduler, ioprio_set), async-signal-safe.
    unsafe {
        c.pre_exec(|| {
            let param = libc::sched_param { sched_priority: 0 };
            if libc::sched_setscheduler(0, libc::SCHED_IDLE, &param) != 0 {
                return Err(std::io::Error::last_os_error());
            }
            if libc::syscall(libc::SYS_ioprio_set, 1, 0, 3 << 13) != 0 {
                return Err(std::io::Error::last_os_error());
            }
            Ok(())
        })
    }
}

/// Starts `argv` detached (process group of its own, input and errors to /dev/null). `tube` ⇒ its standard output
/// is returned as a NON-BLOCKING descriptor (`O_NONBLOCK`): 🛑 MANDATORY, the single loop reads without ever waiting;
/// otherwise /dev/null. `entree` = file given as standard input (otherwise /dev/null: a started program NEVER waits for the
/// keyboard). Separate function so it can be tested without loop (tests `non_blocking_output_pipe`,
/// `standard_input_from_a_file`).
pub fn spawn(argv: &[&str], pipe: bool, input: Option<std::fs::File>, env: &[(String, String)]) -> Result<(std::process::Child, Option<OwnedFd>), String> {
    let (prog, args) = argv.split_first().ok_or("empty command")?;
    let mut child = background_priority(signals_renders(&mut Command::new(prog)), crate::programs::BACKGROUND.contains(prog))
        .args(args)
        .envs(env.iter().map(|(k, v)| (k.as_str(), v.as_str())))
        .stdin(input.map_or_else(Stdio::null, Stdio::from))
        .stdout(if pipe { Stdio::piped() } else { Stdio::null() })
        .stderr(Stdio::null())
        // Process group of its own: a signal to the shell (service restart) does not touch the started application.
        .process_group(0)
        .spawn()
        .map_err(|e| format!("start {prog}: {e}"))?;
    let output = match child.stdout.take() {
        Some(s) => {
            let fd = OwnedFd::from(s);
            let raw = std::os::fd::AsRawFd::as_raw_fd(&fd);
            // SAFETY: valid descriptor, owned by `fd` during both calls.
            let ok = unsafe {
                let f = libc::fcntl(raw, libc::F_GETFL);
                f >= 0 && libc::fcntl(raw, libc::F_SETFL, f | libc::O_NONBLOCK) >= 0
            };
            if !ok {
                return Err(format!("{prog}: output pipe cannot be made non-blocking"));
            }
            Some(fd)
        }
        None => None,
    };
    Ok((child, output))
}

/// A user's application never gets its output on a pipe of ours: nobody reads it, and a pipe never read kills
/// the app (SIGPIPE) at its first write once the coquille drops its end. Test `an_app_output_is_never_piped`.
pub const APP_PIPE: bool = false;

#[cfg(test)]
mod tests {
    use super::*;

    /// Reads a NON-BLOCKING pipe of `spawn` until its REAL end (last write end closed).
    /// 🛑 MANDATORY in these tests, never direct `read_to_end`/`read_to_string`: the tests run on several
    /// threads, and the process copied by ANOTHER test (between its fork and its exec) keeps for a moment the write end
    /// of our pipe ⇒ EAGAIN after `wait()` (measured on 02/12: 5 failures out of 12 of `standard_input_from_a_file`).
    /// Time: no delay — `poll` without bound, it is the kernel that knows when the pipe is finished.
    fn read_pipe(fd: OwnedFd) -> Vec<u8> {
        use std::io::Read;
        let mut f = std::fs::File::from(fd);
        let (mut read, mut bloc) = (Vec::new(), [0u8; 4096]);
        loop {
            match f.read(&mut bloc) {
                Ok(0) => return read,
                Ok(n) => read.extend_from_slice(&bloc[..n]),
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                    let mut p = libc::pollfd { fd: std::os::fd::AsRawFd::as_raw_fd(&f), events: libc::POLLIN, revents: 0 };
                    // SAFETY: a single valid pollfd, owned by `p` during the call.
                    unsafe { libc::poll(&mut p, 1, -1) };
                }
                Err(e) if e.kind() == std::io::ErrorKind::Interrupted => {}
                Err(e) => panic!("pipe read: {e}"),
            }
        }
    }

    /// Number of DIRECT reads of a pipe in the tests of this file (outside `read_pipe`): must stay 0.
    fn reading_directs(source: &str) -> usize {
        let trials = source.split_once(concat!("mod ", "tests {")).map_or("", |(_, t)| t);
        trials.matches(concat!(".read", "_to_")).count()
    }

    #[test]
    fn test_pipes_read_by_helper() {
        assert_eq!(reading_directs(include_str!("launching.rs")), 0, "pipe read without read_pipe (intermittent EAGAIN)");
        let sabotaged = concat!("mod ", "tests {\n std::fs::File::from(fd).read", "_to_end(&mut v);");
        assert_eq!(reading_directs(sabotaged), 1, "guard BLIND on a direct read");
    }

    /// A program started by a shell that BLOCKS SIGTERM leaves with an empty mask (otherwise `pkill -TERM` on it
    /// does nothing: orca stayed on, 02/12). Seen red without `signals_renders`.
    /// `programs::BACKGROUND` programs run at idle CPU and disk priority; every other launch keeps the normal one.
    #[test]
    fn background_program_takes_only_idle_cpu_and_disk() {
        // Field 41 of /proc/<pid>/stat = scheduling policy (proc(5)): 5 = SCHED_IDLE, 0 = SCHED_OTHER.
        let read = |idle: bool| {
            let probe = background_priority(signals_renders(&mut Command::new("sh")), idle)
                .args(["-c", "cut -d' ' -f41 /proc/$$/stat; ionice -p $$"])
                .stdout(Stdio::piped())
                .output()
                .unwrap();
            String::from_utf8(probe.stdout).unwrap()
        };
        let background = read(true);
        assert!(background.starts_with("5\n") && background.contains("idle"), "background launch: {background}");
        let normal = read(false);
        assert!(normal.starts_with("0\n") && !normal.contains("idle"), "normal launch: {normal}");
    }

    #[test]
    fn program_launched_with_an_empty_mask() {
        unsafe {
            let mut m: libc::sigset_t = std::mem::zeroed();
            libc::sigemptyset(&mut m);
            libc::sigaddset(&mut m, libc::SIGTERM);
            libc::pthread_sigmask(libc::SIG_BLOCK, &m, std::ptr::null_mut());
        }
        let (mut child, fd) = spawn(&["sh", "-c", "grep SigBlk /proc/self/status"], true, None, &[]).unwrap();
        let _ = child.wait(); // NON-BLOCKING pipe: read once the program finished, never before
        let text = String::from_utf8(read_pipe(fd.expect("tube"))).unwrap();
        assert!(text.contains("SigBlk:\t0000000000000000"), "inherited mask: {text}");
    }

    /// Pipe of `launch_reading`: non-blocking (the loop must never wait) and read until the end.
    #[test]
    fn non_blocking_output_pipe() {
        let (mut child, fd) = spawn(&["sh", "-c", "printf \"abc$CARTE\""], true, None, &[("CARTE".into(), "-pci".into())]).unwrap();
        let fd = fd.expect("pipe returned");
        let flags = unsafe { libc::fcntl(std::os::fd::AsRawFd::as_raw_fd(&fd), libc::F_GETFL) };
        assert!(flags & libc::O_NONBLOCK != 0, "O_NONBLOCK obligatoire");
        child.wait().unwrap();
        let s = String::from_utf8(read_pipe(fd)).unwrap();
        assert_eq!(s, "abc-pci", "launch environment passed on (chosen graphics card)");
        let (mut e2, f2) = spawn(&["true"], false, None, &[]).unwrap();
        assert!(f2.is_none(), "without pipe: /dev/null");
        e2.wait().unwrap();
        assert!(spawn(&[], false, None, &[]).is_err());
    }

    #[test]
    fn an_app_output_is_never_piped() {
        let (mut child, fd) = spawn(&["sh", "-c", "echo an app writes"], APP_PIPE, None, &[]).unwrap();
        assert!(fd.is_none(), "a pipe nobody reads would kill the app at its first write");
        assert!(child.wait().unwrap().success());
    }

    /// `launch_input` (wl-copy of a capture): the file arrives AS IS on the standard input; without file,
    /// /dev/null (a program that reads its input never blocks).
    #[test]
    fn standard_input_from_a_file() {
        let path = std::env::temp_dir().join(format!("coquille-entree-{}", std::process::id()));
        std::fs::write(&path, b"PNG\x00\xff octets").unwrap();
        let read = |input: Option<std::fs::File>| {
            let (mut e, fd) = spawn(&["cat"], true, input, &[]).unwrap();
            e.wait().unwrap();
            read_pipe(fd.unwrap())
        };
        assert_eq!(read(Some(std::fs::File::open(&path).unwrap())), b"PNG\x00\xff octets");
        assert!(read(None).is_empty(), "without file: /dev/null");
        std::fs::remove_file(&path).unwrap();
    }
}
