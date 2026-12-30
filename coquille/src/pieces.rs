//! REGISTRY of the pieces: the ONLY shared list. One piece = one line; the order = order of startup and of
//! dispatch. 🛑 A piece added here MUST have its variant in `NamePiece` (test `registry_full`).

use coquille_foundation::piece::Piece;

pub fn all() -> Vec<Box<dyn Piece>> {
    vec![
        Box::new(coquille_bar::PieceBar::default()),
        Box::new(coquille_dock::PieceDock::default()),
        Box::new(coquille_launcher::PieceLauncher::default()),
        Box::new(coquille_notifications::PieceNotifications::default()),
        Box::new(coquille_osd::PieceOsd::default()),
        Box::new(coquille_settings::PieceSettings::default()),
        Box::new(coquille_gamemode::PieceModeGame::default()),
        Box::new(coquille_disks::PieceDisks::default()),
        Box::new(coquille_capture::PieceCapture::default()),
        Box::new(coquille_dashboard::PieceDashboard::default()),
        Box::new(coquille_dictation::PieceDictation::default()),
        Box::new(coquille_corners::PieceCorners::default()),
        Box::new(coquille_preview::PiecePreview::default()),
        Box::new(coquille_password::PiecePassword::default()),
    ]
}

#[cfg(test)]
mod tests {
    use super::*;
    use coquille_foundation::piece::NamePiece;
    use coquille_foundation::bridge::spec::Corners;
    use coquille_foundation::piece::{StartWhen, Subscriptions};

    /// What a piece reads, it SUBSCRIBES: the core opens a source only if a piece asks (zero wake-up for nothing),
    /// so a dropped flag = a piece that silently never hears it. The ONE shared sound connection (15/12/2026: the bar
    /// and the gauge each had their own PipeWire context, ~100 KiB at rest for one same state) is read by the bar and
    /// the gauge only; the bar needs workspaces and the clock, notifications the fullscreen « do not disturb » and
    /// their schedule. Mutation proof of 15/12: these lines were blind to every test.
    #[test]
    fn each_piece_subscribes_what_it_reads() {
        let subs: Vec<(NamePiece, Subscriptions)> = all().iter().map(|p| (p.name(), p.subscriptions())).collect();
        let of = |n: NamePiece| subs.iter().find(|(m, _)| *m == n).map(|(_, s)| *s).expect("piece in the registry");
        let sound: Vec<NamePiece> = subs.iter().filter(|(_, s)| s.sound).map(|(n, _)| n.clone()).collect();
        assert_eq!(sound, vec![NamePiece::Bar, NamePiece::Osd], "one sound connection, read by the bar and the gauge only");
        let bar = of(NamePiece::Bar);
        assert!(bar.hypr && bar.minute, "bar: workspaces and clock");
        let notifications = of(NamePiece::Notifications);
        assert!(notifications.hypr && notifications.minute, "notifications: fullscreen do-not-disturb and schedule");
        assert_eq!(Subscriptions::HYPR, Subscriptions { hypr: true, ..Default::default() }, "HYPR = Hyprland events only");
    }

    #[test]
    fn registry_full() {
        let names: Vec<NamePiece> = all().iter().map(|p| p.name()).collect();
        assert_eq!(names, NamePiece::ALL.to_vec(), "one piece per name, in NamePiece's order");
    }

    /// WHEN each piece starts (16/12/2026, launchd's model): exactly the bar and the dock `AtLogin` (any other would
    /// put its start back in front of what the user sees, route 54); `OnDemand` only once a piece's memory at rest is
    /// measured (tests/banc/a-faire.txt), written here with its measure. Sabotage: a third piece `AtLogin`, the dock
    /// `AfterFirstImage`, a piece `OnDemand` without its line here.
    #[test]
    fn only_the_bar_and_the_dock_start_at_login() {
        let of = |w: StartWhen| all().iter().filter(|p| p.start_when() == w).map(|p| p.name()).collect::<Vec<NamePiece>>();
        assert_eq!(of(StartWhen::AtLogin), vec![NamePiece::Bar, NamePiece::Dock]);
        assert_eq!(of(StartWhen::OnDemand), Vec::<NamePiece>::new(), "on demand: none measured yet");
    }

    /// The `start` of an `AtLogin` piece asks NO other process (16/12/2026, route 54 measured: the Hyprland that has
    /// just started answers slowly, bar 150 ms and dock 426 ms in front of the first image); it asks in
    /// `after_first_image`. Forbidden in its body: Hyprland (`_hypr(`, `common::`), D-Bus (`session(`, `system(`,
    /// `.dbus(`), PipeWire (`open_sound`, `sound_connect`), a program (`launch`, `sounds::`). Sabotage: one put back.
    #[test]
    fn at_login_start_asks_nothing() {
        const FORBIDDEN: [&str; 10] = ["_hypr(", "common::", "session(", "system(", ".dbus(", "open_sound", "sound_connect", "launch", "sounds::", "read_clients"];
        let body = |src: &str| -> String {
            let s = src.find("    fn start(&mut self, ctx: &mut Context)").expect("fn start");
            let rest = &src[s + 4..];
            rest[..rest.find("\n    fn ").expect("next fn")].to_string()
        };
        let asks = |src: &str| FORBIDDEN.iter().filter(|f| body(src).contains(*f)).copied().collect::<Vec<&str>>();
        assert_eq!(asks(include_str!("bar/mod.rs")), Vec::<&str>::new(), "bar");
        assert_eq!(asks(include_str!("dock/mod.rs")), Vec::<&str>::new(), "dock");
        let sabotaged = "    fn start(&mut self, ctx: &mut Context) -> Result<(), String> {\n        self.read_clients(ctx);\n    }\n    fn x() {}";
        assert_eq!(asks(sabotaged), vec!["read_clients"], "sabotage seen red");
    }

