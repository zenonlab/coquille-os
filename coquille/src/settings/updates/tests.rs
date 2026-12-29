use super::*;

#[test]
fn an_offline_pass_never_fails_its_unit_a_sick_computer_does() {
    let failing: Vec<_> = Outcome::ALL.iter().filter(|o| o.exit_code() != 0).map(|o| o.word()).collect();
    assert_eq!(failing, ["no-snapshot", "refused", "failed", "rollback-failed", "not-held", "inconsistent"]);
    assert_eq!(Outcome::NoNews.exit_code(), 0);
    assert_eq!(Outcome::SearchFailed.exit_code(), 0);
}

#[test]
fn install_from_file_or_url_shows_the_name() {
    assert_eq!(what_readable("pacman -U --noconfirm https://archive.archlinux.org/packages/p/pacman-contrib/pacman-contrib-1.13.0-2-x86_64.pkg.tar.zst"), "Install: pacman-contrib");
    assert_eq!(what_readable("pacman -U /tmp/a-b-c-1:2.0-3-any.pkg.tar.xz"), "Install: a-b-c");
    assert_eq!(what_readable("pacman -S foo"), "Install: foo");
    assert_eq!(what_readable("/usr/bin/pacman -Syu --noconfirm"), "System update");
    assert_eq!(what_readable("/usr/bin/pacman -Rns bar"), "Uninstall: bar");
}

#[test]
fn pause_lengths_file_and_end() {
    let p = pause_from(1_000, 7).expect("7 days offered");
    assert_eq!(p, Pause { until: 1_000 + 7 * 86_400, days: 7 });
    assert_eq!(pause_from(1_000, 8), None, "a length outside the list is refused");
    assert_eq!(read_pause(&text_pause(&p)), Some(p), "round trip");
    assert_eq!(read_pause(""), None, "file absent or empty: no pause");
    assert_eq!(read_pause("until = 5\ndays = 9\n"), None, "length outside the list: no pause");
    assert_eq!(read_pause("until = x\ndays = 7\n"), None);
    assert_eq!(pause_running(Some(p), 1_000), Some(p));
    assert_eq!(pause_running(Some(p), p.until - 1), Some(p));
    assert_eq!(pause_running(Some(p), p.until), None, "ends at its date");
    assert_eq!(pause_running(Some(p), 0), None, "clock put back: never longer than its length");
    assert_eq!(pause_running(None, 0), None);
    assert_eq!(pause_value(pause_running(Some(p), 2_000)), "7");
    assert_eq!(pause_value(None), "0");
    assert!(phrase_pause(Some(p), |_| "D".to_string()).contains("until D"));
    assert!(phrase_pause(None, |_| String::new()).starts_with("Not paused"));
    assert!(summary_with_pause(&State::Never, &[], true).starts_with("Updates are paused"));
    assert_eq!(summary_with_pause(&State::Never, &[], false), summary(&State::Never, &[]));
    assert_eq!(summary_with_pause(&State::List, &[], true), "Your system is up to date.", "a list read before the pause stays");
}

#[test]
fn dates_of_the_feed_and_of_pacman_log() {
    // 2025-12-02 14:03:10 UTC = 1764684190 (date -d @1764684190 -u).
    assert_eq!(date_rfc2822("Tue, 02 Dec 2025 14:03:10 +0000"), Some(1_764_684_190));
    assert_eq!(date_rfc2822("02 Dec 2025 15:03:10 +0100"), Some(1_764_684_190), "offset applied, weekday optional");
    assert_eq!(date_rfc2822("Tue, 02 Dec 2025 14:03:10 GMT"), Some(1_764_684_190));
    assert_eq!(date_rfc2822("Tue, 02 Foo 2025 14:03:10 +0000"), None);
    assert_eq!(date_rfc2822("not a date"), None);
    assert_eq!(days_from_civil(1970, 1, 1), 0);
    assert_eq!(days_from_civil(2000, 3, 1), 11_017);
    let log = "[2025-12-01T10:00:00+0100] [PACMAN] starting full system upgrade\n\
               [2025-12-01T10:00:05+0100] [ALPM] upgraded shadow (1-1 -> 2-1)\n\
               [2025-12-02T15:03:10+0100] [PACMAN] starting full system upgrade\n\
               [2025-12-03T09:00:00+0100] [PACMAN] Running 'pacman -S foo'\n";
    assert_eq!(last_upgrade(log), Some(1_764_684_190), "the LAST full upgrade, a later install ignored");
    assert_eq!(last_upgrade("[2025-12-03T09:00:00+0100] [PACMAN] Running 'pacman -S foo'\n"), None);
}

