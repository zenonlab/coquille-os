/// The exit 0 « compositor gone » rests on this judgement: alive ⇒ false, dead ⇒ true, on a REAL process.
#[test]
fn pidfd_says_alive_then_finished() {
    use std::os::fd::AsFd;
    let mut child = std::process::Command::new("sleep").arg("30").spawn().unwrap();
    let fd = super::pidfd_of(child.id()).expect("pidfd_open");
    assert!(!super::process_finished(fd.as_fd()), "vivant");
    child.kill().unwrap();
    child.wait().unwrap();
    assert!(super::process_finished(fd.as_fd()), "fini");
}

/// Socket break BEFORE the end of the process (session restarted): the bounded wait sees the end as soon as it
/// arrives, and says « alive » of a process that does not finish.
#[test]
fn expected_end_within_bound() {
    use std::os::fd::AsFd;
    use std::time::{Duration, Instant};
    let mut short = std::process::Command::new("sleep").arg("0.2").spawn().unwrap();
    let fd = super::pidfd_of(short.id()).expect("pidfd_open");
    assert!(!super::process_finished(fd.as_fd()), "still alive at first look");
    let t = Instant::now();
    assert!(super::process_finished_inside(fd.as_fd(), super::BOUND_END_COMPOSITOR), "finished within the bound");
    assert!(t.elapsed() < Duration::from_secs(1), "returned at the end of the process, not at the bound ({:?})", t.elapsed());
    short.wait().unwrap();
    let mut long = std::process::Command::new("sleep").arg("30").spawn().unwrap();
    let fd = super::pidfd_of(long.id()).expect("pidfd_open");
    assert!(!super::process_finished_inside(fd.as_fd(), Duration::from_millis(50)), "alive beyond the bound");
    long.kill().unwrap();
    long.wait().unwrap();
}
