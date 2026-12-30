use super::*;

#[test]
fn hyprland_windows_and_safe_focus() {
    let j = r#"[{"address":"0x5a","mapped":true,"class":"foot","title":"a","workspace":{"id":2,"name":"2"},"focusHistoryID":1},
            {"address":"0x6b","mapped":false,"class":"x","title":"","workspace":{"name":"1"},"focusHistoryID":2},
            {"address":"0x7c","mapped":true,"class":"thunar","title":"b","workspace":{"name":"1"},"focusHistoryID":0}]"#;
    let c = clients(j).expect("lisible");
    assert_eq!(c.iter().map(|c| c.address.as_str()).collect::<Vec<_>>(), ["7c", "5a"], "recent first, not shown left out");
    assert_eq!((c[1].class.as_str(), c[1].title.as_str(), c[1].desktop.as_str()), ("foot", "a", "2"));
    assert_eq!(clients("erreur"), None);
    assert_eq!(lua_focus("0x5a1bF0").as_ref().map(Lua::text), Some("hl.dsp.focus({ window = \"address:0x5a1bF0\" })"));
    assert_eq!(lua_focus("5a\" }) os.execute(\""), None);
    assert_eq!(lua_focus(""), None);
    let moved = "hl.dsp.window.move({ window = \"address:0x5a\", workspace = \"special:coquille-behind\", follow = false })";
    assert_eq!(lua_move("0x5a", front::BEHIND).as_ref().map(Lua::text), Some(moved));
    assert_eq!([lua_move("5g", "1"), lua_move("", "1"), lua_move("5a", ""), lua_move("5a", "1\" })")], [None, None, None, None]);
}

/// End of game mode: the KEPT look wins over hyprland.lua's 6 / 14 / 1 (07/12/2026); only digits are taken
/// from the kept line, a value missing or out of form falls back to its default alone.
#[test]
fn mode_game_end_puts_back_the_kept_look() {
    let kept = "hl.config({ decoration = { rounding = 3 }, general = { gaps_in = 2, gaps_out = 30, border_size = 0 } })";
    assert_eq!(
        mode_game_with(false, Some(kept)).text(),
        "hl.config({ animations = { enabled = true }, general = { gaps_in = 2, gaps_out = 30, border_size = 0 } })"
    );
    assert_eq!(
        mode_game_with(false, Some("hl.config({ general = { gaps_in = x, gaps_out = 9 } })")).text(),
        "hl.config({ animations = { enabled = true }, general = { gaps_in = 6, gaps_out = 9, border_size = 1 } })"
    );
    assert_eq!(kept_integer("gaps_out = 12\" }) os.execute(\"", "gaps_out"), Some(12), "digits only, the rest never enters");
    assert_eq!(mode_game_with(true, Some(kept)).text(), mode_game(true).text(), "start: kept look ignored");
    let s = crate::settings_hypr::with("", crate::settings_hypr::KEY_LOOK, kept).unwrap();
    assert_eq!(crate::settings_hypr::kept(&s, crate::settings_hypr::KEY_LOOK).as_deref(), Some(kept), "read back from the kept file");
}

/// Dialect: EXACT forms (same lines as before the move of 02/12: a file kept at the user's
/// stays valid) and refusal of any text that would leave a Lua string.
#[test]
fn kept_value_walks_the_tables() {
    let l = "hl.config({ input = { natural_scroll = true, kb_layout = \"fr\", touchpad = { natural_scroll = false } }, general = { gaps_in = 7 } })";
    assert_eq!(kept_value(l, "input.natural_scroll").as_deref(), Some("true"));
    assert_eq!(kept_value(l, "input.touchpad.natural_scroll").as_deref(), Some("false"));
    assert_eq!(kept_value(l, "input.kb_layout").as_deref(), Some("fr"));
    assert_eq!(kept_value(l, "general.gaps_in").as_deref(), Some("7"));
    assert_eq!(kept_value(l, "natural_scroll"), None, "a leaf is found by its WHOLE path");
    assert_eq!(kept_value(l, "general.border_size"), None);
    assert_eq!(kept_value("hl.config({ a = }", "a"), None, "a broken line reads nothing");
}