#[test]
fn news_read_and_manual_intervention_holds_the_update() {
    let feed = r#"<?xml version="1.0"?><feed version="2.0"><channel><title>Arch Linux: Recent news updates</title>
            <item><title>glibc 2.43 requires manual intervention</title><description>&lt;p&gt;Run this first.&lt;/p&gt;</description>
            <pubDate>Tue, 02 Dec 2025 14:03:10 +0000</pubDate></item>
            <item><title>New mirror</title><description><![CDATA[A Manual Intervention is not needed... it says it anyway]]></description>
            <pubDate>Mon, 01 Dec 2025 08:00:00 +0000</pubDate></item>
            <item><title>Plain news</title><description>Nothing to do.</description><pubDate>Sun, 30 Nov 2025 08:00:00 +0000</pubDate></item>
            </channel></feed>"#;
    let n = read_news(feed);
    assert_eq!(n.len(), 3);
    assert!(read_news_complete(feed, &n));
    assert_eq!(n[0], News { title: "glibc 2.43 requires manual intervention".into(), date: 1_764_684_190, manual: true });
    assert!(n[1].manual, "found in the text too, any case");
    assert!(!n[2].manual);
    // An item without a readable date: the feed is NOT complete (fail-closed).
    let broken = feed.replace("Sun, 30 Nov 2025 08:00:00 +0000", "someday");
    assert!(!read_news_complete(&broken, &read_news(&broken)));
    assert!(!read_news_complete("<html>captive portal</html>", &[]));
    // Decision: off, paused, unreadable news, no upgrade in the log, intervention after/before the last upgrade.
    assert_eq!(decide(false, false, Some(&n), Some(0)), Outcome::Off);
    assert_eq!(decide(true, true, Some(&n), Some(0)), Outcome::Paused);
    assert_eq!(decide(true, false, None, Some(0)), Outcome::NoNews);
    assert_eq!(decide(true, false, Some(&n), None), Outcome::NoLastUpgrade);
    assert_eq!(decide(true, false, Some(&n), Some(1_764_684_190 - 1)), Outcome::Intervention, "announced after the last upgrade");
    assert_eq!(decide(true, false, Some(&n[..1]), Some(1_764_684_190)), Outcome::Go, "announced before the last upgrade: handled by hand");
    assert_eq!(decide(true, false, Some(&n[2..]), Some(0)), Outcome::Go, "plain news never holds");
}

#[test]
fn auto_codes_state_line_and_note() {
    assert_eq!(after_search(Some(0)), Outcome::Go);
    assert_eq!(after_search(Some(2)), Outcome::UpToDate);
    assert_eq!(after_search(Some(1)), Outcome::SearchFailed);
    assert_eq!(after_search(None), Outcome::SearchFailed);
    assert_eq!(end_auto(Some(0)), Outcome::Updated);
    assert_eq!(end_auto(Some(3)), Outcome::NoSnapshot);
    assert_eq!(end_auto(Some(4)), Outcome::NoSnapshot);
    assert_eq!(end_auto(Some(126)), Outcome::Refused);
    assert_eq!(end_auto(Some(5)), Outcome::Failed);
    assert_eq!(end_auto(None), Outcome::Failed);
    let words: std::collections::BTreeSet<_> = Outcome::ALL.iter().map(Outcome::word).collect();
    assert_eq!(words.len(), Outcome::ALL.len(), "two outcomes share a word");
    for o in Outcome::ALL {
        assert_eq!(read_auto_line(&auto_line(42, &o)), Some((42, o.clone())), "{o:?}");
    }
    assert_eq!(read_auto_line("42 nope"), None);
    assert!(note_auto(false, None, |_| String::new()).starts_with("Off."));
    assert_eq!(note_auto(true, None, |_| String::new()), "On: first pass during the day.");
    assert_eq!(note_auto(true, Some((1, Outcome::UpToDate)), |_| "today".into()), "On. Last pass today: already up to date.");
}