    /// Pareto law: only the dock declares transparent corners (exception granted by the operator).
    #[test]
    fn the_bar_is_opaque_what_floats_is_rounded() {
        assert_eq!(coquille_bar::spec().corners, Corners::Opaques);
        for s in [coquille_dock::spec(), coquille_osd::spec(), coquille_menu::spec("coquille-barre-menu", coquille_menu::Place::UnderFromRight(10), 100, coquille_foundation::bridge::spec::Output::Compositor)] {
            assert!(matches!(s.corners, Corners::Rounded(_)), "{}", s.name);
            assert_eq!(s.validate(), Ok(()));
        }
        assert_eq!(coquille_bar::spec().validate(), Ok(()));
        assert_eq!(coquille_dock::spec().validate(), Ok(()));
    }

    /// Two bottom surfaces: the gauge sits ABOVE the unfolded dock, never on its icons (capture of 28/11).
    #[test]
    fn gauge_above_the_dock() {
        let top_of_dock = (coquille_dock::HEIGHT + coquille_dock::MARGIN_BOTTOM) as i32;
        assert!(coquille_osd::spec().margins[2] >= top_of_dock + 8, "gauge at {} px, dock up to {top_of_dock} px", coquille_osd::spec().margins[2]);
    }

    /// `.rs` files of `src/`: (path relative to `src/`, text).
    fn sources() -> Vec<(String, String)> {
        fn walk(d: &std::path::Path, root: &std::path::Path, v: &mut Vec<(String, String)>) {
            for e in std::fs::read_dir(d).unwrap().flatten() {
                let p = e.path();
                if p.is_dir() {
                    walk(&p, root, v);
                } else if p.extension().is_some_and(|x| x == "rs") {
                    let rel = p.strip_prefix(root).unwrap().to_string_lossy().replace('\\', "/");
                    v.push((rel, std::fs::read_to_string(&p).unwrap()));
                }
            }
        }
        let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("src");
        let mut v = Vec::new();
        walk(&root, &root, &mut v);
        v
    }

    /// Files their parent declares for tests only (`#[cfg(test)]` then `mod NAME;`): the compiler never puts them in the
    /// program. `NAME` of `a/mod.rs` is `a/NAME.rs`; of `a.rs`, `a/NAME.rs`, or `NAME.rs` beside a crate root. PURE.
    fn tests_only(v: &[(String, String)]) -> std::collections::BTreeSet<String> {
        let exists = |f: &String| v.iter().any(|(g, _)| g == f);
        v.iter()
            .flat_map(|(f, t)| {
                let beside = f.rsplit_once('/').map_or(String::new(), |(d, _)| format!("{d}/"));
                let under = if f.ends_with("mod.rs") { beside.clone() } else { format!("{}/", f.trim_end_matches(".rs")) };
                let lines: Vec<&str> = t.lines().map(str::trim).collect();
                lines
                    .windows(2)
                    .filter(|w| w[0] == "#[cfg(test)]")
                    .filter_map(|w| w[1].trim_start_matches("pub(crate) ").strip_prefix("mod ")?.strip_suffix(';').map(str::to_string))
                    .filter_map(|m| [format!("{under}{m}.rs"), format!("{under}{m}/mod.rs"), format!("{beside}{m}.rs")].into_iter().find(&exists))
                    .collect::<Vec<_>>()
            })
            .collect()
    }

    /// The sources that go into the program: every file but the ones declared for tests only.
    fn shipped() -> Vec<(String, String)> {
        let v = sources();
        let tests = tests_only(&v);
        assert!(tests.contains("dock/preview.rs") && tests.contains("core_tests.rs"), "blind guard: test-only files no longer seen ({tests:?})");
        v.into_iter().filter(|(f, _)| !tests.contains(f)).collect()
    }

    #[test]
    fn only_a_file_declared_for_tests_leaves_the_shipped_code() {
        let f = |n: &str, t: &str| (n.to_string(), t.to_string());
        let v = [
            f("a/mod.rs", "#[cfg(test)]\nmod tests;\nmod real;\n"),
            f("a/tests.rs", ""),
            f("a/real.rs", "#[cfg(test)]\nmod deep;\n"),
            f("a/real/deep.rs", ""),
            f("a/deep.rs", ""),
            f("root.rs", "#[cfg(test)]\npub(crate) mod root_tests;\n#[cfg(test)]\nmod inline {\n}\n"),
            f("root_tests.rs", ""),
            f("inline.rs", ""),
        ];
        assert_eq!(tests_only(&v).into_iter().collect::<Vec<_>>(), ["a/real/deep.rs", "a/tests.rs", "root_tests.rs"]);
    }

    /// Does the text write a string that is EXACTLY an XDG variable name (quote, `XDG_`, capitals, quote)?
    /// `"XDG_PICTURES_DIR="` (key read in user-dirs.dirs) and `$XDG_…` of comments do not count.
    fn names_an_xdg_variable(t: &str) -> bool {
        let opens = concat!("\"XDG", "_"); // split: this file must not find itself
        t.match_indices(opens).any(|(i, _)| {
            let rest = &t[i + opens.len()..];
            let n = rest.bytes().take_while(|b| b.is_ascii_uppercase() || *b == b'_').count();
            n > 0 && rest.as_bytes().get(n) == Some(&b'"')
        })
    }

    #[test]
    fn xdg_guard_seen_red_on_its_sabotages() {
        let q = |s: &str| s.replace('\'', "\"");
        assert!(names_an_xdg_variable(&q("std::env::var_os('XDG_CONFIG_HOME')")), "lecture directe");
        assert!(names_an_xdg_variable(&q("dossier('XDG_STATE_HOME', '.local/state')")), "name passed as a parameter (old dock)");
        assert!(!names_an_xdg_variable(&q("strip_prefix('XDG_PICTURES_DIR=')")), "key of user-dirs.dirs");
        assert!(!names_an_xdg_variable("/// `$XDG_CONFIG_HOME/coquille`"), "commentaire");
        // The second guard: the old Printers reader, seen red; prose naming the file is not a reader.
        assert!(reads_user_dirs(&q("std::fs::read_to_string(c.join('user-dirs.dirs'))")), "2nd user-dirs.dirs reader");
        assert!(!reads_user_dirs("/// read from `user-dirs.dirs` by crate::xdg"), "commentaire");
    }

