use super::{alone_in_cgroup, exit_code, inotify_names, program_replaced, restart_due, Core, Update, CODE_ALREADY_LAUNCHED, CODE_RESTART};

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
    assert_eq!(inotify_names(&b), [&b"coquille"[..], b"other", b"coquille.new"]);
    assert!(inotify_names(&b[..20]).is_empty(), "a cut event is never read past its end");
}

#[test]
fn restart_only_alone_and_by_a_code_systemd_restarts() {
    assert!(alone_in_cgroup("42\n", 42));
    assert!(!alone_in_cgroup("42\n77\n", 42), "pacman or a recording beside us: wait, our exit would kill it");
    assert!(!alone_in_cgroup("", 42));
    assert_eq!(exit_code(Update::Idle), 0);
    assert_eq!(exit_code(Update::Waiting), 0, "a stop while an update waits is a wanted stop");
    assert_eq!(exit_code(Update::Restarting), CODE_RESTART);
    assert!(CODE_RESTART != 0 && CODE_RESTART != CODE_ALREADY_LAUNCHED, "0 and 3 are never restarted by coquille.service");
}

#[test]
fn restart_due_only_when_waiting_not_stopping_and_alone() {
    let alone = || Some("42\n".to_string());
    assert!(restart_due(Update::Waiting, false, alone, 42));
    assert!(!restart_due(Update::Idle, false, alone, 42), "no update waiting");
    assert!(!restart_due(Update::Restarting, false, alone, 42), "already restarting");
    assert!(!restart_due(Update::Waiting, true, alone, 42), "a stop is already under way");
    assert!(!restart_due(Update::Waiting, false, || Some("42\n77\n".to_string()), 42), "a child beside us");
    assert!(!restart_due(Update::Waiting, false, || None, 42), "cgroup unreadable: never a restart");
    assert!(!restart_due(Update::Idle, false, || panic!("read while nothing waits"), 42), "the file is read only when needed");
}

#[test]
fn program_replaced_once_and_only_for_our_file() {
    let names: [&[u8]; 2] = [b"other", b"coquille"];
    assert!(program_replaced(&names, b"coquille", Update::Idle));
    assert!(!program_replaced(&names, b"coquille", Update::Waiting), "already waiting: said once");
    assert!(!program_replaced(&names, b"coquille", Update::Restarting), "already restarting");
    assert!(!program_replaced(&names[..1], b"coquille", Update::Idle), "another file of the folder");
    assert!(!program_replaced(&[], b"coquille", Update::Idle));
}

#[test]
fn a_new_shell_starts_idle() {
    let event_loop: super::EventLoop<'static, super::App> = super::EventLoop::try_new().unwrap();
    let c = Core::new(event_loop.handle(), crate::bus::File::default(), None);
    assert!(!c.stop && !c.reply_deferred && c.kept.is_empty(), "born stopping = exits at once");
    assert_eq!(c.update, Update::Idle, "born updating = restarts at once");
    assert!(c.atspi_address.is_none() && c.atspi_id == 0 && c.env_launched.is_empty() && c.dbus.is_empty() && c.fds.is_empty());
}