#[test]
fn health_after_the_update_rolls_back_on_any_sickness() {
    let out = "pre 41\nfailed-before old.service\npacman 0\ndk 0\nfailed-after old.service\nnoise line\n";
    let o = read_observed(out);
    assert_eq!(o, Observed { pre: Some(41), pacman: Some(0), dk: Some(0), failed_before: vec!["old.service".into()], failed_after: vec!["old.service".into()] });
    let fine = Checked { coquille_starts: true, coquille_answers: Some(true), hyprland_answers: Some(true), hyprland_config: Some(true) };
    assert!(health(&o, &fine).is_empty(), "an old failure is not the update's doing");
    assert!(health(&o, &Checked { coquille_answers: None, hyprland_answers: None, hyprland_config: None, ..fine.clone() }).is_empty(), "no session: nothing to ask, not a sickness");
    // Each criterion alone turns the verdict.
    assert_eq!(health(&Observed { pacman: Some(1), ..o.clone() }, &fine), vec![Sickness::Pacman(Some(1))]);
    assert_eq!(health(&Observed { pacman: None, ..o.clone() }, &fine), vec![Sickness::Pacman(None)], "unreadable code = sick");
    assert_eq!(health(&Observed { dk: Some(1), ..o.clone() }, &fine), vec![Sickness::Dependencies]);
    assert_eq!(health(&Observed { dk: None, ..o.clone() }, &fine), vec![Sickness::Dependencies], "-Dk not read = sick");
    let mut f = o.clone();
    f.failed_after.push("broken.service".into());
    assert_eq!(health(&f, &fine), vec![Sickness::FailedUnits(vec!["broken.service".into()])]);
    assert_eq!(health(&o, &Checked { coquille_starts: false, ..fine.clone() }), vec![Sickness::CoquilleStarts]);
    assert_eq!(health(&o, &Checked { coquille_answers: Some(false), ..fine.clone() }), vec![Sickness::CoquilleAnswers]);
    assert_eq!(health(&o, &Checked { hyprland_answers: Some(false), ..fine.clone() }), vec![Sickness::HyprlandAnswers]);
    assert_eq!(health(&o, &Checked { hyprland_config: Some(false), ..fine.clone() }), vec![Sickness::HyprlandConfig]);
    assert_eq!(Sickness::FailedUnits(vec!["a.service".into()]).word(), "failed units a.service", "journal word read by route 93");
    assert_eq!(end_back_auto(Some(0)), Outcome::RolledBack);
    assert_eq!(end_back_auto(Some(3)), Outcome::RollbackFailed, "flat layout (VM): the return cannot be set");
    assert_eq!(end_back_auto(None), Outcome::RollbackFailed);
    assert_eq!(end_auto(Some(7)), Outcome::NotHeld);
    assert_eq!(end_auto(Some(8)), Outcome::Inconsistent);
}