    /// Does the text write the file name `user-dirs.dirs` as a WHOLE string (quote, name, quote)?
    fn reads_user_dirs(t: &str) -> bool {
        t.contains(concat!("\"user-dirs", ".dirs\"")) // split: this file must not find itself
    }

    /// The core presents to a piece only the D-Bus calls of the bus it DECLARES (`Subscriptions::calls`, 03/12/2026:
    /// the filter `if bus != …` was copied in 4 pieces). A piece that writes `call_dbus` without declaring its bus would
    /// receive nothing any more, silently ⇒ RED here.
    #[test]
    fn dbus_call_declares_its_bus() {
        let v = sources();
        let (call, bus) = (concat!("fn call_", "dbus(&mut self"), concat!("calls: &[", "WhichBus::"));
        let muted: Vec<&str> = v.iter().filter(|(c, t)| !["piece.rs", "core_app.rs"].contains(&c.as_str()) && t.contains(call) && !t.contains(bus)).map(|(c, _)| c.as_str()).collect();
        assert!(muted.is_empty(), "call_dbus without Subscriptions::calls (no call would reach it): {muted:?}");
        assert!(v.iter().filter(|(_, t)| t.contains(call)).count() >= 5, "blind guard: the pieces' appel_dbus are no longer seen");
        let filter = concat!("if bus != ", "WhichBus::");
        let filters: Vec<&str> = v.iter().filter(|(_, t)| t.contains(filter)).map(|(c, _)| c.as_str()).collect();
        assert!(filters.is_empty(), "bus filter copied in a piece (declare Subscriptions::calls): {filters:?}");
    }

    /// GUARD of the merges of 28/11/2026 (declared duplicates resolved): ONE copy in the core, never one per piece.
    /// - D-Bus value reader: `bus/values.rs` alone (the old `bar/values.rs` is removed);
    /// - SPA POD: `pw/spa.rs` alone (the old `pw/pod.rs` is removed; pattern = SPA_TYPE_OBJECT_Props);
    /// - a piece NEVER imports another piece (`coquille_capture::` outside the capture: only the registry).
    /// Seen RED on 28/11 on sabotage of a copy (old import of the dashboard put back, `bar/values.rs` recreated).
    /// The PRODUCTION part of a source: up to its final test module (`#[cfg(test)]` at column 0 whose next non-empty
    /// line opens `mod NAME {`, rule of guard 100), never a `#[cfg(test)]` on a single item.
    fn production(text: &str) -> &str {
        let lines: Vec<&str> = text.split_inclusive('\n').collect();
        let mut at = 0;
        for (i, l) in lines.iter().enumerate() {
            if l.trim_end() == "#[cfg(test)]" {
                let next = lines[i + 1..].iter().find(|m| !m.trim().is_empty()).map(|m| m.trim());
                if next.is_some_and(|m| m.starts_with("mod ") && m.ends_with('{')) {
                    return &text[..at];
                }
            }
            at += l.len();
        }
        text
    }

    /// Memory is given back to the kernel by the CORE alone (15/12/2026, src/memory.rs): a piece never trims (it used
    /// to, sometimes before its last frees, and a piece that forgot kept its pages). Production code only; the memory
    /// TESTS give back at once (`release_now`). Exceptions TYPED, each must still hold (dead = red).
    #[test]
    fn memory_given_back_by_the_core_alone() {
        // split: this file must not find itself
        let doors = [concat!("release_", "memory("), concat!("release_", "now("), concat!("release_", "if_due("), concat!("malloc_", "trim")];
        // (file, door, type): `core` = the loop and the end of the start; `close` = the bridge's destroy ASKS;
        // `onnx-thread` = the dictation's model is released on ITS thread, whose arena only a trim there gives back
        // (measured 28/11: 870 MiB kept without it).
        let allowed: [(&str, &str, &str); 4] = [
            ("core.rs", doors[0], "core"),
            ("core.rs", doors[2], "core"),
            ("bridge/mod.rs", doors[0], "close"),
            ("dictation/thread.rs", doors[3], "onnx-thread"),
        ];
        let v = shipped();
        let mut found: Vec<(String, &str)> = Vec::new();
        for (file, text) in &v {
            if file == "memory.rs" {
                continue;
            }
            for d in doors {
                if production(text).contains(d) {
                    found.push((file.clone(), d));
                }
            }
        }
        let outside: Vec<&(String, &str)> = found.iter().filter(|(f, d)| !allowed.iter().any(|(af, ad, _)| af == f && ad == d)).collect();
        assert!(outside.is_empty(), "memory given back outside the core (a piece only frees; the core loop gives back): {outside:?}");
        for (f, d, kind) in allowed {
            assert!(found.iter().any(|(ff, dd)| ff == f && *dd == d), "dead exception `{kind}`: {f} no longer calls {d}");
        }
        // The splitter itself: a single-item `#[cfg(test)]` never ends the production part.
        assert_eq!(production("a\n#[cfg(test)]\nfn b() {}\nc\n#[cfg(test)]\nmod tests {\n}\n"), "a\n#[cfg(test)]\nfn b() {}\nc\n");
    }

