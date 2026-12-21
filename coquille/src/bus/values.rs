//! CORE — SINGLE reader and builder of decoded D-Bus values (`Value`): `a{sv}` dictionaries of
//! NetworkManager, BlueZ, UDisks2, MPRIS, StatusNotifierItem. PURE functions, tested. A field absent or of another
//! type ⇒ `None` / empty (never an invented value).
//! Readers: `barre` (MPRIS, tray, network, Bluetooth), `reglages`, `disques`.
//! 🛑 Merge of 28/11/2026: `bar/values.rs` (older copy) is REMOVED; its readings live here
//! (`integer_large`, `octets` which also accepts an array of `Octet`). If a piece needs another reading, it
//! adds it HERE with its test: never a `values.rs` in a piece.

use std::borrow::Cow;

use crate::bus::Value;

/// Removes the `Variant` envelopes (a property always arrives as `v`).
pub fn nu(v: &Value) -> &Value {
    match v {
        Value::Variant(x) => nu(x),
        other => other,
    }
}

/// Value of key `key` of a text-keyed dictionary (`a{sv}`, `a{oa{sa{sv}}}`...).
pub fn field<'a>(dict: &'a Value, key: &str) -> Option<&'a Value> {
    match nu(dict) {
        Value::Dict(_, _, e) => e.iter().find(|(k, _)| k.string() == Some(key)).map(|(_, v)| nu(v)),
        _ => None,
    }
}

pub fn text(v: &Value) -> Option<&str> {
    nu(v).string()
}

pub fn boolean(v: &Value) -> Option<bool> {
    match nu(v) {
        Value::Boolean(b) => Some(*b),
        _ => None,
    }
}

/// UNSIGNED integer whatever its D-Bus width (`y`, `q`, `u`; positive `i`). Negative or other ⇒ `None`.
pub fn integer(v: &Value) -> Option<u32> {
    match nu(v) {
        Value::Octet(x) => Some(*x as u32),
        Value::U16(x) => Some(*x as u32),
        Value::U32(x) => Some(*x),
        Value::I32(x) if *x >= 0 => Some(*x as u32),
        _ => None,
    }
}

/// ANY integer (`y`, `n`, `q`, `i`, `u`, `x`, `t`), sign kept, brought to i64 (the bar's reading: tray icon
/// sizes, network state and strength). `t` beyond i64::MAX is folded (never seen on these services).
pub fn integer_large(v: &Value) -> Option<i64> {
    Some(match nu(v) {
        Value::Octet(x) => *x as i64,
        Value::I16(x) => *x as i64,
        Value::U16(x) => *x as i64,
        Value::I32(x) => *x as i64,
        Value::U32(x) => *x as i64,
        Value::I64(x) => *x,
        Value::U64(x) => *x as i64,
        _ => return None,
    })
}

/// Real (`d`); an integer is accepted and converted (UPower: `Percentage`).
pub fn real(v: &Value) -> Option<f64> {
    match nu(v) {
        Value::Double(x) => Some(*x),
        _ => integer_large(v).map(|x| x as f64),
    }
}

pub fn sign(v: &Value) -> Option<i32> {
    match nu(v) {
        Value::I16(x) => Some(*x as i32),
        Value::I32(x) => Some(*x),
        _ => None,
    }
}

/// Bytes (`ay`). The core's decoder always returns them in one block (`Bytes`, borrowed); an array of `Octet` (form
/// built by hand) is accepted too, copied. 🛑 Defensive guard taken from `bar/values.rs`: DO NOT remove it.
pub fn bytes(v: &Value) -> Option<Cow<'_, [u8]>> {
    match nu(v) {
        Value::Bytes(o) => Some(Cow::Borrowed(o)),
        Value::Array(_, e) => Some(Cow::Owned(e.iter().filter_map(|x| if let Value::Octet(b) = x { Some(*b) } else { None }).collect())),
        _ => None,
    }
}

/// Array of strings or object paths (`as`, `ao`). Anything else ⇒ empty.
pub fn strings(v: &Value) -> Vec<String> {
    match nu(v) {
        Value::Array(_, l) => l.iter().filter_map(|x| x.string().map(String::from)).collect(),
        _ => vec![],
    }
}

/// Entries of a dictionary (text key, value without envelope). Anything else ⇒ empty.
pub fn inputs(dict: &Value) -> Vec<(&str, &Value)> {
    match nu(dict) {
        Value::Dict(_, _, e) => e.iter().filter_map(|(k, v)| k.string().map(|k| (k, nu(v)))).collect(),
        _ => vec![],
    }
}

pub fn variant(v: Value) -> Value {
    Value::Variant(Box::new(v))
}

/// Dictionnaire `a{sv}`.
pub fn dict_sv(pairs: Vec<(&str, Value)>) -> Value {
    Value::Dict("s".into(), "v".into(), pairs.into_iter().map(|(k, v)| (Value::Str(k.into()), variant(v))).collect())
}

/// Dictionary `a{sa{sv}}` (settings of a NetworkManager connection).
pub fn dict_sasv(sections: Vec<(&str, Value)>) -> Value {
    Value::Dict("s".into(), "a{sv}".into(), sections.into_iter().map(|(k, v)| (Value::Str(k.into()), v)).collect())
}