#[test]
fn pass_never_disturbs_running_work() {
    assert!(!postpone(Some(""), None), "no job, no session");
    assert!(!postpone(Some("\n"), Some(false)));
    assert!(postpone(Some("4242\t1\ty\t30\tcoquille build\n"), Some(false)), "a job holds the memory door");
    assert!(postpone(None, Some(false)), "admit present but unreadable: wait (fail-closed)");
    assert!(postpone(Some(""), Some(true)), "a full-screen window");
    // Once a day, tried every hour: a pass that did not end is tried again at once.
    let now = 1_000_000;
    assert!(due(None, now));
    assert!(!due(Some(&(now - 3600, Outcome::UpToDate)), now));
    assert!(due(Some(&(now - PASS_GAP_S, Outcome::UpToDate)), now));
    assert!(due(Some(&(now - 60, Outcome::Postponed)), now), "postponed: next tick");
    assert!(due(Some(&(now - 60, Outcome::NoNews)), now), "network down: next tick");
    assert!(!due(Some(&(now - 60, Outcome::RolledBack)), now));
    assert!(due(Some(&(now + 60, Outcome::Updated)), now), "clock put back");
    // Asked to the system: what the package lays, what the running processes still map.
    let db = |files: &[&str]| format!("%NAME%\nx\n\n%FILES%\n{}\n\n%BACKUP%\netc/x\n", files.join("\n"));
    let p = |n: &str, files: &[&str]| (n.to_string(), db(files));
    let packages = [
        p("kernel-any-name", &["usr/", "usr/lib/modules/7.0.1/vmlinuz"]),
        p("microcode-of-any-vendor", &["boot/", "boot/cpu-ucode.img"]),
        p("firmware-blobs", &["usr/lib/firmware/x/fw.bin"]),
        p("graphics-library", &["usr/lib/libEGL.so.1.1.0", "usr/share/doc/x"]),
        p("viewer", &["usr/bin/viewer", "usr/lib/libviewer.so"]),
        p("headers", &["usr/include/linux/x.h", "usr/lib/"]),
    ];
    let maps = "7f00-7f10 r-xp 00000000 00:1a 42 /usr/lib/libEGL.so.1.1.0 (deleted)\n7f20-7f30 r--p 0 00:1a 43 /usr/lib/libc.so.6\n7f40-7f50 rw-p 0 00:00 0 \n";
    let deleted: std::collections::HashSet<&str> = deleted_mappings(maps).collect();
    assert_eq!(deleted, ["/usr/lib/libEGL.so.1.1.0"].into_iter().collect());
    assert_eq!(needs_restart(&packages, &deleted), ["kernel-any-name", "microcode-of-any-vendor", "firmware-blobs", "graphics-library"]);
    assert!(needs_restart(&packages[4..], &deleted).is_empty(), "nothing at startup, nothing mapped: no restart");
    assert_eq!(package_files(&db(&["usr/", "usr/bin/x"])), ["usr/bin/x"], "folders left out, other sections ignored");
    let names = ["viewer".to_string(), "kernel-any-name".to_string()];
    assert_eq!(announced("kernel-any-name", &names), true, "a package the update announced");
    assert_eq!(announced("headers", &names), false, "a package it did not announce is never read");
}

/// A program whose output is PARSED runs in the C locale (16/12/2026, route 93: the French session's pacman wrote
/// a translated `[ignored]` mark, no held update was ever seen, Hyprland could never be updated). Sabotage: one `.env("LC_ALL", "C")`
/// removed from updates_auto.rs, or `export LC_ALL=C` removed from maj-hyprland.sh.
#[test]
fn parsed_programs_run_in_the_c_locale() {
    let auto = include_str!("../updates_auto.rs");
    let launched = auto.matches(["std::process::Command", "::new("].concat().as_str()).count();
    assert!(launched > 0, "updates_auto.rs launches programs");
    assert_eq!(auto.matches(".env(\"LC_ALL\", \"C\")").count(), launched, "every program of updates_auto.rs in the C locale");
    for (name, script) in [("maj-hyprland.sh", include_str!("../../../maj-hyprland.sh")), ("jeux.sh", include_str!("../../../jeux.sh"))] {
        assert!(script.lines().any(|l| l == "export LC_ALL=C"), "{name} in the C locale");
    }
}

#[test]
fn hyprland_guarded_path_said_once() {
    let qu = "hyprland 0.57.2-1 -> 0.58.0-1 [ignored]\nfirefox 1-1 -> 2-1\nhyprutils 0.10-1 -> 0.11-1 [ignored]\n";
    let h = held_updates(qu);
    assert_eq!(h.iter().map(|p| (p.name.as_str(), p.after.as_str())).collect::<Vec<_>>(), [("hyprland", "0.58.0-1"), ("hyprutils", "0.11-1")]);
    assert!(held_updates("firefox 1-1 -> 2-1\n").is_empty(), "a plain update is not held");
    assert_eq!(end_hyprland(Some(0)), HyprlandEnd::Installed);
    assert_eq!(end_hyprland(Some(6)), HyprlandEnd::ConfigRefused);
    assert_eq!(end_hyprland(Some(10)), HyprlandEnd::NotNow);
    assert_eq!(end_hyprland(Some(11)), HyprlandEnd::NotNow);
    assert_eq!(end_hyprland(Some(12)), HyprlandEnd::Failed);
    assert_eq!(end_hyprland(None), HyprlandEnd::Failed);
    assert!(hyprland_due(None, "0.58.0-1"));
    assert!(!hyprland_due(Some("0.58.0-1 refused"), "0.58.0-1"), "a refused version is never tried again");
    assert!(!hyprland_due(Some("0.58.0-1 installed"), "0.58.0-1"));
    assert!(hyprland_due(Some("0.58.0-1 refused"), "0.58.1-1"), "a newer version is tried");
    assert!(hyprland_due(Some("0.58.0-1 failed"), "0.58.0-1"), "a failed download is tried again");
    assert_eq!(hyprland_line("0.58.0-1", &HyprlandEnd::ConfigRefused), "0.58.0-1 refused\n");
}