    /// Components a piece creates (production code): `X` of `create_window(…, X::new)`, `create_surface(…, X::new)`,
    /// `add_view(…, X::new)`, and the generated Settings facade (`X::create(ctx`). Pure, tested on its sabotages.
    fn windows_created(text: &str) -> Vec<String> {
        let mut v = Vec::new();
        for l in production(text).lines().filter(|l| !l.trim_start().starts_with("//")) {
            let opens = [concat!("create_", "window("), concat!("create_", "surface("), concat!("add_", "view(")];
            if opens.iter().any(|o| l.contains(o)) && let Some(i) = l.find("::new)") {
                let start = l[..i].rfind(|c: char| !(c.is_alphanumeric() || c == '_')).map_or(0, |k| k + 1);
                v.push(l[start..i].to_string());
            }
            if let Some(i) = l.find(concat!("::create", "(ctx")) {
                let start = l[..i].rfind(|c: char| !(c.is_alphanumeric() || c == '_')).map_or(0, |k| k + 1);
                v.push(l[start..i].to_string());
            }
        }
        v
    }

    /// Components judged by the exact leak judge (`preview_memory::without_leak`, `window_without_leak`).
    fn windows_judged(text: &str) -> Vec<String> {
        let mut v = Vec::new();
        for opens in [concat!("window_without_", "leak(\""), concat!("::without_", "leak(\"")] {
            for (i, _) in text.match_indices(opens) {
                let rest = &text[i + opens.len()..];
                v.push(rest[..rest.find('"').unwrap_or(0)].to_string());
            }
        }
        v
    }

    /// Components a test renders SQUARE: the first argument of each `window_judged_square` call.
    fn windows_squared(text: &str) -> Vec<String> {
        let opens = concat!("window_judged_", "square(\"");
        text.match_indices(opens).map(|(i, _)| {
            let rest = &text[i + opens.len()..];
            rest[..rest.find('"').unwrap_or(0)].to_string()
        }).collect()
    }

    /// 🛑 EVERY SCREEN SQUARE BY CONSTRUCTION (18/12/2026, operator: « nothing cut, everywhere, like the pros »): every
    /// component a piece creates is rendered in a test, real and pseudo-language texts, 1x and 2x, and judged by the ONE
    /// layout judge (`preview_memory::window_judged_square`). A component without it = RED; a judge of a component
    /// nobody creates = RED (dead). TYPED exception `targets`: a window judged WITH its targets by `judge_window` in
    /// the named file (overlap and round buttons need them); that file without `judge_window(` = RED (dead).
    #[test]
    fn every_window_judged_square() {
        const TARGETS: [(&str, &str); 3] = [("Home", "home/mod.rs"), ("Password", "password/mod.rs"), ("PanelSettings", "settings/tests.rs")];
        let v = sources();
        let mut created: Vec<String> = shipped().iter().flat_map(|(_, t)| windows_created(t)).collect();
        created.sort();
        created.dedup();
        assert!(created.len() >= 17, "blind guard: only {created:?} seen created");
        let squared: Vec<String> = v.iter().flat_map(|(_, t)| windows_squared(t)).collect();
        for (c, file) in TARGETS {
            let text = &v.iter().find(|(f, _)| f == file).unwrap_or_else(|| panic!("exception `targets` of {c}: {file} is gone")).1;
            assert!(text.contains(concat!("judge_", "window(")), "exception `targets` of {c} dead: {file} no longer calls judge_window");
        }
        let missing: Vec<&String> = created.iter().filter(|c| !squared.contains(c) && !TARGETS.iter().any(|t| t.0 == c.as_str())).collect();
        assert!(missing.is_empty(), "window(s) created WITHOUT a square render test (preview_memory::window_judged_square): {missing:?}");
        // TYPED exception `probe`: the judge's own test window (src/probe), created by tests only, never by a piece;
        // judged nowhere any more = RED (dead).
        const PROBES: [&str; 1] = ["ClipProbe"];
        for p in PROBES {
            assert!(squared.iter().any(|j| j == p), "exception `probe` of {p} dead: no window_judged_square of it");
        }
        let dead: Vec<&String> = squared.iter().filter(|j| !created.contains(j) && !PROBES.contains(&j.as_str())).collect();
        assert!(dead.is_empty(), "square judge of a window nobody creates (dead): {dead:?}");
        // Sabotage: the reader sees a call and only its name.
        assert_eq!(windows_squared("window_judged_square(\"Bar\", crate::Bar::new, |_| (), [0, 0]);"), ["Bar"]);
    }

    /// Components judged EMPTY (`|_| ()`): the names. A component judged empty proves nothing about its real texts.
    fn windows_judged_empty(text: &str) -> Vec<String> {
        let opens = concat!("window_judged_", "square(\"");
        text.match_indices(opens).filter_map(|(i, _)| {
            let rest = &text[i + opens.len()..];
            let name = &rest[..rest.find('"')?];
            let call = &rest[..rest.find(';').unwrap_or(rest.len())];
            call.contains(concat!("|_| ", "()")).then(|| name.to_string())
        }).collect()
    }

    /// Does the `.slint` text declare `export component <name>` with an input (`in property`, `in-out property`)?
    fn component_has_inputs(slint: &str, name: &str) -> Option<bool> {
        let head = format!("export component {name} ");
        let start = slint.find(&head)?;
        let body = &slint[start..];
        let end = body.find("\n}").unwrap_or(body.len());
        Some(body[..end].lines().any(|l| { let l = l.trim_start(); l.starts_with("in property") || l.starts_with("in-out property") }))
    }