/// WRITES an entry in nested dictionaries (`["vpn", "data", "username"]`), replaced if present, added
/// otherwise. Value of a `…v` dictionary wrapped in a variant; otherwise its signature MUST be the dictionary's.
/// 🛑 Named refusal (never an invented dictionary): intermediate level absent or not a dictionary,
/// signature that does not match. Use: read `GetSettings` again, set, send back through `Update2` (exact round trip).
pub fn set(dict: &mut Value, path: &[&str], v: Value) -> Result<(), String> {
    let (key, rest) = path.split_first().ok_or("empty path")?;
    let d = match dict {
        Value::Variant(b) => b.as_mut(),
        other => other,
    };
    let Value::Dict(_, sig, e) = d else { return Err(format!("'{key}': not a dictionary")) };
    if rest.is_empty() {
        let v = if sig == "v" {
            variant(v)
        } else if v.signature() == *sig {
            v
        } else {
            return Err(format!("'{key}': {} instead of {sig}", v.signature()));
        };
        match e.iter_mut().find(|(k, _)| k.string() == Some(key)) {
            Some((_, x)) => *x = v,
            None => e.push((Value::Str((*key).into()), v)),
        }
        return Ok(());
    }
    let (_, child) = e.iter_mut().find(|(k, _)| k.string() == Some(key)).ok_or_else(|| format!("'{key}' missing"))?;
    set(child, rest, v)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn nested_writing_and_refusals() {
        let mut r = dict_sasv(vec![(
            "vpn",
            dict_sv(vec![("data", Value::Dict("s".into(), "s".into(), vec![(Value::Str("password-flags".into()), Value::Str("1".into()))]))]),
        )]);
        set(&mut r, &["vpn", "data", "password-flags"], Value::Str("0".into())).unwrap();
        set(&mut r, &["vpn", "data", "username"], Value::Str("essai".into())).unwrap();
        set(&mut r, &["vpn", "secrets"], Value::Dict("s".into(), "s".into(), vec![])).unwrap();
        set(&mut r, &["vpn", "secrets", "password"], Value::Str("x".into())).unwrap();
        let data = field(field(&r, "vpn").unwrap(), "data").unwrap();
        assert_eq!(inputs(data).iter().map(|(k, v)| (*k, text(v).unwrap())).collect::<Vec<_>>(), [("password-flags", "0"), ("username", "essai")]);
        assert_eq!(field(field(field(&r, "vpn").unwrap(), "secrets").unwrap(), "password").and_then(text), Some("x"));
        assert_eq!(r.signature(), "a{sa{sv}}", "round trip: signature intact");
        assert!(set(&mut r, &["vpn", "data", "x"], Value::U32(1)).is_err(), "a{{ss}} refuse un u");
        assert!(set(&mut r, &["ipv4", "method"], Value::Str("auto".into())).is_err(), "section absent: named refusal");
        assert!(set(&mut r, &["vpn", "data", "username", "x"], Value::U32(1)).is_err(), "a string is not a dictionary");
        assert!(set(&mut r, &[], Value::U32(1)).is_err());
    }

    #[test]
    fn dictionary_read() {
        let d = dict_sv(vec![("Strength", Value::Octet(70)), ("Ssid", Value::Bytes(b"Maison".to_vec())), ("Paired", Value::Boolean(true))]);
        assert_eq!(field(&d, "Strength").and_then(integer), Some(70));
        assert_eq!(field(&d, "Ssid").and_then(bytes).as_deref(), Some(&b"Maison"[..]));
        assert!(matches!(field(&d, "Ssid").and_then(bytes), Some(Cow::Borrowed(_))), "borrowed block, never copied");
        assert_eq!(field(&d, "Paired").and_then(boolean), Some(true));
        assert_eq!(field(&d, "Absent"), None);
        assert_eq!(field(&Value::U32(1), "x"), None);
        assert_eq!(inputs(&d).len(), 3);
        assert!(inputs(&Value::U32(1)).is_empty());
        assert_eq!(strings(&Value::Array("o".into(), vec![Value::Path("/a".into())])), ["/a"]);
        assert_eq!(strings(&variant(Value::Array("s".into(), vec![Value::Str("b".into())]))), ["b"]);
        assert_eq!(sign(&variant(Value::I16(-60))), Some(-60));
        assert_eq!(integer(&Value::I32(-1)), None);
        assert_eq!(real(&variant(Value::Double(49.5))), Some(49.5));
        assert_eq!(real(&Value::U32(7)), Some(7.0));
        assert_eq!(real(&Value::Str("x".into())), None);
        assert_eq!(dict_sasv(vec![("x", dict_sv(vec![]))]).signature(), "a{sa{sv}}");
    }

    /// Readings taken from the old `bar/values.rs` (removed on 28/11): the bar depends on them.
    #[test]
    fn bar_reads() {
        assert_eq!(integer_large(&variant(Value::I32(-5))), Some(-5), "sign kept");
        assert_eq!(integer_large(&Value::Octet(62)), Some(62));
        assert_eq!(integer_large(&Value::I64(-1)), Some(-1));
        assert_eq!(integer_large(&Value::U64(7)), Some(7));
        assert_eq!(integer_large(&Value::I16(-2)), Some(-2));
        assert_eq!(integer_large(&Value::U16(3)), Some(3));
        assert_eq!(integer_large(&Value::U32(4)), Some(4));
        assert_eq!(integer_large(&Value::Str("1".into())), None);
        let t = Value::Array("y".into(), vec![Value::Octet(1), Value::Octet(2)]);
        assert_eq!(bytes(&t).as_deref(), Some(&[1u8, 2][..]), "array of Octet accepted");
        assert_eq!(bytes(&Value::U32(1)), None);
        assert_eq!(text(&variant(Value::Str("x".into()))), Some("x"));
    }
}