/// Drift: the root scripts print and return what `read_observed`, `end_auto`, `end_back_auto`, `end_hyprland`
/// read; the paths Rust starts are the ones the PKGBUILD installs.
#[test]
fn root_scripts_speak_what_the_pass_reads() {
    let f = |n: &str| std::fs::read_to_string(crate::preview_memory::repo().join("coquille").join(n)).unwrap_or_default();
    let auto = f("maj-auto.sh");
    for said in ["echo \"pre $pre\"", "echo \"pacman $r\"", "echo \"dk $?\"", "\"failed-before \" $1", "\"failed-after \" $1", "exit 7", "exit 8", "pacman -Syu --noconfirm >&2"] {
        assert!(auto.contains(said), "maj-auto.sh no longer says `{said}`");
    }
    assert!(auto.find("exit 7").unwrap_or(usize::MAX) < auto.find("--type pre").unwrap_or(0), "Hyprland held is checked BEFORE the snapshot");
    assert!(f("maj-auto-retour.sh").contains("/usr/lib/coquille/revenir.sh \"$pre\""), "the return goes through revenir.sh");
    let h = f("maj-hyprland.sh");
    for said in ["exit 6", "exit 10", "exit 11", "--verify-config", "--type pre"] {
        assert!(h.contains(said), "maj-hyprland.sh no longer says `{said}`");
    }
    assert!(h.find("--verify-config").unwrap_or(usize::MAX) < h.find("--type pre").unwrap_or(0), "the config is checked BEFORE anything is installed");
    let pkg = f("PKGBUILD");
    for p in [AUTO_SCRIPT, BACK_SCRIPT, HYPRLAND_SCRIPT, "/usr/lib/coquille/maj-demarrage-ok.sh", "/usr/lib/initcpio/install/coquille-essai"] {
        assert!(pkg.contains(p), "PKGBUILD does not install {p}");
    }
    assert!(f("coquille.service").contains("pkexec /usr/lib/coquille/maj-demarrage-ok.sh"), "the session disarms the next-boot trial");
}

/// Drift: the root script names its snapshots with `AUTO_SNAPSHOT` (shown « Automatic update ») and runs without
/// argument; Settings and the script read the same text.
#[test]
fn auto_snapshot_named_by_the_script() {
    let script = std::fs::read_to_string(crate::preview_memory::repo().join("coquille").join("maj-auto.sh")).expect("maj-auto.sh");
    assert!(script.contains(&format!("--description \"{AUTO_SNAPSHOT}\"")), "maj-auto.sh no longer names its snapshots {AUTO_SNAPSHOT}");
    assert!(script.contains("--type pre") && script.contains("--type post"), "snapshot BEFORE and after");
    let pre = script.find("--type pre").unwrap_or(usize::MAX);
    let pacman = script.find("pacman -Syu").unwrap_or(0);
    assert!(pre < pacman, "the snapshot MUST be taken before pacman");
    assert_eq!(what_readable(AUTO_SNAPSHOT), "Automatic update");
    // The timer the switch turns on is the one the package ships, and its service runs `coquille maj-auto`.
    let unit = |f: &str| std::fs::read_to_string(crate::preview_memory::repo().join("coquille").join(f)).unwrap_or_default();
    assert_eq!(auto_timer(true)[4], "coquille-maj-auto.timer");
    assert_eq!(auto_timer(false)[2], "disable");
    assert!(unit("coquille-maj-auto.timer").contains("Persistent=true"));
    assert!(unit("coquille-maj-auto.service").contains("ExecStart=/usr/bin/coquille maj-auto"));
    assert!(unit("PKGBUILD").contains("coquille-maj-auto.timer") && unit("PKGBUILD").contains("maj-auto.sh"));
}