    /// 🛑 NO SCREEN JUDGED EMPTY (21/12/2026, operator: « match the best »): a component that takes inputs is judged
    /// FILLED, realistic and adversarial (long names, many lines, every variant), never with `|_| ()` : empty, its
    /// texts are never drawn, so neither cut nor overlap can be seen. Only a component without any input (a corner
    /// pixel) may be judged as it is.
    #[test]
    fn no_window_with_inputs_judged_empty() {
        fn walk(d: &std::path::Path, v: &mut String) {
            for e in std::fs::read_dir(d).unwrap().flatten() {
                let p = e.path();
                if p.is_dir() { walk(&p, v) } else if p.extension().is_some_and(|x| x == "slint") { v.push_str(&std::fs::read_to_string(&p).unwrap()); v.push('\n') }
            }
        }
        let mut slint = String::new();
        walk(&std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("src"), &mut slint);
        let empty: Vec<String> = sources().iter().flat_map(|(_, t)| windows_judged_empty(t)).collect();
        let unknown: Vec<&String> = empty.iter().filter(|c| component_has_inputs(&slint, c).is_none()).collect();
        assert!(unknown.is_empty(), "component judged empty but not found in any .slint (blind guard): {unknown:?}");
        let with_inputs: Vec<&String> = empty.iter().filter(|c| component_has_inputs(&slint, c) == Some(true)).collect();
        assert!(with_inputs.is_empty(), "component with inputs judged EMPTY (`|_| ()`): fill it, realistic and adversarial: {with_inputs:?}");
        // Sabotages: an empty call is seen, a filled one is not; inputs are seen, a component without them is not.
        assert_eq!(windows_judged_empty("window_judged_square(\"Dock\", crate::Dock::new, |_| (), [0, 0]);"), ["Dock"]);
        assert!(windows_judged_empty("window_judged_square(\"Dock\", crate::Dock::new, |d| d.set_selection(2), [0, 0]);").is_empty());
        assert_eq!(component_has_inputs("export component A inherits Window {\n    in property <int> n;\n}\n", "A"), Some(true));
        assert_eq!(component_has_inputs("export component A inherits Window {\n    Rectangle {}\n}\nexport component B inherits Window {\n    in property <int> n;\n}\n", "A"), Some(false));
        assert_eq!(component_has_inputs("", "A"), None);
    }

    /// 🛑 ZERO LEAK BY CONSTRUCTION (16/12/2026, operator: « zero leak, impossible by design »). Every window a piece
    /// creates is opened and closed again and again under the EXACT judge (blocks counted per thread, to the block):
    /// a component created without its judge = RED, a judge left for a component nobody creates = RED (dead).
    #[test]
    fn every_window_judged_without_leak() {
        let v = sources();
        let mut created: Vec<String> = shipped().iter().flat_map(|(_, t)| windows_created(t)).collect();
        let judged: Vec<String> = v.iter().flat_map(|(_, t)| windows_judged(t)).collect();
        created.sort();
        created.dedup();
        assert!(created.len() >= 17, "blind guard: only {created:?} seen created");
        let missing: Vec<&String> = created.iter().filter(|c| !judged.contains(c)).collect();
        assert!(missing.is_empty(), "window(s) created WITHOUT the exact leak judge (preview_memory::window_without_leak): {missing:?}");
        let dead: Vec<&String> = judged.iter().filter(|j| !created.contains(j) && !["clean", "sabotage", "cache filled once"].contains(&j.as_str())).collect();
        assert!(dead.is_empty(), "leak judge of a window nobody creates (dead): {dead:?}");
        // A component exists ONLY through the bridge (`Win`/`View`: its drop destroys it). Called by hand in production
        // code, it would have no surface and no owner that gives it back ⇒ RED.
        let by_hand: Vec<(String, &String)> = shipped()
            .iter()
            .flat_map(|(f, t)| created.iter().filter(|c| production(t).contains(&format!("{c}::new()"))).map(move |c| (f.clone(), c)))
            .collect();
        assert!(by_hand.is_empty(), "component created by hand, outside the bridge's Win (no owner gives it back): {by_hand:?}");
        // Sabotages: a new window, the Settings facade, a commented line, a test module.
        assert_eq!(windows_created("let ui = ctx.create_window(spec(), Nouvelle::new)?;"), ["Nouvelle"]);
        assert_eq!(windows_created("let (id, ui) = PanelSettings::create(ctx, spec())?;"), ["PanelSettings"]);
        assert!(windows_created("// ctx.create_surface(s, X::new)").is_empty());
        assert!(windows_created("#[cfg(test)]\nmod tests {\nctx.add_view(id, Y::new)\n}\n").is_empty());
        assert_eq!(windows_judged("window_without_leak(\"Bar\", crate::Bar::new, |_| ())"), ["Bar"]);
    }

    /// 🛑 The primitives that lose memory ON PURPOSE (`Box::leak`, `mem::forget`, `ManuallyDrop`, `into_raw`, `.leak()`)
    /// and the only way to hold a Slint component twice (`clone_strong`, the root of every callback cycle: a piece
    /// captures its sender, never its component) are REFUSED in production code (16/12/2026). Exceptions TYPED, each
    /// must still hold (dead = red): `bounded-static` = kept for the whole process AND bounded by construction.
    #[test]
    fn no_leak_primitive_in_production() {
        let primitives = [
            concat!("Box::", "leak("),
            concat!("mem::", "forget("),
            concat!("Manually", "Drop"),
            concat!("into_", "raw("),
            concat!(".leak", "()"),
            concat!("clone_", "strong("),
            concat!("Rc::new_", "cyclic"),
            concat!("static ", "mut "),
        ];
        // i18n.rs: one Session per language ever chosen (`kept`), bounded by the shipped languages + English, so that a
        // `&'static str` handed out stays valid after a live switch.
        let allowed: [(&str, &str, &str); 1] = [("i18n.rs", primitives[0], "bounded-static")];
        let v = shipped();
        let mut found: Vec<(String, &str)> = Vec::new();
        for (file, text) in &v {
            let code: String = production(text).lines().filter(|l| !l.trim_start().starts_with("//")).collect::<Vec<_>>().join("\n");
            for p in primitives {
                if code.contains(p) {
                    found.push((file.clone(), p));
                }
            }
        }
        let outside: Vec<&(String, &str)> = found.iter().filter(|(f, p)| !allowed.iter().any(|(af, ap, _)| af == f && ap == p)).collect();
        assert!(outside.is_empty(), "memory lost on purpose in production code (free it, or a typed exception): {outside:?}");
        for (f, p, kind) in allowed {
            assert!(found.iter().any(|(ff, pp)| ff == f && *pp == p), "dead exception `{kind}`: {f} no longer uses {p}");
        }
    }