#[test]
fn dialect_forms_and_refusals() {
    let c = config(&[
        ("input.sensitivity", Value::Decimal(0.5, 2)),
        ("input.kb_layout", Value::Text("fr".into())),
        ("input.touchpad.tap_to_click", Value::Yes(true)),
        ("input.repeat_rate", Value::Integer(40)),
    ])
    .unwrap();
    assert_eq!(c.text(), r#"hl.config({ input = { sensitivity = 0.50, kb_layout = "fr", touchpad = { tap_to_click = true }, repeat_rate = 40 } })"#);
    assert_eq!(config(&[("input.kb_layout", Value::Text("fr\" }) os.execute(\"".into()))]), None, "quote refused");
    assert_eq!(config(&[("input.x y", Value::Yes(true))]), None, "option name out of form refused");
    assert_eq!(mode_game_with(false, None).text(), "hl.config({ animations = { enabled = true }, general = { gaps_in = 6, gaps_out = 14, border_size = 1 } })");
    let r = RuleScreen { name: "DP-1", off: false, mode: (2560, 1440, 144.0), x: 0, y: 0, scale: 1.0, rotation: 1, copy_of: "", variable: 2, ten_bits: true, hdr: false };
    assert_eq!(
        screen(&r).unwrap().text(),
        r#"hl.monitor({ output = "DP-1", mode = "2560x1440@144.00", position = "0x0", scale = 1, disabled = false, transform = 1, mirror = "", vrr = 2, bitdepth = 10, cm = "srgb" })"#
    );
    // HDR: cm = "hdr" and 10 bits even when 10 bits was not asked.
    assert!(screen(&RuleScreen { hdr: true, ten_bits: false, ..r.clone() }).unwrap().text().ends_with(r#", bitdepth = 10, cm = "hdr" })"#));
    assert!(screen(&RuleScreen { ten_bits: false, ..r.clone() }).unwrap().text().ends_with(r#", bitdepth = 8, cm = "srgb" })"#));
    assert_eq!(screen(&RuleScreen { off: true, ..r.clone() }).unwrap().text(), r#"hl.monitor({ output = "DP-1", disabled = true })"#);
    assert!(screen(&RuleScreen { copy_of: "DP-1", ..r.clone() }).unwrap_err().contains("itself"));
    assert!(screen(&RuleScreen { name: "DP 1\"", ..r }).is_err());
    assert_eq!(shortcut("Escape", "a\"b"), None);
    assert_eq!(without_shortcut("Escape").unwrap().text(), "hl.unbind(\"Escape\")");
    let table = |v: &[(&str, &str)]| v.iter().map(|(d, n)| (d.to_string(), n.to_string())).collect::<shortcuts::Table>();
    assert_eq!(
        remapper(&table(&[("SUPER + E", "SUPER + F"), ("app:foot.desktop", "SUPER + code:59")])).unwrap().text(),
        "coquille_raccourcis.changer({ [\"SUPER + E\"] = \"SUPER + F\", [\"app:foot.desktop\"] = \"SUPER + code:59\" })"
    );
    assert_eq!(remapper(&table(&[("SUPER + E", "SUPER + \"x")])), None);
    assert_eq!(remapper(&table(&[])).unwrap().text(), "coquille_raccourcis.changer({  })", "switch off: original shortcuts");
    assert_eq!(input_shortcut(true).text(), "hl.dsp.submap(\"coquille-saisie\")");
    assert_eq!(input_shortcut(false).text(), "hl.dsp.submap(\"reset\")");
    assert_eq!(env(Env::SizePointer, 48).text(), "hl.env(\"XCURSOR_SIZE\", \"48\")");
    assert_eq!(envs(&[("http_proxy", "http://p:3128/"), ("no_proxy", "")]).unwrap().text(), "hl.env(\"http_proxy\", \"http://p:3128/\"); hl.env(\"no_proxy\", \"\")");
    assert!(envs(&[("http_proxy", "x\") os.execute(\"")]).is_err(), "quote refused");
    assert!(envs(&[("a b", "x")]).is_err() && envs(&[]).is_err());
    assert_eq!(Reading::Option(OptionHypr::Sensitivity).command(), "j/getoption input:sensitivity");
}

#[test]
fn desktop_cards_round_trip_and_refusals() {
    let a = vec!["0000:03:00.0".to_string(), "0000:0c:00.0".to_string()];
    let l = desktop_cards(&a).unwrap();
    assert!(l.text().starts_with("do local l = {}; for _, a in ipairs({ \"0000:03:00.0\", \"0000:0c:00.0\" }) do"), "{}", l.text());
    assert!(l.contains("/sys/class/drm/card\" .. n .. \"/device/uevent") && l.contains("PCI_SLOT_NAME="), "resolved at start, never a cardN written");
    assert!(l.contains("if #l > 0 then hl.env(\"AQ_DRM_DEVICES\", table.concat(l, \":\"))"), "nothing found = nothing set");
    assert!(!l.contains('\n') && !l.contains("/dev/dri/by-path"), "one line, never a by-path link (« : »)");
    assert_eq!(desktop_cards_read(&l), a, "round trip, order kept (first = primary)");
    assert_eq!(desktop_cards(&[]).unwrap().text(), DESKTOP_AUTOMATIC);
    assert!(!DESKTOP_AUTOMATIC.contains("hl.env"), "automatic never sets an empty list");
    assert!(desktop_cards_read(DESKTOP_AUTOMATIC).is_empty());
    assert!(desktop_cards(&["0000:03:00.0\"); os.execute(\"x".to_string()]).is_err(), "quote refused");
    assert!(desktop_cards(&["card1".to_string()]).is_err());
    assert!(desktop_cards_read("do ipairs({ \"x\", \"0000:03:00.0\"").is_empty(), "broken line reads nothing");
}

#[test]
fn reading_typed() {
    let c = client_read(r#"{"address":"0x5a","class":"foot","workspace":{"id":3,"name":"3"},"monitor":1,"hidden":true,"at":[10,20],"size":[300,200]}"#).unwrap();
    assert_eq!((c.address.as_str(), c.desktop_id, c.screen, c.hidden, c.position, c.size), ("5a", 3, 1, true, (10, 20), (300, 200)));
    assert!(!c.fullscreen, "no `fullscreen` field: not full screen");
    assert!(!c.floating && client_read(r#"{"address":"0x1","floating":true}"#).unwrap().floating);
    // `fullscreen`: integer mode since 0.42 (2 = full screen, 3 = both, 1 = maximized only), boolean before.
    let f = |v: &str| client_read(&format!(r#"{{"address":"0x1","fullscreen":{v}}}"#)).unwrap().fullscreen;
    assert_eq!((f("0"), f("1"), f("2"), f("3"), f("true"), f("false")), (false, false, true, true, true, false));
    let m = |v: &str| client_read(&format!(r#"{{"address":"0x1","fullscreen":{v}}}"#)).unwrap().maximised;
    assert_eq!((m("0"), m("1"), m("2"), m("3"), m("true")), (false, true, false, false, false), "maximised: the bar stays");
    assert!(verify_ok("loading config\nconfig ok\n") && !verify_ok("config error: line 3\n") && !verify_ok(""));
    assert_eq!(argv_verify(PROGRAM, "/h/c.lua"), ["Hyprland", "--verify-config", "-c", "/h/c.lua"]);
    let pid = |v: &str| client_read(&format!(r#"{{"address":"0x1","pid":{v}}}"#)).unwrap().pid;
    assert_eq!((pid("4242"), pid("-1")), (4242, 0), "a window without a process: 0");
    let empty = client_read("{}").unwrap();
    assert_eq!(empty.pid, 0);
    assert_eq!((empty.address.as_str(), empty.desktop_id, empty.size), ("", i64::MIN, (0, 0)), "no window: empty address");
    assert_eq!(client_read("not json"), None);
    let b = desktops_read(r#"[{"id":2,"monitor":"DP-1"},{"id":1,"monitor":"HDMI-A-1"},{"name":"no number"}]"#).unwrap();
    assert_eq!(b, vec![Desktop { id: 2, screen: "DP-1".into() }, Desktop { id: 1, screen: "HDMI-A-1".into() }]);
    assert_eq!(desktops_read("x"), None);
    assert_eq!(ErrorHypr::Unreachable.to_string(), "Hyprland is not responding");
    let m = crate::monitors::read_monitors(r#"[{"id":0,"name":"A","width":1,"height":1},{"id":1,"name":"B","width":1,"height":1,"mirrorOf":"0","disabled":true,"vrr":true,"currentFormat":"XRGB2101010","transform":1}]"#).unwrap();
    assert_eq!((m[1].copy_of.as_deref(), m[1].off, m[1].vrr, m[1].ten_bits, m[1].rotation), (Some("A"), true, true, true, 1));
}

#[test]
fn options_typed() {
    assert_eq!(value_option(r#"{"option":"input:sensitivity","float":-0.25,"set":true}"#), Some(ValueHypr::Number(-0.25)));
    assert_eq!(value_option(r#"{"int":0}"#).and_then(|v| v.yes()), Some(false));
    assert_eq!(value_option(r#"{"bool":true}"#).and_then(|v| v.yes()), Some(true));
    assert_eq!(value_option(r#"{"str":"us,fr"}"#).as_ref().and_then(|v| v.text()), Some("us,fr"));
    assert_eq!(value_option("not json"), None);
    assert_eq!(OptionHypr::Animations.name(), "animations:enabled");
    assert_eq!(value_option(r#"{"option":"general:gaps_in","custom":"6 6 6 6","set":true}"#).as_ref().and_then(|v| v.text()), Some("6 6 6 6"));
    assert_eq!(
        [OptionHypr::FollowMouse, OptionHypr::ScrollFactor, OptionHypr::Rounding, OptionHypr::GapsIn, OptionHypr::GapsOut, OptionHypr::BorderSize].map(OptionHypr::name),
        ["input:follow_mouse", "input:scroll_factor", "decoration:rounding", "general:gaps_in", "general:gaps_out", "general:border_size"]
    );
    assert_eq!(OptionHypr::Options.name(), "input:kb_options");
    assert_eq!(OptionHypr::ScreenShader.name(), "decoration:screen_shader");
    assert_eq!(value_option(r#"{"option":"decoration:screen_shader","str":"/home/a/.config/coquille/filtre-greyscale.frag","set":true}"#).as_ref().and_then(|v| v.text()), Some("/home/a/.config/coquille/filtre-greyscale.frag"));
}

#[test]
fn events_types() {
    assert_eq!(translate("workspacev2>>3,3"), Some(EventHypr::Desktop { id: 3, name: "3".into() }));
    assert_eq!(translate("fullscreen>>1"), Some(EventHypr::FullScreen(true)));
    assert_eq!(translate("fullscreen>>0"), Some(EventHypr::FullScreen(false)));
    assert_eq!(
        translate("openwindow>>5a1b,2,foot,a, b, c"),
        Some(EventHypr::WindowOpen { address: "5a1b".into(), desktop: "2".into(), class: "foot".into(), title: "a, b, c".into() })
    );
    assert_eq!(translate("closewindow>>5a1b"), Some(EventHypr::WindowClosed { address: "5a1b".into() }));
    assert_eq!(translate("activewindow>>,"), Some(EventHypr::WindowActive { class: "".into(), title: "".into() }));
    assert_eq!(translate("submap>>"), Some(EventHypr::Other { name: "submap".into(), data: "".into() }));
    assert_eq!(translate("not an event"), None);
    assert_eq!(translate("workspacev2>>x,nom"), None);
}