#[test]
fn search_read_and_codes() {
    let s = "luajit 2.1.1-1 -> 2.1.2-1\nshadow 4.20.0.arch1-1 -> 4.20.4.arch1-1\n==> ERREUR bidon\n";
    let p = read_search(s);
    assert_eq!(p.len(), 2);
    assert_eq!(p[1], Package { name: "shadow".into(), before: "4.20.0.arch1-1".into(), after: "4.20.4.arch1-1".into() });
    assert_eq!(end_search(Some(2), "").unwrap(), vec![]);
    assert!(end_search(Some(1), "").is_err());
    assert!(end_search(None, "").is_err());
    assert_eq!(summary(&State::List, &p), "2 updates available.");
    assert_eq!(summary(&State::List, &[]), "Your system is up to date.");
    assert_eq!(summary(&State::List, &p[..1]), "1 update available.");
}

#[test]
fn progression_and_end() {
    assert_eq!(progression("( 3/12) upgrading shadow").as_deref(), Some("Installing: 3 of 12…"));
    assert_eq!(progression("(1/1) checking keys in keyring"), Some("Installing: 1 of 1…".into()));
    assert_eq!(progression(":: Synchronizing package databases..."), None);
    assert_eq!(progression("(0/3) x"), None);
    assert_eq!(progression("(4/3) x"), None);
    assert!(end_installation(Some(0)).is_ok());
    assert!(end_installation(Some(126)).unwrap_err().contains("cancelled"));
    assert!(end_installation(Some(1)).unwrap_err().contains("failed"));
    assert!(State::Search.busy() && State::Installation(String::new()).busy() && !State::List.busy());
}

#[test]
fn snapshots_in_measured_format() {
    // Form taken in the VM on 30/11/2026 (snapper 0.13.2).
    let j = r#"{"root":[{"number":0,"type":"single","pre-number":null,"date":"","description":"current"},
            {"number":1,"type":"pre","pre-number":null,"date":"2026-11-29 23:09:48","description":"pacman -S --noconfirm pacman-contrib"},
            {"number":2,"type":"post","pre-number":1,"date":"2026-11-29 23:09:49","description":"pacman-contrib"},
            {"number":3,"type":"pre","pre-number":null,"date":"2026-11-30 08:01:02","description":"pacman -Syu --noconfirm"}]}"#;
    let v = read_snapshots(j);
    assert_eq!(v.len(), 2);
    assert_eq!(v[1].number, 1);
    assert_eq!(v[0], Snapshot { number: 3, date: "2026-11-30 at 08:01".into(), what: "pacman -Syu --noconfirm".into(), packages: String::new() });
    assert_eq!(v[0].readable(), "System update");
    assert_eq!(v[1].readable(), "Install: pacman-contrib");
    // Description of the « before » CUT by snap-pac (measured on 30/11): the name comes from the « after ».
    let off = Snapshot { number: 0, date: String::new(), what: "/usr/bin/pacman -U --noconfirm https://archive.archlinux.org/packages/f/ffmpegthu".into(), packages: "ffmpegthumbnailer".into() };
    assert_eq!(off.readable(), "Install: ffmpegthumbnailer");
    let syu = Snapshot { number: 0, date: String::new(), what: "/usr/bin/pacman -Syu --noconfirm".into(), packages: "a b c".into() };
    assert_eq!(syu.readable(), "System update");
    assert_eq!(what_readable("pacman -Rns gimp"), "Uninstall: gimp");
    assert!(read_snapshots("not json").is_empty());
}

#[test]
fn rollback_count_and_end() {
    let i = Snapshot { number: 7, date: "2026-12-04 at 17:10".into(), what: "/usr/bin/pacman -Syu --noconfirm".into(), packages: String::new() };
    assert_eq!(phrase_count(&i, 10), "Back to the state before “System update” (2026-12-04 at 17:10) in 10 s.");
    assert!(end_back(Some(0), &i).unwrap().contains("2026-12-04 at 17:10"));
    assert!(end_back(Some(126), &i).unwrap_err().contains("cancelled"));
    assert!(end_back(Some(127), &i).unwrap_err().contains("cancelled"));
    assert!(end_back(Some(3), &i).unwrap_err().contains("subvolumes"));
    assert!(end_back(Some(2), &i).unwrap_err().contains("failed"));
    assert!(end_back(Some(4), &i).unwrap_err().contains("failed"));
    assert!(end_back(None, &i).unwrap_err().contains("failed"));
}