    #[test]
    fn single_copy_in_foundation() {
        let v = sources();
        assert!(v.len() > 50, "src/ not found ({} files)", v.len());
        let names = |suffix: &str| v.iter().filter(|(c, _)| c.ends_with(suffix)).map(|(c, _)| c.clone()).collect::<Vec<_>>();
        assert_eq!(names("values.rs"), ["bus/values.rs"], "lecteur de valeurs D-Bus en double");
        assert!(names("pod.rs").is_empty(), "2nd POD reader: {:?}", names("pod.rs"));
        let motif = concat!("0x4000", "2"); // split: this file must not find itself
        let props: Vec<&str> = v.iter().filter(|(_, t)| t.contains(motif)).map(|(c, _)| c.as_str()).collect();
        assert_eq!(props, ["pw/spa.rs"], "Props POD written outside the core");
        let month = concat!("n_!(\"Nov", "ember\")"); // split, same reason
        let dates: Vec<&str> = v.iter().filter(|(_, t)| t.contains(month)).map(|(c, _)| c.as_str()).collect();
        assert_eq!(dates, ["hour.rs"], "month names written outside the core's hour.rs (29/11: bar AND Settings)");
        let pw = concat!("getpwuid", "_r("); // split, same reason
        let accounts: Vec<&str> = v.iter().filter(|(_, t)| t.contains(pw)).map(|(c, _)| c.as_str()).collect();
        assert_eq!(accounts, ["accounts.rs"], "account database read outside the core's accounts.rs (29/11: Settings AND password)");
        // Default sound = ONE PipeWire connection, opened by the core (15/12/2026, heaptrack: bar AND gauge each had
        // theirs, two contexts and their buffers at rest for one same state). Pieces read `Event::Sound`.
        let so = concat!("Sound::", "open("); // split, same reason
        let mut openers: Vec<&str> = v.iter().filter(|(_, t)| t.contains(so)).map(|(c, _)| c.as_str()).collect();
        openers.sort();
        assert_eq!(openers, ["core_engine.rs", "pw/sound.rs"], "sound connection opened outside the core (go through Context::sound_connect)");
        // pw/sound.rs opens one for `output_within` only, freed at its return: the health check, a SHORT process that has
        // no core. The shell itself would hold a second connection, and wait inside its loop.
        let ow = concat!("output_", "within("); // split, same reason
        let mut waiters: Vec<&str> = v.iter().filter(|(_, t)| t.contains(ow)).map(|(c, _)| c.as_str()).collect();
        waiters.sort();
        assert_eq!(waiters, ["pw/sound.rs", "settings/boot_health.rs"], "a sound output awaited by the shell (read Event::Sound)");
        // Reading a program's output = the core's `output.rs` ALONE (30/11: the 7 copies from before migrated).
        // `core_engine.rs` and `piece.rs` = the plumbing the door calls.
        let ll = concat!("launch_", "reading("); // split, same reason
        let mut readers: Vec<&str> = v.iter().filter(|(_, t)| t.contains(ll)).map(|(c, _)| c.as_str()).collect();
        readers.sort();
        assert_eq!(readers, ["core_engine.rs", "output.rs", "piece.rs"], "program output read outside the core's output.rs (go through crate::output::Output)");
        // cliphist binary preview = the core's `cliphist.rs` (30/11: launcher in raw English, dashboard with its copy).
        let bin = concat!("(\"[[ bin", "ary"); // split, same reason
        let translators: Vec<&str> = v.iter().filter(|(_, t)| t.contains(bin)).map(|(c, _)| c.as_str()).collect();
        assert_eq!(translators, ["cliphist.rs"], "cliphist binary preview read outside the core's cliphist.rs");
        // base64 and PNG header = the core's `encoding.rs` (30/11: bar and `coquille ordi voir`, never two copies).
        for f in [concat!("fn base", "64("), concat!("fn size", "_png(")] {
            let mut ou: Vec<&str> = v.iter().filter(|(_, t)| t.contains(f)).map(|(c, _)| c.as_str()).collect();
            ou.sort();
            assert_eq!(ou, ["encoding.rs"], "« {f} » outside the core's encoding.rs (go through crate::encoding)");
        }
        // PNG writer = the core's `png_written.rs` (30/11: copies in dock/preview.rs and the test of barre/icons.rs).
        let crc = concat!("fn crc", "32(");
        let ou: Vec<&str> = v.iter().filter(|(_, t)| t.contains(crc)).map(|(c, _)| c.as_str()).collect();
        assert_eq!(ou, ["png_written.rs"], "« {crc} » outside the core's png_written.rs (go through coquille_foundation::png_written)");
        let to = concat!("\"{} T", "B\""); // split, same reason
        let sizes: Vec<&str> = v.iter().filter(|(_, t)| t.contains(to) || t.contains(concat!("\"{} M", "B/s\""))).map(|(c, _)| c.as_str()).collect();
        assert_eq!(sizes, ["sizes.rs"], "size in bytes written outside the core's sizes.rs (30/11: preview AND dashboard)");
        // XDG folders = the core's `xdg.rs` (30/11: 12 copies migrated, one of which passed the name as a parameter and
        // escaped the old guard `var_os("XDG_`). Guard: NO XDG variable name written as a string outside the door.
        let xdg: Vec<&str> = v.iter().filter(|(_, t)| names_an_xdg_variable(t)).map(|(c, _)| c.as_str()).collect();
        assert_eq!(xdg, ["xdg.rs"], "XDG variable read outside the core's xdg.rs (go through crate::xdg)");
        // user-dirs.dirs = the same door (07/12/2026: 2nd reader in Settings > Printers, key `"XDG_PICTURES_DIR="`
        // invisible to the guard above, French fallback `~/Images`). Guard: the FILE NAME as a string outside xdg.rs.
        let user_dirs: Vec<&str> = v.iter().filter(|(_, t)| reads_user_dirs(t)).map(|(c, _)| c.as_str()).collect();
        assert_eq!(user_dirs, ["xdg.rs"], "user-dirs.dirs read outside the core's xdg.rs (crate::xdg::user_dir_or_home)");
        let traverse: Vec<&str> = v
            .iter()
            .filter(|(c, t)| !c.starts_with("capture/") && c != "pieces.rs" && t.contains("coquille_capture::"))
            .map(|(c, _)| c.as_str())
            .collect();
        assert!(traverse.is_empty(), "import of the capture piece outside it (go through the core): {traverse:?}");
    }

