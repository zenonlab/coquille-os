use super::app_scope;
use crate::bus::Value;

#[test]
fn an_app_gets_its_own_scope_named_by_the_systemd_convention() {
    let (name, args) = app_scope("org.gnome.Loupe.desktop", 4242);
    assert_eq!(name, "app-coquille-org.gnome.Loupe-4242.scope");
    let (odd, _) = app_scope("my app-2", 7);
    assert_eq!(odd, "app-coquille-my_app_2-7.scope", "a dash would split the convention's fields, a space is refused");
    assert_eq!(args.iter().map(|v| v.signature()).collect::<String>(), "ssa(sv)a(sa(sv))");
    let Value::Array(_, props) = &args[2] else { panic!("properties") };
    let Value::Struct(pids) = &props[0] else { panic!("PIDs") };
    assert!(matches!(&pids[0], Value::Str(k) if k == "PIDs"));
    assert!(matches!(&pids[1], Value::Variant(v) if matches!(&**v, Value::Array(_, p) if matches!(p[..], [Value::U32(4242)]))), "the app's own pid moves");
    assert!(matches!(&args[1], Value::Str(m) if m == "fail"));
}