    /// System names a line of production code writes WHOLE: a D-Bus name (`org.freedesktop.UPower`) or a path of at
    /// least two folders (`/sys/class/drm`). PURE, for the guard and its sabotages.
    fn system_names(code: &str) -> Vec<&str> {
        let word = |s: &str| !s.is_empty() && s.bytes().all(|b| b.is_ascii_alphanumeric() || b"_-.".contains(&b));
        code.lines()
            .filter(|l| !l.trim_start().starts_with("//"))
            .flat_map(|l| l.split('"').skip(1))
            .filter(|s| match s.strip_prefix('/') {
                Some(p) => p.split('/').count() >= 2 && p.split('/').all(word),
                None => ["org.", "net.", "com.", "fr."].iter().any(|d| s.starts_with(d)) && word(s) && s.split('.').all(|x| !x.is_empty()),
            })
            .collect()
    }

    /// The names two files write: (name, files). PURE.
    fn written_twice(v: &[(String, String)]) -> Vec<(String, Vec<&str>)> {
        let mut by: std::collections::BTreeMap<&str, std::collections::BTreeSet<&str>> = Default::default();
        for (file, text) in v {
            for n in system_names(production(text)) {
                by.entry(n).or_default().insert(file);
            }
        }
        by.into_iter().filter(|(_, f)| f.len() > 1).map(|(n, f)| (n.to_string(), f.into_iter().collect())).collect()
    }

    /// 🛑 ONE FACT, ONE FILE (22/12/2026, operator: never two sources that say the same thing): a system name two files
    /// need lives in `bus/names.rs`, a reader two pieces need in the core (`pacman.rs`, `bus/gpu.rs`). Guard 90 sees
    /// copied CODE, never a copied NAME: 38 names were written in 2 to 8 files.
    #[test]
    fn a_system_name_is_written_once() {
        let v = shipped();
        let twice = written_twice(&v);
        assert!(twice.is_empty(), "system name written in several files (import it from crate::bus::names): {twice:#?}");
        let f = |n: &str, t: &str| (n.to_string(), t.to_string());
        let bus = f("a.rs", "const A: &str = \"org.bluez.Device1\";");
        assert_eq!(written_twice(&[bus.clone(), f("b.rs", "call(c, \"org.bluez.Device1\", x)")]).len(), 1, "sabotage: a bus name");
        assert_eq!(written_twice(&[f("a.rs", "x(\"/sys/class/net\")"), f("b.rs", "y(\"/sys/class/net\")")]).len(), 1, "sabotage: a kernel path");
        assert!(written_twice(&[bus.clone(), f("b.rs", "// \"org.bluez.Device1\"")]).is_empty(), "a comment is no copy");
        assert!(written_twice(&[bus, f("b.rs", "#[cfg(test)]\nmod tests {\n x(\"org.bluez.Device1\")\n}")]).is_empty(), "a test is an oracle");
        assert!(system_names("a(\"/dev/\"); b(\"/tmp\"); c(\"org.\")").is_empty(), "a prefix is no name");
    }

    /// Files outside the bridge that MAKE a surface identifier. PURE, for the guard and its sabotage.
    fn surface_ids_forged(v: &[(String, String)]) -> Vec<&str> {
        v.iter().filter(|(f, t)| f != "ids.rs" && !f.starts_with("bridge/") && production(t).contains("IdSurface::new(")).map(|(f, _)| f.as_str()).collect()
    }

    /// 🛑 A surface identifier comes from the bridge, never made elsewhere (22/12/2026: the type left the bridge for the
    /// leaf crate `coquille-ids`, so its constructor became visible): a forged one would aim at somebody else's window.
    #[test]
    fn a_surface_id_comes_from_the_bridge() {
        let forged = shipped();
        let forged = surface_ids_forged(&forged);
        assert!(forged.is_empty(), "surface identifier made outside the bridge: {forged:?}");
        let f = |n: &str| (n.to_string(), "let id = IdSurface::new(0, 1);".to_string());
        assert_eq!(surface_ids_forged(&[f("dock/mod.rs"), f("bridge/mod.rs"), f("ids.rs")]), ["dock/mod.rs"], "sabotage: a piece forges one");
    }

    /// Lines of production code that cap a collection BY HAND (a copy of `crate::capped`): a loop on a length, a
    /// `truncate` or a `remove(0)` on the piece's own state. PURE, for the guard and its sabotages.
    fn hand_caps(code: &str) -> Vec<String> {
        code.lines()
            .map(str::trim)
            .filter(|l| !l.starts_with("//"))
            .filter(|l| (l.starts_with("while self.") && l.contains(".len() >")) || (l.starts_with("self.") && l.contains(".truncate(")) || l.contains(".remove(0)"))
            .map(String::from)
            .collect()
    }

    /// Fields of `self` that production code APPENDS to and never shrinks: state that can only grow. PURE.
    fn append_only(code: &str) -> Vec<String> {
        const ADD: [&str; 7] = ["push", "push_back", "push_front", "insert", "extend", "entry", "push_str"];
        const SHRINK: [&str; 12] = ["take", "remove", "retain", "clear", "truncate", "pop", "pop_front", "pop_back", "drain", "split_off", "swap_remove", "pop_first"];
        let (mut added, mut shrunk) = (std::collections::BTreeSet::new(), std::collections::BTreeSet::new());
        for (at, _) in code.match_indices("self.") {
            let rest = &code[at + 5..];
            let chain: String = rest.chars().take_while(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '.').collect();
            let after = rest[chain.len()..].trim_start();
            if let Some((field, method)) = chain.rsplit_once('.') {
                if after.starts_with('(') && ADD.contains(&method) {
                    added.insert(field.to_string());
                }
                if after.starts_with('(') && SHRINK.contains(&method) {
                    shrunk.insert(field.to_string());
                }
            }
            if after.starts_with('=') && !after.starts_with("==") {
                shrunk.insert(chain.clone());
            }
            if code[..at].ends_with("take(&mut ") || code[..at].ends_with("replace(&mut ") {
                shrunk.insert(chain);
            }
        }
        added.difference(&shrunk).cloned().collect()
    }

    /// 🛑 A piece's state lives for the whole session (16/12/2026, operator: « zero leak, impossible by design »).
    /// Every list or table that grows is a `crate::capped` collection (the cap in its type), never a cap written by
    /// hand; and no field is appended to without ever shrinking. Typed exceptions only, dead = red.
    #[test]
    fn piece_state_caps_through_the_foundation() {
        // `ranked`: eviction by a score (critical notifications kept, least used launcher entry), not by age: the
        // cap is still held on the same line. `pool`: one slot per screen or connector, a free slot reused BEFORE any
        // push (bounded by the outputs the machine ever had, never by time).
        let hand: [(&str, &str, &str); 2] = [
            ("notifications/state.rs", "while self.actives.len() > MAX_ACTIVES {", "ranked"),
            ("launcher/files.rs", "while self.table.len() > self.cap {", "ranked"),
        ];
        // `queue`: the event file, emptied by the core loop on every turn (`take` in core.rs). `checked`: the insert is
        // itself conditioned on the cap (refused once full). `consumed`: a builder returned by value, dropped with it.
        let pools: [(&str, &str, &str); 10] = [
            ("bar/mod.rs", "bars", "pool"),
            ("capture/mod.rs", "surfaces", "pool"),
            ("corners/mod.rs", "corners", "pool"),
            ("bridge/slots.rs", "cases", "pool"),
            ("bridge/slots.rs", "generations", "pool"),
            ("bridge/events.rs", "file", "queue"),
            ("bus/mod.rs", "file", "queue"),
            ("core.rs", "file", "queue"),
            ("dock/mod.rs", "unknown", "checked"),
            ("png_written.rs", "o", "consumed"),
        ];
        let v = shipped();
        let mut caps: Vec<(String, String)> = Vec::new();
        let mut growing: Vec<(String, String)> = Vec::new();
        for (file, text) in v.iter().filter(|(f, _)| f != "capped.rs" && f != "pieces.rs") {
            let code = production(text);
            caps.extend(hand_caps(code).into_iter().map(|l| (file.clone(), l)));
            growing.extend(append_only(code).into_iter().map(|f| (file.clone(), f)));
        }
        let out: Vec<_> = caps.iter().filter(|(f, l)| !hand.iter().any(|(hf, hl, _)| hf == f && hl == l)).collect();
        assert!(out.is_empty(), "collection capped by hand: use crate::capped::{{Capped, CappedMap}} (or a typed exception): {out:?}");
        let out: Vec<_> = growing.iter().filter(|(f, g)| !pools.iter().any(|(pf, pg, _)| pf == f && pg == g)).collect();
        assert!(out.is_empty(), "state appended to and never shrunk (grows for life): {out:?}");
        for (f, l, kind) in hand {
            assert!(caps.iter().any(|(cf, cl)| cf == f && cl == l), "dead exception `{kind}`: {f} no longer has « {l} »");
        }
        for (f, g, kind) in pools {
            assert!(growing.iter().any(|(gf, gg)| gf == f && gg == g), "dead exception `{kind}`: {f} `{g}` now shrinks (remove it)");
        }
    }

    #[test]
    fn state_guard_seen_red_on_its_sabotages() {
        assert_eq!(hand_caps("self.x.push_back(1);\nwhile self.x.len() > N {\n    self.x.pop_front();\n}"), ["while self.x.len() > N {"]);
        assert_eq!(hand_caps("self.h.truncate(9);\nv.truncate(3);\nself.t.remove(0);"), ["self.h.truncate(9);", "self.t.remove(0);"]);
        assert!(hand_caps("// while self.x.len() > N {\nself.x.push_back(1);").is_empty(), "a comment is not code");
        assert_eq!(append_only("self.log.push(x);"), ["log"]);
        assert!(append_only("self.log.push(x);\nself.log.clear();").is_empty());
        assert!(append_only("self.a.b.insert(k, v);\nself.a.b.remove(&k);").is_empty());
        assert!(append_only("self.log.push(x);\nself.log = Vec::new();").is_empty(), "reassigned = shrunk");
        assert_eq!(append_only("self.log.push(x);\nif self.log == y {}"), ["log"], "a comparison is not a reassignment");
        assert!(append_only("self.log.push(x);\nlet o = std::mem::take(&mut self.log);").is_empty());
        assert!(append_only("self.q.push(x);\nwhile let Some(e) = self.q.take() {}").is_empty(), "a queue taken from shrinks");
        assert!(hand_caps("while b.len() >= HEAD {").is_empty(), "a parse loop on a local is not a cap");
    }
}
